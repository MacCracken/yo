#!/usr/bin/env bash
# tests/integration/run.sh — end-to-end checks that need a network namespace.
#
# What the unit suite cannot reach: the SOCK_RAW fallback, real Ctrl-C delivery,
# a multi-target run, RSS over a long run, DNS end to end, and a machine too busy to
# let yo read a reply. A letter in front of a check names the 0.7.2 audit finding it
# pins (docs/audit/2026-11-08-audit.md).
#
# Builds yo fresh into build/yo-integration on every run (set YO=<binary> to
# test another build instead, e.g. an older release for a before/after), then
# re-runs itself inside a new network + mount namespace. YO_ARCH=aarch64 builds
# for aarch64 instead and runs that binary under qemu-aarch64. The namespace:
#   - `unshare -r -n -m` where unprivileged user namespaces are allowed;
#   - else `sudo -n unshare -n -m` (GitHub's Ubuntu 24.04 runners restrict
#     unprivileged user namespaces through AppArmor).
# Inside, ping_group_range denies SOCK_DGRAM until the last few checks, so yo takes
# the SOCK_RAW fallback; a dummy interface gives a black-hole address (10.9.9.2, fd00::2);
# /etc/resolv.conf is bind-mounted to point at tests/integration/fake_dns.py on
# 127.0.0.1:53, and 1.1.1.1 (yo's fallback resolver) is a trap that logs any
# query it gets.
#
# Exit: 0 all passed, 1 any failed, 77 could not enter a namespace (CI sets
# YO_REQUIRE_NETNS=1 so that is a failure there, not a skip).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"

if [ "${YO_IN_NETNS:-0}" != 1 ]; then
    if [ -z "${YO:-}" ]; then
        YO="$ROOT/build/yo-integration"
        mkdir -p "$ROOT/build"
        case "${YO_ARCH:-}" in
        "")
            (cd "$ROOT" && cyrius build src/main.cyr "$YO") >/dev/null 2>&1 || { echo "build failed"; exit 1; } ;;
        aarch64)
            # $YO is a two-line wrapper here, so every check below runs it as it
            # runs a native binary; exec keeps its pid the one that is signalled.
            QEMU="$(command -v qemu-aarch64)" || { echo "YO_ARCH=aarch64 needs qemu-aarch64 on PATH"; exit 1; }
            YO="$ROOT/build/yo-integration-aarch64"
            (cd "$ROOT" && cyrius build --aarch64 src/main.cyr "$YO.elf") >/dev/null 2>&1 || { echo "build failed"; exit 1; }
            printf '#!/bin/sh\nexec "%s" "%s" "$@"\n' "$QEMU" "$YO.elf" > "$YO" && chmod +x "$YO" ;;
        *)
            echo "unknown YO_ARCH '$YO_ARCH' (aarch64, or unset for the host)"; exit 1 ;;
        esac
    fi
    if unshare -r -n -m true 2>/dev/null; then
        exec unshare -r -n -m -- env YO_IN_NETNS=1 YO="$YO" bash "$0"
    elif sudo -n true 2>/dev/null; then
        exec sudo -n unshare -n -m -- env YO_IN_NETNS=1 YO="$YO" PATH="$PATH" bash "$0"
    fi
    echo "SKIP: needs 'unshare -r -n -m' or passwordless sudo"
    if [ "${YO_REQUIRE_NETNS:-0}" = 1 ]; then exit 1; fi
    exit 77
fi

W="$(mktemp -d)"
DNS_PID=""
cleanup() { [ -n "$DNS_PID" ] && kill "$DNS_PID" 2>/dev/null; rm -rf "$W"; }
trap cleanup EXIT
pass=0; fail=0
ok()    { echo "  ok    $1"; pass=$((pass + 1)); }
bad()   { echo "  FAIL  $1"; fail=$((fail + 1)); }
check() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }
ms_since() { echo $(( ($(date +%s%N) - $1) / 1000000 )); }

