#!/bin/bash
# rman_setup.sh -- on db1 and on db2, as root: the backups of BANK with RMAN (backup/nfs_client.sh first: /backup of
# em1 here) -- docs/ODIGIES_BACKUP.md:
#
#   sudo bash ~/rman_setup.sh            (rman_backup.sh beside it, in the home of chris)
#   sudo bash ~/rman_setup.sh --now      and a first backup (level 0) now, on the primary
#
# 1. RMAN of this host (its control file): the retention a recovery window of 7 days, the control file and the spfile
#    backed up by themselves after every backup (to /backup/BANK), compressed backup sets (BASIC: no extra licence),
#    2 channels; the archived logs deleted on the primary only when applied on all standby and in a backup, on a
#    standby when applied (it may see no backup: db3 and dbdr have no /backup -- December 2026: the disk of dbdr full);
#    log_archive_dest_1 to the recovery area, its limit what the disk can give (fra_check.sh --fix).
# 2. Block change tracking (the level 1 reads only the changed blocks): on the primary, and on the standby too
#    (Active Data Guard): after a switchover it is there.
# 3. rman_backup.sh to /usr/local/bin, and the timers of systemd (as oracle): level0 Sunday 01:30, level1 the other
#    days 01:30, arch every 4 hours. On both hosts: only the primary backs up (rman_backup.sh asks the role).
# 4. fra_check.sh to /usr/local/bin and its timer (every hour, :40): the disk, the recovery area, the policy, the
#    broker -- [!] in the journal (journalctl -t fra_check) and the unit failed (systemctl --failed).
# /backup (backup/nfs_client.sh) is needed on the primary; a standby without it (db3, dbdr) only deletes its logs.
set -euo pipefail
NOW=
[ "${1:-}" = --now ] && NOW=1
ORACLE_HOME=/u01/app/oracle/product/26ai/dbhome_1
DEST=/backup/BANK
SRC=$(dirname "$(readlink -f "$0")")
die() { echo "== $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "as root: sudo bash $0 $*"
case $(hostname -s) in db1|db2|db3|dbdr) ;; *) die "this is $(hostname): rman_setup.sh is for db1, db2, db3 and dbdr (Data Guard)" ;; esac
for f in rman_backup.sh fra_check.sh; do [ -f "$SRC/$f" ] || die "no $f beside this file ($SRC)"; done
O() { runuser -l oracle -c "$*"; }
ROLE=$(printf 'set heading off feedback off pages 0\nselect database_role from v$database;\n' | O "sqlplus -s / as sysdba" | tr -d '[:space:]')
case $ROLE in
  PRIMARY|PHYSICALSTANDBY) echo "== $(hostname -s): BANK $ROLE" ;;
  *) die "the database BANK does not answer on $(hostname -s) ($(grep -m1 -o 'ORA-[0-9]*' <<<"$ROLE" || echo "$ROLE")): sudo systemctl start oracle-bank, then again" ;;
esac
if findmnt -n /backup >/dev/null && runuser -u oracle -- test -w "$DEST"; then
  :
elif [ "$ROLE" = PRIMARY ]; then
  findmnt -n /backup >/dev/null || die "no /backup here: sudo bash ~/nfs_client.sh"
  die "oracle cannot write in $DEST"
else
  echo "== no $DEST here (a standby: it only deletes its applied archived logs; the backups on the primary)"
fi

echo "== 1. RMAN: retention 7 days, autobackup of the control file, compressed, to $DEST"
# (the retention: only on a current control file -- RMAN-05021 on the standby; rman_backup.sh sets it again on the
# primary before every backup, so after a switchover the new primary has it too)
RETENTION=
[ "$ROLE" = PRIMARY ] && RETENTION='configure retention policy to recovery window of 7 days;'
# (the policy by the role; rman_backup.sh sets it again at every run: after a switchover it follows)
POLICY='configure archivelog deletion policy to applied on all standby;'
[ "$ROLE" = PRIMARY ] && POLICY='configure archivelog deletion policy to applied on all standby backed up 1 times to device type disk;'
O "rman target /" <<RMAN || die "RMAN configure failed (above): nothing else done"
$RETENTION
configure controlfile autobackup on;
configure controlfile autobackup format for device type disk to '$DEST/cf_%F';
configure device type disk parallelism 2 backup type to compressed backupset;
configure channel device type disk format '$DEST/%d_%T_%U';
configure compression algorithm 'BASIC';
$POLICY
show all;
RMAN

