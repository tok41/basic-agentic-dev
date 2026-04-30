#!/usr/bin/env bash
#
# Sync subagent definitions from this repository to ~/.claude/agents/.
#
# Source of truth: <repo>/agents/*.md
# Destination:     ~/.claude/agents/*.md  (user-level Claude Code subagents)
#
# Run after editing any file under <repo>/agents/.
# Safe to run from any working directory; resolves paths relative to this script.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_DIR="$REPO_ROOT/agents"
DEST_DIR="${CLAUDE_AGENTS_DIR:-$HOME/.claude/agents}"

if [ ! -d "$SRC_DIR" ]; then
  echo "error: source directory not found: $SRC_DIR" >&2
  exit 1
fi

shopt -s nullglob
src_files=("$SRC_DIR"/*.md)
shopt -u nullglob

if [ "${#src_files[@]}" -eq 0 ]; then
  echo "error: no *.md files in $SRC_DIR" >&2
  exit 1
fi

mkdir -p "$DEST_DIR"

echo "Syncing ${#src_files[@]} subagent file(s):"
echo "  source:      $SRC_DIR"
echo "  destination: $DEST_DIR"
echo

for src in "${src_files[@]}"; do
  name="$(basename "$src")"
  dest="$DEST_DIR/$name"
  if [ -f "$dest" ] && cmp -s "$src" "$dest"; then
    echo "  =  $name (unchanged)"
  else
    cp "$src" "$dest"
    echo "  ->  $name"
  fi
done

echo
echo "Done."
