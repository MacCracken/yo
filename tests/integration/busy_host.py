#!/usr/bin/env python3
"""The far host for yo's integration checks, and the busy machine yo runs on.

tests/integration/run.sh has a dummy interface whose addresses nothing answers. This
program answers for one of them, as late as it is told to, and keeps yo from running
for a while, so that each case of "the reply came, but yo did not read it" happens on
purpose and every time.

    busy_host.py --iface d0 --target ADDR --hold send|wait|no --reply intime|late|never
                 [--wait-ms N] -- YO [ARG...]

It runs `YO ARG... -c 1 -W N ADDR` and prints what yo printed, on the same streams.
Its exit status is yo's, or 70 when it could not make the case happen.

  --hold send   yo stops as its send returns, before it can look at the clock or the
                socket again. A debugger stop (ptrace) does that: yo runs from system
                call to system call, and the one after which the request is on the wire
                was the send. That needs no luck, and holds for qemu-aarch64 too.
  --hold wait   yo is stopped with SIGSTOP once it sleeps in its wait for the reply,
                surely before that wait is over.
  --hold no     yo runs freely.

  --reply intime  the reply is delivered while yo is held, surely before -W runs out.
  --reply late    the reply is delivered surely after -W has run out.
  --reply never   there is no reply.

"Surely before" is before the clock reaches -W counted from a moment before the send.
On a machine too busy for that the attempt does not count, and the next one gets twice
the -W. A held yo goes on when -W has surely run out and the reply, if there is one,
has been there for a while. Python 3 standard library only; needs CAP_NET_RAW.
"""
import argparse
import ctypes
import ipaddress
import os
import select
import signal
import socket
import struct
import sys
import time

MARGIN = 0.05                  # how surely "surely" is, in seconds
ATTEMPTS = 8
ETH_P_ALL = 3
SO_TIMESTAMP = 29
PTRACE_TRACEME, PTRACE_DETACH, PTRACE_SYSCALL, PTRACE_SETOPTIONS = 0, 17, 24, 0x4200
PTRACE_O_TRACESYSGOOD, PTRACE_O_EXITKILL = 1, 0x100000

libc = ctypes.CDLL(None, use_errno=True)
libc.ptrace.restype = ctypes.c_long
libc.ptrace.argtypes = [ctypes.c_long, ctypes.c_long, ctypes.c_void_p, ctypes.c_void_p]


def ptrace(request, pid, data=0):
    if libc.ptrace(request, pid, None, data) < 0:
        raise OSError(ctypes.get_errno(), "ptrace %d" % request)


