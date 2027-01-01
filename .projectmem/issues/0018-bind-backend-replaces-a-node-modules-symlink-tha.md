# #0018 Bind backend replaces a node_modules symlink that is committed to Git; Git then reports it as deleted (seen in quizer)

- 2027-01-01T12:06:33Z `issue`: Bind backend replaces a node_modules symlink that is committed to Git; Git then reports it as deleted (seen in quizer) [bin/nodetmp]
- 2027-01-01T12:08:58Z `fix`: link_target keeps a symlink that Git tracks as a symlink, also with the bind backend. New case in tests/nodetmp_mount_test.sh fails on the old code; quizer restored and its git status is clean [bin/nodetmp]
