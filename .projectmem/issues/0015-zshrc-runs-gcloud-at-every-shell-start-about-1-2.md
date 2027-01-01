# #0015 .zshrc runs gcloud at every shell start (about 1.2 s) and overwrites GOOGLE_CLOUD_PROJECT with an empty value when no project is set

- 2027-01-01T10:57:15Z `issue`: .zshrc runs gcloud at every shell start (about 1.2 s) and overwrites GOOGLE_CLOUD_PROJECT with an empty value when no project is set [dotfiles/.zshrc:28]
- 2027-01-01T11:09:04Z `fix`: .zshrc reads the project from gcloud's active configuration file: 1.19 s to 0.19 s, and an existing value is kept when gcloud has no project