def checksum(data):
    if len(data) % 2:
        data += b"\0"
    s = sum(struct.unpack("!%dH" % (len(data) // 2), data))
    while s >> 16:
        s = (s & 0xFFFF) + (s >> 16)
    return ~s & 0xFFFF


class Host:
    """Sees the requests yo sends to `target`, and delivers replies to them."""

    def __init__(self, iface, target):
        self.target = ipaddress.ip_address(target).packed
        self.v6 = len(self.target) == 16
        # On a dummy interface a frame that yo sends goes nowhere else, but a packet
        # socket on it gets a copy, before the send returns.
        self.wire = socket.socket(socket.AF_PACKET, socket.SOCK_DGRAM, socket.htons(ETH_P_ALL))
        self.wire.bind((iface, ETH_P_ALL))
        self.wire.setblocking(False)
        # The kernel stamps a frame as it comes in only once a socket has asked for
        # stamps, and begins to a moment after the first one did. (Until then a stamp
        # is made up when the frame is read, and yo has nothing to say.) So ask now,
        # and wait for the first stamp that is older than the read.
        self.stamps = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.stamps.setsockopt(socket.SOL_SOCKET, SO_TIMESTAMP, 1)
        self.stamps.bind(("127.0.0.1", 0))
        while True:
            self.stamps.sendto(b"", self.stamps.getsockname())
            time.sleep(0.002)
            before_read = time.time()
            _, records, _, _ = self.stamps.recvmsg(1, 64)
            secs, usecs = struct.unpack("@ll", records[0][2])
            if secs + usecs / 1e6 < before_read:
                break
        # The reply comes from an address this machine does not have, so it is sent
        # with its own IP header; it is for this machine, so it goes over loopback.
        self.out = socket.socket(socket.AF_INET6 if self.v6 else socket.AF_INET,
                                 socket.SOCK_RAW, socket.IPPROTO_RAW)

    def request(self, timeout=0):
        """The next echo request to the target as (source, ICMP message), or None."""
        end = time.monotonic() + timeout
        while True:
            try:
                p = self.wire.recv(65535)
            except BlockingIOError:
                left = end - time.monotonic()
                if left <= 0:
                    return None
                select.select([self.wire], [], [], left)
                continue
            if self.v6:
                if p[0] >> 4 == 6 and p[6] == 58 and p[24:40] == self.target and p[40] == 128:
                    return p[8:24], p[40:]
            else:
                ihl = (p[0] & 15) * 4
                if p[0] >> 4 == 4 and p[9] == 1 and p[16:20] == self.target and p[ihl] == 8:
                    return p[12:16], p[ihl:struct.unpack("!H", p[2:4])[0]]

    def reply(self, request):
        src, msg = request
        body = msg[4:]                  # ident, sequence number, payload
        if self.v6:
            head = b"\x81\0"
            pseudo = self.target + src + struct.pack("!II", len(msg), 58)
            icmp = head + struct.pack("!H", checksum(pseudo + head + b"\0\0" + body)) + body
            ip = struct.pack("!IHBB", 6 << 28, len(icmp), 58, 64) + self.target + src
            self.out.sendto(ip + icmp, (socket.inet_ntop(socket.AF_INET6, src), 0))
        else:
            head = b"\0\0"
            icmp = head + struct.pack("!H", checksum(head + b"\0\0" + body)) + body
            # The kernel fills in the length and the checksum of this IP header.
            ip = struct.pack("!BBHHHBBH", 0x45, 0, 0, 0, 0, 64, 1, 0) + self.target + src
            self.out.sendto(ip + icmp, (socket.inet_ntoa(src), 0))


def state(pid):
    """The process state of `pid`, and how often it has gone to sleep so far."""
    with open("/proc/%d/status" % pid) as f:
        lines = dict(line.split(":", 1) for line in f)
    return lines["State"].split()[0], int(lines["voluntary_ctxt_switches"])


def stop_in_wait(pid):
    """Stop yo in its wait for the reply: once it has slept through 5 ms in one go,
    which it does nowhere else. False when it ended first."""
    before = None
    while True:
        now = state(pid)
        if now[0] in "ZX":
            return False
        if now[0] == "S" and now == before:
            break
        before = now
        time.sleep(0.005)
    os.kill(pid, signal.SIGSTOP)
    while state(pid)[0] not in "TtZX":
        time.sleep(0.001)
    return state(pid)[0] in "Tt"


def sleep_until(t):
    while time.monotonic() < t:
        time.sleep(max(0.0, t - time.monotonic()))


def attempt(host, a, wait_s):
    """One run of yo. Returns (its exit status, output, errors), or None when this
    machine was too slow for the case asked for: the reply that had to be in time may
    not have been, or yo's wait may have been over before it could be stopped there."""
    argv = a.yo + ["-c", "1", "-W", str(int(wait_s * 1000)), a.target]
    while host.request() is not None:
        pass
    out_r, out_w = os.pipe()
    err_r, err_w = os.pipe()
    pid = os.fork()
    if pid == 0:
        try:
            os.dup2(out_w, 1)
            os.dup2(err_w, 2)
            libc.ptrace(PTRACE_TRACEME, 0, None, None)
            os.execv(argv[0], argv)
        finally:
            os._exit(127)
    os.close(out_w)
    os.close(err_w)

    # Step yo from system call to system call until its request is on the wire. yo read
    # the clock for the start of -W in one of the last few steps, so -W cannot run out
    # before `floor` + wait_s, `floor` being a time some steps further back.
    _, st = os.waitpid(pid, 0)          # stopped by its execve
    if not os.WIFSTOPPED(st):
        raise RuntimeError("cannot run " + argv[0])
    ptrace(PTRACE_SETOPTIONS, pid, PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL)
    steps = [time.monotonic()] * 8
    sig = 0
    while True:
        ptrace(PTRACE_SYSCALL, pid, sig)
        _, st = os.waitpid(pid, 0)
        if not os.WIFSTOPPED(st):
            raise RuntimeError("yo ended before it sent a request")
        # A system call, or the exec of what a wrapper script runs, stops yo with a
        # SIGTRAP that is not for it. Any other signal is, so it goes on with that one.
        sig = os.WSTOPSIG(st)
        if sig & 0x7F == signal.SIGTRAP:
            sig = 0
        request = host.request()
        if request is not None:
            break
        steps = steps[1:] + [time.monotonic()]
    floor, seen = steps[0], time.monotonic()
    over = seen + wait_s + MARGIN       # -W has surely run out here

    if a.hold != "send":
        ptrace(PTRACE_DETACH, pid)
    held = stop_in_wait(pid) if a.hold == "wait" else True
    if a.reply == "intime":
        host.reply(request)
    if (a.hold == "wait" or a.reply == "intime") and (not held or time.monotonic() >= floor + wait_s):
        os.kill(pid, signal.SIGKILL)
        os.waitpid(pid, 0)
        os.close(out_r)
        os.close(err_r)
        return None
    if a.reply == "late":
        sleep_until(over)
        host.reply(request)
        over = time.monotonic() + MARGIN
    if a.hold != "no":
        sleep_until(over)
        if a.hold == "send":
            ptrace(PTRACE_DETACH, pid)
        else:
            os.kill(pid, signal.SIGCONT)

    with os.fdopen(out_r, "rb") as f:
        out = f.read()
    with os.fdopen(err_r, "rb") as f:
        err = f.read()
    _, st = os.waitpid(pid, 0)
    return os.waitstatus_to_exitcode(st), out, err


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--iface", required=True)
    p.add_argument("--target", required=True)
    p.add_argument("--hold", choices=("send", "wait", "no"), required=True)
    p.add_argument("--reply", choices=("intime", "late", "never"), required=True)
    p.add_argument("--wait-ms", type=int, default=200)
    p.add_argument("yo", nargs="+")
    a = p.parse_args()
    host = Host(a.iface, a.target)
    wait_s = a.wait_ms / 1000
    for _ in range(ATTEMPTS):
        done = attempt(host, a, wait_s)
        if done is not None:
            code, out, err = done
            sys.stdout.buffer.write(out)
            sys.stdout.flush()
            sys.stderr.buffer.write(err)
            return code
        wait_s *= 2
    print("busy_host.py: this machine is too busy to do its part within %d ms"
          % (wait_s * 500), file=sys.stderr)
    return 70


if __name__ == "__main__":
    sys.exit(main())
