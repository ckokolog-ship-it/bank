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
# The applications that show the state of their backups (the mini market: its pages and notices, MM_BACKUP_STATE)
# are told how a level 0 or level 1 of the primary went: BK_BACKUP_TELL, "<PDB>:<schema>" (MMPDB:MM by default, none:
# empty); a PDB or schema not in this database (the RAC): left out. Never an error of the backup itself.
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
TELL=${BK_BACKUP_TELL-MMPDB:MM}
DEST=${BK_BACKUP_DEST:-/backup/$DB}
# the role, and (RAC) whether this instance is the one that backs up: PRIMARY:ME, PRIMARY:OTHER, PHYSICALSTANDBY:ME
ANS=$(sqlplus -s / as sysdba <<'SQL' | tr -d '[:space:]'
set heading off feedback off pages 0
select d.database_role || ':' || case when i.instance_number =
         (select min(instance_number) from gv$instance where status = 'OPEN') then 'ME' else 'OTHER' end
  from v$database d, v$instance i;
SQL
)
ROLE=${ANS%%:*}
# the log: in /backup of em1; a standby without /backup (db3, dbdr: em1 shares it only with db1, db2, rac1, rac2)
# still deletes its applied logs, its log then local -- else its disk fills (December 2026: dbdr, then ORA-00257 on db1)
LOGS=$DEST/logs
CAT=1
LOG=$LOGS/$(hostname -s)_${KIND}_$(date +%Y%m%d-%H%M%S).log
if ! mkdir -p "$LOGS" 2>/dev/null || ! touch "$LOG" 2>/dev/null; then
  if [ "$ROLE" != PHYSICALSTANDBY ]; then
    echo "== $DEST is not writable: is /backup of em1 mounted? (findmnt /backup; on em1: systemctl status nfs-server)" >&2
    exit 1
  fi
  CAT=
  LOGS=${ORACLE_BASE:-/u01/app/oracle}/admin/rman_logs
  LOG=$LOGS/$(hostname -s)_${KIND}_$(date +%Y%m%d-%H%M%S).log
  mkdir -p "$LOGS" && touch "$LOG" || { echo "== $LOGS is not writable" >&2; exit 1; }
fi
exec > >(tee -a "$LOG") 2>&1
[ -n "$CAT" ] || echo "== no $DEST here: the standby only deletes its applied archived logs (the log: $LOG)"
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
  # BANK: the policy set by the role at every run (after a switchover the new primary has its own) -- a log deleted on
  # the primary only once applied on all standby AND in a backup (the RAC, EMCDB: theirs, of their setup)
  POLICY=
  [ "$DB" = BANK ] && POLICY='configure archivelog deletion policy to applied on all standby backed up 1 times to device type disk;'
  rman target / <<RMAN
$POLICY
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
  # a standby: its logs deleted once applied (a backup it may not see: db3, dbdr have no /backup); the backups of the
  # primary cataloged where /backup is
  CATALOG=
  [ -n "$CAT" ] && CATALOG="catalog start with '$DEST/' noprompt;
crosscheck backup;"
  POLICY=
  [ "$DB" = BANK ] && POLICY='configure archivelog deletion policy to applied on all standby;'
  rman target / <<RMAN
$POLICY
$CATALOG
delete noprompt archivelog all;
RMAN
else
  echo "== the database $DB does not answer ($(grep -m1 -o 'ORA-[0-9]*' <<<"$ROLE" || echo "$ROLE")): no backup" >&2
  exit 1
fi
# the logs of the backups: 30 days kept (the backups themselves: RMAN, delete obsolete above)
find "$LOGS" -maxdepth 1 -name '*.log' -mtime +30 -delete 2>/dev/null || true
# the applications told (BK_BACKUP_TELL): Y and what was taken, or N and the error; only the level 0 and 1 of the primary
tell() {
  local ok=$1 text=${2//\'/\'\'} pdb schema out
  [ "$ROLE" = PRIMARY ] && [ "$KIND" != arch ] && [ -n "$TELL" ] || return 0
  pdb=${TELL%%:*}; schema=${TELL#*:}
  out=$(sqlplus -s / as sysdba <<SQL 2>&1
whenever sqlerror exit failure
set heading off feedback off pages 0
alter session set container = $pdb;
set serveroutput on
declare
  n number;
begin
  select count(*) into n from dba_objects
   where owner = upper('$schema') and object_name = 'MM_CORE' and object_type = 'PACKAGE BODY' and status = 'VALID';
  if n = 0 then
    dbms_output.put_line('no $schema.MM_CORE');
    return;
  end if;
  execute immediate 'begin $schema.mm_core.backup_done(:1, :2); end;' using '$ok', substr('$text', 1, 380);
  commit;
  dbms_output.put_line('told');
end;
/
SQL
)
  case $out in
    *ORA-65011*|*"no $schema.MM_CORE"*) echo "== $pdb/$schema: not in this database (not told)" ;;
    *ORA-*|*SP2-*) echo "== [!] $pdb/$schema not told: $(grep -m1 -oE '(ORA|SP2)-[0-9]+.*' <<<"$out")" ;;
    *told*) echo "== $pdb/$schema told: $ok" ;;
    *) echo "== [!] $pdb/$schema not told: $out" ;;
  esac
}

# RMAN: its errors in the log (RMAN-00569 the banner of an error stack)
if grep -qE 'RMAN-00569|RMAN-03009|RMAN-03002|ORA-[0-9]+' "$LOG"; then
  echo "== $(date '+%F %T') FAILED: $LOG" >&2
  tell N "RMAN $KIND of $DB on $(hostname -s) failed: $(grep -oE '(RMAN|ORA)-[0-9]+.*' "$LOG" | grep -v RMAN-00569 | head -1) (the log: $LOG)"
  exit 1
fi
tell Y "RMAN $KIND of $DB on $(hostname -s), $(date '+%F %H:%M') ($DEST)"
echo "== $(date '+%F %T') done: $LOG"
