# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [0.10.0] - 2026-12-25

### Added

- **yo says so when this machine was too busy to read a reply in time.** A probe is lost
  when yo has not read its reply by the end of `-W`, and also when the reply had come
  and yo itself got no processor time to read it. The loss then looked like the
  network's. Now one line follows the summary, on stderr:

  ```
  yo: 10.9.9.7: this machine was too busy (or yo was stopped). Replies that came within -W but were read too late: 1; counted as lost: 1. Use a longer -W, or a quieter machine.
  ```

  What yo counts did not change, nor did anything on stdout or the exit status, and
  there is no option for it: such a probe is still lost
  ([ADR 0003](docs/adr/0003-warn-about-a-busy-machine.md)). The first number also takes in
  replies that yo was waiting for and read late; those count as received, with an RTT
  longer than `-W`.
- yo claims this only when the kernel says when the reply came: `SO_TIMESTAMP` on Linux,
  the echo's own round trip on AGNOS (1.57.18 or later). A reply that came after `-W`
  does not raise it, but for two rare cases that the ADR names, nor does a stamp that is
  missing or lies in the future, nor a wall clock that was set meanwhile, nor a reply read
  within 2 ms of its coming (20 ms on AGNOS). It does not find every case: when the
  processor goes away before the request has left, the reply does come after `-W`. In
  floods of 40,000 loopback probes at `-W 1`, on one processor shared with six busy loops,
  it accounted for 197 to 225 of the 389 to 463 lost.
- On AGNOS no probe is lost this way, because the kernel looks at what has come in before
  it looks at the clock. The line there is about replies that were read late.

The cost on Linux, in processor time per probe (the least of 250 alternating runs): 15.09 →
15.57 us for one answered over loopback, 17.00 → 17.91 us for a lost one, which gets one
more look at the socket that cannot wait. The default build grows from 173,544 to
177,856 B, the `CYRIUS_DCE=1` one from 64,304 to 68,616 B.

### Tests and CI

- Unit: 523 → 600 assertions: the decision at its edges, the time stamp read out of the
  kernel's record and moved to yo's clock, a clock that was set, and the last look, which
  takes at most 64 frames and does not wait. Fuzz: 22 → 24 invariants. Of 64 mutations
  of the new code 63 were caught; the last swaps the order of two clock reads, which
  shows only when yo is stopped between them.
- Integration: 29 → 44 checks. `tests/integration/busy_host.py` answers for an address of
  its own and holds yo while the reply comes in, or until long after `-W`: before yo
  looks at the socket (a debugger stop as the send returns) and in its wait (SIGSTOP). Both
  families, on raw and on ping sockets, with a late reply and no reply as controls.
- `scripts/agnos-qemu-smoke.sh` stops a flooding yo eight times for longer than `-W` and
  expects the line, and expects none for a target that does not answer. 6 mutations of
  the AGNOS arm and the output, 6 caught. It passes on agnos 1.58.2, and on 1.57.9, where
  yo must stay silent.

## [0.9.0] - 2026-12-24

yo moves to cyrius 6.7.24 and taar 0.10.0. The Linux backend no longer holds any
syscall number, so its aarch64 build works, and the AGNOS backend gets a
microsecond clock and an interval sleep that a signal ends at once.

### Changed

- **An IPv4 octet with a leading zero is no longer an address.** yo read
  `127.0.0.010` as 127.0.0.10; iputils `ping` reads the same text as octal and
  pings 127.0.0.8. yo now treats such text as a host name and asks the resolver,
  as it does for any other name. If the resolver does not know it, yo exits with 2.
  systemd-resolved accepts the form and answers with the decimal reading; the
  banner then shows the address it gave. The rule is taar's, whose parser has
  refused leading zeros since 0.8.2; yo comes from 0.6.2. It holds in the other two
  places yo reads an IPv4 address: the tail of an IPv6 literal (`::ffff:010.1.1.1`)
  and a `nameserver` line, where a leading zero makes the server unusable. A file
  that names only unusable servers fails closed, as before.
- **RTTs on AGNOS show fractions of a millisecond.** The clock is now
  `sys_clock_monotonic_ns`, which reads `uptime_us`#95 and counts microseconds; it
  was `uptime_ms`#40, so every RTT was a whole millisecond and a LAN reply printed
  `0.00 ms`. RTTs print to 0.01 ms, as on Linux: in the QEMU smoke the gateway now
  answers in, for example, 0.20 and 0.98 ms. On a boot whose timer calibration the
  kernel refused, the clock falls back to #40.
