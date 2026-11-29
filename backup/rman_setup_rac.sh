#!/bin/bash
# rman_setup_rac.sh -- on rac1 and on rac2, as root: the backups of the RAC database BANKRAC with RMAN
# (backup/nfs_client.sh first: /backup of em1 here, with actimeo=0) -- docs/ODIGIES_BACKUP.md §7:
#
#   sudo bash ~/rman_setup_rac.sh            (rman_backup.sh beside it, in the home of chris)
#   sudo bash ~/rman_setup_rac.sh --now      and a first backup (level 0) now (on rac1)
#
# 1. RMAN (one control file, in ASM, for both instances: the same on rac1 and rac2): the retention a recovery window
#    of 7 days, the autobackup of the control file and the spfile to /backup/BANKRAC, compressed (BASIC), 2 channels,
#    the archived logs (both threads, in +RECO) deleted once in a backup; the snapshot control file in +DATA (RAC:
#    on shared storage, else ORA-00245 in a backup).
# 2. Block change tracking, its file in +DATA (OMF: shared by the two instances).
# 3. rman_backup.sh to /usr/local/bin, the timers of systemd (as oracle, BK_DB=BANKRAC): level0 Sunday 02:30, level1
#    the other days 02:30, arch every 4 hours at :45 -- an hour after those of BANK, not on the disk of em1 together.
#    On both nodes; the backup by the lowest open instance (rac1; rac2 when rac1 is down).
set -euo pipefail
NOW=
[ "${1:-}" = --now ] && NOW=1
DB=BANKRAC
DB_HOME=/u01/app/oracle/product/26ai/dbhome_1
DEST=/backup/$DB
SRC=$(dirname "$(readlink -f "$0")")
die() { echo "== $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "as root: sudo bash $0 $*"
H=$(hostname -s)
case $H in rac1|rac2) ;; *) die "this is $(hostname): rman_setup_rac.sh is for rac1 and rac2 (rman_setup.sh: db1, db2)" ;; esac
SID=$DB${H#rac}
[ -f "$SRC/rman_backup.sh" ] || die "no rman_backup.sh beside this file ($SRC)"
ls "$DEST" >/dev/null 2>&1 || true     # (the automount of /backup: mounted at the first use)
findmnt -n /backup >/dev/null || die "no /backup here: sudo bash ~/nfs_client.sh"
findmnt -n -o OPTIONS /backup | grep -q 'acregmax=0' || die "/backup without actimeo=0: sudo bash ~/nfs_client.sh (the new one)"
runuser -u oracle -- test -w "$DEST" || die "oracle cannot write in $DEST"
D() { runuser -l oracle -c "export ORACLE_HOME=$DB_HOME ORACLE_SID=$SID PATH=$DB_HOME/bin:\$PATH; $*"; }
# (no ':' in the SQL: sqlplus takes :x for a bind variable -- ORA-01745)
STATE=$(printf 'set heading off feedback off pages 0\nselect database_role || status from v$database, v$instance;\n' \
  | D "sqlplus -s / as sysdba" | tr -d '[:space:]')
[ "$STATE" = PRIMARYOPEN ] || die "the instance $SID does not answer ($(grep -m1 -o 'ORA-[0-9]*' <<<"$STATE" || echo "$STATE")): srvctl status database -db $DB (as oracle)"
echo "== $H: $DB ($SID) open"

echo "== 1. RMAN: retention 7 days, autobackup of the control file, compressed, to $DEST"
D "rman target /" <<RMAN || die "RMAN configure failed (above): nothing else done"
configure retention policy to recovery window of 7 days;
configure controlfile autobackup on;
configure controlfile autobackup format for device type disk to '$DEST/cf_%F';
configure device type disk parallelism 2 backup type to compressed backupset;
configure channel device type disk format '$DEST/%d_%T_%U';
configure compression algorithm 'BASIC';
configure archivelog deletion policy to backed up 1 times to device type disk;
configure snapshot controlfile name to '+DATA/$DB/snapcf_$DB.f';
show all;
RMAN

echo "== 2. block change tracking (in +DATA)"
D "sqlplus -s / as sysdba" <<'SQL'
set feedback off heading off serveroutput on
whenever sqlerror continue
declare n number; begin
  select count(*) into n from v$block_change_tracking where status = 'ENABLED';
  if n = 0 then execute immediate 'alter database enable block change tracking using file ''+DATA'''; end if;
exception when others then dbms_output.put_line('(block change tracking: ' || sqlerrm || ')');
end;
/
select 'block change tracking: ' || status || ' ' || filename from v$block_change_tracking;
exit
SQL

echo "== 3. rman_backup.sh and the timers"
install -o root -g root -m 755 "$SRC/rman_backup.sh" /usr/local/bin/rman_backup.sh
U=rman-bankrac
cat > /etc/systemd/system/$U@.service <<UNIT
[Unit]
Description=RMAN: a backup of $DB (%i) to /backup of em1
After=remote-fs.target
RequiresMountsFor=/backup

[Service]
Type=oneshot
User=oracle
Group=oinstall
Environment=ORACLE_HOME=$DB_HOME ORACLE_SID=$SID BK_DB=$DB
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
timer level0 'Sun *-*-* 02:30' level0
timer level1 'Mon..Sat *-*-* 02:30' level1
timer arch '*-*-* 00/4:45' arch
systemctl daemon-reload
systemctl enable -q --now $U-level0.timer $U-level1.timer $U-arch.timer
systemctl list-timers "$U-*" --no-pager

if [ -n "$NOW" ]; then
  echo "== a first backup now (level 0: some minutes; on rac2 it backs up only when rac1 is down)"
  systemctl start $U@level0.service || die "the backup failed: journalctl -u $U@level0 -n 50"
  systemctl status $U@level0.service --no-pager -n 15 || true
fi
echo "== the backups of $DB on $H. Their logs: $DEST/logs"
