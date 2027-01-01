# #0001 nodetmp enforce/link moves Git-tracked vendor/ and target/ source to /tmp; lost on VM recycle

- 2026-12-22T05:38:19Z `issue`: nodetmp enforce/link moves Git-tracked vendor/ and target/ source to /tmp; lost on VM recycle [bin/nodetmp:132]
- 2026-12-22T05:55:33Z `fix`: vendor/target need a manifest, and directories with Git-tracked files are never moved; covered in tests/nodetmp_test.sh [bin/nodetmp]
