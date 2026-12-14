#!/bin/bash
# dr_switch.sh -- the drill of the DR site at once, on forms1, as chris (docs/ODIGIES_ERGASTIRIO.md §12): the BANK to
# dbdr and the BANKRAC to racdr (switchover: nothing lost), the Forms and mm-api of forms1 restarted on the new primary,
# every application asked; and all back. Not a failover: for the lab lost, ODIGIES_DG §16.6 and ODIGIES_RAC §10.5.
#
#   sudo install -m 755 ~oracle/bank/dg/dr_switch.sh /usr/local/bin/dr_switch     (once; as lab_update)
#   dr_switch status          the two configurations, the Fast-Start Failover of the BANK (asks the passwords too)
#   dr_switch to-dr           BANK -> BANK_DBDR (Fast-Start Failover off first), BANKRAC -> BANKRAC_DR
#   dr_switch back            BANKRAC -> BANKRAC, BANK -> BANK_DB1, Fast-Start Failover on again
#   dr_switch to-dr --bank    only the BANK (--rac: only the BANKRAC)
#
# The passwords of SYS (of the BANK; of the BANKRAC, Enter: the same) asked once (read -s), given to dgmgrl on its
# standard input, never in a file or an argument. dgmgrl of the database home of forms1 (as the observer), with its own
# tnsnames.ora for the run (a folder of oracle only, removed at the end). Before each switchover its validate: not
# "Ready for Switchover: Yes" -> it stops there (and the Fast-Start Failover on again).
# The proof (dg/dr_proof.sh, installed as dr_proof): the data of the applications noted before the BANK goes, and
# asked again after to-dr and after back -- nothing lost, the files of the appointments whole. Not installed: said.
set -uo pipefail
die() { echo "== $*" >&2; exit 1; }
MODE=${1:-}
DO_BANK=1
DO_RAC=1
for a in "${@:2}"; do
  case $a in
    --bank) DO_RAC= ;;
    --rac) DO_BANK= ;;
    *) die "unknown: $a (--bank, --rac)" ;;
  esac
done
case $MODE in status|to-dr|back) ;; *) sed -n '2,17p' "$0"; exit 2 ;; esac
[ "$(hostname -s)" = forms1 ] || die "this is $(hostname): dr_switch runs on forms1"
[ "$(id -un)" != root ] || die "as chris, not as root (sudo is asked when needed)"
OH=$(sudo awk -F: '/^[A-Za-z0-9_]+:\// && $2 != "" {print $2; exit}' /etc/oratab)
sudo test -x "$OH/bin/dgmgrl" || die "no dgmgrl in $OH/bin (the home of the observer, ODIGIES_DG §9)"
DOMAIN_CFG=/u01/app/oracle/config/domains/forms_domain/config/fmwconfig

# its own tnsnames.ora: the members by their addresses (the RAC by the VIPs of its nodes: forms1 knows no SCAN)
TNSD=$(sudo -u oracle mktemp -d /tmp/dr_switch.XXXXXX)
trap 'sudo rm -rf "$TNSD"; unset PW_BANK PW_RAC' EXIT
sudo -u oracle tee "$TNSD/tnsnames.ora" > /dev/null <<'TNS'
BANK_DB1 = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = 192.168.178.221)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANK_DB1)(UR = A)))
BANK_DB2 = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = 192.168.178.222)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANK_DB2)(UR = A)))
BANK_DBDR = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = 192.168.182.221)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANK_DBDR)(UR = A)))
BANKRAC = (DESCRIPTION = (ADDRESS_LIST = (ADDRESS = (PROTOCOL = TCP)(HOST = 192.168.178.233)(PORT = 1521))
  (ADDRESS = (PROTOCOL = TCP)(HOST = 192.168.178.234)(PORT = 1521)))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANKRAC)(UR = A)))
BANKRAC_DR = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = 192.168.182.231)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANKRAC_DR)(UR = A)))
TNS

