#!/bin/bash
# rman_setup_em.sh -- on em1, as root: the backups of the database of the repository of EM (EMCDB, its PDB EMREP)
# with RMAN, to /backup of em1 itself (backup/nfs_server.sh first: the disk of the backups there) --
# docs/ODIGIES_BACKUP.md §8:
#
#   sudo bash ~/rman_setup_em.sh            (rman_backup.sh beside it, in the home of chris)
#   sudo bash ~/rman_setup_em.sh --now      and a first backup (level 0) now
#
# 1. Archive log mode (dbca of em_host.sh made EMCDB without it: no online backup, no recovery to a moment): once,
#    with EM stopped (emctl stop oms) -- the console down some minutes; then EM up again. The recovery area set when
#    there is none (/u01/app/oracle/fast_recovery_area, 20 GB).
# 2. RMAN: the retention a recovery window of 7 days, the autobackup of the control file and the spfile to
#    /backup/EMCDB, compressed (BASIC), 2 channels, the archived logs deleted once in a backup.
# 3. Block change tracking (its file beside the datafiles).
# 4. rman_backup.sh to /usr/local/bin, the timers of systemd (as oracle, BK_DB=EMCDB): level0 Sunday 03:30, level1
#    the other days 03:30, arch every 4 hours at :30 -- after those of BANK and BANKRAC.
# 0. First the unit oracle-em through bash (SELinux: systemd does not run the files of /u01 itself -- 203/EXEC at
#    boot, as db2 showed); EMCDB started when it is down (after such a boot), and EM after it.
# Again: what is done already is left.
set -euo pipefail
NOW=
[ "${1:-}" = --now ] && NOW=1
DB=EMCDB
ORACLE_BASE=/u01/app/oracle
DB_HOME=$ORACLE_BASE/product/26ai/dbhome_1
MW=$ORACLE_BASE/middleware
# the emctl of the OMS: middleware/oms_home in EM 24ai (middleware/bin in 13c); empty: no OMS here
EMCTL=
for e in "$MW/oms_home/bin/emctl" "$MW/bin/emctl"; do [ -x "$e" ] && { EMCTL=$e; break; }; done
FRA=$ORACLE_BASE/fast_recovery_area
DEST=/backup/$DB
SRC=$(dirname "$(readlink -f "$0")")
die() { echo "== $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "as root: sudo bash $0 $*"
[ "$(hostname -s)" = em1 ] || die "this is $(hostname): rman_setup_em.sh is for em1"
[ -f "$SRC/rman_backup.sh" ] || die "no rman_backup.sh beside this file ($SRC)"
findmnt -n /backup >/dev/null || die "no /backup here: sudo bash ~/nfs_server.sh"
[ -d "$DEST" ] || install -d -o oracle -g oinstall -m 750 "$DEST" "$DEST/logs"
runuser -u oracle -- test -w "$DEST" || die "oracle cannot write in $DEST"
D() { runuser -l oracle -c "export ORACLE_HOME=$DB_HOME ORACLE_SID=$DB PATH=$DB_HOME/bin:\$PATH; $*"; }
q() { printf 'set heading off feedback off pages 0\n%s\n' "$1" | D "sqlplus -s / as sysdba" | tr -d '[:space:]'; }
echo "== 0. the unit oracle-em through bash (SELinux)"
if [ -f /etc/systemd/system/oracle-em.service ] && grep -qE '^Exec[A-Za-z]*=/u01/' /etc/systemd/system/oracle-em.service; then
  sed -i -E "s#^(Exec[A-Za-z]*=)(/u01/.*)\$#\\1/usr/bin/bash -c '\\2'#" /etc/systemd/system/oracle-em.service
  echo "   $(grep -c '^Exec.*bash -c' /etc/systemd/system/oracle-em.service) lines changed"
else
  echo "   (already)"
fi
systemctl daemon-reload
STATE=$(q "select log_mode || '/' || status from v\$database, v\$instance;")
if ! [[ $STATE =~ ARCHIVELOG/OPEN$ ]] && grep -q 'ORA-01034' <<<"$STATE"; then
  # (down: after a boot of em1 with the unit of before -- 203/EXEC); then EM too (gcstartup found no database)
  echo "   $DB is down: started (oracle-em), then EM"
  systemctl reset-failed oracle-em 2>/dev/null || true
  systemctl start oracle-em || die "systemctl start oracle-em failed: journalctl -u oracle-em -b -n 20"
  [ -n "$EMCTL" ] && { runuser -l oracle -c "$EMCTL start oms" || echo "   (emctl start oms failed: again by hand, as oracle)"; }
  STATE=$(q "select log_mode || '/' || status from v\$database, v\$instance;")
fi
case $STATE in
  ARCHIVELOG/OPEN|NOARCHIVELOG/OPEN) echo "== em1: $DB $STATE" ;;
  *) die "the database $DB does not answer ($(grep -m1 -o 'ORA-[0-9]*' <<<"$STATE" || echo "$STATE")): sudo systemctl start oracle-em, then again" ;;
esac

