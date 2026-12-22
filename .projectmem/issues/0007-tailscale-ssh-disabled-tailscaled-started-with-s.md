# #0007 Tailscale SSH disabled: tailscaled started with --state in ~/.tailscale but no --statedir ("no var root for ssh keys")

- 2026-12-22T07:40:57Z `issue`: Tailscale SSH disabled: tailscaled started with --state in ~/.tailscale but no --statedir ("no var root for ssh keys") [dotfiles/.customize_environment]
- 2026-12-22T07:47:12Z `attempt`: Manual tailscaled restart with --statedir on second Cloud Shell: 'sudo nohup ... >/var/log/tailscaled.log' failed, Permission denied; redirect runs as the user, not root. Daemon never started, so --statedir remains untested. [dotfiles/.customize_environment:65] (failed)
- 2026-12-22T08:02:22Z `attempt`: Added --statedir to the boot script, README recovery steps and an install test check. All 5 test suites pass; peer's Tailscale SSH now answers with a login check, end-to-end login still awaits user approval. [dotfiles/.customize_environment:65] (partial)
- 2026-12-22T08:03:16Z `fix`: tailscaled started with --statedir; Tailscale SSH login to the second instance succeeded end to end. Boot script, README and install test updated in 51334f1.
