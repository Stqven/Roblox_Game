#!/usr/bin/env bash
# Runs every check a pull request must pass. Reports all failures, not just the first.
# Usage: scripts/check.sh [output.rbxl]
set -uo pipefail
cd "$(dirname "$0")/.."

out="${1:-game.rbxl}"
scripts/install-tools.sh || exit 1
mkdir -p "$(dirname "$out")"
export PATH="$PWD/.tools:$PATH"

failed=()
run() {
  local name="$1"
  shift
  echo "==> $name"
  "$@" || failed+=("$name")
}

types() {
  rojo sourcemap default.project.json --output sourcemap.json &&
    luau-lsp analyze --sourcemap=sourcemap.json --definitions=.tools/globalTypes.d.luau src
}

run "Build" rojo build --output "$out"
run "Format" stylua --check src
run "Lint" selene src
run "Types" types

if ((${#failed[@]})); then
  echo "FAILED: ${failed[*]}" >&2
  exit 1
fi
echo "All checks passed. Built $out"
