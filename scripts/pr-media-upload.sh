#!/usr/bin/env bash
# Upload PR proof media to the `pr-media` branch and print ready-to-paste markdown.
# Usage: pr-media-upload.sh <slug> <file>...   (run inside the target repo)
# Uses a temporary worktree, so your feature branch and working tree are untouched.
set -euo pipefail
[ $# -ge 2 ] || { echo "usage: $0 <slug> <file>..." >&2; exit 2; }
slug=$1; shift
for f in "$@"; do [ -f "$f" ] || { echo "missing file: $f" >&2; exit 1; }; done
sz=$(du -k "$@" | awk '$1>10240{print $2}'); [ -z "$sz" ] || echo "warning: >10MB, may not render: $sz" >&2

root=$(git rev-parse --show-toplevel)
slug_re='^[A-Za-z0-9._-]+$'; [[ $slug =~ $slug_re ]] || { echo "bad slug" >&2; exit 2; }
repo=$(git -C "$root" remote get-url origin | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')
wt=$(mktemp -d); trap 'git -C "$root" worktree remove --force "$wt" >/dev/null 2>&1 || true' EXIT

git -C "$root" fetch origin pr-media >/dev/null 2>&1 || true
if git -C "$root" rev-parse --verify -q origin/pr-media >/dev/null; then
  git -C "$root" worktree add -q --detach "$wt" origin/pr-media
else
  git -C "$root" worktree add -q --detach "$wt" HEAD
  git -C "$wt" checkout -q --orphan pr-media
  git -C "$wt" rm -rfq . >/dev/null 2>&1 || true
fi
mkdir -p "$wt/$slug"
for f in "$@"; do cp "$f" "$wt/$slug/$(basename "$f")"; done
git -C "$wt" add "$slug"
git -C "$wt" commit -qm "pr-media: $slug"
git -C "$wt" push -q origin HEAD:refs/heads/pr-media

for f in "$@"; do
  b=$(basename "$f"); url="https://github.com/$repo/blob/pr-media/$slug/$b?raw=true"
  echo "<img src=\"$url\" width=\"420\">  <!-- $b -->"
done
