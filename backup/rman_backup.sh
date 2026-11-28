#!/bin/bash
# rman_backup.sh -- the backups of a database with RMAN, to /backup of em1 (NFS), as oracle; run by the timers of
# systemd: BANK of Data Guard on db1 and db2 (backup/rman_setup.sh), BANKRAC of the RAC on rac1 and rac2
# (backup/rman_setup_rac.sh) -- the database in BK_DB of the service (BANK by default), its folder /backup/$BK_DB
# (docs/ODIGIES_BACKUP.md):
#
#   rman_backup.sh level0      every Sunday: the whole database (all its PDBs: BANKPDB, PROPOPDB, MMPDB, ...)
#   rman_backup.sh level1      the other days: what changed since the last level 0 (block change tracking: fast)
#   rman_backup.sh arch        every 4 hours: the archived logs not in a backup yet
#
# Only the primary backs up -- after a switchover or a failover the other host by itself; first the backups in the
# shared folder are cataloged, so the primary of now knows those of the primary of before. The standby only catalogs
# them and deletes its archived logs that the policy allows (applied, and in a backup): its recovery area does not
# fill. Then what the retention (7 days) no longer needs: deleted. Its log in /backup/BANK/logs; an error of RMAN:
# exit 1 (systemctl status, journalctl, and the backups page of Enterprise Manager say so).
# RAC: the timers on both nodes, the backup by one -- the instance with the lowest number of those open (rac1; rac2
# when rac1 is down): RMAN there backs up all the threads (the archived logs of both, in +RECO).
set -uo pipefail
KIND=${1:?level0, level1 or arch}
case $KIND in level0|level1|arch) ;; *) echo "== level0, level1 or arch, not $KIND" >&2; exit 2 ;; esac
export ORACLE_HOME=${ORACLE_HOME:-/u01/app/oracle/product/26ai/dbhome_1}
export ORACLE_SID=${ORACLE_SID:-BANK}
export PATH=$ORACLE_HOME/bin:$PATH
export NLS_DATE_FORMAT='YYYY-MM-DD HH24:MI:SS'
DB=${BK_DB:-BANK}
DEST=${BK_BACKUP_DEST:-/backup/$DB}
LOG=$DEST/logs/$(hostname -s)_${KIND}_$(date +%Y%m%d-%H%M%S).log
if ! mkdir -p "$DEST/logs" 2>/dev/null || ! touch "$LOG" 2>/dev/null; then
  echo "== $DEST is not writable: is /backup of em1 mounted? (findmnt /backup; on em1: systemctl status nfs-server)" >&2
  exit 1
fi
exec > >(tee -a "$LOG") 2>&1
# the role, and (RAC) whether this instance is the one that backs up: PRIMARY:ME, PRIMARY:OTHER, PHYSICALSTANDBY:ME
ANS=$(sqlplus -s / as sysdba <<'SQL' | tr -d '[:space:]'
set heading off feedback off pages 0
select d.database_role || ':' || case when i.instance_number =
         (select min(instance_number) from gv$instance where status = 'OPEN') then 'ME' else 'OTHER' end
  from v$database d, v$instance i;
SQL
)
ROLE=${ANS%%:*}
echo "== $(date '+%F %T') $(hostname -s) $DB ($ORACLE_SID) $ANS: $KIND"
if [ "$ANS" = PRIMARY:OTHER ]; then
  echo "== RAC: another instance (the lowest open) backs up"
  exit 0
fi

if [ "$ROLE" = PRIMARY ]; then
  case $KIND in
    level0) WHAT="backup incremental level 0 database plus archivelog;" ;;
    level1) WHAT="backup incremental level 1 cumulative database plus archivelog;" ;;
    arch) WHAT="backup archivelog all not backed up 1 times;" ;;
  esac
  rman target / <<RMAN
configure retention policy to recovery window of 7 days;
catalog start with '$DEST/' noprompt;
crosscheck backup;
$WHAT
delete noprompt obsolete;
delete noprompt archivelog all;
list backup summary;
RMAN
elif [ "$ROLE" = PHYSICALSTANDBY ]; then
  [ "$KIND" = arch ] || { echo "== the standby: the backups are taken on the primary"; exit 0; }
  rman target / <<RMAN
catalog start with '$DEST/' noprompt;
crosscheck backup;
delete noprompt archivelog all;
RMAN
else
  echo "== the database $DB does not answer ($(grep -m1 -o 'ORA-[0-9]*' <<<"$ROLE" || echo "$ROLE")): no backup" >&2
  exit 1
fi
# the logs of the backups: 30 days kept (the backups themselves: RMAN, delete obsolete above)
find "$DEST/logs" -maxdepth 1 -name '*.log' -mtime +30 -delete 2>/dev/null || true
# RMAN: its errors in the log (RMAN-00569 the banner of an error stack)
if grep -qE 'RMAN-00569|RMAN-03009|RMAN-03002|ORA-[0-9]+' "$LOG"; then
  echo "== $(date '+%F %T') FAILED: $LOG" >&2
  exit 1
fi
echo "== $(date '+%F %T') done: $LOG"
