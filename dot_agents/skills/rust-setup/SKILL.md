---
name: rust-setup
description: Rust workspace layout, toolchain, lints, dependency policy, and test tooling. Use when starting a Rust project or crate, or adding or tightening Rust tooling (clippy, cargo-deny, nextest, fuzzing, benches, mutation testing, crane).
---

# Rust setup

## Layout

A workspace from the start: `crates/<name>/`, members `crates/*`. Logic goes in
library crates that are pure and testable on the host; binaries, UI, and
hardware crates are thin shells over them. `fuzz/` is its own workspace.

## New project

1. Copy [assets/](assets/) to the repo root and add `target/` to `.gitignore`.
   Set `rust-toolchain.toml` to the current stable release and `rust-version`
   to match; add any cross targets there and to `deny.toml`.
2. Each crate inherits: `edition.workspace = true` (likewise `version`,
   `rust-version`, `publish`) and `[lints] workspace = true`. Once a license is
   chosen, set `license` in `[workspace.package]` and inherit it too. Shared
   dependencies are declared in `[workspace.dependencies]`.
3. Wire the toolchain and checks into the flake:
   [references/flake.md](references/flake.md).
4. With a first crate in place, `git add` everything, run
   `nix develop -c cargo generate-lockfile`, then `git add Cargo.lock`. The dev
   shell and flake checks see only tracked files.

Done when `nix flake check` and `cargo deny check` pass.

## Lints

Fix the finding. An `allow` is scoped to the site and gives a `reason`. A crate
that parses outside input also denies `clippy::arithmetic_side_effects` and
`clippy::cast_possible_truncation`. An embedded crate that needs `unsafe` can't
inherit the workspace lints, since cargo allows no overrides: give it its own
copy of the tables without `unsafe_code = "forbid"`, denying
`clippy::undocumented_unsafe_blocks` instead.

## Testing

Unit tests and nextest are the baseline. For fuzzing, benchmarks, property
tests, mutation testing, coverage, or proofs, read
[references/testing.md](references/testing.md).
