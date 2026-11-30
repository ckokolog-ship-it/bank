#!/bin/bash
# racdr.sh -- on racdr (192.168.182.231, the DR site), as root: the physical standby of the RAC database BANKRAC, a single
# instance BANKRAC_DR (docs/ODIGIES_RAC.md §10). Before: dg/db_host.sh here (the software, BK_NAME=racdr), and on
# rac1 rac/racdr_primary.sh --primary (its password file in the home of chris here):
#
#   sudo bash ~/racdr.sh
#
# 1. The MTU of the card 1390: the IPsec of the FRITZ!Boxes between the two sites (ping -M do: "mtu = 1390").
# 2. The listener (static entries BANKRAC_DR for RMAN while the instance is only started, BANKRAC_DR_DGMGRL for the
#    broker), tnsnames.ora (BANKRAC by the SCAN, BANKRAC_DR); the password file of the RAC (the same: else no redo).
# 3. An instance NOMOUNT, then RMAN DUPLICATE ... FOR STANDBY FROM ACTIVE DATABASE from the RAC over the IPsec: the
#    files into a folder here (OMF: db_create_file_dest), one instance (cluster_database false), its own undo.
#    RMAN asks the password of SYS twice (the RAC, racdr: the same one).
# 4. The broker started; the database with the VM (systemd oracle-bankrac, through bash: SELinux).
# 5. Flashback: once the broker (rac1: racdr_primary.sh --broker) applies the redo -- this again then.
set -euo pipefail
ORACLE_BASE=/u01/app/oracle
ORACLE_HOME=$ORACLE_BASE/product/26ai/dbhome_1
SID=BANKRAC
UNIQUE=BANKRAC_DR
MTU=${BK_MTU:-1390}
SRC=$(getent passwd "${SUDO_USER:-chris}" | cut -d: -f6)
die() { echo "== $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "as root: sudo bash $0"
[ "$(hostname -s)" = racdr ] || die "this is $(hostname): racdr.sh is for racdr (dg/db_host.sh with BK_NAME=racdr first)"
[ -x "$ORACLE_HOME/bin/rman" ] || die "no $ORACLE_HOME/bin/rman: first dg/db_host.sh"
ora() { runuser -l oracle -c "export ORACLE_SID=$SID; $1"; }
sqlsys() { runuser -l oracle -c "export ORACLE_SID=$SID; sqlplus -s / as sysdba"; }
running() { printf 'set heading off feedback off pages 0\nselect status from v$instance;\n' | sqlsys 2>/dev/null | grep -qE '^(STARTED|MOUNTED|OPEN)'; }
dgm() { runuser -l oracle -c "export ORACLE_SID=$SID; dgmgrl -silent /"; }

echo "== 1. the MTU: $MTU (the IPsec between the sites)"
CON=$(nmcli -t -f NAME,DEVICE con show --active | awk -F: '$2 != "lo" && $2 != "" {print $1; exit}')
if [ "$(nmcli -g 802-3-ethernet.mtu con show "$CON")" != "$MTU" ]; then
  nmcli con mod "$CON" 802-3-ethernet.mtu "$MTU"
  nmcli con up "$CON" >/dev/null
fi
echo "   $CON: mtu $(nmcli -g 802-3-ethernet.mtu con show "$CON")"

echo "== 2. the password file of the RAC"
PW=$ORACLE_HOME/dbs/orapw$SID
if [ -f "$SRC/orapw$SID" ]; then
  install -o oracle -g oinstall -m 640 "$SRC/orapw$SID" "$PW"
  rm -f "$SRC/orapw$SID"
fi
[ -f "$PW" ] || die "no orapw$SID: on rac1 sudo bash ~/racdr_primary.sh --primary, then scp it here (docs/ODIGIES_RAC.md §10)"

echo "== the listener and tnsnames.ora"
NET=$ORACLE_HOME/network/admin
cat > "$NET/listener.ora" <<LSNR
LISTENER =
  (DESCRIPTION_LIST =
    (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = racdr.home.lan)(PORT = 1521)))
    (DESCRIPTION = (ADDRESS = (PROTOCOL = IPC)(KEY = EXTPROC1521))))
