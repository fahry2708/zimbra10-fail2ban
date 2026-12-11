#!/usr/bin/env bash
# Run each filter against its sample log and check the number of matched lines.
set -euo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)"
fail=0

check() { # <name> <sample log> <filter: file path or built-in name> <expected matches>
  local got
  got=$(fail2ban-regex "$DIR/tests/$2" "$3" | awk '/^Lines:/{print $(NF-3)}')
  if [[ "$got" == "$4" ]]; then echo "PASS $1: $got matched"
  else echo "FAIL $1: expected $4, got $got"; fail=1; fi
}

check zimbra-smtp zimbra-smtp.log "$DIR/filter.d/zimbra-smtp.conf" 3
check zimbra-web  zimbra-web.log  "$DIR/filter.d/zimbra-web.conf"  2
check sshd        sshd.log        'sshd[mode=aggressive]'           5
exit $fail