echo "== 1. archive log mode"
if [ "${STATE%%/*}" = ARCHIVELOG ]; then
  echo "   (already)"
else
  if [ -z "$(q "select value from v\$parameter where name = 'db_recovery_file_dest';")" ]; then
    install -d -o oracle -g oinstall -m 750 "$FRA"
    D "sqlplus -s / as sysdba" <<SQL
whenever sqlerror exit failure
alter system set db_recovery_file_dest_size = 20G scope=both;
alter system set db_recovery_file_dest = '$FRA' scope=both;
exit
SQL
    echo "   the recovery area: $FRA (20 GB)"
  fi
  [ -n "$EMCTL" ] || echo "   (no emctl of the OMS in $MW: EM not stopped -- it may need emctl start oms after)"
  if [ -n "$EMCTL" ]; then
    echo "   EM stopped for some minutes (emctl stop oms -all)"
    runuser -l oracle -c "$EMCTL stop oms -all" || true
  fi
  D "sqlplus -s / as sysdba" <<'SQL' || die "archive log mode failed (above); EM: sudo -iu oracle ${EMCTL:-/u01/app/oracle/middleware/oms_home/bin/emctl} start oms"
whenever sqlerror exit failure
shutdown immediate
startup mount
alter database archivelog;
alter database open;
alter pluggable database all open;
exit
SQL
  [ -n "$EMCTL" ] && { echo "   EM started again"; runuser -l oracle -c "$EMCTL start oms" || echo "   (emctl start oms failed: again by hand, as oracle)"; }
  echo "   $DB: $(q "select log_mode from v\$database;")"
fi

echo "== 2. RMAN: retention 7 days, autobackup of the control file, compressed, to $DEST"
D "rman target /" <<RMAN || die "RMAN configure failed (above): nothing else done"
configure retention policy to recovery window of 7 days;
configure controlfile autobackup on;
configure controlfile autobackup format for device type disk to '$DEST/cf_%F';
configure device type disk parallelism 2 backup type to compressed backupset;
configure channel device type disk format '$DEST/%d_%T_%U';
configure compression algorithm 'BASIC';
configure archivelog deletion policy to backed up 1 times to device type disk;
show all;
RMAN

echo "== 3. block change tracking"
# (dbca of em_host.sh: the datafiles in a folder, no db_create_file_dest -- the file named)
D "sqlplus -s / as sysdba" <<SQL
set feedback off heading off serveroutput on
whenever sqlerror continue
declare n number; begin
  select count(*) into n from v\$block_change_tracking where status = 'ENABLED';
  if n = 0 then
    execute immediate 'alter database enable block change tracking using file ''$ORACLE_BASE/oradata/$DB/bct_$DB.chg'' reuse';
  end if;
exception when others then dbms_output.put_line('(block change tracking: ' || sqlerrm || ')');
end;
/
select 'block change tracking: ' || status || ' ' || filename from v\$block_change_tracking;
exit
SQL

echo "== 4. rman_backup.sh and the timers"
install -o root -g root -m 755 "$SRC/rman_backup.sh" /usr/local/bin/rman_backup.sh
U=rman-emcdb
cat > /etc/systemd/system/$U@.service <<UNIT
[Unit]
Description=RMAN: a backup of $DB (%i) to /backup
After=oracle-em.service
RequiresMountsFor=/backup

[Service]
Type=oneshot
User=oracle
Group=oinstall
Environment=ORACLE_HOME=$DB_HOME ORACLE_SID=$DB BK_DB=$DB
ExecStart=/usr/local/bin/rman_backup.sh %i
TimeoutStartSec=6h
UNIT
timer() { # name, OnCalendar, the kind
  cat > "/etc/systemd/system/$U-$1.timer" <<UNIT
[Unit]
Description=RMAN: $3 of $DB ($2)

[Timer]
OnCalendar=$2
Unit=$U@$3.service
Persistent=true
RandomizedDelaySec=5min

[Install]
WantedBy=timers.target
UNIT
}
timer level0 'Sun *-*-* 03:30' level0
timer level1 'Mon..Sat *-*-* 03:30' level1
timer arch '*-*-* 00/4:30' arch

systemctl daemon-reload
systemctl enable -q --now $U-level0.timer $U-level1.timer $U-arch.timer
systemctl list-timers "$U-*" --no-pager

if [ -n "$NOW" ]; then
  echo "== a first backup now (level 0: some minutes)"
  systemctl start $U@level0.service || die "the backup failed: journalctl -u $U@level0 -n 50"
  systemctl status $U@level0.service --no-pager -n 15 || true
fi
# EM up (a reboot of em1, or an archive log mode of before that could not find the OMS: it stayed down)
if [ -n "$EMCTL" ] && ! runuser -l oracle -c "$EMCTL status oms" 2>/dev/null | grep -qi "is up"; then
  echo "== EM is down: emctl start oms (5-10 minutes)"
  runuser -l oracle -c "$EMCTL start oms" || echo "   (emctl start oms failed: again by hand, as oracle: $EMCTL start oms)"
fi
echo "== the backups of $DB on em1. Their logs: $DEST/logs"
