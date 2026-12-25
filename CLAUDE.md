# yo — Claude Code Instructions

> **Core rule**: this file is **preferences, process, and procedures** —
> durable rules that change rarely. Volatile state (current version,
> module line counts, supported backends, test counts, dep-gap status,
> consumers) lives in [`docs/development/state.md`](docs/development/state.md).
> Do not inline state here.

## Project Identity

**yo** (English wordplay: *Yodel-Out*) — sovereign Cyrius reimplementation of `ping`. ICMP echo probe; the call across the network valley, awaiting the return.

- **Type**: Binary (CLI tool)
- **License**: GPL-3.0-only
- **Language**: Cyrius (toolchain pinned in `cyrius.cyml [package].cyrius`)
- **Version**: `VERSION` at the project root is the source of truth — do not inline the number here
- **Genesis repo**: [agnosticos](https://github.com/MacCracken/agnosticos)
- **Standards**: [First-Party Standards](https://github.com/MacCracken/agnosticos/blob/main/docs/development/first-party/first-party-standards.md) · [First-Party Documentation](https://github.com/MacCracken/agnosticos/blob/main/docs/development/first-party/first-party-documentation.md)
- **Shared crates**: [shared-crates.md](https://github.com/MacCracken/agnosticos/blob/main/docs/development/planning/shared-crates.md)

## Goal

Own the **`ping` surface** in the AGNOS network-tools family: ICMP echo probes against IPv4 / IPv6 hosts, RTT measurement, packet-loss accounting. Cyrius-native, **per-backend sovereignty**:

- **Linux backend** (`src/platform_linux.cyr`) — POSIX `socket()` pragmatic path, reached through the stdlib's `sys_*` wrappers (no libc, and no syscall numbers: a number means another call on another architecture).
- **AGNOS backend** (`src/platform_agnos.cyr`) — sovereign ring-3 syscalls only; **no POSIX, no `socket()`**, ever, on this path. The rule is per-backend, not project-wide.
- **Windows / Apple** — post-1.0. Host kernels, so they inherit the pragmatic treatment; the sovereignty rule only bites on AGNOS.

The two backends are deliberately **not at feature parity** — the AGNOS arm stubs what the kernel does not expose rather than emulating it. Which primitives the kernel offers, and which are still asks, is state: see [`docs/development/state.md`](docs/development/state.md) § Kernel coupling. The decisions behind both are [ADR 0001](docs/adr/0001-per-backend-sovereignty.md) (why per-backend) and [ADR 0002](docs/adr/0002-focused-kernel-icmp-syscall.md) (why the kernel's ICMP syscall is focused rather than a general send/recv pair — that pair was considered and **rejected**, so do not reintroduce it from this file's earlier wording).

Substrate library `taar` was extracted **on the second-consumer trigger, not from naming** — `dig` grew a real resolver, so the shared IPv4 codec moved out. The rule that produced it still stands for anything else: do not pre-build a shared lib before a second consumer drives the shape.

First entry in the **network-tools family** (English-wordplay / trickster lane). Sibling tools — `whirl` (curl/wget) and `dig` (DNS) — share the **taar** substrate library (Hindi तार, *wire/connection*); per the brainstorm-window pattern the three-consumer surface justifies `taar` as a real lib from network-tools cycle open, not a private-in-yo extraction-on-second-consumer.

## Current State

> Volatile state lives in [`docs/development/state.md`](docs/development/state.md) —
> current version, surface area, in-flight work, consumers, dep gaps.
> Refreshed every release.

This file (`CLAUDE.md`) is durable rules.

## Scaffolding

Project was scaffolded with `cyrius init` (greenfield) or `cyrius port` (Rust → Cyrius migration). **Do not manually create project structure** — use the tools. If a tool is missing something, fix the tool.

## Quick Start

```sh
cyrius deps                          # resolve sibling deps
cyrius build src/main.cyr build/yo
cyrius test                          # run [build].test + tests/*.tcyr
```

## Key Principles

- **Correctness over cleverness** — if it's wrong, the bugs own you
- Test after every change, not after the feature is "done"
- ONE change at a time — never bundle unrelated changes
- Research before implementation — check vidya / existing patterns
- Build with `cyrius build`, not raw `cat file | cycc` — the manifest auto-resolves deps and prepends includes
- Source files only need project includes — stdlib / external deps auto-resolve from `cyrius.cyml`
- Every buffer declaration is a contract: a bare `var buf[N]` is N **bytes** inside a function but N **8-byte slots** (N × 8 bytes) at module scope — the cyrius guide's scope rule. Size each buffer against its largest write with that in mind
- `&&` / `||` short-circuit; mixed expressions require explicit parens

## Rules (Hard Constraints)

- **Do not commit or push** — the user handles all git operations
- **Never use `gh` CLI** — use `curl` to the GitHub API if needed
- Do not skip tests before claiming changes work
- Do not use `sys_system()` with unsanitized input — command injection
- Do not trust external data (file / network / args) without validation
- Do not modify `lib/` files (vendored stdlib / dep symlinks)
- Do not hardcode toolchain versions in CI YAML — `cyrius = "X.Y.Z"` in `cyrius.cyml` is the source of truth

## Documentation

- [`docs/adr/`](docs/adr/) — Architecture Decision Records (*why X over Y?*)
- [`docs/architecture/`](docs/architecture/) — Non-obvious constraints (*what's true about the code?*)
- [`docs/guides/`](docs/guides/) — Task-oriented how-tos
- [`docs/examples/`](docs/examples/) — Runnable examples
- [`docs/development/state.md`](docs/development/state.md) — Live state snapshot
- [`docs/development/roadmap.md`](docs/development/roadmap.md) — Milestones through v1.0

## Process

1. **Work phase** — features, roadmap items, bug fixes
2. **Build check** — `cyrius build`
3. **Test + benchmark additions** for new code
4. **Internal review** — performance, memory, correctness, edge cases
5. **Documentation** — update CHANGELOG, `docs/development/state.md`, any ADR the change earned
6. **Version sync** — `VERSION`, `cyrius.cyml`, CHANGELOG header

