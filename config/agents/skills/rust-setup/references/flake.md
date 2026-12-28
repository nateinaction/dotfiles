# Rust in the flake

Changes to the `nix-flake` skill's template.

Inputs:

```nix
rust-overlay = {
  url = "github:oxalica/rust-overlay";
  inputs.nixpkgs.follows = "nixpkgs";
};
crane.url = "github:ipetkov/crane";
```

Add both to the `outputs` arguments, and give `forAll` the overlay:

```nix
forAll =
  f:
  nixpkgs.lib.genAttrs systems (
    system:
    f (
      import nixpkgs {
        inherit system;
        overlays = [ rust-overlay.overlays.default ];
      }
    )
  );
```

In the outer `let`, one toolchain for shell, hooks, and builds, pinned through
`rust-overlay` in `flake.lock` so the compiler moves with `flake.lock` instead
of drifting from a separate `rust-toolchain.toml`:

```nix
rustToolchain =
  pkgs:
  pkgs.rust-bin.stable.latest.minimal.override {
    extensions = [
      "clippy"
      "rustfmt"
      "rust-src"
    ];
    # Add cross targets here when building for another arch.
    # targets = [ "thumbv8m.main-none-eabihf" ];
  };

rust =
  pkgs:
  let
    craneLib = (crane.mkLib pkgs).overrideToolchain (rustToolchain pkgs);
    common = {
      src = pkgs.lib.fileset.toSource {
        root = ./.;
        # Add other files the build or tests read.
        fileset = pkgs.lib.fileset.unions [
          ./Cargo.toml
          ./Cargo.lock
          ./clippy.toml
          (craneLib.fileset.commonCargoSources ./crates)
        ];
      };
      pname = "CHANGE-ME";
      version = "0.1.0";
      strictDeps = true;
    };
    # Dependencies build once per lockfile and every check reuses them.
    cargoArtifacts = craneLib.buildDepsOnly common;
  in
  {
    clippy = craneLib.cargoClippy (
      common
      // {
        inherit cargoArtifacts;
        cargoClippyExtraArgs = "--workspace --all-targets -- -D warnings";
      }
    );
    test = craneLib.cargoNextest (common // { inherit cargoArtifacts; });
    # nextest doesn't run doc tests.
    doctest = craneLib.cargoDocTest (common // { inherit cargoArtifacts; });
    doc = craneLib.cargoDoc (
      common
      // {
        inherit cargoArtifacts;
        env.RUSTDOCFLAGS = "-D warnings";
      }
    );
  };
```

In `hooksFor`, under `shared`:

```nix
rustfmt = {
  enable = true;
  packageOverrides = {
    cargo = rustToolchain pkgs;
    rustfmt = rustToolchain pkgs;
  };
};
```

Checks become `rust pkgs // { pre-commit = ...; }`. Add to the dev shell
packages: `(rustToolchain pkgs)`, `pkgs.cargo-deny`, `pkgs.cargo-nextest`,
`pkgs.cargo-machete`. A shipped binary is `craneLib.buildPackage` with the same
`common` and `cargoArtifacts`, under `packages`.

In CI, `nix flake check` covers clippy, tests, and docs. Add a `deny` job
(`nix develop -c cargo deny check licenses bans sources`) to `release`'s
`needs`, and run `cargo deny check advisories` nightly, since a new advisory is
not the PR's fault.
