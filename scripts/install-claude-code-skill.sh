#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: scripts/install-claude-code-skill.sh [--symlink|--copy]

Installs the git-notes skill for Claude Code at:
  ${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}/git-notes

Options:
  --symlink  Create a symlink to this repo's skill/ directory. Default.
  --copy     Copy the skill directory instead of symlinking it.
USAGE
}

mode="${1:---symlink}"
if [[ $# -gt 1 || "$mode" == "-h" || "$mode" == "--help" ]]; then
  usage
  exit 0
fi

if [[ "$mode" != "--symlink" && "$mode" != "--copy" ]]; then
  usage >&2
  exit 2
fi

resolve_from() {
  local base_dir="$1"
  local path="$2"

  if [[ "$path" != /* ]]; then
    path="$base_dir/$path"
  fi

  local dir
  local name
  dir="$(dirname "$path")"
  name="$(basename "$path")"
  printf '%s/%s\n' "$(cd "$dir" && pwd -P)" "$name"
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/.." && pwd)"
skill_src="$(cd "$repo_root/skill" && pwd -P)"

if [[ ! -f "$skill_src/SKILL.md" ]]; then
  echo "Missing skill entrypoint: $skill_src/SKILL.md" >&2
  exit 1
fi

dest_root="${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}"
dest="$dest_root/git-notes"

mkdir -p "$dest_root"

if [[ -e "$dest" || -L "$dest" ]]; then
  if [[ -L "$dest" && "$(resolve_from "$(dirname "$dest")" "$(readlink "$dest")")" == "$skill_src" ]]; then
    echo "Already installed: $dest -> $skill_src"
    exit 0
  fi

  echo "Install target already exists: $dest" >&2
  echo "Remove it first, or set CLAUDE_SKILLS_DIR to another directory." >&2
  exit 1
fi

case "$mode" in
  --symlink)
    ln -s "$skill_src" "$dest"
    echo "Installed: $dest -> $skill_src"
    ;;
  --copy)
    cp -R "$skill_src" "$dest"
    echo "Installed copy: $dest"
    ;;
esac

echo "Invoke in Claude Code with: /git-notes"
