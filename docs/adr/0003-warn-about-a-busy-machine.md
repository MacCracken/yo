# 0003 — Warn about a busy machine, do not count its late reads

**Status**: Accepted
**Date**: 2026-12-25

## Context

yo reads the clock before it looks at the socket. When yo itself gets no processor
time for longer than `-W`, the probe is counted as lost although its reply is in the
socket: the network did its part, and the machine yo runs on did not. A reply that comes
while yo waits for it, and that yo reads late for the same reason, is counted as
received, with an RTT that is mostly the time yo was not running. Neither line says so,
and both send the reader to look at the network.

Two questions follow: does such a reply count, and how does yo know that the fault was
this machine's?

## Decision

**The counts stay as they are, and yo says on stderr when this machine was at fault.**

- A probe whose reply yo had not read when `-W` ran out is lost. Standard output and the
  exit status are what they were.
- After the summary, one line on stderr says how many replies came within `-W` and were
  read after it, and how many of those count as lost. No line when there were none.
- yo claims this only when the kernel says when the reply came: the socket time stamp
  on Linux (`SO_TIMESTAMP`), the echo's own round trip on AGNOS. Without a time that can
  be right, yo says nothing.
- A reply that came after `-W` does not raise it (two rare cases apart, below), and
  neither does one that yo read within 2 ms of its coming (20 ms on AGNOS, whose
  scheduler ticks every 10). A missing line is better than a false one: where yo can only
  put the arrival between two times, it takes the later one.

## Consequences

- **Positive** — Loss caused by the local machine can be told from loss on the path,
  with nothing to switch on and nothing for a script to parse differently.
- **Negative** — The line is not complete. When the processor goes away between the
  start of `-W` and the send, the reply really does come after `-W`, and yo is silent:
  on one processor shared with six busy loops it explained about half of the losses.
  A clock set by more than 1 ms, or a kernel that gives no stamp, silences it too.
- **Negative** — In two rare cases a reply looks earlier than it was, and one that came
  after `-W` can raise the line. On AGNOS the kernel counts the round trip from inside the
  echo call, and yo counts on from a clock read just before that call. A yo that loses the
  processor between the two takes the reply for that much earlier. The line blames the
  right side even then: the round trip alone was within `-W`, and this machine added the
  rest. On Linux, a wall clock that was set back before the reply came and forward by as
  much after it, to within 1 ms, leaves nothing that yo could see.
- **Negative** — Each answered probe costs about 0.5 us of processor time more on
  Linux, for the stamp, and each lost one about 1 us, for one more look at the socket.
- **Neutral** — `-W` still bounds the wait and not the count: a reply that comes after
  `-W` and is read by a wait that was late to end is still counted as received.

## Alternatives considered

- **Count the reply that one last look finds.** The loss figure would then depend less
  on the machine. But its RTT would be the time yo was not running, or would need the
  kernel's stamp in place of yo's own clock, and yo would report as healthy a run that
  it could not follow.
- **Say nothing.** The loss is honest as yo counts. But the user cannot see that a
  longer `-W` or a quieter machine is the cure.
- **Guess from the time that has passed** (the loop is late, so the machine is busy). A
  slow reply and a slow machine look alike from there, and yo would blame the machine
  for the network's fault.
- **A nanosecond stamp** (`SO_TIMESTAMPNS`). yo counts in microseconds, and qemu-user,
  which runs the aarch64 tests, does not pass that option on.