# A check that samples or signals a running yo waits for what yo has done, not
# for time to pass. On a busy machine half a second may not even cover its start,
# least of all when qemu has to start first.
#
# cpu_ms PID              CPU time used so far; prints nothing once PID has ended
# after_cpu PID MS        wait until it has used MS of CPU time
# after_line PID FILE RE  wait until it has written a line matching RE to FILE
# Both waits return 1 when the process ends first, or after two minutes.
cpu_ms() { sed 's/^.*) //' "/proc/$1/stat" 2>/dev/null | awk -v hz="$(getconf CLK_TCK)" '{ print int(($12 + $13) * 1000 / hz) }'; }
rss_kb() { awk '/VmRSS/{print $2}' "/proc/$1/status" 2>/dev/null; }
after_cpu() {
    local end=$((SECONDS + 120)) used
    while [ "$SECONDS" -lt "$end" ]; do
        used="$(cpu_ms "$1")"
        [ -n "$used" ] || return 1
        [ "$used" -ge "$2" ] && return 0
        sleep 0.05
    done
    return 1
}
after_line() {
    local end=$((SECONDS + 120))
    while [ "$SECONDS" -lt "$end" ]; do
        grep -qE "$3" "$2" 2>/dev/null && return 0
        kill -0 "$1" 2>/dev/null || return 1
        sleep 0.05
    done
    return 1
}
# Send SIGINT to yo (pid $1), wait for its end and leave the time that took in
# $ms. A yo that had already ended was not interrupted: $ms is then past any limit.
interrupt() {
    local t0; t0=$(date +%s%N)
    if kill -INT "$1" 2>/dev/null; then wait "$1"; ms=$(ms_since "$t0"); else ms=999999; fi
}

# --- the namespace's network ---
ip link set lo up
ip link add d0 type dummy && ip link set d0 up
ip addr add 10.9.9.1/24 dev d0
ip addr add 1.1.1.1/32 dev d0          # yo's fallback resolver address: a trap
ip -6 addr add fd00::1/64 dev d0 nodad

# --- DNS: resolv.conf -> the fake server on 127.0.0.1 ---
printf 'nameserver 127.0.0.1\n' > "$W/resolv.conf"
mount --bind "$W/resolv.conf" /etc/resolv.conf || { echo "cannot bind-mount /etc/resolv.conf"; exit 1; }
python3 -I "$HERE/fake_dns.py" --listen 127.0.0.1 --trap 1.1.1.1 \
    --trap-log "$W/trap.log" --ready "$W/dns.ready" &
DNS_PID=$!
for _ in $(seq 50); do [ -e "$W/dns.ready" ] && break; sleep 0.1; done
[ -e "$W/dns.ready" ] || { echo "fake DNS server did not start"; exit 1; }

echo "yo integration — $("$YO" -h | head -1) — binary: $YO"
echo "ping_group_range: $(tr '\t' ' ' < /proc/sys/net/ipv4/ping_group_range)"

# --- A: the SOCK_RAW fallback ---
out=$("$YO" -q -n -c 1 -W 200 --diag 10.9.9.2 2>&1)
check "A: v4 takes the SOCK_RAW fallback here" grep -q 'SOCK_RAW' <<<"$out"
out=$("$YO" -q -n -c 1 -W 200 --diag fd00::2 2>&1)
check "A/M: --diag names the v6 SOCK_RAW fallback" grep -q 'SOCK_RAW' <<<"$out"
check "A: RAW v4 live host answers" grep -q '2 received' <<<"$("$YO" -q -n -c 2 -i 100 127.0.0.1)"
check "A: RAW v6 live host answers" grep -q '2 received' <<<"$("$YO" -q -n -c 2 -i 100 ::1)"
for fam in 4 6; do
    if [ "$fam" = 4 ]; then live=127.0.0.1; dead=10.9.9.2; else live=::1; dead=fd00::2; fi
    stolen=0
    for _ in 1 2 3; do
        "$YO" -q -n -c 3 -W 500 -i 500 "$live" >/dev/null 2>&1 &
        a=$!
        "$YO" -q -n -c 3 -W 500 -i 500 "$dead" > "$W/b" 2>&1; rb=$?
        wait "$a"
        if [ "$rb" -ne 1 ] || ! grep -q ' 0 received' "$W/b"; then stolen=$((stolen + 1)); fi
    done
    check "A: v$fam dead host stays dead beside a live probe (3 of 3 runs)" [ "$stolen" -eq 0 ]
