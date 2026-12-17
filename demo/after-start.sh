#!/bin/bash
# Runs once IRIS is up. With DEMO_MODE=1 (set on the public Developer Cloud demo) the
# default SYS passwords are replaced with random ones nobody knows, so the public demo
# has no admin login at all. Local docker compose keeps SuperUser / SYS.
if [ "${DEMO_MODE:-0}" = "1" ]; then
iris session IRIS -U %SYS <<'OS' >/tmp/demo/lockdown.log 2>&1
for u="SuperUser","_SYSTEM","Admin","irisowner","IAM" if ##class(Security.Users).Exists(u) { kill p set p("Password")=$system.Encryption.Base64Encode($system.Encryption.GenCryptRand(24)),p("ChangePassword")=0 set sc=##class(Security.Users).Modify(u,.p) write u," ",$select(sc=1:"locked",1:"failed"),! }
halt
OS
fi
exit 0
