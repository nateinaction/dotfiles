# Go project setup

Copy [../assets/dot_golangci.yaml](../assets/dot_golangci.yaml) to
`.golangci.yaml` and set the `gci` prefix to the module path. Lint reports zero
issues; a disabled linter gets a comment saying why. Copy
[../assets/_typos.toml](../assets/_typos.toml) to the root too.

## Flake

Changes to the `nix-flake` skill's template. Add to the dev shell packages:
`pkgs.go`, `pkgs.golangci-lint`.

These hooks need the module cache, which the check sandbox lacks, so they go in
`gitOnly`:

```nix
gofmt.enable = true;
govet = {
  enable = true;
  entry = "${pkgs.go}/bin/go vet ./...";
  pass_filenames = false;
  extraPackages = [ pkgs.go ];
};
golangci-lint = {
  enable = true;
  entry = "${pkgs.golangci-lint}/bin/golangci-lint run";
  pass_filenames = false;
  extraPackages = [ pkgs.go ];
};
```

So CI runs them in the dev shell, as a job `release` also needs:

```sh
nix develop -c golangci-lint run
nix develop -c go run github.com/onsi/ginkgo/v2/ginkgo -r --procs=8 --race --randomize-all --cover
```
