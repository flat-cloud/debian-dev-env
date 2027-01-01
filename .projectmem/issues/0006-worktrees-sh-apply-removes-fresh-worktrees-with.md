# #0006 worktrees.sh --apply removes fresh worktrees with no commits, including ignored files such as .env

- 2026-12-22T05:38:19Z `issue`: worktrees.sh --apply removes fresh worktrees with no commits, including ignored files such as .env [claude/skills/cloudshell/scripts/worktrees.sh:80]
- 2026-12-22T05:55:38Z `fix`: worktrees.sh keeps branches without own commits, lists ignored files, and parses detached worktrees correctly; tests/worktrees_test.sh passes [claude/skills/cloudshell/scripts/worktrees.sh]
