# #0012 nodetmp fix runs npm in yarn/pnpm/bun projects and reports a failed virtualenv as restored

- 2027-01-01T10:57:15Z `issue`: nodetmp fix runs npm in yarn/pnpm/bun projects and reports a failed virtualenv as restored [bin/nodetmp restore_managed_link]
- 2027-01-01T11:09:04Z `fix`: fix picks npm, pnpm, yarn or bun by lockfile and counts a failed virtualenv as failed
