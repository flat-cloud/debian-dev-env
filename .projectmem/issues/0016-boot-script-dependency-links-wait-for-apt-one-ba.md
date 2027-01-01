# #0016 Boot script: dependency links wait for apt, one bad package blocks all, amd64/noble/php8.3 hardcoded, postgres password statement never works

- 2027-01-01T10:57:15Z `issue`: Boot script: dependency links wait for apt, one bad package blocks all, amd64/noble/php8.3 hardcoded, postgres password statement never works [dotfiles/.customize_environment]
- 2027-01-01T11:09:05Z `fix`: Boot script repairs links before apt, installs packages one by one if the batch fails, detects architecture, distribution and PHP version, and sets the postgres password on new servers only
