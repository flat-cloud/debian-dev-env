# #0019 scan and install.sh --check report empty folders without a project manifest as broken; fix cannot clear them

- 2027-01-01T12:06:33Z `issue`: scan and install.sh --check report empty folders without a project manifest as broken; fix cannot clear them [bin/nodetmp]
- 2027-01-01T12:08:59Z `fix`: scan reports an empty folder as broken only next to a project manifest. Covered by tests/nodetmp_mount_test.sh; scan of the real home now reports none [bin/nodetmp]
