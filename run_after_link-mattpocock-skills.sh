#!/bin/sh
# Expose the skills listed in the mattpocock plugin manifest to every agent
# that reads ~/.agents/skills (opencode). Idempotent: ln -sfn.
set -eu

repo="$HOME/.agents/vendor/mattpocock-skills"
dest="$HOME/.agents/skills"
manifest="$repo/.claude-plugin/plugin.json"

[ -f "$manifest" ] || { echo "missing $manifest" >&2; exit 1; }
mkdir -p "$dest"

resolved_repo="$(cd "$repo" && pwd -P)"

jaq -r '.skills[]' "$manifest" | while IFS= read -r rel; do
  candidate="$resolved_repo/${rel#./}"
  [ -d "$candidate" ] || { echo "missing skill dir $candidate" >&2; exit 1; }
  resolved_src="$(cd "$candidate" && pwd -P)"
  case "$resolved_src" in
    "$resolved_repo"/*) ;;
    *) echo "refusing skill path outside repo: $rel" >&2; exit 1 ;;
  esac
  [ -f "$resolved_src/SKILL.md" ] || { echo "missing $resolved_src/SKILL.md" >&2; exit 1; }
  name="$(basename "$resolved_src")"
  case "$name" in
    ""|"."|".."|*/*) echo "invalid skill name: $name" >&2; exit 1 ;;
  esac
  ln -sfn "$resolved_src" "$dest/$name"
done
