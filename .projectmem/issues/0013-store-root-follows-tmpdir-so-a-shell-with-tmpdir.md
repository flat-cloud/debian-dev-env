# #0013 Store root follows TMPDIR, so a shell with TMPDIR set treats the links made at boot as unmanaged

- 2027-01-01T10:57:15Z `issue`: Store root follows TMPDIR, so a shell with TMPDIR set treats the links made at boot as unmanaged [bin/nodetmp STORE_ROOT]
- 2027-01-01T11:09:04Z `fix`: Store root is always /tmp/dev_tmp_store/UID unless NODETMP_STORE_DIR is set; links under TMPDIR still count as managed
