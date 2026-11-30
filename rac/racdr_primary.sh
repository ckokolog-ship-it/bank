#!/bin/bash
# racdr_primary.sh -- the RAC side of its disaster recovery: the standby of BANKRAC on racdr (192.168.182.231, the DR
# site, through the IPsec of the FRITZ!Boxes) -- docs/ODIGIES_RAC.md §10. As root:
#
#   sudo bash ~/racdr_primary.sh              on rac1 AND on rac2: racdr in /etc/hosts, BANKRAC_DR in tnsnames.ora
#   sudo bash ~/racdr_primary.sh --primary    on rac1, once: BANKRAC ready for Data Guard (force logging, standby
#                                             redo logs of both threads, the files of the broker in ASM, the broker
#                                             started on both instances, flashback), and its password file (from
#                                             ASM) in the home of chris, for racdr
#   sudo bash ~/racdr_primary.sh --broker     on rac1, after rac/racdr.sh on racdr: the configuration of the broker
#                                             BANKRAC (primary) and BANKRAC_DR (standby, ASYNC: another site, 7 ms),
#                                             enabled; the redo goes to racdr by itself
#
# As sysdba of this host (no password). Again: harmless.
set -euo pipefail
GRID_HOME=/u01/app/23.0.0/grid
DB_HOME=/u01/app/oracle/product/26ai/dbhome_1
DB=BANKRAC
DR_IP=192.168.182.231
die() { echo "== $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "as root: sudo bash $0 $*"
H=$(hostname -s)
case $H in rac1|rac2) ;; *) die "this is $(hostname): racdr_primary.sh is for rac1 and rac2 (racdr: rac/racdr.sh)" ;; esac
SID=$DB${H#rac}
D() { runuser -l oracle -c "export ORACLE_HOME=$DB_HOME ORACLE_SID=$SID PATH=$DB_HOME/bin:\$PATH; $*"; }
G() { runuser -l oracle -c "export ORACLE_HOME=$GRID_HOME ORACLE_SID=+ASM${H#rac} PATH=$GRID_HOME/bin:\$PATH; $*"; }

case ${1:-} in
'')
  echo "== $H: racdr in /etc/hosts"
  sed -i '/ racdr\.home\.lan racdr # bank-rac$/d' /etc/hosts
  echo "$DR_IP racdr.home.lan racdr # bank-rac" >> /etc/hosts
  echo "== $H: BANKRAC_DR in the tnsnames.ora of the database home"
  TNS=$DB_HOME/network/admin/tnsnames.ora
  touch "$TNS"
  cp -p "$TNS" "$TNS.before-racdr"
  if ! grep -q '^BANKRAC_DR ' "$TNS"; then
    cat >> "$TNS" <<T
BANKRAC_DR = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = $DR_IP)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANKRAC_DR)(UR = A)))
T
  fi
  # BANKRAC itself by the SCAN (dbca writes it; written when it is not there)
  if ! grep -q '^BANKRAC ' "$TNS"; then
    cat >> "$TNS" <<'T'
BANKRAC = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = rac-scan.home.lan)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANKRAC)))
T
  fi
  chown oracle:oinstall "$TNS"
  if timeout 3 bash -c "echo > /dev/tcp/$DR_IP/1521" 2>/dev/null; then echo "== racdr answers on 1521"
  else echo "== racdr does not answer on 1521 yet (after db_host.sh and racdr.sh there)"; fi
  [ "$H" = rac1 ] && echo "== next, here: sudo bash ~/racdr_primary.sh --primary (and this one on rac2 too)"
  exit 0 ;;

--primary)
  [ "$H" = rac1 ] || die "--primary on rac1"
  # both nodes must know BANKRAC_DR: the RMAN of racdr comes in by the SCAN, to either instance (on rac2 without it:
  # ORA-12154, Cannot find alias BANKRAC_DR)
  grep -q '^BANKRAC_DR ' "$DB_HOME/network/admin/tnsnames.ora" || die "not here yet: sudo bash ~/racdr_primary.sh (no option) first"
  N2=$(runuser -u oracle -- ssh -o BatchMode=yes -o ConnectTimeout=5 rac2 "grep -c '^BANKRAC_DR ' $DB_HOME/network/admin/tnsnames.ora" 2>/dev/null || true)
  [ "${N2:-0}" -ge 1 ] || die "rac2 does not know BANKRAC_DR: on rac2 sudo bash ~/racdr_primary.sh (no option) first"
  echo "== BANKRAC ready for Data Guard"
  D "sqlplus -s / as sysdba" <<'SQL'
