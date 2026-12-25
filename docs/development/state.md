# yo — Current State

> **⚠ NOT A LOG.** Live state with pointers — current truth only. Per-release history → [`../../CHANGELOG.md`](../../CHANGELOG.md). Milestone path → [`roadmap.md`](roadmap.md). Audits → [`../audit/`](../audit/).
>
> **Last refresh**: 2026-12-25 (0.10.0: the line yo prints when this machine was too busy to read a reply in time, [ADR 0003](../adr/0003-warn-about-a-busy-machine.md)). The tests, sizes, position and the kernel rows this touches were re-checked at this release; the dependency and family sections, and in § Kernel coupling the clock, sleep and signal rows, at 0.9.0 the day before, against the agnos 1.58.2 source.

---

## Snapshot

| Field | Value |
|---|---|
| Current version | **0.10.0** |
| Cyrius pin | 6.7.24 · taar dep 0.10.0 |
| Status | **Both shipping backends work and are validated, and the tree is audited.** Linux is at POSIX-ping output parity for v4 + v6. AGNOS reaches ICMP through the sovereign kernel surface, is iron-validated, and passes its QEMU smoke; since 0.8.0 it honours `-W`, prints the kernel ICMP counters in `--diag`, and stops on SIGINT, and since 0.9.0 its clock counts microseconds, so RTTs are real to the 0.01 ms they print. On both, since 0.10.0, yo says on stderr when replies came within `-W` and this machine kept it from reading them in time. The 0.7.2 P(-1) fixed 25 findings ([report](../audit/2026-11-08-audit.md)). Windows / Apple are v1 backlog. |
| Backends | Linux (**working**) · AGNOS (**working, validated**) · Windows / Apple (post-1.0) |
| Tests | **600** assertions in `tests/yo.tcyr`; its guards are mutation-checked as they land (37 mutations at 0.7.2, 12 at 0.8.0, 14 at 0.9.0, every one caught; 64 at 0.10.0, all but one, which swaps two clock reads and shows only when yo is stopped between them), and the AGNOS-only guards the host cannot reach are mutation-checked through the QEMU smoke (§ Verification). `tests/yo.fcyr`: 20,000 deterministic fuzz rounds, 24 invariants, run plain and under `--poison`. `tests/integration/run.sh`: **44** end-to-end checks in a network namespace. CI runs the unit suite and these checks on x86_64 and again on the aarch64 build under `qemu-aarch64`. `tests/yo.bcyr`: 8 rows. Bare `cyrius test` also runs the `src/test.cyr` stub, so it reports 2 units. Exit codes are clamped to 1 (since 0.5.9). |
| Cleanliness | `cyrius audit` fully clean — fmt, lint, docs (every public fn documented) — and gated in CI. |
| Build size | **177,856 B** default (627 unreachable fns, 109,132 B). **68,616 B** with `CYRIUS_DCE=1`. AGNOS 190,856 B, or 69,224 B under DCE. aarch64 267,968 B. (0.9.0: 173,544 / 64,304; AGNOS 190,664 / 64,944; aarch64 267,752. In the file the code is padded to a whole page and the data follows it, so new code shows as nothing or as a page. In the default x86_64 build and both DCE builds it took one page more, 4096 B; the other 184 to 216 B of each difference are data.) iputils `ping` is 155,160 B, so the DCE build is smaller and the default build is not; the 1.0 size criterion turns on which one releases ship (roadmap 0.10.x). |
| Speed | 0.9.0 against 0.8.0 on a busy host, 2026-12-24. One `-c 1 -n -q 127.0.0.1`, fastest of 60 alternating rounds: **yo 1336 µs**, 0.8.0 1533 µs, iputils 2977 µs. (On an idle host 0.6.0 took 381 µs against iputils' 458 µs; not repeated since.) Benchmarks, fastest of 12 alternating runs, 0.8.0 → 0.9.0: `icmp_checksum` 64 B 241 → 154 ns, `icmp_build_echo_request` 478 → 205 ns, IPv4 parse 137 → 80 ns, IPv6 parse 799 → 430 ns, `output_ipv4_to_buf` 209 → 104 ns, `probe_reply_is_ours` raw+cksum 254 → 168 ns, PTR parse + hostname check 410 → 229 ns, question echo 289 → 129 ns. 0.9.0 → 0.10.0, processor time per probe, least of 250 alternating runs: answered over loopback 15.09 → 15.57 µs, lost 17.00 → 17.91 µs. |
| Iron-validation host | archaemenid (Beelink SER, AMD) |
| Family position | First entry in the network-tools family; sibling to `dig` and `whirl`, all three on the `taar` substrate |

## Current position

**0.9.0 closed backend parity as far as yo can take it.** `src/` holds no syscall
number, so the aarch64 build works and CI runs it. On AGNOS the clock went to
microseconds, and the interval sleep became one wait that a SIGINT ends. What remains
before 1.0 is three bands ([`roadmap.md`](roadmap.md)):

- **AGNOS evidence — any release**: a gateway-literal iron run, which would also be
  the first iron run of #100, the counters, the microsecond clock and the epoll
  sleep; and a decision on running AGNOS in CI. What the kernel does not offer is in
  § Kernel coupling: agnos raises no signal from the console, and a signal cannot end
  a reply wait.
- **0.9.x — Linux completeness** (still open; 0.10.0 did not wait for it): IPv6
  nameservers, ICMP error replies, answer owner-name checks, signed release
  artifacts, the integer-flag wrap.
- **0.10.x — behaviour decisions, then the surface freeze.** 0.10.0 made the first: a
  reply that came in time and was read too late stays lost, and yo says so. The
  audit's other choices (loss-% format, continuous mode, `-W`/`-i` units, interval
  semantics, the unprivileged minimum interval, exit aggregation, `-v`, source
  filtering, the missing-resolv.conf default, DCE release builds) have to be made
  before the CLI and output are frozen as the 1.0 contract.

