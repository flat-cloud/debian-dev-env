# #0005 install.sh overwrites ~/.customize_environment and ~/.zshrc without backup; local additions are lost

- 2026-12-22T05:38:19Z `issue`: install.sh overwrites ~/.customize_environment and ~/.zshrc without backup; local additions are lost [install.sh:63]
- 2026-12-22T05:55:37Z `fix`: deploy_file backs up differing files; live Tailscale, PHP SQLite and claude1/claude2 blocks added to repo; tests/install_deploy_test.sh passes [install.sh]