done

# --- G: sequence numbers past 65535 ---
# The replies come over loopback at once. -W is long because yo counts a probe as
# lost when it gets no CPU for that long between the send and the wait; at 200 ms a
# busy machine lost up to 25 of them that way.
check "G: 65540 probes, 65540 replies" grep -q '65540 received' <<<"$("$YO" -q -n -c 65540 -i 0 -W 5000 127.0.0.1)"

# --- F: no per-probe memory growth ---
"$YO" -q -n -c 100000000 -i 0 127.0.0.1 >/dev/null 2>&1 &
p=$!; r1=""; r2=""
# The first reading comes after 0.5 s of CPU time. Memory still grows until yo has
# started: under qemu by several MB, over its first 40 ms of CPU time or so.
if after_cpu "$p" 500; then
    r1=$(rss_kb "$p"); c1=$(cpu_ms "$p")
    after_cpu "$p" $((c1 + 2000)) && r2=$(rss_kb "$p")
fi
kill "$p" 2>/dev/null; wait "$p" 2>/dev/null
check "F: RSS flat over 2 s (CPU time) of flood probing (${r1:-no reading} -> ${r2:-no reading} KB)" bash -c '[ -n "$1" ] && [ -n "$2" ] && [ $(($2 - $1)) -lt 1024 ]' _ "$r1" "$r2"

# --- E: waits end on Ctrl-C, and so does the run ---
out=$("$YO" -W 0 127.0.0.1 2>&1); rc=$?
check "E: -W 0 refused (it meant: wait forever)" [ "$rc" -eq 2 ]
"$YO" -n -c 3 -i 10000 127.0.0.1 > "$W/e1" 2>&1 &
p=$!; after_line "$p" "$W/e1" 'seq=0 .*rtt='; sleep 1; interrupt "$p"
check "E: Ctrl-C ends a 10 s interval sleep within 1 s (${ms} ms)" [ "$ms" -lt 1000 ]
check "E: ...and the summary still prints" grep -q '1 sent' "$W/e1"
"$YO" -n -c 3 -W 5000 10.9.9.2 > "$W/e2" 2>&1 &
p=$!; after_line "$p" "$W/e2" '^yo 10\.9\.9\.2 '; sleep 1; interrupt "$p"
check "E: Ctrl-C ends a 5 s reply wait within 1 s (${ms} ms)" [ "$ms" -lt 1000 ]
"$YO" -n -c 5 -i 500 127.0.0.1 127.0.0.1 > "$W/e3" 2>&1 &
p=$!; after_line "$p" "$W/e3" 'seq=0 .*rtt='; interrupt "$p"
check "E: Ctrl-C stops a two-target run after the first target" [ "$(grep -c '^yo ' "$W/e3")" -eq 1 ]

# --- H, L, P, Q: CLI and error paths ---
check "H: -s 70000 refused" [ "$("$YO" -s 70000 127.0.0.1 >/dev/null 2>&1; echo $?)" -eq 2 ]
check "L: an unroutable send says ENETUNREACH, not timeout" grep -q 'ENETUNREACH' <<<"$("$YO" -n -c 1 192.0.2.1 2>&1)"
# This time holds yo's start too, which is slow in bursts on a busy machine. So try
# until one run is within the limit, 20 times at most: a yo that waits for something
# is past it every time.
for _ in $(seq 20); do
    t0=$(date +%s%N); out=$("$YO" -4 ::1 2>&1); rc=$?; ms=$(ms_since "$t0")
    [ "$ms" -lt 500 ] && break
