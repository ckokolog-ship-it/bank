#!/bin/bash
# third.sh -- one more member of Data Guard: db3 (192.168.178.223, the i9) or dbdr (192.168.182.221, the DR site, through
# the IPsec of the FRITZ!Boxes) -- docs/ODIGIES_DG.md §15, §16. As root:
#
#   sudo bash ~/third.sh [db3|dbdr]            on every other member (db1, db2, db3), before standby.sh on the new one:
#                                               its name in /etc/hosts, BANK_<NAME> in tnsnames.ora (and its address
#                                               the last of BANKPDB)
#   sudo bash ~/third.sh --rac                 on every member (db1, db2, db3, dbdr): the RAC too -- BANKRAC (by the
#                                               SCAN) and BANKRAC_DR (racdr) in tnsnames.ora, the SCAN and the VIPs in
#                                               /etc/hosts: dgmgrl sys@BANKRAC from any of them (in the DR drill it was
#                                               run on dbdr: ORA-12154)
#   sudo bash ~/third.sh [db3|dbdr] --broker   on the primary (db1), after standby.sh there: BANK_<NAME> in the
#                                               configuration of the broker, ASYNC (another computer, or another
#                                               site: a commit does not wait for it), enabled
#
# Without a name: db3. db2 stays the target of Fast-Start Failover (SYNC, the same laptop); db3 and dbdr are there if
# the laptop, or the whole house, is lost: a manual failover (§15.8). dgmgrl as sysdba of this host: no password.
# Again: harmless.
set -euo pipefail
ORACLE_HOME=/u01/app/oracle/product/26ai/dbhome_1
NET=$ORACLE_HOME/network/admin
die() { echo "== $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "as root: sudo bash $0 $*"
M=db3
BROKER=
RAC=
for a in "$@"; do
  case $a in
    db3|dbdr) M=$a ;;
    --broker) BROKER=1 ;;
    --rac) RAC=1 ;;
    *) die "db3, dbdr, --broker or --rac, not $a" ;;
  esac
done
case $M in db3) IP=192.168.178.223 ;; dbdr) IP=192.168.182.221 ;; esac
U=BANK_${M^^}
H=$(hostname -s)
if [ -n "$RAC" ]; then
  case $H in db1|db2|db3|dbdr) ;; *) die "this is $(hostname): --rac is for db1, db2, db3, dbdr" ;; esac
else case $H in
  "$M") die "this is $M itself: here db_host.sh and standby.sh" ;;
  db1|db2|db3) ;;
  dbdr) die "this is dbdr: here only --rac" ;;
  *) die "this is $(hostname): third.sh is for db1, db2, db3 (and dbdr: --rac)" ;;
esac; fi
dgm() { runuser -l oracle -c "dgmgrl -silent /"; }

if [ -n "$RAC" ]; then
  echo "== $H: the RAC in /etc/hosts (the SCAN sends a client on to a VIP: its name must resolve here)"
  sed -i '/ # bank-rac-names$/d' /etc/hosts
  cat >> /etc/hosts <<'HOSTS'
192.168.178.233 rac1-vip.home.lan rac1-vip # bank-rac-names
192.168.178.234 rac2-vip.home.lan rac2-vip # bank-rac-names
192.168.178.235 rac-scan.home.lan rac-scan # bank-rac-names
192.168.182.231 racdr.home.lan racdr # bank-rac-names
HOSTS
  TNS=$NET/tnsnames.ora
  [ -f "$TNS" ] || die "no $TNS (primary.sh / standby.sh first)"
  cp -p "$TNS" "$TNS.before-rac"
  grep -q '^BANKRAC ' "$TNS" || cat >> "$TNS" <<'T'
BANKRAC = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = rac-scan.home.lan)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANKRAC)))
T
  grep -q '^BANKRAC_DR ' "$TNS" || cat >> "$TNS" <<'T'
BANKRAC_DR = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = racdr.home.lan)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANKRAC_DR)(UR = A)))
T
  chown oracle:oinstall "$TNS"
  if runuser -l oracle -c "tnsping BANKRAC" >/dev/null 2>&1; then echo "== BANKRAC answers: dgmgrl sys@BANKRAC works here"
  else echo "== BANKRAC does not answer from $H (is the RAC up? the IPsec, from dbdr?)"; fi
  exit 0
fi

if [ -n "$BROKER" ]; then
  ROLE=$(printf 'set heading off feedback off pages 0\nselect database_role from v$database;\n' \
    | runuser -l oracle -c "sqlplus -s / as sysdba" | tr -d '[:space:]')
  [ "$ROLE" = PRIMARY ] || die "$H is $ROLE: --broker on the primary"
  runuser -l oracle -c "tnsping $U" >/dev/null 2>&1 || die "$U does not answer: first sudo bash ~/third.sh $M here, and standby.sh on $M"
  if echo "show configuration;" | dgm | grep -qiE "^[[:space:]]+${U,,} - "; then
    echo "== $U is in the configuration already"
  else
    echo "== $U in the broker (ASYNC)"
    printf "add database %s as connect identifier is %s;\nedit database %s set property LogXptMode = 'ASYNC';\nenable database %s;\n" \
      "$U" "$U" "$U" "$U" | dgm
  fi
  sleep 20
  printf 'show configuration;\nshow database %s;\n' "$U" | dgm
  echo "== $M receives the redo of $H. A minute later: show configuration -> SUCCESS (a WARNING first: it catches up)"
  exit 0
fi

echo "== $H: $M in /etc/hosts"
sed -i "/ $M\\.home\\.lan $M # bank-hosts\$/d" /etc/hosts
echo "$IP $M.home.lan $M # bank-hosts" >> /etc/hosts

echo "== $H: $U in tnsnames.ora"
TNS=$NET/tnsnames.ora
[ -f "$TNS" ] || die "no $TNS (primary.sh / standby.sh first)"
cp -p "$TNS" "$TNS.before-$M"
if ! grep -q "^$U " "$TNS"; then
  cat >> "$TNS" <<T
$U = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = $M.home.lan)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = $U)(UR = A)))
T
fi
# BANKPDB: the new member its last address (the closing ")))" of its address list moves to the new line)
if ! awk '/^BANKPDB/,/CONNECT_DATA/' "$TNS" | grep -q "HOST = $M.home.lan"; then
  awk -v host="$M" '
    /^BANKPDB/ { inb = 1 }
    inb && /^    \(ADDRESS = \(PROTOCOL = TCP\)\(HOST = .*\)\(PORT = 1521\)\)\)$/ {
      sub(/\)\)\)$/, "))"); print
      print "    (ADDRESS = (PROTOCOL = TCP)(HOST = " host ".home.lan)(PORT = 1521)))"
      inb = 0; next
    }
    { print }' "$TNS" > "$TNS.new" && mv "$TNS.new" "$TNS"
fi
chown oracle:oinstall "$TNS"
grep -c "$M" "$TNS" | xargs -I{} echo "   ({} lines with $M; the file before: $TNS.before-$M)"
if timeout 3 bash -c "echo > /dev/tcp/$IP/1521" 2>/dev/null; then
  echo "== $M answers on 1521"
else
  echo "== $M does not answer on 1521 yet (it will, after db_host.sh and standby.sh there)"
fi
[ "$H" = db1 ] && echo "== next: the password file to $M, standby.sh on $M, then here: sudo bash ~/third.sh $M --broker"
exit 0
