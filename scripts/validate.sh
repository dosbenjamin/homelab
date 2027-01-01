#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

nix_cmd=(nix --extra-experimental-features "nix-command flakes")

# Nix flakes in a Git repository only see tracked files. During the initial
# bootstrap, use an explicit path source so the working tree can be validated
# before it is committed. Once flake.nix is tracked, use normal Git semantics
# so untracked files are never copied into the Nix store.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1 &&
  git ls-files --error-unmatch flake.nix >/dev/null 2>&1; then
  flake_ref="."
else
  flake_ref="path:${repo_root}"
fi

echo "==> Flake checks (${flake_ref})"
"${nix_cmd[@]}" flake check "$flake_ref"

echo "==> Python checks"
python3 -m py_compile hosts/homelab-pi/media-bot.py hosts/homelab-pi/telegram-send.py hosts/homelab-pi/health-check.py
python3 -m unittest discover -s tests -p 'test_*.py'

echo "==> Whitespace check"
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git diff --check
  git diff --cached --check
fi

echo "Validation passed."
