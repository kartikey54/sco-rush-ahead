#!/bin/bash
# Container entrypoint: IRIS as usual, plus the public-demo hardening once IRIS is up.
mkdir -p /tmp/demo
exec /iris-main "$@" -a /home/irisowner/rushahead/demo/after-start.sh