- **The interval sleep on AGNOS is one wait, not slices.** It is a timed
  `epoll_wait`#21 on the SIGINT signalfd, so a SIGINT ends it at once and yo is
  not woken every 50 ms to look. Signalled near the start of a sleep in the QEMU
  smoke, yo answers after 0.2 ms (the median of nine signals); 0.8.0, signalled the
  same way, took 41 to 50 ms in three smoke runs. agnos has had that wait since
  1.57.17. yo asks for it only from 1.57.18, the first kernel it can tell apart
  (`power_source`#114 answers there), and keeps the 50 ms slices on anything older.

### Fixed

- **The aarch64 Linux build works.** `src/platform_linux.cyr` called the kernel by
  x86_64 number. An `--aarch64` build was clean and then wrong: the signal-mask
  call ran `removexattr` and the `signalfd4` call ran `pkey_alloc`, so the
  Ctrl-C watch never worked. Run under `qemu-aarch64`, 0.8.0 fails its unit suite
  and 4 of its 28 integration checks, all four about Ctrl-C. All 26 calls now go
  through the stdlib's `sys_*` wrappers. The clock is the stdlib's too
  (`sys_clock_monotonic_ns`, in the `syscalls` module yo already has), so `chrono`
  did not have to be added for it. Releases are still x86_64 only.

### Removed

- The stack-byte workaround for writing a newline (`_emit_lf` and its copies).
  A `"\n"` literal is a newline.

### Tests and CI

- Unit: 505 → 523 assertions. New are the leading zeros, the choice between the
  timed wait and the slices, what the interval sleep does with each answer of that
  wait, and the unit of the clock. 14 mutations of the new code, 14 caught.
- Integration: 28 → 29 checks. `YO_ARCH=aarch64` runs them all on the aarch64
  build under `qemu-aarch64`.
- The integration checks that sample or signal a running yo now wait for what it has
  done (CPU time used, a line printed). They waited half a second or a second, and on
  a busy machine yo, or the qemu under it, may still be starting then. The memory
  check then measured qemu's own start: on the aarch64 build it failed 3 of 25 times
  under load, and in its new form 0 of 25. It and the two timed Ctrl-C checks also
  fail now when there is no yo running; they passed.
- The sequence-wrap check runs with `-W 5000`, not 200, because yo counts a probe as
  lost when it gets no CPU for longer than `-W`. The check that `-4 ::1` is
  refused within 500 ms tries up to 20 times, since a slow start is in that time too.
- The AGNOS smoke has two new checks. At least one RTT must not be a whole
  millisecond. And a SIGINT must end the interval sleep at once: `yosmoke`, the
  smoke's helper, sends it about 5 ms into the sleep, where a sleep in 50 ms slices
  still has some 40 ms to go, and takes the median of nine such runs. On agnos before
  1.57.18, where yo does sleep in slices, the smoke says so and leaves that check out.
- Nine mutations of the AGNOS arm each turn the smoke red. Four of them put the sleep
  back into slices, and only the second new check catches those: no epoll watch, no
  `epoll_wait`, one with a timeout of 0, and never using the timed wait. The other
  five are an epoll instance that watches nothing, an `epoll_wait` without a timeout,
  no interval sleep at all, the #40 clock, and the echo always on #55.
- The smoke's timed runs no longer count the time the console takes to draw yo's
  output. With it, the `-W` run was over its check's 1700 ms limit in 5 of 9 runs on
  a busy host; without it, 25 runs on a less busy one took 1034 to 1374 ms. A SIGINT
  in the interval sleep, whose check allows 400 ms, seemed to take 327 to 545 ms on
  agnos 1.57.9 (one run of 0.8.0, two of 0.9.0). Without the console it took 50 ms in
  a run of 0.8.0 and 30 ms in one of 0.9.0.
- CI has a new leg that runs the unit suite and the integration checks on the
  aarch64 build, and a new step that refuses a bare `syscall(` in `src/`.
- CI and the release workflow download the toolchain installer to a file, with
  retries, and then run it. They piped `curl` into `sh`, where a failed download is
  an empty script and passes.

### Toolchain and dependencies

- cyrius 6.7.18 → **6.7.24**. taar 0.6.2 → **0.10.0**, whose functions carry a
  `taar_` prefix: yo calls `taar_ipv4_parse`. `cyrius.lock` was written from an
  empty `lib/`; it goes from 29 files to 31 (`alloc_scope` and `mmap` are new, both
  pulled in by the stdlib).
- Size: Linux 205,104 → 173,544 B by default and 86,320 → 64,304 B with
  `CYRIUS_DCE=1`; AGNOS 215,968 → 190,664 B and 88,992 → 64,944 B.
- Speed, 0.8.0 → 0.9.0, fastest of 12 alternating runs of each benchmark on a busy
  host: `icmp_checksum` 64 B 241 → 154 ns, `icmp_build_echo_request` 478 → 205 ns,
  IPv4 parse 137 → 80 ns, IPv6 parse 799 → 430 ns, address formatting
  209 → 104 ns, reply acceptance 254 → 168 ns, PTR parse with the host-name check
  410 → 229 ns, question check 289 → 129 ns.

### Documentation

- `docs/guides/diagnosing-no-reply.md` still said the `icmp socket` line is wrong
  on IPv6. That was fixed in 0.7.2, and the guide now says so.
- ADRs 0001 and 0002 each have an update for this release.

## [0.8.0] - 2026-11-08

The three AGNOS items of roadmap 0.8.x. Each uses kernel surface agnos 1.56.48
added and the vendored stdlib already wraps; `src/` reaches it only through the
`sys_*` wrappers, never by number. The Linux backend is unchanged apart from
one shared check in `probe_run` (below).

### Added — AGNOS backend

- **`-W` is the reply bound on AGNOS.** The echo goes through
  `sys_icmp_echo_ex(dst, -W)` (`icmp_echo_ex`#100). It used to be
  `icmp_echo`#55, whose bound is a fixed ~3 s whatever `-W` said. The bound is
  clamped to 1 ms … 60 s: the kernel caps at 60 s, and 0 would select its ~3 s
  default. In the QEMU smoke, two lost probes at `-W 500` take 1077 ms; on #55
  they took about 6 s.
- **A kernel without #100 still works.** An agnos older than 1.56.48 has no #100
  arm and answers -1, which would read as a timeout: every live host, the 1.51.7
  kernel yo was iron-validated on included, would report 100% loss. yo probes
  once per process through `net_config`#61 field 4, which arrived in the same
  agnos commit, and falls back to #55 there. `--diag` then says `-W` was not
  applied.
- **ICMP counters in `--diag`.** The AGNOS dump prints `icmp tx`, `icmp rx`,
  `icmp timeouts` and `pings answered` (`net_config`#61 fields 4..7), each as
  `N this run (M since boot)`. The counters are kernel-wide and never reset, so
  they are sampled when the target begins and the movement is what is reported.
  A `verdict` line reads them:
  - tx did not move: no request left this host, a local fault;
  - tx moved and rx did not: the path or the target dropped them;
  - rx moved, yet yo got nothing: another process was pinging.

  On a kernel without the counters it says so.
- **SIGINT ends an AGNOS run with a summary.** `platform_install_interrupt_watch`
  blocks SIGINT (`sys_sigprocmask`#17) and opens a `sys_signalfd`#18 on it; it was
  a -1 stub. The set comes from the stdlib's agnos `sigset_add`, because agnos
  sets are `1 << sig`, not Linux's `1 << (sig - 1)`. What it can and cannot do
  follows from the kernel:
  - **No console key raises SIGINT on agnos** (agnos-userland-abi.md § 4.9).
    Ctrl-C at the console reaches no program, so this is not interactive Ctrl-C.
    The signal comes from `kill`#16, which only yo's parent, yo itself or init
    may send: a supervisor stopping yo, for instance.
  - **A SIGINT cannot end a reply wait.** agnos signals are pending bits with no
    default action and do not wake a kernel wait; only kill 9 ends the echo's.
    The wait runs to its reply or to `-W`, and the signal is seen at the next
    check.
  - **The interval sleep is sliced** into `sleep_ms`#41 calls of at most 50 ms
    against an absolute deadline, with a check before each. In the smoke a SIGINT
    in a 2 s interval ended yo 45 ms later, and the summary printed.

  Before this, SIGINT did nothing at all to yo on AGNOS.

### Changed

- **AGNOS keeps the ICMP and UDP reply bounds apart.**
  `platform_set_recv_timeout_ms` now stores per fd, as `SO_RCVTIMEO` is per socket
  on Linux. One shared value used to serve both, and `-W` reached the echo only
  because `probe_run` set it after the last DNS lookup.
- **`probe_run` checks for an interrupt after the last probe**, which has no
  interval sleep after it. On Linux this closes a window of microseconds. On AGNOS
  the window is the whole last reply wait: a SIGINT during it used to be noticed
  only when the next target's loop began, after its banner.
- **The AGNOS `--diag` echo lines.** `icmp_echo #55: …` becomes
  `echo timeout ms` plus `icmp_echo_ex#100: …`, or `icmp_echo #55` with a note
  on an old kernel. When no request reached the kernel (every send refused, as
  with `-s 3000`) the dump says `not called`; it used to print a bare `0`, which
  read like an RTT.

### Tests

- **Unit: 483 → 505 assertions.** The choices the AGNOS arm makes from kernel
  answers are pure helpers above `platform.cyr`'s `#ifdef`, so the Linux-built
  suite holds them to their contracts: the echo bound, the #100 probe, the
  counter verdict and the sleep slice. Written failing-first: 11 went red
  against guard-less bodies. **12 host mutations, 12 killed.**
- **`scripts/agnos-qemu-smoke.sh` has three more runs.** All pass:
  - `-W 500` against an unreachable address, timed in the guest, with the
    `--diag` counters and verdict;
  - a SIGINT in the interval sleep;
  - a SIGINT during the last reply wait, with a second target queued.

  The SIGINT comes from `tests/agnos/yosmoke.cyr`, a small AGNOS-only parent that
  spawns yo, signals it and times it. agnos allows no other sender, and agnsh has
  no `kill` builtin. The smoke's key map gained capital letters, so `-W` could
  be typed.
- **AGNOS-side mutations, through the smoke: 6 of 6 killed.** Each is a guard the
  host suite cannot reach, and each is caught by its own assertion:
  - #55 only: the `-W` run took 6085 ms;
  - no post-loop check: the second target started;
  - totals printed for deltas: the counter lines failed;
  - one shared bound: the `-W` run took 2084 ms;
  - an unsliced sleep: SIGINT took 824 ms;
  - no watch: the run went on for 55 s, all 30 sent.

### Size

- Linux: 200,936 → 205,104 B by default; 86,248 → 86,320 B with `CYRIUS_DCE=1`.
  AGNOS: 215,144 → 215,968 B; 84,072 → 88,992 B with DCE.

## [0.7.2] - 2026-11-08

A P(-1) review of everything yo ships found 25 issues: 1 high, 9 medium, 11 low
and 4 info. All are fixed. The full report, with the method, the reproductions
and the deferred items, is
[`docs/audit/2026-11-08-audit.md`](docs/audit/2026-11-08-audit.md). The letters
below are its finding IDs.

### Security

- **A dead host could read as alive on the SOCK_RAW fallback (A, high).** Two
  things let one yo accept another yo's replies. The ICMP ident was the constant
  `0x1234` in every yo process. On IPv6 the raw-socket mode was never recorded,
  so the ident was not compared at all. A black-hole host probed beside a live
  one therefore reported `2 received` and exit 0: 6 of 6 runs on 0.7.1, over
  IPv4 and IPv6. The ident is now random per process, and both opens record
  their mode.
- **Hostname heap overflow from argv (B).** The encoded name had a per-label cap
  but no total cap, and it was written into a 512-byte buffer. The 255-byte
  limit is now checked before each byte is stored.
- **PTR names are printed only when they are hostnames (C).** A reverse-zone
  answer could carry ESC sequences or CR/LF into the banner. Names outside
  letters, digits, `-`, `_` and `.` are now dropped, as glibc's `res_hnok` drops
  them.
- **AGNOS: `-s` 2041 and up overran a 2048-byte global (D).** It is now refused
  with EMSGSIZE. The QEMU smoke checks this.
- **A resolv.conf that names only unusable resolvers fails closed (I).** For
  example, IPv6-only servers used to send every lookup to 1.1.1.1. A file that
  names no server still falls back.
- **DNS replies have to come from the server and echo the question (K).** The
  changes:
  - Linux connects the UDP socket;
  - AGNOS drops other sources;
  - the query ID comes from `getrandom`;
  - the question section is checked;
  - only class-IN answers count.
- **CI supply chain (J).** Actions are SHA-pinned, and checkout no longer
  persists credentials. The installer is fetched at the pinned cyrius tag. The
  token is read-only except in the release job.

### Fixed

- **`-W 0` waited forever, and Ctrl-C was slow (E).** Ctrl-C could not interrupt
  a reply wait or an interval sleep: 0.7.1 took 9.0 s with `-i 10000` and 4.4 s
  with `-W 5000`. Both waits now `ppoll` on the socket and the signalfd, and
  Ctrl-C lands within a millisecond. A probe also now waits at most `-W`; the
  old worst case on a busy raw socket was about 2×`-W`.
- **Memory grew about 410 B per probe, without bound (F).** 0.7.1 reached
  28.9 MB of peak RSS at 60,000 probes. Peak RSS is now flat at about 13 MB.
- **Sequence numbers past 65535 (G).** Every reply from probe 65536 on was
  rejected; the comparison now uses the 16 bits on the wire.
- **`-s` too large (H).** `-s 70000` printed "timeout" for each probe; `-s` past
  2 GiB crashed.
- **Send failures were printed as "timeout" (L).**
- **`--diag` (M).** It said "never opened" for an IPv6 socket, and it carried one
  target's facts into the next.
- **resolv.conf parsing (N).** CRLF files never parsed, and a file over 4 KB
  could be cut mid-address.
- **`%zone` (O).** It was put into a `/sys` path unchecked, so `../` worked.
  Numeric zones now work.
- **Wrong-family literals (P).** `-4 ::1` used to try DNS and fail after about
  4 s.
- **`--help` (Q).** The option rows went to stderr.
- **AGNOS details (R).** A Linux-only hint printed on AGNOS, and the result of
  `getrandom` was unchecked.
- **The SOCK_RAW checksum is verified (S).** A raw socket receives before
  `icmp_rcv` checks it.
- **cmsg records are bounds-checked (V).**

### Changed — visible to scripts

- **Values out of range exit 2, and the message names the flag.** That covers
  `-W 0`, `-W` or `-i` over 2147483647 ms, and `-s` over 65507.
- **`-4` with an IPv6 literal, or `-6` with an IPv4 or IPv4-mapped one, exits 2
  at once.**
- **Ctrl-C ends the whole run** after the current target's summary. It used to
  end only the current target.
- **`--help` prints entirely on stdout,** and the help text states the ranges.
- **A failed send prints `seq=N  send failed: -101 ENETUNREACH`,** where it
  printed `timeout`.
- **A bad option names the token:** `yo: unknown option: --bogus`.
- **Everything else is byte-identical to 0.7.1,** with RTT values masked: the
  15-case output comparison, exit codes included.

### Tests and CI

- **Unit tests: 386 → 483 assertions.** The DNS guards were written failing-first:
  15 went red against 0.7.1. All **37** new guards are mutation-checked; removing
  any one turns a suite red.
- **`tests/yo.fcyr` is a real fuzz harness.** It was a stub that included no yo
  code. Now it runs 20,000 deterministic rounds over every byte parser, checks 22
  invariants, and runs in CI both plain and under `cyrius fuzz --poison`.
- **New `tests/integration/run.sh` and `fake_dns.py`.** The harness runs the
  binary in a fresh network and mount namespace, with a fake DNS server and a
  trap on 1.1.1.1. It has 28 checks: 0.7.2 passes all 28, and the 0.7.1 binary
  fails 18. CI runs it under `sudo unshare`; that path has not yet run on
  GitHub.
- **CI also runs `cyrius audit`** (fmt, lint, docs). It is clean; the audit
  started from 8 lint warnings and 46 undocumented functions.
- **`tests/yo.bcyr` has three more rows.** They cover reply acceptance with the
  checksum, the PTR hostname check, and the question echo. The existing rows are
  unchanged within noise.
- **`scripts/agnos-qemu-smoke.sh` is hardened.**
  - Each image step is checked.
  - QEMU's output is logged instead of discarded.
  - It runs `python3 -I`.
  - The QMP socket path is short.
  - A lock stops two runs clobbering each other.
  - It adds the `-s 3000` check.

  It passes: 2/2 replies, EMSGSIZE at `-s 3000`, no kernel fault.

### Refactored

- **One `_dns_exchange`** replaces four copies of the resolve loop.
- **One cmsg walker.**
- **Shared header builders.**
- **Static scratch buffers** on the per-probe path.
- **`ipv6_literal_family`**, a new pure helper.
- **`probe_reply_is_ours`**, which carries the reply-acceptance rules as a pure
  function.

### Documentation

- **New audit report:** `docs/audit/2026-11-08-audit.md`.
- **`roadmap.md` is reorganised.**
  - Shipped history is removed; this file holds it.
  - Open work runs 0.8.x (backend parity) → 0.9.x (Linux completeness) → 0.10.x
    (behaviour decisions, then the surface freeze), followed by the 1.0 criteria
    and a trigger-gated v1 backlog.
  - Every deferred audit item is on it.
- **Architecture note 001.** It called both RAW reply paths "correct" and RAW
  checksum verification redundant; both claims are corrected.
- **Other corrections:**
  - the diagnosing guide;
  - CLAUDE.md's buffer rule: a bare `var a[N]` is N × 8 bytes at module scope;
  - the README's `-W 2` example, which meant 2 ms;
  - stale source headers.

### Size

- **x86_64:** 191,784 → 200,936 B by default, and 77,096 → 86,248 B under
  `CYRIUS_DCE=1`.
- **AGNOS:** 206,368 → 215,144 B, and 84,072 B under DCE.
- **The growth is about 9 KB of live code:** the poll-based waits, the help rows
  and the DNS checks.
- **Per invocation:** 448–449 µs against 444–445 µs for 0.7.1.

## [0.7.1] - 2026-11-08

### Changed

- **Toolchain `6.7.9` → `6.7.18`.** No source change. The 11 stdlib modules yo declares
  gained four symbols and lost none (254 → 258): `io::env_block` and three `str` JSON
  helpers. yo defines none of those names. The 6.7.10–6.7.18 migration notes were checked
  against the 47 stdlib and taar functions yo calls, and against the language features it
  uses. Three entries touch yo, and none changes what it does:
  - `args_init()` now returns a negative errno on failure, not 0 (6.7.12, LIB-14). `main`
    ignores the return value.
  - On AGNOS, a negative fd no longer aliases socket slot 7 (6.7.11, LIB-3). yo's ICMP
    sentinel fd never reaches `sys_close` (`src/platform_agnos.cyr:104`), and
    `platform_read_file` checks the open before reading.
  - `cyrius lint` gained overrun and write-length rules (6.7.11, TL-3). They report
    nothing in `src/` or `tests/`. The eight long-line warnings are the same ones 6.7.9
    gives.

  The workflow's own steps, run from the YAML on a fresh checkout, pass: `--locked`,
  build, the AGNOS build, tests (386 assertions), bench and fuzz. The same steps pass in
  this checkout. Output and exit codes match 0.7.0 in the same 15 cases, with RTT values
  masked out, and the `CYRIUS_DCE=1` build matches too. `lib/` is re-vendored: the same 29
  files, each byte-identical to the 6.7.18 bundled stdlib. Per-call time is unchanged.
  One bench row moved: `icmp_checksum` measured 101–115 ns, against 95–96 ns for 0.7.0,
  over three back-to-back runs. The other four rows are within noise.
- **taar `0.6.0` → `0.6.2`**, the latest taar, on cyrius 6.7.18. 0.6.2 is an audit release.
  Its fixes cover fail-closed resolver choice, AGNOS UDP peer filtering, and TCP connect
  and send timeouts, all in the socket and DNS half yo does not call. The bundle's
  `ipv4` section is byte-identical to 0.6.0's. No fn or var name in the bundle is also
  defined in yo's `src/`, so the "last definition wins" rule cannot swap a body.
- **`cyrius.lock` is regenerated** for the new pin. It holds one commit pin, `d203629`
  (taar 0.6.2), which matches the published tag.
- **Sizes.** The default x86_64 build went from 187,632 to 191,784 B, and the AGNOS build
  from 197,976 to 206,368 B. Under `CYRIUS_DCE=1`, x86_64 grew only 56 B, to 77,096 B, so
  its growth is unreachable code. The AGNOS DCE build grew 4,296 B, to 79,392 B, and that
  is live code. `sys_write`'s socket branch now carries 6.7.11's send-deadline logic
  (LIB-6), and `_agnos_sock_send_left`, `_agnos_dl_left_us` and `_agnos_dl_whole_us` are
  newly kept. yo writes only to stdout and stderr, so that branch never runs.

## [0.7.0] - 2026-11-08

### Changed

- **Toolchain `6.6.20` → `6.7.9`, the 6.7 language minor.** No source change. The 11
  stdlib modules yo declares have the same 254 symbols at both tags in
  `docs/api-surface.snapshot`. `src/` and `tests/` were checked against the 6.7.x
  migration notes for changes that compile but compute differently, and none apply:
  - no lone `!` (before 6.7.3 the lexer dropped it, so `!x` meant `x`);
  - no unary `-` or `~` on a constant followed by an operator and a literal (6.7.9
    re-binds those). The one enum, `CliResult`, is never negated;
  - no identifier the 6.7.x releases reserved (`trait`, `const`, `true`, `false`, `do`,
    `dyn`);
  - no `bool`, `f32`, typed pointer, slice, generic or `impl`.

  The changes that became compile errors (an unmatched `}`, a `for` step on an
  undeclared name, forward-call arity) do not fire. The 6.7.9 run passes build, the AGNOS
  build, tests (386 assertions), bench and fuzz. Output and exit codes match the 0.6.2
  build in 15 cases, including `-v`, `--diag`, `-s 1000` and two targets in one run. RTT
  values were masked out. The `CYRIUS_DCE=1` build matches too. Sizes moved by bytes:
  187,632 B default (+8), 197,976 B AGNOS (+16), 77,040 B under DCE (+8). `lib/` is
  re-vendored: the same 29 files, each byte-identical to the 6.7.9 bundled stdlib.
- **taar `0.5.2` → `0.6.0`**, taar's cyrius 6.7.9 release. Its bundle differs from 0.5.2
  only in the version line.
- **`path = "../taar"` no longer overrides the tag.** From cyrius 6.7.6 a `path` beside
  `git` + `tag` is read only in local mode. A default `cyrius deps`, `build` or `test` in
  this checkout now builds taar 0.6.0, checks its commit pin, and prints
  `hint: 1 dep has a local checkout not in use (taar)`. The 0.6.2 warning about
  committing a lock produced beside `../taar` therefore no longer applies.
  `CYRIUS_LOCAL=1` builds `../taar` instead (today taar 0.6.2, two commits past 0.6.0)
  from `build/local-deps/lib/`, and leaves `lib/` and `cyrius.lock` untouched. The
  `cyrius.cyml` comment that called `path` the local-dev resolution path is rewritten.
- **`cyrius.lock` is regenerated for the new pin**, as the 6.7.x migration guide asks. A
  resolve over the old lock kept the taar 0.5.2 commit row beside the new 0.6.0 one. The
  regenerated lock holds only `2c02641`, taar 0.6.0, which matches the published tag.
  `cyrius deps --locked` passes against it in a CI-faithful copy and in this checkout.
- **CI and release resolve with `cyrius deps --locked`.** Plain `cyrius deps` failed on a
  stdlib hash that disagreed with the pin, but it rewrote a wrong `lib/taar.cyr` hash and
  exited 0, so a stale committed lock went through. `ci.yml`'s "Resolve dependencies"
  step and `release.yml`'s Build step now use `--locked`. On a fresh checkout it checks
  the resolve against `cyrius.lock` alone, writes nothing, and the build steps then
  vendor `lib/` from the same tags. Both workflows' `run:` blocks were run from the YAML
  on a fresh staged checkout and pass, leaving the lock unchanged. With a zeroed taar
  hash, a zeroed stdlib hash or a zeroed commit pin, the resolve step fails and names the
  difference. ⚠ A leftover commit row for an old tag is not flagged, because cyrius keeps
  those rows on purpose. Regenerate the lock at a tag bump to drop them.

## [0.6.2] - 2026-11-08

### Changed

- **Toolchain `6.6.2` → `6.6.20`.** No source change. Across the two tags the 11 stdlib
  modules yo declares went from 233 to 254 symbols in `docs/api-surface.snapshot`, with no
  removals and no arity changes. The 6.6.20 run passes build, the AGNOS build, tests
  (386 assertions), bench and fuzz. Output is byte-identical to the 6.6.2 build for `--help`,
  `-h`, no arguments, three error paths, v4 and v6 probes, a resolved name, `-q`, and a
  timeout against `192.0.2.1`. Exit codes match too. RTT values were masked out of the
  comparison. `lib/` is re-vendored to 29 files, each byte-identical to the 6.6.20 bundled
  stdlib. Two of them, `poison` and `alloc_cx`, now come in transitively.
- **taar `0.5.0` → `0.5.2`**, taar's cyrius 6.6.20 release. The `ipv4_*` surface yo uses is
  unchanged. The bundle gained a `# Requires` block for `syscalls` and `fmt`, both of which
  yo already declares. The rest of the diff is comments.
- **`cyrius.lock` now records the tagged taar.** The committed lock carried taar **0.5.1**'s
  bundle hash and no commit pin, while the manifest said `0.5.0`. The cause is the
  `path = "../taar"` override: at cyrius 6.6.x an existing `path` wins over `git` + `tag`, so
  local resolves vendored taar's working tree. This lock was produced in a copy staged
  outside `~/Repos`, where the override cannot resolve, so it matches what CI resolves: the
  0.5.2 bundle (`157081d5…`) plus commit pin `74cb83c`.
  ⚠ A `cyrius deps`, `build` or `test` in a checkout beside `../taar` still vendors taar's
  working tree. Today that is taar 0.6.2, which is pinned to cyrius 6.7.18. It rewrites the
  lock's `lib/taar.cyr` hash to that bundle's and keeps the commit pin, so the lock then
  names one taar and hashes another. Do not commit a lock produced that way. The summary
  line tells the two resolves apart: `1 commit-pinned (1 re-verified)` means the tag was
  checked, and `(0 re-verified)` means the override was used.
- **Bare `cyrius test` now also runs `src/test.cyr`**, the `[build].test` entry. cyrius
  6.6.17 made the runner read that key. The stub exits 0, so the runner reports 2 units
  where it reported 1. The CI comment saying bare `cyrius test` picks up the `[build].test`
  entry is now true.
- **The default binary grew from 152,712 to 187,624 B** on x86_64, and the AGNOS build grew
  from 150,400 to 197,960 B. Nearly all of the x86_64 growth is unreachable stdlib: 494
  unreachable fns totalling 110,024 B, up from 439 totalling 93,490 B. `CYRIUS_DCE=1` now
  removes them. A DCE build is 70,792 B at 6.6.2 and 77,032 B at 6.6.20, so live code grew
  by about 6 KB. The DCE binary's output matches the default build's.

## [0.6.1] - 2026-09-11

### Changed

- **Toolchain `6.5.35` → `6.6.2`.** No source change; the value form needed none.
  Build, tests, and any bench/fuzz/distlib target the repo ships re-verified at the new pin.


## [0.6.0] — 2026-08-26 — documentation reconciliation, the v1.0-criteria pass, and a SOCK_RAW defect it uncovered

Planned as a docs-and-measurement release. Writing the architecture note found a
real bug that had shipped since 0.3.0, so it carries that fix too.

### Fixed
- **The IPv4 `SOCK_RAW` fallback accepted nothing — 100% loss against hosts that
  were answering.** `raw(7)`: an `AF_INET SOCK_RAW` socket includes the IP header
  on every packet **received**. yo never stripped it, so `icmp_type(rxbuf)` read
  the version/IHL byte (`0x45` = 69) instead of the ICMP type, never matched
  `ICMP_ECHO_REPLY` (0), and every genuine reply was counted as a timeout.
  Reproduced, and fixed, with:

  ```
  unshare -r -n -- sh -c 'ip link set lo up; yo -c 3 127.0.0.1'
  before: 3 sent · 0 received · 100% loss
  after:  3 sent · 3 received · 0% loss
  ```

  Four things landed together, because the first and last are only correct as a
  pair — stripping without looping still loses the probe to yo's *own* outbound
  request, which a raw socket also receives:
  1. `_lx_strip_ipv4_header(buf, n, ttl_out)` removes the header in place on the
     RAW path. It reads `ihl` from the low nibble rather than assuming 20, refuses
     to strip anything whose version nibble isn't 4 or whose IHL is under the
     minimum, and lifts the real TTL from header offset 8 when the cmsg walk found
     none. Pure, and unit-tested.
  2. `ident` is matched when the RAW fallback is in play, gated on the new
     `platform_icmp_raw_mode()`. The gate matters: `SOCK_DGRAM` replaces ident with
     the socket-managed id, so an unconditional check would reject every reply.
  3. `seq` is matched unconditionally — it survives on every path, and this catches
     a late reply from probe *n-1* being timed against probe *n*'s `t0`.
  4. The recv **loops** until a frame matches or the `-W` deadline passes, instead
     of accepting the first frame. On `SOCK_DGRAM` the first frame matches and the
     loop exits immediately, so that path is unchanged.

  **Who was affected:** anyone reaching the RAW fallback — `CAP_NET_RAW` plus
  exclusion from `ping_group_range`. Root on stock Debian/Ubuntu is *not* affected
  (gid 0 is inside the default `0 0`, so it gets `SOCK_DGRAM`). Containers and
  fresh network namespaces are, since they default to `65534 65534`. Nothing in the
  repo records the v4 RAW path ever having been exercised before now — treat it as
  never-tested rather than as a regression.

  Found by writing [architecture note 001](docs/architecture/001-reply-acceptance-invariants.md),
  and surfaced by `--diag`: `last recv : no error recorded` was the tell — frames
  *were* coming back and being rejected after the read.

### Added
- **[ADR 0001 — Per-backend sovereignty](docs/adr/0001-per-backend-sovereignty.md).**
  Why Linux uses POSIX pragmatically while AGNOS uses sovereign syscalls only, and
  where the seam is.
- **[ADR 0002 — Focused kernel ICMP syscall](docs/adr/0002-focused-kernel-icmp-syscall.md).**
  Why agnos exposes one-shot `icmp_echo(dst) → rtt_ms` rather than a general
  send/recv surface, and what that costs: `-W` is inapplicable on AGNOS (the ~3 s
  bound is fixed inside the kernel), RTT resolution is the 100 Hz tick, and the
  reported TTL is a literal `64`.
- **[Architecture note 001 — Reply-acceptance invariants](docs/architecture/001-reply-acceptance-invariants.md).**
  What yo checks before believing a frame is its reply, and why the answer differs
  per backend. This is the note that found the bug above.
- **[Guide — Diagnosing a probe that gets nothing back](docs/guides/diagnosing-no-reply.md).**
  A decision tree over `--diag` output, per backend, with decoded errnos.
- **Real benchmarks.** `tests/yo.bcyr` had been a `noop` stub since 0.1.0. It now
  measures the pure hot paths: `icmp_checksum` 64 B **95 ns**,
  `icmp_build_echo_request` **197 ns**, `ipv4_parse` **52 ns**, `ipv6_parse`
  **291 ns**, `output_ipv4_to_buf` **86 ns**.
- **CI gates the AGNOS arm.** `ci.yml` now runs `cyrius build --agnos` plus
  `cyrius bench` and `cyrius fuzz`. `src/platform.cyr` dispatches on `#ifdef`, so
  the host build never compiled `src/platform_agnos.cyr` and `cyrius test` never
  reached it — a break there used to land green.

### Changed
- **Deferred-language sweep across `src/`, `tests/`, `scripts/`, `docs/` and the CI
  YAML.** Every TODO, `[cleanup:]` marker, "not yet", "planned" and "future" was
  read and resolved one of two ways — fixed if stale, or written into
  `roadmap.md` **§ 0.6.x** if real. Nothing was left as an untracked comment.
  Stale ones found and fixed:
  - `CLAUDE.md` § Goal called the AGNOS backend "future … slots in when the agnos
    surface lands", and promised `net_send_raw` / `net_recv_raw` primitives that
    ADR 0002 rejects. It also still said `taar` "extracts only when a second
    consumer drives the abstraction. Until then, everything yo needs lives inline
    in `src/`" — it extracted at 0.5.5. Rewritten to carry the durable rule and
    point at state.md for the state, per the file's own core rule.
  - `README.md` called AGNOS "planned", promised the same rejected primitives,
    repeated the `taar` claim, documented **`scripts/install.sh`, which does not
    exist**, and showed example output with the wrong payload size (64 B; the
    default is 56) and no `ttl=` field, which has been displayed since 0.4.3.
  - `src/platform.cyr` opened with "Today: Linux only" — two lines above its own
    note that the AGNOS branch had landed, and listing 7 of what are now 21
    `platform_*` functions.
- **Every raw `write` now goes through `sys_write`.** Chasing the
  `[cleanup: route this through the stdlib.]` marker that had sat in
  `src/platform_agnos.cyr` since 0.5.3 turned up seven call sites — `_puts`,
  `_eputs`, `_emit_lf`, `cli_print_usage`, `_output_puts` and two single-byte
  writes — all spelled `syscall(1, ...)`, which hardcodes the **x86_64** write
  number (it is 64 on aarch64). `sys_write` is arch-dispatched. Both
  `_LX_SYS_WRITE` constants are now unreferenced and deleted. Output verified
  byte-identical across help, usage-error, IPv4, IPv6 and `--diag`.
- **`docs/development/roadmap.md` reconciled with reality.** § 0.6.x (AGNOS
  backend), § 0.7.x (iron validation) and § 0.8.x (`taar` extraction) are all
  **closed** — and had been for some time. Both AGNOS gates closed months ago
  (`args.cyr` at cyrius 6.0.87/6.1.32; `icmp_echo`#55 at agnos 1.45.4), the backend
  shipped at 0.5.3, and it was iron-validated on the agnos 1.51.7 burn on
  2026-07-02. The Completed table gains every release from 0.5.3 to 0.5.11.
- **`docs/development/state.md` is a snapshot again.** It had accumulated ~80 lines
  of per-release "carryover" narrative under a heading that says **NOT A LOG** —
  that history is `CHANGELOG.md`'s job and now lives only there. It also described
  the AGNOS backend as gated and never-run, which had been false for four releases.
- **Two v1.0 criteria re-based on measurement** rather than on guesses written
  before anything was measured:
  - *Wall-clock parity within 10% of `iputils-ping`* — **met and exceeded**:
    `-c 1 -n 127.0.0.1`, best of 3 × 100 runs, **yo 381 µs** vs `ping` 458 µs.
  - *Binary ≤ 30 KB after DCE* — **withdrawn as written.** The premise is false:
    `CYRIUS_DCE=1` **NOPs** unreachable functions, it does not strip them, so the
    file is byte-identical either way (152,704 B; 400 fns / 68,740 bytes NOPed).
    No flag yo controls can reach 30 KB. Either cyrius grows a section-GC pass or
    the criterion is restated as "no larger than the system `ping`" — which yo
    already satisfies (155,160 B). Recorded rather than silently dropped.

### Notes
- **373 → 386 assertions**, +13 for the RAW header strip. Mutation-checked:
  neutering `_lx_strip_ipv4_header` turns 7 of them red.
- Host + `--agnos` build clean; `cyrius bench` and `cyrius fuzz` green;
  `scripts/agnos-qemu-smoke.sh` still PASSes after the probe-loop change.
- Every runtime path re-verified after the fix: DGRAM v4, DGRAM v6, DNS, `%zone`,
  v4-mapped, RAW v4 in a namespace, and AGNOS under QEMU.
- **Upstream, not yo:** agnos **1.56.48** (2026-08-26) closed four of the six kernel asks
  this roadmap had filed — `#100 icmp_echo_ex(dst_ip, timeout_ms)`, ICMP counters on
  `net_config`#61 fields 4..7, echo-reply matching on **id + sequence** (which closes the
  hazard [ADR 0002](docs/adr/0002-focused-kernel-icmp-syscall.md) filed as *untested, not
  broken*), and the discovery that ring-3 signals already existed, making Ctrl-C on AGNOS
  a yo-side stub rather than a kernel gap. **None of it is consumed here.** ⏸ **0.6.1 is
  gated on a cyrius release > 6.5.35** carrying the wrappers (`SYS_ICMP_ECHO_EX`,
  `sys_icmp_echo_ex`, `sys_net_icmp_*`); they exist in cyrius's tree, not in any release,
  and calling the raw numbers instead is precisely the mis-dispatch bug class agnos's
  roadmap tracks. See `docs/development/roadmap.md` § 0.6.x.
- Known latent, unchanged: `--aarch64` builds clean and would be wrong
  (`platform_linux.cyr` hardcodes x86_64 syscall numbers; the aarch64 peer has no
  `SYS_SENDTO`). yo ships x86_64 only.


## [0.5.11] — 2026-08-26 — `--diag` first-fail diagnostics + the AGNOS run gate

Two roadmap items: the last unchecked **feature** in § 0.7.x, and the last open
item in § 0.6.x. Together they close the gap between "the AGNOS backend compiles"
and "the AGNOS backend demonstrably works, and says why when it doesn't".

### Added
- **`--diag` — first-fail diagnostics on a silent probe.** When a target ends at
  100% loss (or its ICMP socket never opened), `--diag` dumps the per-backend
  state that explains it. Long-only on purpose: § Future reserves `-D` for the
  POSIX timestamp option, and a test pins that `-D` is still rejected so claiming
  it later stays non-breaking. Not gated on `-q` — `-q --diag` is the shape a
  scripted health check wants, and suppressing the reason with the chatter would
  defeat the flag.

  On **Linux** it answers, in order: did we get an unprivileged socket or fall
  back to raw; does `ping_group_range` even permit our gid (it is `0 0` on stock
  Debian/Ubuntu — the usual reason yo works as root and not otherwise); did the
  packets leave (a negative `sendto` errno is conclusive); and if they left, did
  anything come back (`-11 EAGAIN` is `SO_RCVTIMEO` firing, i.e. a real network
  timeout rather than a local failure).

  On **AGNOS** it prints the `net_config`#61 fields — ip / netmask / gateway /
  dns. That is the whole first fork in an AGNOS network debug: an unset `net ip`
  means DHCP never leased, so nothing could have been sent. There is no `ip addr`
  and no second terminal on that box; the tool has to print its own network state
  or the information does not exist.

- **`scripts/agnos-qemu-smoke.sh` — yo actually RUNS on AGNOS, in CI-able form.**
  Boots a production agnos kernel against an ext2 rootfs carrying `/bin/agnsh` +
  `/bin/yo`, types a probe at the shell, and asserts on the serial log. Verified
  in both directions on archaemenid:
  - `10.0.2.2` (SLIRP gateway) → `2 sent · 2 received · 0% loss`, `ttl=64`,
    **PASS** — `icmp_echo`#55 round-tripped through `_ag_icmp_pong`'s bridge and
    yo's own parser accepted the synthesised reply.
  - `10.0.2.99` (nothing there) → `100% loss`, the `--diag` block correctly
    showing a healthy lease (`net ip 10.0.2.15`, gateway, dns) and
    `icmp_echo #55: -1`, `run: exit 1`, **FAIL**. A gate that cannot fail is
    worthless; this one was made to fail on purpose before being trusted.

### Notes
- Until now the AGNOS backend's only evidence was two **manual** iron burns in
  agnos's CHANGELOG (1.45.16: `yo google.com` 2/4, RX-ring overflow; 1.51.7 on
  2026-07-02: 4/4 at 0% loss). Manual burns are not a regression gate — nothing
  caught a break between them. This is that gate.
- **agnos has no serial RX path.** Console input comes from `kbd_read_blocking`
  (`kernel/core/syscall.cyr`), a USB-keyboard read, so `-serial stdio` is
  output-only and piping to QEMU's stdin reaches nothing. The smoke drives the
  guest the way `agnosticos/scripts/qemu-fb-smoke.sh` does: `-device qemu-xhci`
  + `-device usb-kbd,bus=xhci.0`, typing via QMP `send-key`. **No agnos-side
  kernel change was needed** — an earlier draft of this work assumed a
  compile-gated `YO_SELFTEST` hook would be required, and it is not.
- Two bugs were caught in the smoke itself by running the failure case:
  `grep '0% loss'` also matches "10**0% loss**" (it reported PASS on a total
  failure), and waiting on `% loss` truncated the run before the `--diag` block
  printed — the trap `agnos/scripts/smoke/lib/qemu-dwell.sh` warns about in its
  header. It now anchors the match and waits for the shell prompt to return.
- Host + `--agnos` build clean; **373/373 tests** (365 + 8 for `--diag`).
- roadmap.md and state.md still describe § 0.6.x / § 0.7.x as open and the AGNOS
  backend as never-run. They are wrong and are being reconciled in **0.6.0**,
  together with the v1.0-criteria pass.


## [0.5.10] — 2026-08-26 (toolchain 6.5.35; taar 0.5.0)

Readability/robustness only — **no behaviour change**, no probe path touched.

### Changed
- **AGNOS `platform_dns_server` now calls `sys_net_dns_server()`** instead of the raw
  `syscall(61, 3)` it shipped as in 0.5.7 (`src/platform_agnos.cyr:139`). 0.5.7 labelled
  that literal "Interim" for exactly this reason: cyrius had no wrapper, so the number
  went in bare and the entry promised to retire it once one existed. The 6.5.35 vendored
  stdlib ships it — `lib/syscalls_x86_64_agnos.cyr:1190`, with `SYS_NET_CONFIG = 61`
  at :361 and the field-0/1/2 peers `sys_net_ip` / `sys_net_netmask` / `sys_net_gateway`.
  The stdlib's own comment states the stake plainly: **#61 is `net_config` on AGNOS but
  `wait4(2)` on Linux.** The `#ifdef CYRIUS_TARGET_AGNOS` arm kept that safe, but a
  number meaning two different things on two kernels does not belong in a source file.
  This retires the last raw syscall number in yo's AGNOS backend.

  Follows the precedent the substrate lib already set (`taar/src/socket.cyr:396`), whose
  comment records the same swap for the same reason at the same pin. Deliberately held
  out of 0.5.8, which was kept a pure toolchain/dep bump with zero source edits per the
  one-change-at-a-time rule; this is that change, on its own.

### Notes
- Host **and** `--agnos` build clean; **365/365 tests** green, unchanged from 0.5.9.
- The two spellings are semantically identical — `sys_net_dns_server()` is defined as
  `syscall(SYS_NET_CONFIG, 3)`. The emitted `--agnos` binary is *not* byte-identical,
  because the wrapper is a real call rather than an inlined literal and pulls its three
  `net_config` peer into the reachable set (`--agnos` unreachable fns 421 → 420). That
  is a codegen difference, not a behavioural one.
- The swapped line sits inside the AGNOS `#ifdef`, so the host build does not exercise
  it and `cyrius test` cannot cover it — `cyrius build --agnos` is the only gate that
  proves this change, and it is clean. Unchanged from 0.5.7, the AGNOS backend still has
  no runtime validation: the ring-3 `icmp_ping` syscall gate is open, so nothing here has
  been *run* on agnos, only compiled for it.

## [0.5.9] — 2026-08-26

Soundness fix to the **test gate** itself, plus the exit-syscall portability that
came with it. No change to probe behaviour; yo's `0` / `1` / `2` exit contract is
byte-for-byte what it was.

### Fixed
- **Test entry points exited with the raw assertion-failure COUNT, so a failing suite
  could score PASS.** `assert_summary()` returns `_assert_fail` — the failure count,
  not a boolean (`lib/assert.cyr:186`, `return _assert_fail;`). A process wait status
  is only 8 bits, so exactly **256 / 512 / 768** failures truncate to exit **0** and the
  runner reports green over a broken suite. yo has 365 assertions (46 `assert` +
  299 `assert_eq` sites, many inside loops), so 256 concurrent failures is reachable,
  not theoretical. All three entry points now clamp any non-zero return to 1 before
  exiting — the shape `cyrius init` already generates
  (`cyrius/programs/cyrius-init-templates/proj-tcyr:12-17`):
  `tests/yo.tcyr`, `tests/yo.bcyr`, `tests/yo.fcyr`.

  Demonstrated both directions by injecting exactly 256 failing assertions into
  `tests/yo.tcyr`: with the old bare `syscall(60, exit_code)` the runner printed
  `365 passed, 256 failed` and then scored **`1 passed, 0 failed`, exit 0**; with the
  clamp it scores **`0 passed, 1 failed`, exit 1**. The probe was removed afterward —
  the shipped suite is unchanged at 365 assertions.

### Changed
- **Retired the hardcoded `syscall(60, …)` / `syscall(SYS_EXIT, …)` exits in favour of
  `sys_exit_group(…)`.** Two reasons, one per half of the swap:
  - *Portability.* The literal `60` is x86_64-only — exit is **93** on aarch64 and
    differs again on agnos. `sys_exit_group` is present on every peer yo targets:
    `lib/syscalls_linux_common.cyr:176`, `lib/syscalls_x86_64_agnos.cyr:471`,
    `lib/syscalls_windows.cyr:136`. Same class of bug as the v5.4.11 aarch64 syscall
    split that this stdlib already carries a warning about.
  - *Correctness.* `sys_exit` is `exit(2)`, which ends only the **calling thread**;
    `exit_group(2)` ends the **process**. Single-threaded today, but the wrong one of
    the two is a latent hang, not a style preference.

  Applied to the three test entry points above and to the two source exits —
  `src/main.cyr:199` and `src/test.cyr:12`. **No clamp on `src/main.cyr`**: its
  `0` (reply) / `1` (no reply) / `2` (error) are the documented POSIX-ping exit
  contract, all well under 256, and clamping them would flatten a real distinction.

### Notes
- `cyrius test` **365/365, exit 0**; a deliberately broken assertion now reports
  `FAIL` and exits **1**. Host **and** `--agnos` builds clean. `cyrius bench` and
  `cyrius fuzz` both compile and run green (exit 0) with the new epilogue.
- Exit contract re-verified against the built binary, not just the source:
  `yo -c 1 127.0.0.1` → 0, `yo -c 1 ::1` → 0, `yo -c 1 192.0.2.1` (timeout) → 1,
  `yo -c 1 <unresolvable>` → 2.
- Held out of **0.5.8** deliberately — that release was a pure toolchain/dep bump with
  zero source edits, per CLAUDE.md's "ONE change at a time" rule.

## [0.5.8] — 2026-08-26 (toolchain 6.5.35; taar 0.5.0)

Pure toolchain + dependency bump — **no source edits, no behaviour change**.

### Changed
- **Toolchain pin 6.2.24 → 6.5.35.** Three minor bands (6.3.x, 6.4.x, 6.5.x) in one
  step. Verified source-clean *before* building, by diffing cyrius's own
  `docs/api-surface.snapshot` between the two tags, filtered to the eleven stdlib
  modules yo declares: the surface grew **219 → 280 symbols with zero removals and
  zero arity changes**. Nothing yo calls moved. This also clears the
  `cyrius.cyml pins 6.2.24 but cycc is 6.5.35` drift warning — 6.2.24 was no longer
  installed locally, so the pin had stopped describing what actually compiled yo.
- **`taar` dep 0.3.1 → 0.5.0.** yo consumes exactly one taar symbol — `ipv4_parse`
  (`src/dns.cyr:287`, `src/main.cyr:91`, `src/ipv6.cyr:163`) — and it is byte-identical
  across the bump. Everything 0.4.0/0.5.0 changed lives in the `socket`/`dns` half of
  the bundle that DCEs out of yo's binary: AGNOS `taar_tcp_recv` now reports a deadline
  expiry as `_TAAR_ERR_TIMEOUT` instead of collapsing it into `0`, plus a DNS TCP
  fallback on truncation. taar 0.5.0 is itself pinned to 6.5.35, so this bump also puts
  yo and its substrate back on one toolchain.
- **Vendored stdlib snapshot refreshed** — 23 of 27 `lib/*.cyr` changed hash
  (`cyrius.lock`); no files added or removed. `args_agnos.cyr`, `args_win.cyr`,
  `flags.cyr` and `str.cyr` were already current.

### Notes
- Host **and** `--agnos` build clean; **365/365 tests** green, unchanged from 0.5.7.
  `cyrius bench` (`tests/yo.bcyr`) and `cyrius fuzz` (`tests/yo.fcyr`) also compile and run
  green at this pin — neither is wired into CI, which gates only `deps`/`build`/`test`.
- Smoke-tested on archaemenid across every resolution path, not just the compile:
  `yo 127.0.0.1` and `yo ::1` (ttl + reverse DNS → `(localhost)`), `yo dns.google`
  (forward A — the live `ipv4_parse` call site), `yo ::1%lo` (scope id), and
  `yo ::ffff:127.0.0.1` (v4-mapped → ICMPv4 dispatch). All exit 0 with replies.
- Build grew to ~145 KB (148,120 B) pre-DCE, 400 unreachable fns (was 349 on the prior
  snapshot). The growth is the larger vendored stdlib plus taar's 979-line bundle — all
  of it DCE-eligible (`CYRIUS_DCE=1`), none of it reachable.

### Known latent (found while verifying the bump, not introduced by it)
- **`cyrius build --aarch64` returns OK and must not be trusted.** `src/platform_linux.cyr:20-32`
  hardcodes x86_64 syscall numbers (`_LX_SYS_SENDTO = 44`, `_LX_SYS_OPEN = 2`, …). The aarch64
  backend remaps only numbers it holds constants for, and the 6.5.35 aarch64 peer
  (`lib/syscalls_aarch64_linux.cyr`) has **no `SYS_SENDTO` at all** — so `44` would arrive as
  `fstatfs(2)`. taar hit exactly this and documented it at its 0.3.3: a clean `--aarch64` build
  whose `taar_udp_send` silently ran `fstatfs` and scribbled a `struct statfs` over the query
  buffer. **yo ships x86_64 only, so this is latent, not live.** If an aarch64 target is ever
  added, route `platform_linux.cyr` through the arch-dispatched stdlib wrappers (`sys_socket`,
  `sys_sendto`, `sys_recvfrom`, …) rather than raw numbers, and add a CI leg that *runs* the
  binary under `qemu-aarch64` — a build-only leg cannot catch this.
- **The three test entry points don't clamp their exit code.** `assert_summary()` returns the raw
  failure *count* (`lib/assert.cyr:186`), and `tests/yo.tcyr` ends in a bare `syscall(60, exit_code)`.
  A wait status is 8 bits, so exactly 256/512/768 failures would exit 0 and score PASS. yo has 365
  assertions, so 256 is reachable. Not hit here — this release failed 0 — but the gate is not sound.
  `cyrius init`'s current template clamps (`if (exit_code > 0) { exit_code = 1; }`) and uses
  `sys_exit_group`, which is also the portable spelling (`60` is x86_64-only). Left for its own
  change per the one-change-at-a-time rule.

### Documentation
- **`docs/development/state.md`: AGNOS gate #1 is closed and has been for some time.**
  The blocker section (written 2026-06-03 against pin 6.0.51) claimed `cyrius/lib/args.cyr`
  had no `CYRIUS_TARGET_AGNOS` branch, so an agnos build would see zero args. Checked
  against the live vendored source: `lib/args.cyr:99` dispatches to `lib/args_agnos.cyr`,
  which recovers argc/argv from the SysV init stack via an entry-parked `r15` (cyrius
  6.0.87 / 6.1.32). Its hash is *unchanged* by this bump — it was already present at the
  6.2.24 pin, so the doc was stale rather than newly outdated. **The remaining AGNOS gate
  is the ring-3 `icmp_ping`/UDP/ifindex syscall surface in agnos, alone.**
- state.md was also still headed "0.5.6" — it never got its 0.5.7 refresh. Now current.


## [0.5.7] — 2026-06-23

### Changed
- **AGNOS nameserver selection prefers the kernel-leased DNS server.** On agnos,
  `_dns_choose_nameserver` (`src/dns.cyr`) now calls the new **`net_config(3)`#61**
  syscall first via `platform_dns_server` (`src/platform_agnos.cyr`) — the DHCP
  option-6 on-subnet resolver — and uses it when `> 0`, before `/etc/resolv.conf` and
  the `1.1.1.1` fallback. The off-subnet fallback needs working gateway routing the
  kernel can't guarantee on real iron (it froze `yo google.com` on archaemenid).
  Linux's `platform_dns_server` returns `0`, so the `/etc/resolv.conf` path is
  unchanged there. Interim raw `syscall(61, 3)`. **Requires agnos ≥ 1.45.16.**
- **`taar` dep 0.3.0 → 0.3.1** — the regenerated `dist/taar.cyr` bundle (carries taar's
  matching kernel-leased-resolver path); yo still consumes only the `ipv4_*` codec, so
  no API change to yo's surface (the new `socket`/`dns` modules DCE out of yo's binary).

## [0.5.6] — 2026-06-19 (toolchain 6.2.24; taar 0.3.0)

### Changed
- **Toolchain pin 6.2.6 → 6.2.24.** Build + tests green on the current wrapper;
  resolves the manifest-pin/wrapper drift (`cyrius --version` no longer warns).
- **`taar` dep 0.1.0 → 0.3.0.** taar grew its socket + DNS substrate (whirl
  extraction) and an AGNOS socket backend; yo still consumes only the pure
  IPv4 codec, so the bump is the regenerated `dist/taar.cyr` bundle (now 656
  lines, vendored to `lib/taar.cyr` via `cyrius deps`) with no API change to the
  `ipv4_*` surface yo uses. The new `socket`/`dns` modules ride along in the
  bundle and DCE out of yo's binary.

### Notes
- Host + `--agnos` both build clean; **365/365 tests** green. Pure dep/toolchain
  bump — no behavior change, no QEMU re-smoke needed.

## [0.5.5] — 2026-06-15 (fold onto taar — IPv4 codec extracted)

### Changed
- **`src/ipv4.cyr` removed; folds onto `taar` 0.1.0.** yo and `dig` shipped a
  byte-identical IPv4 parser — the documented extraction trigger. The codec
  now lives in `taar/src/ipv4.cyr` (and gains `ipv4_format_to_buf`, which yo
  didn't carry before); yo pulls it via `[deps.taar]` (`path = "../taar"` for
  local dev, `git`+`tag` published fallback) and `include "lib/taar.cyr"` in
  `src/main.cyr`. No behavior change — `ipv4` is pure code (no syscalls), so
  the AGNOS backend (`platform_agnos.cyr`) is unaffected.

### Notes
- Host + `--agnos` both build clean; **365/365 tests** green. Pure-code
  refactor — no QEMU re-smoke needed; the 0.5.4 ICMP-on-agnos result stands.

## [0.5.4] — 2026-06-14 (pin → 6.2.6; drop the chrono workaround)

### Changed
- **Toolchain pin 6.2.5 → 6.2.6.** cyrius 6.2.6 bound chrono's agnos monotonic clock + sleep to the real kernel
  syscalls and added `sys_uptime_ms`(#40) / `sys_sleep_ms`(#41) peer wrappers (the fix for the gap `dig`/`yo`
  surfaced — cyrius issue `2026-06-14-chrono-agnos-monotonic-sleep-stale-stubs.md`).
- **`src/platform_agnos.cyr` drops the direct `syscall(40)/(41)` workaround** → uses the `sys_uptime_ms`/
  `sys_sleep_ms` wrappers (`platform_now_us`, `platform_sleep_ms`, and the UDP-recv poll-loop deadline).
- Dropped the regenerated stale `lib/` again (a 6.2.5-era vendored snapshot shadowed the 6.2.6 stdlib); the build
  uses the version-pinned snapshot.

## [0.5.3] — 2026-06-14 (AGNOS breakout — yo builds for the sovereign kernel)

### Added
- **`src/platform_agnos.cyr` — the AGNOS backend.** Replaces the POSIX `socket()` path with the sovereign ring-3
  syscalls via the `CYRIUS_TARGET_AGNOS` peer (cyrius ≥ 6.2.3). **The ICMP model bridge**: AGNOS exposes
  `icmp_echo`(#55) as a *one-shot* primitive (send + wait + return RTT in one blocking call), so yo's POSIX-shaped
  `icmp_open → send_to → recv_ext` surface is collapsed — `send_to` stores the request, `recv_ext` calls
  `icmp_echo` and then **echoes the stored request back** as the reply (flip type 8→0, recompute the RFC-1071
  checksum via yo's own `icmp_checksum`) so yo's parser sees a valid echo-reply matching its id/seq/payload; RTT is
  measured host-side across `send_to..recv_ext`. DNS resolution rides the UDP peer (`udp_bind`/`send`/`recv`/
  `unbind` #51-54). IPv6-ICMP / ifindex / interrupt-watch report unavailable (no AGNOS ring-3 surface yet).
  `src/platform.cyr` dispatches `#ifdef CYRIUS_TARGET_AGNOS`. **yo now builds for AGNOS** (`cyrius build --agnos`).

### Changed
- **Toolchain pin 6.0.51 → 6.2.5** (the cyrius release carrying the AGNOS net peer).
- **Dropped the stale committed `lib/`** (81-file vendored snapshot that shadowed the 6.2.5 snapshot — the
  reference tools don't vendor `lib/`). yo now uses the version-pinned stdlib snapshot.

### Notes
- Worked around a cyrius-side gap: chrono's agnos `clock_now_ms`/`sleep_ms` are stale stubs — the backend calls
  `uptime_ms`#40 / `sleep_ms`#41 directly until chrono's agnos branch binds them.
- One pre-existing `_LX_SYS_WRITE` leak in `probe.cyr`'s error path is satisfied in the agnos backend (write is
  also syscall #1 on AGNOS; the branch is dead there); flagged for a stdlib-routing cleanup.

### Changed
- Toolchain pin bumped `cyrius = "6.0.1"` → `"6.0.51"` in `cyrius.cyml` (resolves the wrapper-vs-manifest drift; installed toolchain was already 6.0.51). Build + all 365 test assertions green on 6.0.51, no source changes required.

## [0.5.2] — 2026-05-23

IPv6 tail items from 0.5.1. Scope IDs (`fe80::1%eth0`) for link-local probing and the IPv4-embedded textual form (`::ffff:1.2.3.4`, `2001:db8::1.2.3.4`, `0:0:0:0:0:ffff:1.2.3.4`) for the parser and the RFC 5952 §5 output formatter. v4-mapped destinations dispatch through the IPv4 socket path because ICMPv6 can't carry a v4 probe.

### Added
- `src/ipv6.cyr` — `_ipv6_parse_pure` (the prior body, factored), `_ipv6_parse_with_v4` (pre-scans for `.`, splits at the last `:` before the first dot, parses the dotted-quad via `ipv4_parse`, then synthesizes `<prefix>0:0` and feeds the pure parser, finally overwriting the trailing 4 bytes), `ipv6_parse_ex(s, out, scope_out, scope_cap)` (splits off the `%zone` suffix into a caller-owned cstr buffer, returns the zone length), `ipv6_is_v4_mapped(addr16)` (predicate for the mapped `::ffff:0:0/96` block). `ipv6_parse` keeps its old contract (no `%`, returns OK/FAIL) by forwarding to `_ipv6_parse_with_v4` after a `%`-presence check.
- `src/platform_linux.cyr` — `_lx_sockaddr_in6` gained a `scope_id` parameter (writes sin6_scope_id at offset 24). `platform_icmp6_send_to` plumbs the scope id through. `_lx_resolve_ifindex(name)` reads `/sys/class/net/<name>/ifindex` via `platform_read_file` and parses the decimal payload. `platform_resolve_ifindex(name)` is the public wrapper used from main.
- `src/probe.cyr` — `probe_run` signature: `scope_id` inserted after `addr_arg`; threaded into the v6 send path.
- `src/main.cyr` — literal-v6 branch uses `ipv6_parse_ex`; on `%zone` it resolves the ifindex and aborts the target with `yo: unknown interface: <name>` + exit 2 when the resolve fails. v4-mapped addresses (`ipv6_is_v4_mapped`) collapse to the v4 dispatch with the embedded octets repacked as a u32. Banner preserves whatever the user typed (`::ffff:127.0.0.1`, `fe80::1%lo`) because the original `target` cstr is passed straight through.
- `src/output.cyr` — `_output_is_v4_mapped` predicate; `output_ipv6_to_buf` short-circuits v4-mapped addresses to `::ffff:a.b.c.d` form per RFC 5952 §5. IPv4-compatible (`::a.b.c.d`, deprecated) keeps plain hex.
- `tests/yo.tcyr` — 67 new assertions (365 total). New groups: `ipv6_parse embedded v4` (15 — happy paths for `::ffff:1.2.3.4`, `::1.2.3.4`, `2001:db8::1.2.3.4`, full no-`::` form; rejects for bare quad, short quad, long quad, octet > 255), `ipv6_parse scope id` (12 — no-scope, `eth0`, truncation contract, bare `%` rejected, mapped+zone composite, null-ptr), `platform resolve ifindex` (2 — `lo`→1 and unknown→0). `output ipv6_to_buf` extended by 6 (v4-mapped 127.0.0.1, max-octet mapped, v4-compat stays plain). Two prior rejection lines (`::ffff:1.2.3.4` and `fe80::1%eth0`) updated to match the new contract — only the bare `ipv6_parse` rejects `%`; the `_ex` variant accepts it.

### Iron-verified
- `yo ::ffff:127.0.0.1` → banner `::ffff:127.0.0.1 (localhost)`, two replies via ICMPv4 socket, ttl=64, ~0.03 ms.
- `yo ::1%lo` → banner `::1%lo (localhost)`, two replies via ICMPv6, ttl=64.
- `yo fe80::b241:6fff:fe0c:e425%enp1s0` → real link-local probe of the host's own enp1s0 address; PTR resolves to `archaemenid8`; ~0.03 ms.
- `yo ::1%nope` → `yo: unknown interface: nope`, exit 2.
- `yo -q 127.0.0.1 ::1%lo ::ffff:127.0.0.1` → mixed v4 / link-local v6 / v4-mapped multi-target; all replies received; exit 0.

### Deferred
- Nothing from the 0.5.x band remains. Next milestone: 0.6.x AGNOS backend, still blocked on the kernel ICMP surface (r8169 RX-path 5-part bundle iron-validating, Attempt 97 pending in agnos).

## [0.5.1] — 2026-05-23

IPv6 polish. AAAA DNS lookup, `ip6.arpa` PTR reverse-DNS, `-4` / `-6` family-forcing flags, and a canonical RFC 5952 v6-address formatter for banners. `yo dns.google` still defaults to IPv4 (POSIX expectation); `yo -6 dns.google` does the AAAA route. Closes the headline gaps from 0.5.0; scope IDs and IPv4-embedded form remain deferred.

### Added
- `src/dns.cyr` — `DNS_TYPE_AAAA=28`. `_dns_build_query` gained a `qtype` parameter (callers updated). `dns_resolve_aaaa(host, out16)` issues an AAAA query; `_dns_parse_aaaa_response` walks to the first AAAA record and copies its 16-byte rdata. `_dns_build_reverse_qname_v6(addr16, buf)` emits 32 single-nibble labels least-sig-first per RFC 3596 §2.5 + `ip6.arpa.` (74 bytes total). `_dns_build_ptr_query_v6` + `dns_reverse_resolve_v6` mirror the v4 reverse path. `_dns_nibble_to_hex` helper.
- `src/cli.cyr` — `-4` / `--ipv4` and `-6` / `--ipv6` bool flags. Registry layout grew 72 B → 88 B (10 slots). New `CLI_ERR_AF_CONFLICT` when both flags are set; main.cyr surfaces `yo: -4 and -6 are mutually exclusive` on stderr and exits 2.
- `src/main.cyr` — resolution order per target: `ipv4_parse` → `ipv6_parse` → `dns_resolve` (A) → `dns_resolve_aaaa`. `-4` restricts to v4 paths; `-6` restricts to v6 paths. v6 literals now use `dns_reverse_resolve_v6` for banner parens (unless `-n`). AAAA-resolved targets get a canonical formatted address in the banner via `output_ipv6_to_buf`.
- `src/output.cyr` — `output_ipv6_to_buf(addr16, buf)` renders RFC 5952 canonical text: lowercase, longest zero-run compressed to `::` (≥2 groups only, first-of-equal-length wins), no leading zeros in groups. Buf ≥ 40 bytes. Helpers `_output_nibble_to_buf`, `_output_u16_hex_to_buf`.
- `tests/yo.tcyr` — 46 new assertions (298 total): CLI `-4`/`-6` (5), v6 reverse qname byte-shape (15), AAAA response parser (5 — happy + rdlen + qid mismatch), `output_ipv6_to_buf` (14 — `::`, `::1`, `1::`, `2001:db8::1`, Google v6, full 8-group, single-zero not compressed).

### Iron-verified
- `yo dns.google` → A path → `(8.8.8.8)`. `yo -4 dns.google` same.
- `yo -6 dns.google` → AAAA path → banner `dns.google (2001:4860:4860::8844)`, probe timeout (no global v6 route on archaemenid, same as 0.5.0).
- `yo ::1` → ip6.arpa PTR → banner `::1 (localhost)`.
- `yo -6 ::1 <ula-self>` → both v6 literals probe; ULA banner shows `(archaemenid)` from local ip6.arpa PTR.
- `yo -4 ::1` → resolution fails ("cannot resolve host: ::1") with exit 2.
- `yo -4 -6 host` → AF_CONFLICT, exit 2.

### Deferred
- Scope IDs (`fe80::1%eth0`) — needs zone-index lookup against `/sys/class/net` or netlink. Plausible in 0.5.2.
- IPv4-embedded textual form (`::ffff:1.2.3.4`) — small parser extension. Plausible in 0.5.2.

## [0.5.0] — 2026-05-23

IPv6 literal probe. `yo ::1`, `yo 2001:db8::1`, and any full eight-group form now run end-to-end ICMPv6 against the Linux backend with the same UX as the v4 path (banner + per-packet hop limit + summary, multi-target dispatch, `-c`/`-W`/`-i`/`-s`/`-q`/`-n` flags). The probe loop dispatches on address family per-target; v4 and v6 targets can mix in a single invocation (`yo ::1 1.1.1.1`).

### Added
- `src/ipv6.cyr` — strict RFC 4291 colon-hex parser. Single allowed `::`, 1-4 hex digits per group, case-insensitive, output is 16 packed bytes in network byte order. Rejects scope IDs (`fe80::1%eth0`) and IPv4-embedded textual form (`::ffff:1.2.3.4`) — both deferred to 0.5.1.
- `src/icmp.cyr` — `ICMPV6_ECHO_REQUEST=128`, `ICMPV6_ECHO_REPLY=129`, `icmp6_build_echo_request(buf, ident, seq, payload, len)`. Wire shape identical to ICMPv4 minus the checksum work; the kernel fills the cksum field on AF_INET6 SOCK_DGRAM when `IPV6_CHECKSUM` is enabled with offset=2.
- `src/platform_linux.cyr` — IPv6 constants (`AF_INET6=10`, `IPPROTO_IPV6=41`, `IPPROTO_ICMPV6=58`, `IPV6_CHECKSUM=7`, `IPV6_RECVHOPLIMIT=51`, `IPV6_HOPLIMIT=52`). New primitives: `_lx_sockaddr_in6(addr16, port)` builds the 28 B sockaddr; `_lx_enable_ipv6_checksum(fd)` sets the kernel-checksum offset; `_lx_enable_recvhoplimit(fd)` opts into hop-limit ancillary; `platform_icmp6_open` / `platform_icmp6_send_to` / `platform_icmp6_recv_ext` mirror the v4 trio; `_lx_cmsg_find_hoplimit` walks the cmsg chain for `(IPPROTO_IPV6, IPV6_HOPLIMIT)`.
- `src/probe.cyr` — `probe_run(target, af, addr_arg, banner_parens, ...)` now takes an address-family selector; v4 passes a packed u32 in `addr_arg`, v6 passes a pointer to 16 packed bytes. ICMP framing, send, recv, and reply-type acceptance all branch on `af`.
- `src/main.cyr` — resolution order per target: `ipv4_parse` → `ipv6_parse` → `dns_resolve` (A only). Reverse DNS only runs on the v4 path for this release.
- `tests/yo.tcyr` — 65 new assertions (252 total): 52 covering `ipv6_parse` (happy paths for `::`, `::1`, `1::`, `2001:db8::1`, full 8-group, uppercase + mixed case, trailing `::`, Google v6; rejects for empty, single-colon, leading/trailing single colon, double `::`, 5-digit group, 7-group-without-`::`, 9-group, `::` with full 8 groups, non-hex digit, scope-id, IPv4-embedded, null ptr) plus 13 covering `icmp6_build_echo_request` byte placement.

### Iron-verified
- `yo ::1` → ttl=64, rtt ≤ 0.1 ms.
- `yo <ula-self>` (`fd81:…:e425`) → ttl=64, rtt ≤ 0.1 ms — full eight-group hex parse.
- `yo ::1 <ula> 127.0.0.1` mixed v4+v6 → all three respond, exit 0.
- WAN IPv6 (`2001:4860:4860::8888`) was not reachable from the iron-validation host (no global v6 route on this network — confirmed by system `ping -6` also returning `Network is unreachable`); the v6 send path itself is exercised end-to-end on link-local + ULA + loopback.

### Deferred to 0.5.1
- AAAA DNS lookup for hostnames (`yo google.com` continues to resolve to IPv4 only).
- IPv6 reverse DNS (PTR via `nibble.…ip6.arpa.`).
- `-4` / `-6` flags to force address family when a hostname could resolve to both.
- Scope IDs (`fe80::1%eth0`) and IPv4-embedded textual form (`::ffff:1.2.3.4`).

## [0.4.3] — 2026-05-23

TTL / hop-limit display. Per-packet output now shows the response TTL between `seq=` and `rtt=` — fourth and final item in the 0.4.x band. With this, yo has POSIX-ping output parity on the Linux backend; next milestone is 0.5.x IPv6.

### Added
- `src/platform_linux.cyr` — `IP_RECVTTL` enabled via `_lx_enable_recvttl(fd)` right after each successful `socket()` (both SOCK_DGRAM and SOCK_RAW). New `platform_icmp_recv_ext(fd, buf, maxlen, ttl_out)` switches the recv path from `recvfrom` to `recvmsg` (syscall 47): builds a 56 B `msghdr` + 16 B `iovec` + 64 B ancillary control buffer, calls recvmsg, and writes the TTL into `*ttl_out` (0 when absent). The pure helper `_lx_cmsg_find_ttl(control, controllen)` walks the cmsg chain looking for `(IPPROTO_IP, IP_TTL)`; CMSG_ALIGN performed inline as `((clen + 7) >> 3) << 3`.
- `src/output.cyr` — `output_reply` gains a `ttl` parameter; renders `  seq=N  ttl=T  rtt=X.XX ms\n` when `ttl > 0`, omits the chunk gracefully otherwise (older kernels / non-Linux backends without ancillary TTL).
- `src/probe.cyr` — allocates a one-slot `ttl_slot` outside the probe loop, passes it to `platform_icmp_recv_ext`, then forwards the value to `output_reply`.
- `tests/yo.tcyr` — 6 new assertions (187 total) in the `cmsg ttl walk` group: single IP_TTL cmsg returns the value, non-matching level/type returns 0, second-in-chain walk respects CMSG_ALIGN(20)=24, truncated buffer rejected, `cmsg_len < 16` rejected, empty buffer returns 0.

### Behavior
- The `platform_icmp_recv` (recvfrom-only) function is retained but no longer used by the probe loop — it's kept as a thin primitive for any future caller that doesn't need ancillary data.

### Fixed
- Stray output (e.g. `570x`, `130x`, `610x`) between targets in multi-target mode and a missing/garbled trailing newline in two other sites (`yo: cannot resolve host: <name>` on stderr, and `output_summary`'s all-packets-lost branch). Root cause: under the current Cyrius toolchain, a 1-byte string literal `"\n"` passed alone to `syscall(1, fd, "\n", 1)` / `_puts("\n")` mis-binds, with strlen reading past the intended byte. Multi-character literals containing `\n` (e.g. `" ms\n"`, `"\nA"`) render correctly. Workaround: small `_emit_lf(fd)` helper in main.cyr (and an inline equivalent in output.cyr) that writes the LF byte from a stack scratch buffer. The pre-existing buggy sites had been latent since 0.3.0 (`output_summary` all-lost branch) and 0.4.0 (resolve-failure stderr); the 0.4.2 inter-target separator surfaced the visible regression that drove the diagnosis.

## [0.4.2] — 2026-05-23

Multiple targets. `yo router 8.8.8.8 1.1.1.1` now runs sequential per-target probes with a combined exit code — third item in the 0.4.x band.

### Added
- `src/main.cyr` — wraps the resolve + `probe_run` block in a loop over `cli_target_count(reg)`. Each target is independently resolved (forward DNS for hostnames, reverse DNS for literal IPs unless `-n`), probed with the same per-target settings (`-c`, `-W`, `-i`, `-s`), and gets its own banner+summary block separated by a blank line in non-quiet mode. Aggregate exit code: `0` if any target received at least one reply, `2` if no replies and any target hit a resolve/socket error, `1` otherwise.
- `src/cli.cyr` — `cli_target_count(reg)` and `cli_target_at(reg, idx)` accessors. `cli_target(reg)` retained as the singular accessor (returns the first positional). Usage line updated to `<host> [host ...]`.
- `tests/yo.tcyr` — 12 new assertions (181 total) covering multi-positional parse (3 targets, flag interleave, single-target count=1) and the new accessors.

### Behavior
- Unresolvable hosts in a multi-target list no longer abort the run — yo prints `yo: cannot resolve host: <name>` to stderr and proceeds to the next target. Process exit code still reflects the failure (2) unless another target succeeded (0).

## [0.4.1] — 2026-05-23

Reverse DNS. `yo 8.8.8.8` now banners as `yo 8.8.8.8 (dns.google) — 56 bytes` — the symmetric completion of the 0.4.0 forward-DNS work. Second item in the 0.4.x band.

### Added
- `src/dns.cyr` — `dns_reverse_resolve(packed, out, cap)` issues a PTR query against the `D.C.B.A.in-addr.arpa.` name and decodes the answer's RDATA into the caller's buffer. New helpers: `_dns_build_reverse_qname` (octets emitted least-significant-first per RFC 1035 §3.5), `_dns_build_ptr_query`, `_dns_decode_name` (compressed-pointer-aware with a 16-jump loop guard), `_dns_parse_ptr_response`. Shared `_dns_walk_to_type` factored out so forward (A) and reverse (PTR) parsing share header validation + answer walking. Shorter timeout (1 s) and 1 attempt so probe start isn't delayed when no PTR record exists.
- `src/cli.cyr` — `-n` / `--numeric` flag (POSIX-ping shape) to skip reverse lookup. Registry grew from 64 B to 72 B (8 slots).
- `src/output.cyr` — `output_ipv4_to_buf(packed, buf)` formats a packed IPv4 as a NUL-terminated cstr. `output_banner` now takes a `parens` cstr (or 0) instead of `(packed_addr, show_resolved)` — main.cyr fills the parens with the resolved IP for hostname targets or the reverse-DNS name for literal IPs.
- `src/main.cyr` — chooses the banner parens: forward path formats the resolved IPv4, reverse path calls `dns_reverse_resolve` unless `-n` was given. Reverse-lookup failure silently leaves parens empty.
- `tests/yo.tcyr` — 36 new assertions (169 total) covering reverse-QNAME bytes for single- and triple-digit octets, name decoder (uncompressed, single pointer, label-then-pointer, self-loop guard, out-of-bounds pointer, out-buf overflow), PTR response extraction, `output_ipv4_to_buf` shape, and `-n` / `--numeric` parse.

## [0.4.0] — 2026-05-23

DNS resolution. `yo <hostname>` now works — first item in the 0.4.x DNS + UX-polish band per [roadmap.md](docs/development/roadmap.md).

### Added
- `src/dns.cyr` — RFC 1035 A-record resolver. QNAME encoder, query builder, response parser (handles compressed-pointer NAMEs, walks past CNAMEs to find the first A record), and an `/etc/resolv.conf` nameserver-line parser. Falls back to `1.1.1.1` when resolv.conf is missing/empty/IPv6-only. Two attempts at 2 s SO_RCVTIMEO before giving up. Self-contained: uses `platform_udp_*` directly, no `lib/net.cyr` import (per-backend sovereignty rule).
- `src/platform_linux.cyr` — UDP primitives: `platform_udp_open`, `platform_udp_send_to(fd, packed_addr, port, ...)`, `platform_udp_recv`. New `platform_read_file(path, buf, maxlen)` for slurping `/etc/resolv.conf`. Refactored `_lx_sockaddr_in` to accept a port argument (network byte order), shared by ICMP (port=0) and UDP send paths.
- `src/output.cyr` — `_output_print_ipv4(packed)` helper. `output_banner` now takes `(target, packed_addr, show_resolved, size)`; when `show_resolved=1` the banner appends `(a.b.c.d)` after the hostname.
- `src/main.cyr` — on `ipv4_parse` failure, falls through to `dns_resolve(target)`. On success, banner shows both forms (`yo google.com (142.250.x.x)`); on failure, exits 2 with `yo: cannot resolve host: <name>`.
- `tests/yo.tcyr` — 46 new assertions (133 total) covering QNAME encoding (happy + rejects), query builder field placement, name-skip (uncompressed / pointer / oversized-label reject), response parser (single A, CNAME-then-A, ID mismatch, non-zero RCODE, QR=0, truncated, ANCOUNT=0), and `/etc/resolv.conf` parsing (tab separator, comments, indented lines, IPv6 skip, missing trailing newline).

## [0.3.0] — 2026-05-23

First working release. `yo <ipv4>` produces real ICMP echo probes on Linux.

### Architecture
- **Multi-backend pivot.** yo is no longer gated on the agnos kernel ICMP surface. `src/platform.cyr` dispatches to backend-specific implementations; `src/platform_linux.cyr` is the working Linux backend (POSIX socket: unprivileged SOCK_DGRAM ICMP, falls back to SOCK_RAW). AGNOS, Windows, Apple backends plug in later as siblings.
- **Per-backend sovereignty rule.** Linux uses POSIX `socket()` pragmatically. The AGNOS backend (future) will use sovereign `icmp_echo` / `net_send_raw` primitives. v1.0 release gate enforces no-POSIX on the AGNOS backend only.
- **`taar` stays unextracted.** Everything yo needs lives inline in `yo/src/`. Substrate extraction waits for `dig` to grow into a second consumer per the brainstorm-window pattern.

### Added
- `src/icmp.cyr` — RFC 792 ICMP echo framing + RFC 1071 Internet checksum (`icmp_checksum`, `icmp_verify`, `icmp_build_echo_request`, accessors). Checksum byte-identical to `agnos/kernel/core/net.cyr:25`.
- `src/cli.cyr` — full flag inventory (`-c -W -i -s -q -v -h` + long forms) via `lib/flags.cyr`. yo is the first consumer of `lib/flags.cyr` in the ecosystem.
- `src/ipv4.cyr` — strict dotted-quad parser. Returns packed u32 matching the kernel's `ip4()` packing.
- `src/stats.cyr` — RTT accumulator (microsecond integer math, no f64). Pure data structure.
- `src/output.cyr` — probe-time printers (`output_banner` / `output_reply` / `output_timeout` / `output_summary`). Buf-writing `_output_us_as_ms_to_buf` is unit-tested.
- `src/platform.cyr` + `src/platform_linux.cyr` — Linux backend. Raw syscalls: `socket`, `sendto`, `recvfrom`, `setsockopt`, `clock_gettime`, `nanosleep`, `close`. Self-contained; no `lib/net.cyr` import.
- `src/probe.cyr` — the probe loop. Per-packet send/recv with SO_RCVTIMEO, sleep between iterations, POSIX exit codes (0 / 1 / 2).
- **Ctrl-C handler** via signalfd. `platform_install_interrupt_watch()` blocks SIGINT + creates non-blocking signalfd; probe loop checks between iterations and breaks cleanly with summary printed. Avoids the `rt_sigaction` + `sa_restorer` trampoline that x86_64 requires without inline asm.
- `cyrius.cyml [deps].stdlib` += `args`, `flags`.
- `tests/yo.tcyr` — 87 assertions covering ICMP framing/checksum, CLI parse (defaults / short / long / errors), IPv4 parse (happy + all rejects), RTT stats, and output format byte-exactness.
- `.github/workflows/ci.yml` — added `workflow_call:` trigger so `release.yml` can invoke it as a reusable workflow gate.

### Fixed
- Trailing-byte glitch in `output_summary`: `syscall(1, 1, "\n", 1)` immediately following `_output_puts(" ms")` was dropping the newline and emitting a stray digit. Consolidated to a single `_output_puts(" ms\n")` write.

## [0.1.0]

### Added
- Initial project scaffold
