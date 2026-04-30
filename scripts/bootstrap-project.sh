#!/usr/bin/env bash
#
# Bootstrap another project with this agentic dev workflow.
#
# Copies CLAUDE.md and docs/templates/ from this toolkit into <target-dir>.
#
# Usage:   scripts/bootstrap-project.sh <target-dir>
# Example: scripts/bootstrap-project.sh ~/projects/my-other-repo
#
# Does NOT:
#   - copy agents/*.md  (already deployed globally via sync-agents.sh; ~/.claude/agents/ covers all projects)
#   - copy this repo's .gitignore  (its policy is toolkit-specific; adopting projects usually want to track docs/tasks/)
#   - create docs/SESSION_LOG.md or docs/decisions_log.md  (subagents create them when needed)
#   - overwrite existing files  (reports a hint to diff manually)

set -euo pipefail

usage() {
  cat >&2 <<EOF
usage: $(basename "$0") <target-dir>

Copies CLAUDE.md and docs/templates/ from this toolkit into <target-dir>.
Existing files are never overwritten — diff hints are printed instead.
EOF
  exit 1
}

if [ "$#" -ne 1 ]; then
  usage
fi

TARGET="$1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

if [ ! -d "$TARGET" ]; then
  echo "error: target directory does not exist: $TARGET" >&2
  exit 1
fi

TARGET_ABS="$(cd "$TARGET" && pwd)"

if [ "$TARGET_ABS" = "$REPO_ROOT" ]; then
  echo "error: target is the toolkit repo itself; nothing to do" >&2
  exit 1
fi

copy_or_diff() {
  local src="$1"
  local dest="$2"
  local label="$3"

  if [ -e "$dest" ]; then
    if cmp -s "$src" "$dest"; then
      echo "  =  $label (identical, skipped)"
    else
      echo "  !  $label exists with different content — skipped"
      echo "     to compare: diff '$dest' '$src'"
    fi
  else
    cp "$src" "$dest"
    echo "  +  $label"
  fi
}

echo "Bootstrapping agentic dev workflow"
echo "  source: $REPO_ROOT"
echo "  target: $TARGET_ABS"
echo

# 1. CLAUDE.md
echo "[1/2] CLAUDE.md"
copy_or_diff "$REPO_ROOT/CLAUDE.md" "$TARGET_ABS/CLAUDE.md" "CLAUDE.md"
echo

# 2. docs/templates/
echo "[2/2] docs/templates/"
mkdir -p "$TARGET_ABS/docs/templates"
shopt -s nullglob
template_files=("$REPO_ROOT/docs/templates"/*.md)
shopt -u nullglob

if [ "${#template_files[@]}" -eq 0 ]; then
  echo "  (no template files found in $REPO_ROOT/docs/templates)" >&2
else
  for src in "${template_files[@]}"; do
    name="$(basename "$src")"
    copy_or_diff "$src" "$TARGET_ABS/docs/templates/$name" "docs/templates/$name"
  done
fi
echo

cat <<EOF
Done.

------------------------------------------------------------
Next steps in the target project ($TARGET_ABS):

  1. Review CLAUDE.md and add project-specific rules
     (TDD conventions, coding standards, review diff scope, etc.)

  2. Decide .gitignore policy for runtime artifacts:
       docs/tasks/            -> typically TRACK (ADR-style traceability)
       docs/SESSION_LOG.md    -> typically TRACK (or ignore if too noisy)
       docs/decisions_log.md  -> typically TRACK (or ignore if too noisy)
     The toolkit repo's .gitignore is intentionally NOT copied.

  3. Make sure ~/.claude/agents/ is up to date:
       cd "$REPO_ROOT" && ./scripts/sync-agents.sh

  4. Start your first task:
       mkdir -p "$TARGET_ABS/docs/tasks/<task_name>"
------------------------------------------------------------
EOF
