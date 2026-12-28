# Beyond unit tests

Add each when its row applies.

| Technique | Applies to | Gate |
| --- | --- | --- |
| `proptest` | pure functions with invariants or round trips | PR |
| `cargo-fuzz` | every parser of outside input | short run on PR, ten minutes a target nightly |
| `criterion` | pure hot paths | run once untimed on PR (`--all-targets`); no timing gate |
| `cargo-mutants` | core crates whose tests matter | nightly, or advisory on the PR diff |
| `cargo-llvm-cov` | the workspace | nightly report |
| Kani | arithmetic and state machines that must be proved | nightly |
| Policy tests | rules an ADR states that lints can't | PR |

- **Fuzz** targets live in `fuzz/fuzz_targets/`, a workspace of its own; a script
  runs them all for a given number of seconds. On a stable Nix toolchain, use
  `RUSTC_BOOTSTRAP=1` with `--sanitizer none`, which is sound only when the
  crates forbid `unsafe`.
- **Benches** use `harness = false` and `default-features = false` with
  `cargo_bench_support`. Keep inputs within the code's own limits so they time
  the work, not an early error.
- **Policy tests** are a `crates/policy` crate that ships nothing: its tests
  read the source tree and fail on a broken rule.
- **Mutation testing** excludes code never compiled in tests (Kani proofs) in
  `.cargo/mutants.toml`, and gates on a catch-rate floor rather than zero
  survivors.