echo "== 2. block change tracking"
O "sqlplus -s / as sysdba" <<'SQL'
set feedback off heading off
whenever sqlerror continue
declare n number; begin
  select count(*) into n from v$block_change_tracking where status = 'ENABLED';
  if n = 0 then execute immediate 'alter database enable block change tracking'; end if;
exception when others then dbms_output.put_line('(block change tracking: ' || sqlerrm || ')');
end;
/
select 'block change tracking: ' || status || ' ' || filename from v$block_change_tracking;
exit
SQL

echo "== 3. rman_backup.sh and the timers"
install -o root -g root -m 755 "$SRC/rman_backup.sh" /usr/local/bin/rman_backup.sh
install -o root -g root -m 755 "$SRC/fra_check.sh" /usr/local/bin/fra_check.sh
cat > /etc/systemd/system/rman-bank@.service <<UNIT
[Unit]
Description=RMAN: a backup of BANK (%i) to /backup of em1
After=oracle-bank.service remote-fs.target

[Service]
Type=oneshot
User=oracle
Group=oinstall
Environment=ORACLE_HOME=$ORACLE_HOME ORACLE_SID=BANK
ExecStart=/usr/local/bin/rman_backup.sh %i
TimeoutStartSec=6h
UNIT
timer() { # name, OnCalendar, the kind
  cat > "/etc/systemd/system/rman-bank-$1.timer" <<UNIT
[Unit]
Description=RMAN: $3 of BANK ($2)

[Timer]
OnCalendar=$2
Unit=rman-bank@$3.service
Persistent=true
RandomizedDelaySec=5min

[Install]
WantedBy=timers.target
UNIT
}
timer level0 'Sun *-*-* 01:30' level0
timer level1 'Mon..Sat *-*-* 01:30' level1
timer arch '*-*-* 00/4:15' arch
cat > /etc/systemd/system/rman-bank-check.service <<UNIT
[Unit]
Description=The space of the archived logs of BANK (fra_check.sh)
After=oracle-bank.service

[Service]
Type=oneshot
User=oracle
Group=oinstall
Environment=ORACLE_HOME=$ORACLE_HOME ORACLE_SID=BANK
ExecStart=/usr/local/bin/fra_check.sh
UNIT
cat > /etc/systemd/system/rman-bank-check.timer <<UNIT
[Unit]
Description=The space of the archived logs of BANK, every hour

[Timer]
OnCalendar=*-*-* *:40
Persistent=true

[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable -q --now rman-bank-level0.timer rman-bank-level1.timer rman-bank-arch.timer rman-bank-check.timer
systemctl list-timers 'rman-bank-*' --no-pager

echo "== 4. fra_check.sh --fix: log_archive_dest_1, the limit of the recovery area, the logs of a standby"
O "/usr/local/bin/fra_check.sh --fix" || echo "== [!] above: what --fix does not put right by itself"

if [ -n "$NOW" ]; then
  if [ "$ROLE" = PRIMARY ]; then
    echo "== a first backup now (level 0: some minutes)"
    systemctl start rman-bank@level0.service || die "the backup failed: journalctl -u rman-bank@level0 -n 50"
    systemctl status rman-bank@level0.service --no-pager -n 15 || true
  else
    echo "== (--now: this host is $ROLE: the first backup on the primary)"
  fi
fi
if runuser -u oracle -- test -w "$DEST"; then
  echo "== the backups of BANK on $(hostname -s). Their logs: $DEST/logs"
else
  echo "== $(hostname -s): only its applied logs deleted. Their logs: /u01/app/oracle/admin/rman_logs"
fi