SID_LIST_LISTENER =
  (SID_LIST =
    (SID_DESC = (GLOBAL_DBNAME = ${UNIQUE})(ORACLE_HOME = $ORACLE_HOME)(SID_NAME = $SID))
    (SID_DESC = (GLOBAL_DBNAME = ${UNIQUE}_DGMGRL)(ORACLE_HOME = $ORACLE_HOME)(SID_NAME = $SID)))
LSNR
cat > "$NET/tnsnames.ora" <<'TNS'
BANKRAC = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = rac-scan.home.lan)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANKRAC)))
BANKRAC_DR = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = racdr.home.lan)(PORT = 1521))
  (CONNECT_DATA = (SERVER = DEDICATED)(SERVICE_NAME = BANKRAC_DR)(UR = A)))
TNS
chown oracle:oinstall "$NET/listener.ora" "$NET/tnsnames.ora"
ora "lsnrctl status >/dev/null 2>&1 && lsnrctl reload >/dev/null || lsnrctl start >/dev/null"
ora "tnsping BANKRAC" >/dev/null 2>&1 || die "the RAC does not answer (tnsping BANKRAC: rac-scan.home.lan:1521 through the IPsec?)"
# (RMAN goes back from the RAC to here as BANKRAC_DR, from either instance: both nodes need racdr_primary.sh)

ROLE=""
if running; then
  ROLE=$(printf 'set heading off feedback off pages 0\nselect database_role from v$database;\n' | sqlsys 2>/dev/null | tr -d '[:space:]' || true)
fi
if [ "$ROLE" = PHYSICALSTANDBY ]; then
  echo "== 3. the standby is here already"
else
  echo "== 3. an instance NOMOUNT for RMAN"
  mkdir -p "$ORACLE_BASE/admin/$UNIQUE/adump" "$ORACLE_BASE/oradata/$UNIQUE" "$ORACLE_BASE/fast_recovery_area/$UNIQUE"
  chown -R oracle:oinstall "$ORACLE_BASE/admin" "$ORACLE_BASE/oradata" "$ORACLE_BASE/fast_recovery_area"
  echo "db_name=$SID" > "$ORACLE_HOME/dbs/init$SID.ora"
  chown oracle:oinstall "$ORACLE_HOME/dbs/init$SID.ora"
  if running; then echo "shutdown abort" | sqlsys >/dev/null; fi
  echo "startup nomount pfile='$ORACLE_HOME/dbs/init$SID.ora'" | sqlsys
  grep -q "^$SID:" /etc/oratab || echo "$SID:$ORACLE_HOME:Y" >> /etc/oratab

  echo "== RMAN DUPLICATE FOR STANDBY FROM ACTIVE DATABASE, from the RAC over the IPsec (some 20-60 minutes)"
  echo "   RMAN asks the password of SYS: twice (target: the RAC, auxiliary: racdr; the same one)"
  RMF=$ORACLE_BASE/dup_racdr.rman
  cat > "$RMF" <<RMAN
run {
  allocate channel p1 type disk;
  allocate channel p2 type disk;
  allocate auxiliary channel s1 type disk;
  allocate auxiliary channel s2 type disk;
  duplicate target database for standby from active database using compressed backupset
    spfile
      set db_unique_name = '$UNIQUE'
      set cluster_database = 'FALSE'
      set control_files = '$ORACLE_BASE/oradata/$UNIQUE/control01.ctl', '$ORACLE_BASE/fast_recovery_area/$UNIQUE/control02.ctl'
      set db_create_file_dest = '$ORACLE_BASE/oradata'
      set db_recovery_file_dest = '$ORACLE_BASE/fast_recovery_area'
      set db_recovery_file_dest_size = '60G'
      set audit_file_dest = '$ORACLE_BASE/admin/$UNIQUE/adump'
      set undo_tablespace = 'UNDOTBS1'
      set remote_listener = ''
      set local_listener = '(ADDRESS=(PROTOCOL=TCP)(HOST=racdr.home.lan)(PORT=1521))'
      set fal_server = 'BANKRAC'
      set log_archive_dest_2 = ''
      set dg_broker_start = 'FALSE'
      set dg_broker_config_file1 = '$ORACLE_HOME/dbs/dr1$UNIQUE.dat'
      set dg_broker_config_file2 = '$ORACLE_HOME/dbs/dr2$UNIQUE.dat'
    nofilenamecheck;
}
RMAN
  chown oracle:oinstall "$RMF"
  ora "rman target sys@BANKRAC auxiliary sys@$UNIQUE cmdfile=$RMF log=$ORACLE_BASE/dup_racdr.log" \
    || die "RMAN failed: $ORACLE_BASE/dup_racdr.log (its end: sudo tail -40 $ORACLE_BASE/dup_racdr.log)"
  rm -f "$ORACLE_HOME/dbs/init$SID.ora"
