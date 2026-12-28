---
name: typescript-setup
description: TypeScript layout, strict tsconfig, type-aware linting (oxlint + tsgolint), formatting (oxfmt), and Nix flake checks. Use when starting a TypeScript project, converting JS to TS, or adding or tightening TypeScript lint, format, or type-check tooling.
---

# TypeScript setup

## Layout

Split code into folders with one-way imports enforced by a policy test (`tests/imports.test.js` or `.ts`). Keep shared message types in a zero-import `protocol/` module as plain JSON-serializable data, keep domain logic pure, and push DOM, clock, I/O, and storage into a thin shell at the edge.

## New project

1. Copy [assets/tsconfig.json](assets/tsconfig.json) to `tsconfig.json`, [assets/oxlintrc.json](assets/oxlintrc.json) to `.oxlintrc.json`, and [assets/oxfmtrc.json](assets/oxfmtrc.json) to `.oxfmtrc.json`.
2. Set `include` and `lib` in `tsconfig.json` to match the runtime. In browser repos with Node tests, include tests (and a minimal `tests/node.d.ts` when there is no `node_modules`) in root `tsconfig.json` so `oxlint --type-aware --type-check` covers everything, and add `tsconfig.app.json` excluding tests so `tsc` proves Node APIs never leak into browser bundles.
3. Keep syntax erasable (`erasableSyntaxOnly: true`, no `enum`, namespaces, or parameter properties) so Node 24 (`node --test`) and bundlers (`esbuild`, Hugo) run `.ts` files with no extra build step.
4. Wire `tsc`, `oxlint` + `tsgolint`, and `oxfmt` into `flake.nix`: [references/flake.md](references/flake.md).

Done when `nix flake check` passes with zero warnings.

## Lints and formatting

- **Toolchain:** `tsc --noEmit` for types, `oxlint --type-aware --type-check --deny-warnings --report-unused-disable-directives-severity error` (backed by `tsgolint`) for type-aware linting and fast pre-commit type checks, and `oxfmt` for formatting and import sorting. All three ship as standalone binaries in `nixpkgs` with no `node_modules` required.
- **Suppressions:** fix the finding. Any `oxlint-disable-next-line` is scoped to the line and carries a written reason.
- **Core purity:** ban `Date` (`no-restricted-globals`) and `Math.random` (`no-restricted-properties`) in pure modules via `.oxlintrc.json` overrides. When `tsconfig.json` includes `"dom"`, also add a `tsconfig.core.json` with `"lib": ["es2023"]` (no `dom`) checked by `tsc` so `document`, `performance`, and `globalThis.*` DOM globals fail at compile time.
- **Tests:** relax `complexity`, `max-lines-per-function`, `no-shadow`, and `typescript/no-non-null-assertion` only in test file `overrides`, matching `clippy.toml` and `golangci.yaml`.
- **Alternatives:** if a full npm app needs custom ESLint plugins (such as `eslint-plugin-functional` or framework-specific rules), use ESLint flat config with `typescript-eslint` `strictTypeChecked` and Prettier instead.

## Read when

| File | Read it when |
| --- | --- |
| [references/flake.md](references/flake.md) | wiring TypeScript checks, hooks, or dev shell tools into `flake.nix` |
