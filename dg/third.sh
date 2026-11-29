#!/bin/bash
# third.sh -- the third member of Data Guard: db3 (192.168.178.223, on the i9), the standby of disaster recovery
# (docs/ODIGIES_DG.md §15). As root:
#
#   sudo bash ~/third.sh              on db1 and on db2, before standby.sh on db3: the name db3 in /etc/hosts, BANK_DB3
#                                     in tnsnames.ora (and db3 the third address of BANKPDB)
#   sudo bash ~/third.sh --broker     on db1 (the primary), after standby.sh on db3: BANK_DB3 in the configuration of
#                                     the broker, ASYNC (another computer: a commit does not wait for it), enabled;
#                                     the redo goes to db3 by itself and is applied there
#
# db2 stays the target of Fast-Start Failover (SYNC, the same laptop); db3 is there if the laptop is lost: a manual
# failover to BANK_DB3 (§15). dgmgrl as sysdba of this host: no password. Again: harmless.
set -euo pipefail
ORACLE_HOME=/u01/app/oracle/product/26ai/dbhome_1
NET=$ORACLE_HOME/network/admin
die() { echo "== $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "as root: sudo bash $0 $*"
H=$(hostname -s)
case $H in db1|db2) ;; *) die "this is $(hostname): third.sh is for db1 and db2 (db3: db_host.sh, standby.sh)" ;; esac
dgm() { runuser -l oracle -c "dgmgrl -silent /"; }

if [ "${1:-}" = --broker ]; then
  ROLE=$(printf 'set heading off feedback off pages 0\nselect database_role from v$database;\n' \
    | runuser -l oracle -c "sqlplus -s / as sysdba" | tr -d '[:space:]')
  [ "$ROLE" = PRIMARY ] || die "$H is $ROLE: --broker on the primary"
  runuser -l oracle -c "tnsping BANK_DB3" >/dev/null 2>&1 || die "BANK_DB3 does not answer: first sudo bash ~/third.sh here, and standby.sh on db3"
  if echo "show configuration;" | dgm | grep -qi "bank_db3"; then
    echo "== BANK_DB3 is in the configuration already"
  else
    echo "== BANK_DB3 in the broker (ASYNC)"
    dgm <<'DGM'
add database BANK_DB3 as connect identifier is BANK_DB3;
edit database BANK_DB3 set property LogXptMode = 'ASYNC';
enable database BANK_DB3;
DGM
  fi
  sleep 20
  printf 'show configuration;\nshow database BANK_DB3;\n' | dgm
  echo "== db3 receives the redo of db1. A minute later: show configuration -> SUCCESS (a WARNING first: it catches up)"
  exit 0
fi

echo "== $H: db3 in /etc/hosts"
sed -i '/ db3\.home\.lan db3 # bank-hosts$/d' /etc/hosts
echo "192.168.178.223 db3.home.lan db3 # bank-hosts" >> /etc/hosts

echo "== $H: BANK_DB3 in tnsnames.ora"
TNS=$NET/tnsnames.ora
[ -f "$TNS" ] || die "no $TNS (primary.sh / standby.sh first)"
cp -p "$TNS" "$TNS.before-db3"
if ! grep -q '^BANK_DB3 ' "$TNS"; then
  cat >> "$TNS" <<'T'
BANK_DB3 = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = db3.home.lan)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANK_DB3)(UR = A)))
T
fi
# BANKPDB: db3 the third address, after db2
if ! grep -q 'HOST = db3.home.lan)(PORT = 1521)))' "$TNS"; then
  sed -i 's#^    (ADDRESS = (PROTOCOL = TCP)(HOST = db2.home.lan)(PORT = 1521)))$#    (ADDRESS = (PROTOCOL = TCP)(HOST = db2.home.lan)(PORT = 1521))\n    (ADDRESS = (PROTOCOL = TCP)(HOST = db3.home.lan)(PORT = 1521)))#' "$TNS"
fi
chown oracle:oinstall "$TNS"
grep -c db3 "$TNS" | xargs -I{} echo "   ({} lines with db3; the file before: $TNS.before-db3)"
if getent hosts db3 >/dev/null && timeout 3 bash -c 'echo > /dev/tcp/192.168.178.223/1521' 2>/dev/null; then
  echo "== db3 answers on 1521"
else
  echo "== db3 does not answer on 1521 yet (it will, after db_host.sh and standby.sh there)"
fi
[ "$H" = db1 ] && echo "== next: the password file to db3, standby.sh on db3, then here: sudo bash ~/third.sh --broker"
exit 0
