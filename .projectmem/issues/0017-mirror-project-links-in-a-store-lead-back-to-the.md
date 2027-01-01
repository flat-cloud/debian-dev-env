# #0017 mirror_project links in a store lead back to the project: linking dist fails, and a mount could use the home disk as storage

- 2027-01-01T11:59:28Z `issue`: mirror_project links in a store lead back to the project: linking dist fails, and a mount could use the home disk as storage [bin/nodetmp]
- 2027-01-01T12:00:19Z `fix`: mirror_project skips directories that are already offloaded, and link_directory removes a mirrored link at the destination first. Covered by tests/nodetmp_test.sh and the symlink-to-mount case in tests/nodetmp_mount_test.sh [bin/nodetmp]
