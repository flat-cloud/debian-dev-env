# #0014 install.sh hides failures: always prints "complete"; --force deletes Oh My Zsh custom/; a failed cloudflared download aborts or installs an error page

- 2027-01-01T10:57:15Z `issue`: install.sh hides failures: always prints "complete"; --force deletes Oh My Zsh custom/; a failed cloudflared download aborts or installs an error page [install.sh]
- 2027-01-01T11:09:04Z `fix`: install.sh lists every failure at the end, --force resets repos and keeps custom/, and cloudflared is downloaded to a temporary file first. Tested in Ubuntu 24.04 and Debian 13 containers