done
check "P: -4 with an IPv6 literal fails at once, saying why (${ms} ms)" bash -c '[ "$1" -eq 2 ] && [ "$2" -lt 500 ] && grep -q -- "-4 given" <<<"$3"' _ "$rc" "$ms" "$out"
check "P: -6 with an IPv4 literal fails" [ "$("$YO" -6 127.0.0.1 >/dev/null 2>&1; echo $?)" -eq 2 ]
# 127.0.0.01 used to be read as 127.0.0.1. inet_aton(3) reads such an octet as
# octal, so the same string could name two hosts; now it is a name nobody has.
out=$("$YO" -c 1 127.0.0.01 2>&1); rc=$?
check "an IPv4 octet with a leading zero is not an address" bash -c '[ "$1" -eq 2 ] && grep -q "cannot resolve host: 127.0.0.01" <<<"$2"' _ "$rc" "$out"
check "Q: --help is all on stdout" [ "$("$YO" -h 2>&1 >/dev/null | wc -c)" -eq 0 ]
check "Q: --help lists every option" [ "$("$YO" -h 2>/dev/null | grep -cE '^ +-')" -ge 11 ]

# --- C, K: what DNS answers are believed ---
out=$("$YO" -c 1 127.0.0.1 2>&1)
check "C: an ESC-laden PTR name never reaches the terminal" bash -c '! grep -q $'"'"'\x1b'"'"' <<<"$1"' _ "$out"
check "C: ...and the banner shows no name for it" grep -qx 'yo 127.0.0.1 — 56 bytes' <<<"$(head -1 <<<"$out")"
check "C: a clean PTR name is still shown" grep -q '(gw.test)' <<<"$("$YO" -c 1 -W 200 10.9.9.1 2>&1)"
check "K: plain.test resolves through the fake server" grep -q '(127.0.0.1)' <<<"$("$YO" -4 -c 1 plain.test 2>&1)"
check "K: a forged answer from another port is ignored" grep -q '(127.0.0.1)' <<<"$("$YO" -4 -c 1 forge.test 2>&1)"

# --- I, N: resolv.conf ---
printf 'nameserver 127.0.0.1\r\n' > "$W/resolv.conf"
check "N: a CRLF resolv.conf works" grep -q '(127.0.0.1)' <<<"$("$YO" -4 -c 1 plain.test 2>&1)"
printf 'nameserver fe80::1\n' > "$W/resolv.conf"
rm -f "$W/trap.log"
out=$("$YO" -4 -c 1 plain.test 2>&1); rc=$?
check "I: only-IPv6 resolvers -> cannot resolve (exit 2)" [ "$rc" -eq 2 ]
check "I: ...and nothing went to the 1.1.1.1 fallback" [ ! -s "$W/trap.log" ]
printf 'search test\n' > "$W/resolv.conf"
"$YO" -4 -c 1 -W 200 plain.test >/dev/null 2>&1
check "I: a resolv.conf naming no server still falls back to 1.1.1.1" [ -s "$W/trap.log" ]

