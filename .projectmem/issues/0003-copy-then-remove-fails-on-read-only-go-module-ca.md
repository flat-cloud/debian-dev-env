# #0003 copy_then_remove fails on read-only Go module cache; every later enforce and install.sh run aborts

- 2026-12-22T05:38:19Z `issue`: copy_then_remove fails on read-only Go module cache; every later enforce and install.sh run aborts [bin/nodetmp:190]
- 2026-12-22T05:55:35Z `fix`: remove_tree restores write permission and retries when rm fails; covered in tests/nodetmp_test.sh [bin/nodetmp]
