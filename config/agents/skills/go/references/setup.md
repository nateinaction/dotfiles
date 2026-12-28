# Go project setup

Copy [../assets/golangci.yaml](../assets/golangci.yaml) to `.golangci.yaml` and
set the `gci` prefix to the module path. Lint reports zero issues; a disabled
linter gets a comment saying why. Copy
[../assets/_typos.toml](../assets/_typos.toml) to the root too.

## Flake

Changes to the `nix-flake` skill's template. Add to the dev shell packages:
`pkgs.go`, `pkgs.golangci-lint`.

In `shared` (`gofmt` needs no module cache, and `golangci-lint run` in v2 does
not run `formatters:`):

```nix
gofmt.enable = true;
```

These hooks need the module cache, which the check sandbox lacks, so they go in
`gitOnly` (`golangci.yaml` already enables `govet`):

```nix
golangci-lint = {
  enable = true;
  entry = "${pkgs.golangci-lint}/bin/golangci-lint run";
  pass_filenames = false;
  extraPackages = [ pkgs.go ];
};
ginkgo = {
  enable = true;
  entry = "${pkgs.go}/bin/go run github.com/onsi/ginkgo/v2/ginkgo -r --procs=8 --race --randomize-all";
  pass_filenames = false;
  extraPackages = [ pkgs.go ];
};
```

So CI runs them in the dev shell, as a job `release` also needs (dropping
generated files before enforcing the 60% coverage floor):

```sh
nix develop -c golangci-lint run
nix develop -c go run github.com/onsi/ginkgo/v2/ginkgo -r --procs=8 --race --randomize-all --cover --coverprofile=coverprofile.out
grep -vE '_mock\.go:|\.pb\.go:|_gen\.go:' coverprofile.out > cover.filtered.out
total=$(nix develop -c go tool cover -func=cover.filtered.out | awk '/^total:/ { sub(/%/, "", $3); print $3 }')
awk -v total="$total" 'BEGIN { exit (total + 0 < 60) }'
```