whenever sqlerror exit failure
set feedback off serveroutput on
alter database force logging;
alter system set standby_file_management = AUTO scope = both sid = '*';
declare
  started varchar2(10);
begin
  select value into started from v$parameter where name = 'dg_broker_start';
  if started = 'FALSE' then
    -- the files of the broker shared by the two instances (ASM), before it starts
    execute immediate q'[alter system set dg_broker_config_file1 = '+DATA/BANKRAC/dr1bankrac.dat' scope = both sid = '*']';
    execute immediate q'[alter system set dg_broker_config_file2 = '+RECO/BANKRAC/dr2bankrac.dat' scope = both sid = '*']';
    execute immediate q'[alter system set dg_broker_start = TRUE scope = both sid = '*']';
    dbms_output.put_line('the broker started (its files in +DATA and +RECO)');
  end if;
end;
/
-- standby redo logs: per thread, one more than its online logs, of the same size (after a switchover too)
declare
  sz   number;
  have number;
begin
  for t in (select thread#, count(*) n from v$log group by thread#) loop
    select max(bytes) into sz from v$log where thread# = t.thread#;
    select count(*) into have from v$standby_log where thread# = t.thread#;
    for i in 1 .. t.n + 1 - have loop
      execute immediate 'alter database add standby logfile thread ' || t.thread# || ' size ' || sz;
      dbms_output.put_line('a standby redo log, thread ' || t.thread#);
    end loop;
  end loop;
end;
/
declare
  fb varchar2(20);
begin
  select flashback_on into fb from v$database;
  if fb = 'NO' then
    execute immediate 'alter database flashback on';
    dbms_output.put_line('flashback on');
  end if;
end;
/
select 'force logging ' || force_logging || ', flashback ' || flashback_on || ', standby logs '
       || (select count(*) from v$standby_log) from v$database;
exit
SQL

  echo "== its password file (in ASM) for racdr: the home of chris"
  PWF=$(D "srvctl config database -db $DB" | awk -F': ' '/^Password file/ {print $2}')
  [ -n "$PWF" ] || die "no password file in srvctl config database -db $DB"
  TMP=/tmp/orapw$DB.$$
  G "asmcmd pwcopy '$PWF' '$TMP'" >/dev/null || die "asmcmd pwcopy $PWF failed"
  CH=$(getent passwd "${SUDO_USER:-chris}" | cut -d: -f6)
  install -o "${SUDO_USER:-chris}" -m 600 "$TMP" "$CH/orapw$DB"
  rm -f "$TMP"
  echo "== $CH/orapw$DB: now scp ~/orapw$DB chris@$DR_IP: && rm ~/orapw$DB, then on racdr: sudo bash ~/racdr.sh"
  exit 0 ;;

--broker)
  [ "$H" = rac1 ] || die "--broker on rac1"
  D "tnsping BANKRAC_DR" >/dev/null 2>&1 || die "BANKRAC_DR does not answer: first rac/racdr.sh on racdr"
  dgm() { D "dgmgrl -silent /"; }
  if echo "show configuration;" | dgm | grep -qiE "^[[:space:]]+bankrac_dr - "; then
    echo "== BANKRAC_DR is in the configuration already"
  elif echo "show configuration;" | dgm | grep -qiE "^[[:space:]]+bankrac - "; then
    echo "== the configuration is there: BANKRAC_DR added"
    printf "add database BANKRAC_DR as connect identifier is BANKRAC_DR;\nedit database BANKRAC_DR set property LogXptMode = 'ASYNC';\nenable database BANKRAC_DR;\n" | dgm
  else
    echo "== the configuration bankrac: BANKRAC (primary), BANKRAC_DR (standby, ASYNC)"
    dgm <<'DGM'
create configuration bankrac as primary database is BANKRAC connect identifier is BANKRAC;
add database BANKRAC_DR as connect identifier is BANKRAC_DR;
edit database BANKRAC_DR set property LogXptMode = 'ASYNC';
enable configuration;
DGM
  fi
  sleep 30
  printf 'show configuration;\nshow database BANKRAC_DR;\n' | dgm
  echo "== racdr receives the redo of both threads. Then on racdr: sudo bash ~/racdr.sh (again: its flashback)"
  exit 0 ;;

*) die "nothing, --primary or --broker" ;;
esac
