# Architecture notes

Non-obvious constraints, quirks, and invariants that a reader cannot derive from the code alone. Numbered chronologically — never renumber.

Not decisions (those live in [`../adr/`](../adr/)) and not guides (those live in [`../guides/`](../guides/)). An item here describes *how the world is*, not *what we chose* or *how to do something*.

## Items

| Note | Invariant |
|---|---|
| [001](001-reply-acceptance-invariants.md) — Reply-acceptance invariants | yo takes a frame for its reply when the type and the sequence number match. On raw sockets it also compares the ident, and on IPv4 raw sockets it verifies the checksum, because nothing has done so before; elsewhere on Linux the kernel does these checks first. On AGNOS yo builds the "reply" from its own stored request, so its checks pass there and prove nothing about the wire. The note says why, path by path. |