PW_BANK=
PW_RAC=
if [ -n "$DO_BANK" ]; then read -rsp "Ο κωδικός του SYS της BANK: " PW_BANK; echo; fi
if [ -n "$DO_RAC" ]; then
  read -rsp "Ο κωδικός του SYS της BANKRAC (Enter: ο ίδιος): " PW_RAC; echo
  [ -n "$PW_RAC" ] || PW_RAC=$PW_BANK
fi
[[ "$PW_BANK$PW_RAC" != *'"'* ]] || die "a password with \" in it: dgmgrl can not take it so"

# dgmgrl connected to $1 (an alias above) with the password $2; its commands on stdin after it; in English
dg() {
  local alias=$1 pw=$2
  { printf 'connect sys/"%s"@%s\n' "$pw" "$alias"; cat; } |
    sudo -u oracle env ORACLE_HOME="$OH" TNS_ADMIN="$TNSD" NLS_LANG=AMERICAN_AMERICA.AL32UTF8 "$OH/bin/dgmgrl" -silent 2>&1 |
    grep -v '^Connected'
}
# the primary of a configuration, asked through any of its members
primary() {
  local pw=$1 a out
  shift
  for a in "$@"; do
    out=$(echo 'show configuration;' | dg "$a" "$pw")
    if p=$(echo "$out" | awk '/- Primary database/ {print $1; exit}') && [ -n "$p" ]; then echo "${p^^}"; return 0; fi
  done
  return 1
}
# show configuration until SUCCESS, at most 10 minutes (after a switchover: WARNING a few minutes)
settle() {
  local alias=$1 pw=$2 i out
  for i in $(seq 1 30); do
    out=$(echo 'show configuration;' | dg "$alias" "$pw")
    if echo "$out" | grep -q '^SUCCESS'; then echo "$out" | sed 's/^/   /'; return 0; fi
    [ "$i" = 1 ] && echo "   (WARNING for a while: the old primary starts as a standby; every 20 s, up to 10 minutes)"
    sleep 20
  done
  echo "$out" | sed 's/^/   /'
  echo "== [!] not SUCCESS after 10 minutes: look above (dgmgrl show configuration)"
  return 1
}
# a switchover to $3, through $1 (the primary now), after its validate
switch() {
  local via=$1 pw=$2 to=$3 out
  echo "== validate database $to"
  out=$(echo "validate database $to;" | dg "$via" "$pw")
  echo "$out" | grep -Ei 'Ready for Switchover|ORA-|Error' | sed 's/^/   /'
  echo "$out" | grep -Eqi 'Ready for Switchover:[[:space:]]*Yes' || return 1
  echo "== switchover to $to (some minutes)"
  out=$(echo "switchover to $to;" | dg "$via" "$pw")
  echo "$out" | tail -4 | sed 's/^/   /'
  echo "$out" | grep -qi 'succeeded' || return 1
}
fsfo() {        # the Fast-Start Failover of the BANK: show, enable, disable
  case $2 in
    show) echo 'show fast_start failover;' | dg "$1" "$PW_BANK" | grep -E '^Fast-Start Failover|Active Target|Observer:' | sed 's/^/   /' ;;
    *) echo "$2 fast_start failover;" | dg "$1" "$PW_BANK" | sed 's/^/   /' ;;
  esac
}
# forms1: the Forms and mm-api reconnect (their connections to the old primary gone); where /@BK_DB lands
forms() {
  echo "== forms1: weblogic-forms and mm-api restarted"
  sudo systemctl restart weblogic-forms mm-api
  printf "set heading off feedback off pages 0\nselect sys_context('userenv','server_host') || ' ' || sys_context('userenv','database_role') from dual;\n" |
    sudo -u oracle env TNS_ADMIN="$DOMAIN_CFG" "$OH/bin/sqlplus" -s -L /@BK_DB 2>&1 | sed 's/^/   \/@BK_DB: /'
}
proof() {      # dr_proof save|compare, if installed (never stops the drill: it only tells)
  if command -v dr_proof > /dev/null; then echo "== dr_proof $1"; dr_proof "$1" || true
  else echo "== (the proof of the data: sudo install -m 755 ~oracle/bank/dg/dr_proof.sh /usr/local/bin/dr_proof, §12)"; fi
}
apps() {
  if [ -x /usr/local/bin/lab_update ]; then /usr/local/bin/lab_update --check
  else echo "== (the applications: lab_update --check, ODIGIES_ERGASTIRIO §13)"; fi
}

