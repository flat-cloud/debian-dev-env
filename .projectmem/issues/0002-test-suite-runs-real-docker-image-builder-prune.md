# #0002 Test suite runs real docker image/builder prune --all before the docker stub is installed

- 2026-12-22T05:38:19Z `issue`: Test suite runs real docker image/builder prune --all before the docker stub is installed [tests/nodetmp_test.sh:199]
- 2026-12-22T05:55:34Z `fix`: Docker stub is installed before any nodetmp call; zero calls leaked to an outer docker recorder [tests/nodetmp_test.sh]