fi

echo "== 4. the broker started"
sqlsys <<'SQL'
whenever sqlerror exit failure
set feedback off
alter system set dg_broker_start = TRUE scope = both;
alter system set local_listener = '(ADDRESS=(PROTOCOL=TCP)(HOST=racdr.home.lan)(PORT=1521))' scope = both;
alter system register;
alter system set standby_file_management = AUTO scope = both;
SQL

# 5. flashback: on a standby only with the apply stopped, once the files are recovered enough (ORA-38788 right after
# the duplicate): after the broker applies the redo. A member: its own line in show configuration
FB=$(printf 'set heading off feedback off pages 0\nselect flashback_on from v$database;\n' | sqlsys | tr -d '[:space:]')
if [ "$FB" = YES ]; then
  echo "== 5. flashback: on"
elif echo "show configuration;" | dgm | grep -qiE "^[[:space:]]+${UNIQUE,,} - "; then
  echo "== 5. flashback: the apply stopped a moment"
  echo "edit database ${UNIQUE,,} set state='APPLY-OFF';" | dgm
  printf 'whenever sqlerror continue\nalter database flashback on;\n' | sqlsys
  echo "edit database ${UNIQUE,,} set state='APPLY-ON';" | dgm
else
  echo "== 5. flashback: not yet (first on rac1: sudo bash ~/racdr_primary.sh --broker; then this again)"
fi

echo "== the database with the VM: systemd oracle-bankrac"
sed -i "s#^$SID:\([^:]*\):N#$SID:\1:Y#" /etc/oratab
cat > /etc/systemd/system/oracle-bankrac.service <<UNIT
[Unit]
Description=Oracle: the standby $UNIQUE of the RAC and its listener
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
User=oracle
Group=oinstall
Environment=ORACLE_HOME=$ORACLE_HOME
# through bash: SELinux does not let systemd run the files of /u01 itself (203/EXEC at boot)
ExecStartPre=-/usr/bin/bash -c '$ORACLE_HOME/bin/lsnrctl start'
ExecStart=/usr/bin/bash -c '$ORACLE_HOME/bin/dbstart $ORACLE_HOME'
ExecStop=/usr/bin/bash -c '$ORACLE_HOME/bin/dbshut $ORACLE_HOME'
ExecStopPost=-/usr/bin/bash -c '$ORACLE_HOME/bin/lsnrctl stop'
TimeoutStartSec=600
TimeoutStopSec=600

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable -q oracle-bankrac

printf 'set lines 160\ncol name for a8\ncol db_unique_name for a12\nselect name, db_unique_name, database_role, open_mode, flashback_on from v$database;\n' | sqlsys
# the next step by what is done (it said --broker even when the broker had it: confusing)
if echo "show configuration;" | dgm | grep -qiE "^[[:space:]]+${UNIQUE,,} - "; then
  echo "== $UNIQUE ready, in the broker. A check on rac1: sudo -iu oracle bash -c 'echo \"show configuration\" | dgmgrl -silent /'"
else
  echo "== $UNIQUE ready. Next on rac1: sudo bash ~/racdr_primary.sh --broker (docs/ODIGIES_RAC.md §10)"
fi
