#!/usr/bin/env bash
# Evaluate dot_config/user-packages across the target machine matrix without
# building derivations. Catches missing/renamed nixpkgs attributes, unfree or
# broken packages, and platform mismatches across personal and work profiles.
set -euo pipefail

repo_root="${1:-$(pwd)}"
pkg_dir="${repo_root}/dot_config/user-packages"

if [ ! -f "${pkg_dir}/flake.nix" ] || [ ! -f "${pkg_dir}/flake.lock" ]; then
  echo "missing flake.nix or flake.lock under ${pkg_dir}" >&2
  exit 1
fi

# Resolve symlinks (e.g. macOS /tmp -> /private/tmp) because Nix `path:` flake
# references reject symlinked path components.
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${tmp}"' EXIT

non_work_dir="${tmp}/non-work"
work_dir="${tmp}/work"
mkdir -p "${non_work_dir}" "${work_dir}"

cp "${pkg_dir}/flake.nix" "${pkg_dir}/flake.lock" "${non_work_dir}/"
cp "${pkg_dir}/flake.nix" "${pkg_dir}/flake.lock" "${pkg_dir}/work.nix" "${work_dir}/"

# Target matrix: linux non-work, darwin non-work, darwin work.
cases=(
  "x86_64-linux:non-work:${non_work_dir}"
  "aarch64-linux:non-work:${non_work_dir}"
  "aarch64-darwin:non-work:${non_work_dir}"
  "aarch64-darwin:work:${work_dir}"
)

failures=0
err_file="${tmp}/eval.err"
for entry in "${cases[@]}"; do
  IFS=":" read -r system variant dir <<<"${entry}"
  label="${system} (${variant})"
  if drv="$(nix --extra-experimental-features "nix-command flakes" \
    eval --no-write-lock-file --raw "path:${dir}#packages.${system}.user-cli-tools.drvPath" 2>"${err_file}")"; then
    printf 'OK:   %s -> %s\n' "${label}" "${drv}"
  else
    failures=$((failures + 1))
    printf 'FAIL: %s\n' "${label}" >&2
    cat "${err_file}" >&2
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
      printf '::error file=dot_config/user-packages/flake.nix,title=user-packages eval (%s)::Failed to evaluate user-cli-tools for %s\n' \
        "${label}" "${label}"
    fi
  fi
done

if [ "${failures}" -gt 0 ]; then
  printf '\nFAILED: user-packages eval (%d failure(s))\n' "${failures}" >&2
  printf 'Reproduce locally: nix run .#check-user-packages\n' >&2
  exit 1
fi

echo "OK: user-packages eval (all 4 matrix targets)"
