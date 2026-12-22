# #0004 One unmanaged dependency symlink aborts the whole nodetmp enforce pass and install.sh

- 2026-12-22T05:38:19Z `issue`: One unmanaged dependency symlink aborts the whole nodetmp enforce pass and install.sh [bin/nodetmp:329]
- 2026-12-22T05:55:36Z `fix`: enforce isolates each target, project and cache, finishes the pass, then returns nonzero; install.sh warns and continues [bin/nodetmp]
