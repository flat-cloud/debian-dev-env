# #0009 npm workspaces break after offloading: ../packages/x links in node_modules resolve inside the /tmp store

- 2027-01-01T10:57:15Z `issue`: npm workspaces break after offloading: ../packages/x links in node_modules resolve inside the /tmp store [bin/nodetmp link_target]
- 2027-01-01T11:09:04Z `fix`: mirror_project links the visible project entries into the store, so ../packages/x (npm) and ../app (Composer) resolve. Tested with real npm and Composer
