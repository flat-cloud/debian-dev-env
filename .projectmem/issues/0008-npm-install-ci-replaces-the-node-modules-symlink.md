# #0008 npm install/ci replaces the node_modules symlink with a real directory, so npmi and fix write packages to persistent home

- 2027-01-01T10:57:15Z `issue`: npm install/ci replaces the node_modules symlink with a real directory, so npmi and fix write packages to persistent home [bin/nodetmp do_install]
- 2027-01-01T11:09:04Z `fix`: install and fix run npm in a private mount namespace where node_modules is the store; without namespaces the result is moved afterwards. Tested with real npm 12 and in tests/nodetmp_test.sh
