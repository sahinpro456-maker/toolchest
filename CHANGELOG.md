# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-17

First release. Nine standalone, strictly typed modules:

- **Signal**: typed events with thread reuse and error isolation.
- **Janitor**: cleanup of connections, instances, threads and functions.
- **Validate**: schema validation for RemoteEvent / RemoteFunction input.
- **RateLimiter**: token-bucket rate limiting and cooldowns.
- **Retry**: retries with exponential backoff and jitter.
- **WeightedRandom**: loot tables and pity counters.
- **Format**: number abbreviation, thousands separators, clock and duration text.
- **TableUtil**: copy, merge, compare, freeze, shuffle and array helpers.
- **StateMachine**: finite state machine with validated transitions.

Quality and safety highlights:

- Secure defaults in `Validate`: strings, arrays and maps are limited to 1000 characters / items;
  `Validate.vector3` and `Validate.cframe` reject NaN / infinite components.
- `init.luau` is `--!strict` and re-exports the public types, so `Toolchest.Signal<string>` works.
- Performance: `Signal` connect/disconnect is O(1) (disconnecting 20,000 connections newest-first took
  4.5 s with a linear scan, now about 15 ms). `bench/run.luau` measures this.
- `RateLimiter` keeps refilling when a custom clock jumps backwards.
- Tests: unit tests, Roblox-datatype tests (Instance / Vector3 / CFrame under Lune), and randomised
  model-based tests. CI checks formatting, strict types (with Roblox definitions) and tests.
