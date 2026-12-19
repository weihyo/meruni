<!--
PR title follows the commit rules in .agents/skills/contribution-flow/SKILL.md:
imperative observable outcome, no Conventional Commits type: prefix, ~70 chars max.
Example: Preserve subgraph labels when compressing narrow flowchart tracks
-->

## Summary

<!-- Explain why this change is needed and its observable outcome. -->

## Linked Issue

<!-- Replace with Closes #<number>, or remove if no Issue applies. -->

Closes #

## Verification

<!-- Commands run, tested hosts/platforms (e.g. Lua 5.4, Neovim, OS), and key scenarios verified. -->

- [ ] Required local gate passes (`zig build fmt-check`, `zig build test`, `./verify.sh --release=safe`, `hk check --all`, or `hk check --all` for doc-only changes)
- [ ] Layout, gallery, TypeScript declaration, or Zig package checks run when affected (`make measure`, `python3 scripts/build-gallery.py`, `make typecheck`, `./scripts/check-zig-package.sh`)
- [ ] Tests cover the change without modifying baseline `fixtures/` snapshots unless approved

## Checklist

- [ ] PR title describes the observable outcome and follows repository commit rules
- [ ] Branch is rebased onto the latest commit of the PR target branch and intermediate commits are squashed into clean, atomic commit(s) before merge
- [ ] `CHANGELOG.md` updated under `## Unreleased` for user-visible changes (or N/A)
- [ ] No unrelated changes mixed in
