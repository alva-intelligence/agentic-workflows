#!/usr/bin/env bash
# Git pre-commit backstop for harnesses without hooks. Blocks commits on a protected base branch.
# Bypass is deliberate and visible: AW_GATE_SKIP=1 git commit ...
[ "${AW_GATE_SKIP:-}" = 1 ] && exit 0
b="$(git symbolic-ref --short HEAD 2>/dev/null)"
case "$b" in
  develop|development|main)
    echo "frndOS gate: direct commit to '$b' blocked. Work on <feature|fix|improvement>/vc-<slug>. (AW_GATE_SKIP=1 to override.)" >&2
    exit 1 ;;
esac
