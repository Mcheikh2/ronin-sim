# Security policy

## Supported versions

| Version | Supported |
|---|---|
| 0.1.x | yes |

## Reporting a vulnerability

Please report security problems to the project maintainers through the issue tracker. If a report would put
users at risk before a fix exists, open an issue that only asks for a private channel, and leave out the
details. You should get an answer within a week. Fixes are released as a patch version and noted in
[CHANGELOG.md](CHANGELOG.md).

## What Ronin Sim does and does not protect against

Ronin Sim is a simulation library. It has no network code, runs no external processes, and touches files only
when you call `RoninSnapshot.write_file` or `read_file`.

* **Checksums are not signatures.** `RoninStateHash` and the snapshot checksum use a 63-bit prefix of MD5. They
  detect accidental divergence and corruption reliably, but anyone can recompute them. Do not use them to
  decide whether a save, a replay or a network message is authentic. If players can edit save files or
  replays and that matters to you, for example for leaderboards, add your own signature, such as an HMAC
  computed with `Crypto` and a key that players do not have.
* **Snapshots are not encrypted.** Do not put secrets in them.
* **Malformed input is refused, not trusted.** `RoninSnapshot.from_bytes` validates the magic, the format
  version, every size field and the checksum before it reads a section. `RoninReplay.from_bytes` returns `null`
  for inconsistent data. The test suite feeds random garbage, truncated buffers and every possible single-byte
  flip, and checks that each is rejected without a crash. Bugs that make a crafted buffer crash the reader,
  hang it, or allocate unbounded memory are in scope for a report.
* **Resource limits are the caller's job.** A valid snapshot can still be large. Check `byte_size` and
  `count_of(...)` before you restore data from an untrusted source, and cap them for your game.

## Out of scope

* Cheating in deterministic multiplayer, beyond what the checksums detect.
* Problems in the Godot engine itself. Report those to the Godot project.
