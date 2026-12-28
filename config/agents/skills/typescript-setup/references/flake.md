# TypeScript in the flake

Changes to the `nix-flake` skill's template.

## Hooks

In `hooksFor`, under `shared` (exclude generated output directories such as `^public/` or `^dist/`):

```nix
oxfmt = {
  enable = true;
  stages = [ "pre-commit" ];
};
oxlint = {
  enable = true;
  extraPackages = [ pkgs.tsgolint ];
  settings = {
    typeAware = true;
    typeCheck = true;
    denyWarnings = true;
    reportUnusedDisableDirectivesSeverity = "error";
    tsconfig = "tsconfig.json";
    configPath = ".oxlintrc.json";
  };
};
```

## Checks and dev shell

When browser production code and Node tests live in the same zero-`node_modules` repo:

- Keep root `tsconfig.json` covering both production and test `.ts` files (plus a minimal `tests/node.d.ts`), so editors and `oxlint --type-aware --type-check` see every file under the same strict options.
- Add `tsconfig.app.json` (`extends: "./tsconfig.json"`, excluding `**/*.test.ts` and `tests/`) to guarantee Node globals never leak into browser code.
- If pure core modules share the repo with browser UI code, also add `tsconfig.core.json` (`extends: "./tsconfig.json"`, `"lib": ["es2023"]` without `dom`, including only core modules and excluding `**/*.test.ts`) and check all three with `tsc`.

Add a check derivation using `pkgs.lib.fileset.toSource` so doc edits skip rebuilds (include `./tsconfig.core.json` and `tsc --project tsconfig.core.json` when using a core tsconfig):

```nix
types-and-tests =
  let
    src = pkgs.lib.fileset.toSource {
      root = ./.;
      fileset = pkgs.lib.fileset.unions [
        ./src
        ./tests
        ./tsconfig.app.json
        ./tsconfig.json
        # ./tsconfig.core.json
      ];
    };
  in
  pkgs.runCommand "ts-tests"
    {
      nativeBuildInputs = [
        pkgs.nodejs
        pkgs.typescript
      ];
    }
    ''
      cd ${src}
      # tsc --project tsconfig.core.json
      tsc --project tsconfig.app.json
      tsc --project tsconfig.json
      node --test "src/**/*.test.ts" "tests/**/*.test.ts"
      touch $out
    '';
```

Add to `devShells.default.packages`: `pkgs.nodejs`, `pkgs.oxfmt`, `pkgs.oxlint`, `pkgs.tsgolint`, `pkgs.typescript`.

## Rule notes and traps

- **`typescript/consistent-return` is off** in `oxlintrc.json`: it flags exhaustive `switch` statements without a `default` branch, which `noImplicitReturns: true` and `typescript/switch-exhaustiveness-check` already enforce.
- **`oxc/no-map-spread` is off** in `oxlintrc.json`: it advises mutating objects in place, which conflicts with `code-style`'s immutable data rules.
- **Root `tsconfig.json` vs `tsgolint`:** `tsgolint` resolves root `tsconfig.json` first; excluding test files from root `tsconfig.json` causes it to fall back to non-strict defaults on tests. Include tests in `tsconfig.json` and isolate production with `tsconfig.app.json`.
- **Hugo + `tsgolint`:** Hugo writes an `assets/jsconfig.json` containing `"*": ["*"]`, which `tsgolint` rejects. Set `[build] noJSConfigInAssets = true` in `config.toml` when the repo has its own `tsconfig.json`.
- **Untyped `.js` files:** the `**/*.js` override turns off type-annotation-dependent rules that infer narrow literal types for untyped JS parameters, while keeping AST correctness, suspicious, and formatting checks active.