# --- a busy machine: replies that came within -W and were read after it ---
# busy_host.py answers for 10.9.9.7 and fd00::7, in time or late, and keeps yo from
# running meanwhile. yo says so in one line on stderr, and only when the reply was in
# time; stdout and the exit status know nothing of it.
#
# busy ADDR HOLD REPLY [YO-ARG...] runs one such case and leaves yo's output in $W/out
# and $W/err and its exit status in $rc.
busy() {
    local addr="$1" hold="$2" reply="$3"; shift 3
    python3 -I "$HERE/busy_host.py" --iface d0 --target "$addr" --hold "$hold" --reply "$reply" \
        -- "$YO" -n "$@" > "$W/out" 2> "$W/err"; rc=$?
}
# too_late ADDR LOST: the line yo prints for one reply read too late.
too_late() { echo "yo: $1: this machine was too busy (or yo was stopped). Replies that came within -W but were read too late: 1; counted as lost: $2. Use a longer -W, or a quieter machine."; }
# lost / received: yo's stdout and exit status are those of one probe that was.
lost()     { [ "$rc" -eq 1 ] && grep -qx '  seq=0  timeout' "$W/out" && grep -qx '1 sent · 0 received · 100% loss' "$W/out"; }
received() { [ "$rc" -eq 0 ] && grep -qE '^  seq=0 .*rtt=' "$W/out" && grep -q '^1 sent · 1 received · 0% loss · ' "$W/out"; }
# warned ADDR HOLD LOST: a reply in time, and yo held. yo must say so, and nothing
# else. It has three tries: yo reads two clocks one after the other to tell when the
# reply came, and is silent if this machine really is so busy that it was stopped
# between them each of the eight times it tried.
warned() {
    local n
    for n in 1 2 3; do
        busy "$1" "$2" intime
        [ "$(cat "$W/err")" = "$(too_late "$1" "$3")" ] && return 0
    done
    return 1
}
shown() { echo "        exit status $rc, output:"; cat "$W/out" "$W/err" | sed 's/^/        | /'; }
busy_checks() {      # busy_checks NAME: the cases of both families, on the socket yo gets now
    local fam addr said
    for fam in 4 6; do
        if [ "$fam" = 4 ]; then addr=10.9.9.7; else addr=fd00::7; fi
        if warned "$addr" send 1 && lost; then ok "busy, $1 v$fam: held after the send: lost, and yo says the reply was here"
        else bad "busy, $1 v$fam: held after the send: lost, and yo says the reply was here"; shown; fi
        if warned "$addr" wait 0 && received; then ok "busy, $1 v$fam: held in the wait: received, and yo says it was read too late"
        else bad "busy, $1 v$fam: held in the wait: received, and yo says it was read too late"; shown; fi
        said=""
        busy "$addr" send late;  { [ ! -s "$W/err" ] && lost; }     || said="$said; held after the send"
        busy "$addr" wait late;  { [ ! -s "$W/err" ] && received; } || said="$said; held in the wait"
        # Not held, yo has given up by then, unless this machine really holds it up.
        busy "$addr" no   late;  { [ ! -s "$W/err" ] && { lost || received; }; } || said="$said; not held"
        busy "$addr" send never; { [ ! -s "$W/err" ] && lost; }     || said="$said; no reply at all"
        check "busy, $1 v$fam: yo is silent about a reply after -W, and about none$said" [ -z "$said" ]
    done
}
busy_checks raw
warned_q() { local n; for n in 1 2 3; do busy 10.9.9.7 send intime -q 10.9.9.2; [ -s "$W/err" ] && return 0; done; return 1; }
check "busy: with -q too, one line, for the target it is about" bash -c '[ "$1" = "$2" ]' _ "$(warned_q; cat "$W/err")" "$(too_late 10.9.9.7 1)"
check "a silent target and an answering one leave stderr empty" [ -z "$("$YO" -n -c 3 -i 0 -W 100 10.9.9.2 fd00::2 2>&1 >/dev/null; "$YO" -n -c 50 -i 0 -W 60000 127.0.0.1 ::1 2>&1 >/dev/null)" ]
# Last, because it cannot be undone here: ping sockets for group 0.
echo '0 0' > /proc/sys/net/ipv4/ping_group_range
check "yo gets a ping socket now" grep -q 'SOCK_DGRAM' <<<"$("$YO" -q -n -c 1 -W 200 --diag 10.9.9.2 2>&1)"
busy_checks ping

echo "integration: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