BANK_MEMBERS=(BANK_DB1 BANK_DB2 BANK_DBDR)
RAC_MEMBERS=(BANKRAC BANKRAC_DR)
if [ -n "$DO_BANK" ]; then
  BP=$(primary "$PW_BANK" "${BANK_MEMBERS[@]}") || die "the BANK: no member answers (its password? the members up?)"
  echo "== BANK: the primary is $BP"
fi
if [ -n "$DO_RAC" ]; then
  RP=$(primary "$PW_RAC" "${RAC_MEMBERS[@]}") || die "the BANKRAC: no member answers (its password? the RAC up?)"
  echo "== BANKRAC: the primary is $RP"
fi

case $MODE in
status)
  if [ -n "$DO_BANK" ]; then echo 'show configuration;' | dg "$BP" "$PW_BANK" | sed 's/^/   /'; fsfo "$BP" show; fi
  if [ -n "$DO_RAC" ]; then echo 'show configuration;' | dg "$RP" "$PW_RAC" | sed 's/^/   /'; fi
  ;;
to-dr)
  if [ -n "$DO_BANK" ]; then
    if [ "$BP" = BANK_DBDR ]; then echo "== BANK: on dbdr already"
    else
      proof save
      echo "== BANK: Fast-Start Failover off (else only db2 may become the primary)"
      fsfo "$BP" disable
      if ! switch "$BP" "$PW_BANK" BANK_DBDR; then
        echo "== BANK: not ready, nothing switched: Fast-Start Failover on again"; fsfo "$BP" enable
        die "the BANK stays on $BP (above: why)"
      fi
      settle BANK_DBDR "$PW_BANK"
    fi
  fi
  if [ -n "$DO_RAC" ]; then
    if [ "$RP" = BANKRAC_DR ]; then echo "== BANKRAC: on racdr already"
    else switch "$RP" "$PW_RAC" BANKRAC_DR || die "the BANKRAC stays on $RP (above: why)"; settle BANKRAC_DR "$PW_RAC"; fi
  fi
  [ -n "$DO_BANK" ] && { forms; proof compare; }
  apps
  echo "== on the DR site. Back: dr_switch back"
  ;;
back)
  if [ -n "$DO_RAC" ]; then
    if [ "$RP" = BANKRAC ]; then echo "== BANKRAC: on the RAC already"
    else switch "$RP" "$PW_RAC" BANKRAC || die "the BANKRAC stays on $RP (above: why)"; settle BANKRAC "$PW_RAC"; fi
  fi
  if [ -n "$DO_BANK" ]; then
    if [ "$BP" = BANK_DB1 ]; then echo "== BANK: on db1 already"
    else switch "$BP" "$PW_BANK" BANK_DB1 || die "the BANK stays on $BP (above: why)"; settle BANK_DB1 "$PW_BANK"; fi
    echo "== BANK: Fast-Start Failover on again"
    fsfo BANK_DB1 enable
    fsfo BANK_DB1 show
    echo 'show fast_start failover;' | dg BANK_DB1 "$PW_BANK" | grep -q '^Fast-Start Failover: *Enabled' \
      || echo "== [!] Fast-Start Failover not Enabled: dgmgrl sys@BANK_DB1 on db1, enable fast_start failover"
    forms
    proof compare
  fi
  apps
  echo "== back in the lab"
  ;;
esac
