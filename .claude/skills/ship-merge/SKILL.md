---
name: ship-merge
description: Commit the change, push its branch, open a pull request, merge it once CI passes, and pull main into the main checkout. Use only when the user types /ship-merge.
disable-model-invocation: true
argument-hint: [commit message]
---

Ship the current change all the way to `main`. Running this command is the user's request to
commit, push, open a pull request and merge it.

1. If the branch is `main`, make a `claude/<short-name>` branch from `origin/main` first.
2. Run `script/test.sh check`. If it prints RED, stop and report each failure; commit nothing.
3. Commit the change, with the message the user gave or one that says what changed and why.
4. Push the branch and open a pull request against `main` with `gh pr create`.
5. Wait for its CI checks. If one fails, stop and report the failing check with its link. Never
   merge over a red or pending check.
6. Merge with `gh pr merge <n> --merge`, the repo's style (a merge commit).
7. Pull `main` into the main checkout, as `## Release` in `CLAUDE.md` says.
8. Report the pull request's link, the merge commit, and the main checkout's commit.