## Verification — what is actually proven, and how

| Surface | Evidence | Gate |
|---|---|---|
| Linux ICMP v4 + v6, DNS both directions, scope IDs, v4-mapped, SOCK_RAW header strip, reply acceptance, CLI ranges, interruptible waits, no per-probe allocation, when a reply came and whether that was in time | 600 unit assertions, guards mutation-checked | `cyrius test` + `cyrius audit`, **in CI** |
| The AGNOS arm's decisions: the #100 echo bound (1 ms … 60 s), the #100 probe (field 4 = -1 → #55; 0 is a live kernel), the counter verdict, the timed-wait probe (#114), what the interval sleep does with each `epoll_wait` answer, the sleep slice, when the echo's round trip can be believed and what arrival it gives | pure helpers in `src/platform.cyr`, held by the same suite and mutation-checked there | `cyrius test`, **in CI** |
| Every byte parser (DNS, resolv.conf, ICMP frames, cmsg, IPv6 literals) | 20,000 fuzz rounds, 24 invariants, plain and under `--poison` (a heap overrun exits 86) | `cyrius fuzz`, **in CI** |
| The SOCK_RAW fallback (v4 + v6), Ctrl-C, multi-target stop, RSS over a long run, the seq wrap, a leading-zero octet, DNS end to end (PTR injection, a forged reply, fail-closed resolv.conf, CRLF), a reply that came in time and was read too late | `tests/integration/run.sh`: 44 checks in an `unshare` network + mount namespace with a fake DNS server, and a fake far host (`busy_host.py`) that delivers its reply while yo is held and lets it go again | **in CI** under `sudo unshare` |
| aarch64 Linux | the same 600 assertions and 44 checks on the `--aarch64` build under `qemu-aarch64` (user mode). At 0.8.0 the suite and 4 of 28 checks fail there. No run on aarch64 hardware is on record, and releases are x86_64 only | **in CI** |
| No syscall number in `src/` | a grep for a bare `syscall(`; 0.8.0 has 26 | **in CI** |
| AGNOS backend **compiles** | `cyrius build --agnos` | **in CI** |
| AGNOS backend **runs** | `scripts/agnos-qemu-smoke.sh`: boots agnos, types probes over QMP `send-key`, asserts on serial. 2026-12-25, on the released agnos 1.58.2 and gnoboot 0.10.1: 2/2 replies from the SLIRP gateway, in 2.15 and 0.17 ms; `-s 3000` refused with EMSGSIZE; `-W 500` × 2 lost probes in **1041 ms**, timed in the guest; `--diag` showing `icmp tx: 2 this run` with rx unmoved and the "requests left this host" verdict; a SIGINT in a 2 s interval ending yo in **1 ms** with its summary (the time includes the signal, the summary and the exit); a SIGINT about 5 ms into the interval sleep answered after **0.17 ms**, the median of nine, where 0.8.0 takes 41 to 50 ms; a SIGINT during the last reply wait stopping the run before the second target; a flood at `-W 100`, stopped eight times for 150 ms, saying that replies came in time and were read too late (6 to 8 of them, none lost), and the same against an address that does not answer saying nothing; no kernel fault. The SIGINTs and the stops come from `tests/agnos/yosmoke.cyr`, yo's parent in the guest. The `-W` gate allows 1700 ms for ~1000 ms of waiting. The console's drawing time used to count in every timed run, and on a busy host the `-W` run missed its gate; without it, 25 runs took 1034 to 1374 ms. **AGNOS-side mutations, through the smoke**: 6 of 6 at 0.8.0; 9 of 9 at 0.9.0 (no epoll watch, no `epoll_wait`, one with a timeout of 0, the timed wait never used, an epoll instance that watches nothing, a wait without a timeout, no interval sleep, the #40 clock, the echo always on #55); 6 of 6 since, about the replies read too late. The first four of those nine leave a sleep in slices, which only the `yosmoke wake` check tells from one wait. That yo reads its clock just before the echo is not held by the smoke, because a stop hardly ever falls between the start of a probe and that read. It was tried by hand, on agnos 1.58.2: with a 30 ms sleep built in there and `-W 25`, yo says nothing about its replies, which come after `-W`; counting from the start of the probe, it blames the machine for all of them. On the released agnos 1.57.9 the smoke passes on the slice fallback, and says that it left that check out; there yo does not know when a reply came, and the smoke checks that it says nothing. ⚠ the `ttl=64` it prints is a literal from `_ag_icmp_pong`, not a measurement | manual — needs the agnos / gnoboot / agnoshi checkouts, QEMU and OVMF |
| AGNOS on real hardware | agnos **1.51.7** burn, 2026-07-02: `yo google.com` **4/4 at 0% loss**, real DHCP lease. A gateway-literal run is not separately recorded, and nothing since (#100, the counters, SIGINT, the microsecond clock, the epoll sleep) has run on iron; 1.51.7 predates #100, the counters, #95 and the timed `epoll_wait`, so a new yo there takes its fallback for each (roadmap § AGNOS evidence) | manual burn |

## Dependencies (current)

**stdlib** (`cyrius.cyml [deps].stdlib`, 11 leaves — unchanged since the CLI landed):

```
string fmt alloc io vec str syscalls assert bench args flags
```

`args` + `flags` arrived with the CLI. DNS (0.4.0) and IPv6 (0.5.x) added none — the
resolver and the v6 framing are built directly on `platform_*` and stay in-tree.
`cyrius deps` vendors these into the gitignored `lib/`, hash-locked in `cyrius.lock`
(31 files at the 6.7.24 pin, each byte-identical to the bundled stdlib but taar's;
`poison`, `alloc_cx`, `alloc_scope` and `mmap` arrive transitively).

**Pin status**: `cyrius = "6.7.24"`; 6.7.22 is the least that taar 0.10.0 and the clock
(`sys_clock_monotonic_ns`) need. Read cyrius's `docs/development/ecosystem-migration.md`
at the target tag before the next move.

**taar** (`cyrius.cyml [deps.taar]`) — **0.10.0**, `modules = ["dist/taar.cyr"]`, commit
pin `f01c684` in `cyrius.lock`. yo consumes **one function**, `taar_ipv4_parse`, and its
failure value `TAAR_IPV4_PARSE_FAIL`; the bundle's `socket`/`dns` modules ride along and
DCE out. taar's names carry the `taar_` prefix since 0.9.1. Its bundle still defines
three old ones (`ipv4_parse`, `ipv4_format_to_buf`, `IPV4_PARSE_FAIL`, deprecated until
its 1.0.0), and in cyrius the last definition of a name wins, so yo must not define
those. It defines none of them.

**`path = "../taar"` is a local-mode override** (cyrius ≥ 6.7.6). A default `cyrius deps` /
`build` / `test` builds the tag, checks the commit pin, and prints
`hint: 1 dep has a local checkout not in use (taar)`. `CYRIUS_LOCAL=1` (or `--local`)
builds `../taar` from `build/local-deps/lib/` and writes neither `lib/` nor
`cyrius.lock`. CI and `release.yml` resolve with `cyrius deps --locked`, which fails by
name on a committed lock the tags no longer produce. `--locked` does not flag a leftover
old-tag commit row; regenerate the lock at a tag bump.

## Family (all three consumers now real)

| Repo | Version | Cyrius pin | taar | Relationship |
|---|---|---|---|---|
| **taar** | 0.10.0 | 6.7.24 | — | Substrate. yo folded `src/ipv4.cyr` onto it at 0.5.5. |
| **dig** | 0.5.2 | 6.7.18 | 0.6.2 | DNS resolver. Second `ipv4` consumer — it forced the extraction. |
| **whirl** | 0.8.0 | 6.7.24 | 0.10.0 | curl/wget. Third consumer; uses taar's `socket` + `dns`, which yo does not. |

Tagged versions, 2026-12-25. **Family drift**: yo and `whirl` are on cyrius 6.7.24 and
taar 0.10.0; the tagged `dig` pins 6.7.18 and taar 0.6.2. When it follows: taar's
unprefixed names are deprecated and go at its 1.0.0, and its IPv4 parser refuses a
leading zero. yo's 0.7.2 resolver findings (I, K, N) are worth checking in `dig`, which
carries its own resolver.

## Kernel coupling (AGNOS backend only)

The AGNOS backend reaches ICMP through the sovereign kernel ABI; the Linux backend has
no AGNOS coupling at all. The kernel logic lives in `agnos/kernel/core/net_icmp.cyr`
(`icmp_ping` + `net_handle_icmp`) and has been reachable from ring 3 since **agnos 1.45.4**.

**The kernel chose the focused shape, and yo adapted to it** — the echo is one-shot:
`icmp_echo_ex(dst_ip, timeout_ms)`#100 (agnos ≥ 1.56.48; `icmp_echo(dst_ip)`#55,
with a fixed ~3 s bound, before that) sends, waits, and returns the RTT in one
blocking call. So `platform_agnos.cyr` collapses `_send_to + _recv` onto it and
synthesises the reply packet locally. yo picks the arm once per process:
`net_config`#61 field 4 (`icmp_tx`) arrived in the same agnos commit as #100, and
an older kernel answers -1 to both. #100's -1 would read as a timeout, so the
probe is what keeps a new yo working on, for example, the 1.51.7 kernel it was
iron-validated on. The rationale and its costs are in
[ADR 0002](../adr/0002-focused-kernel-icmp-syscall.md); the acceptance consequences in
[architecture note 001](../architecture/001-reply-acceptance-invariants.md).

`src/probe.cyr` and `src/dns.cyr` call this platform surface. Both backends implement
all of it; the right-hand column is what AGNOS does:

| Platform call | AGNOS implementation |
|---|---|
| `platform_icmp_open()` | returns a sentinel fd (900) — there is no socket |
| `platform_icmp_send_to(fd, addr, pkt, len)` | **stores** the request (at most 2048 B; a longer one is refused with -EMSGSIZE); nothing is sent yet |
| `platform_icmp_recv_ext(fd, buf, max, ttl_out)` | calls `sys_icmp_echo_ex`#100 with -W as the bound (clamped to the kernel's 1 ms … 60 s), or `sys_icmp_echo`#55 on a kernel without #100, then synthesises the reply from the stored request. `ttl_out` gets a **nominal 64** — neither arm surfaces the real TTL |
| `platform_wait_readable` | "readable" at once: the wait happens inside the echo. ⚠ **A SIGINT does not end that wait.** An ordinary agnos signal is a pending bit: it wakes an `epoll_wait`#21 (next row), not the echo, where only a kill or a stop takes effect. So a SIGINT during the echo is seen when the echo returns, at the reply or at -W |
| `platform_icmp_look(fd, af, buf, max)` | **-11** (nothing there): no socket, and no reply is ever left behind. The echo looks at what has come in before it looks at its clock (agnos ≥ 1.57.7), so a reply in time is returned as one however late yo runs again |
| `platform_reply_arrival_us()` | a clock read just before the echo call, plus the echo's own round trip, which the kernel counts from inside the call to the moment the reply comes in, rounded up to the next millisecond. Too early only when yo loses the processor between that read and the call ([ADR 0003](../adr/0003-warn-about-a-busy-machine.md)). Believed only on agnos ≥ 1.57.18 (told by #114, as in the next row; the stamp itself is from 1.57.7) with a `uptime_us`#95 that answers; otherwise "not known", and yo does not warn |
| `platform_sleep_interruptible(sigfd, ms)` | one timed `sys_epoll_wait`#21 on the signalfd, to an absolute deadline: a SIGINT ends it at once, and another signal (-4) sends it back to the wait. Used only where `sys_power_source`#114 answers (agnos ≥ 1.57.18). The timed form is one release older, but on 1.57.17 nothing tells yo it is there, and before 1.56.40 the call halts the CPU with interrupts off when nothing is ready (read in the kernel source, not run). Otherwise `sys_sleep_ms`#41 in slices of at most 50 ms (`PLATFORM_SLEEP_SLICE_MS`), reading the signalfd before each |
| `platform_icmp6_*` | **unavailable** (`-1`) — agnos has no ICMPv6 syscall, so yo's v6 path is inert there |
| `platform_resolve_ifindex(name)` | **0** — no ifindex concept exposed to ring 3 |
| `platform_udp_open / _send_to / _recv` | `sys_udp_bind` / `sys_udp_send` / `sys_udp_recv` (#51-53), listener-id based, non-blocking with a host-side deadline. The kernel delivers by destination port alone, so `_recv` drops datagrams whose source is not the recorded peer (`platform_peer_match`) |
| `platform_random_u16()` | `sys_getrandom`#45, degrading to the clock if it fails |
| `platform_read_file(path, buf, max)` | `sys_open` / `sys_read` / `sys_close` |
| `platform_set_recv_timeout_ms(fd, ms)` | per fd, as `SO_RCVTIMEO` is on Linux: on the ICMP sentinel it is -W, which #100 enforces in the kernel; on a UDP listener the DNS poll deadline |
| `platform_now_us()` / `platform_sleep_ms(ms)` | `sys_clock_monotonic_ns` / 1000: `uptime_us`#95, or `uptime_ms`#40 on a boot whose timer calibration the kernel refused / `sys_sleep_ms`#41 |
| `platform_install_interrupt_watch()` / `_check_interrupted` / `_remove_interrupt_watch` | `sys_sigprocmask`#17 SIG_BLOCK on SIGINT, then `sys_signalfd`#18, watched by one epoll instance per process (#19-21) for the interval sleep; the check is a non-blocking `sys_read_nb` of the signalfd; remove drops the epoll watch, closes the signalfd and unblocks. The set comes from the stdlib's agnos `sigset_add` (agnos sets are `1 << sig`, not Linux's `1 << (sig - 1)`). ⚠ **No console key raises SIGINT on agnos** (agnos-userland-abi.md § 4.9), so Ctrl-C at the keyboard reaches no one; the signal must come from `kill`#16, which only yo's parent, yo itself or init may send |
| `platform_diag_reset()` / `platform_diag_dump()` | the address fields (`net_config`#61 fields 0..3) and the ICMP counters (fields 4..7, agnos ≥ 1.56.48): sampled at reset, printed as `N this run (M since boot)`, read by `platform_icmp_verdict` into "nothing left this host" / "sent, nothing came back" / "another process was pinging" |
| `platform_dns_server()` | `sys_net_dns_server` (`net_config`#61 field 3) — the DHCP-leased resolver, preferred over `/etc/resolv.conf` |

On Linux the same surface is POSIX:
- **TTL / hop limit:** `IP_RECVTTL` and `recvmsg` cmsg walking for the real TTL;
  `IPV6_RECVHOPLIMIT` for v6.
- **Waits:** `ppoll` on the socket and the SIGINT signalfd against the `-W` deadline.
  `SO_RCVTIMEO` remains as a backstop, and it is what DNS waits on.
- **When a reply came:** `SO_TIMESTAMP`, read from the same `recvmsg`. The stamp is on the
  wall clock; yo subtracts the difference between that clock and the monotonic one. When
  the difference has changed by more than 1 ms since yo last compared the two (the wall
  clock was set, or the machine slept), the answer is "not known". A change of 1 ms or
  less can be a small step or just the time between two clock reads, so yo subtracts the
  smaller of the two differences, which gives the later arrival. The last look at the
  socket after a lost probe is a `recvmsg` with `MSG_DONTWAIT`.
- **DNS:** a UDP socket connected to the nameserver.
- **Clock and signals:** `sys_clock_monotonic_ns`, `sys_sigprocmask` and `sys_signalfd`,
  like every other call through the stdlib wrapper for the target architecture.
- **Scope IDs:** a validated `/sys/class/net/<name>/ifindex` lookup, or a numeric zone.

## Carry-forward (dependent on other repos)

| Item | Blocked on | Owning repo |
|---|---|---|
| **IPv6 on agnos** — blocks `yo -6` there | agnos has **no IPv6 stack at all** (no `0x86DD` arm, no NDP, no ICMPv6; still so at 1.58.2); formally backlogged in agnos's `roadmap.md` § OPEN | agnos |
| Integer flags wrap silently past 2^64 | `lib/flags.cyr` has no overflow check, 6.7.24 included. cmdit has one, so adopting cmdit closes it without cyrius (roadmap 0.9.x) | cyrius, or yo by adopting cmdit |
| Family toolchain drift | the tagged `dig` (6.7.18 / taar 0.6.2) trails yo's 6.7.24 / taar 0.10.0 | dig |

## Consumers

None yet. yo IS a leaf consumer of the kernel; nothing depends on yo today.

## Cross-references

- [`roadmap.md`](roadmap.md) — the plan through v1.0 and the v1 backlog
- [`../audit/2026-11-08-audit.md`](../audit/2026-11-08-audit.md) — the 0.7.2 P(-1): findings, method, deferred items
- [`../adr/0001-per-backend-sovereignty.md`](../adr/0001-per-backend-sovereignty.md) · [`../adr/0002-focused-kernel-icmp-syscall.md`](../adr/0002-focused-kernel-icmp-syscall.md)
- [`../architecture/001-reply-acceptance-invariants.md`](../architecture/001-reply-acceptance-invariants.md) — what yo checks before believing a reply
- [`../guides/diagnosing-no-reply.md`](../guides/diagnosing-no-reply.md) — the `--diag` decision tree
- [`../adr/0003-warn-about-a-busy-machine.md`](../adr/0003-warn-about-a-busy-machine.md) — why a reply read too late does not count, and why yo says so
- `agnos/kernel/core/net_icmp.cyr` (`icmp_ping_us`, `net_handle_icmp`) + `agnos/kernel/core/syscall.cyr` (`num == 55`, `num == 100`, `num == 61`) — the kernel ICMP logic, the two ring-3 echo arms and the counters. Read the #55 / #100 comment blocks for the contract: RTT in ms, #55's fixed ~3 s bound, #100's caller bound clamped to 60 s and never early.
- `agnos/docs/development/agnos-userland-abi.md` § 4.9 — signals on agnos: `1 << sig` sets, no default action outside 9 / 18 / 19, no console signal.
- [agnosticos shared-crates.md § yo + taar](https://github.com/MacCracken/agnosticos/blob/main/docs/development/planning/shared-crates.md) — substrate plan

> **Doc hygiene note (2026-08-26, 0.6.0):** this file had drifted twice over, in two
> different ways, and both are worth remembering.
>
> **It lagged reality.** It described the AGNOS backend as gated and never-run while
> that backend had shipped at 0.5.3, been iron-validated at agnos 1.51.7 in July, and
> been running in QEMU since 0.5.11. The `args.cyr` gate it listed as open had closed
> at cyrius 6.0.87. Every one of those facts was checkable in source; none was checked.
> **Verify against code — including the claims in this file — never against prose,
> including this repo's own.**
>
> **And it had become a log.** ~80 lines of per-release "carryover" narrative for
> 0.3.0 through 0.5.2 sat under a heading that says NOT A LOG, duplicating
> `CHANGELOG.md`. That history now lives only in the CHANGELOG, where it belongs; this
> file is one current-state block again.
