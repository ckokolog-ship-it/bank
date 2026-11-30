#!/bin/bash
# rman_status.sh -- the state of the backups of the database of this host, as oracle (no password: / as sysdba);
# only reads, changes nothing (docs/ODIGIES_BACKUP_ELEGXOS.md):
#
#   sudo -iu oracle /usr/local/bin/rman_status.sh   (the whole path: /usr/local/bin is not in the PATH of oracle)
#   rman_status.sh            on db1 or db2 (BANK), rac1 or rac2 (BANKRAC), em1 (EMCDB)
#   rman_status.sh --validate and a restore ... validate (reads the backups as a restore would: some minutes)
#
# 1. The role of the database and the last backup of each kind (level 0, level 1, archived logs), with its age.
# 2. The archived logs not in a backup yet (a few, of the last hours: normal).
# 3. What RMAN says: report need backup (the retention of 7 days), report obsolete (what delete obsolete would remove).
# 4. The folder of the backups: its size, the free space of /backup, the last logs, any FAILED.
set -uo pipefail
VALIDATE=
[ "${1:-}" = --validate ] && VALIDATE=1
[ "$(id -un)" = oracle ] || { echo "== as oracle: sudo -iu oracle $(readlink -f "$0") $*" >&2; exit 1; }
H=$(hostname -s)
case $H in
  db1|db2|db3|dbdr) DB=BANK; SID=BANK ;;
  rac1|rac2) DB=BANKRAC; SID=BANKRAC${H#rac} ;;
  em1) DB=EMCDB; SID=EMCDB ;;
  *) echo "== this is $H: rman_status.sh is for db1, db2, db3, rac1, rac2, em1" >&2; exit 1 ;;
esac
export ORACLE_HOME=${ORACLE_HOME:-/u01/app/oracle/product/26ai/dbhome_1}
export ORACLE_SID=$SID PATH=$ORACLE_HOME/bin:$PATH NLS_DATE_FORMAT='YYYY-MM-DD HH24:MI'
DEST=/backup/$DB

echo "== $H: $DB ($SID)"
sqlplus -s / as sysdba <<'SQL'
set lines 200 pages 100 feedback off
col role for a18
col kind for a26
col last_end for a16
col hours for 990.9
col gb for 9990.99
select database_role role, open_mode from v$database;
prompt
prompt == the last backup of each kind (hours: how long ago)
-- (backup_type D with incremental_level 0 is a level 0; D without a level: the control file and the spfile)
select case when backup_type = 'L' then 'archived logs'
            when incremental_level = 0 then 'level 0'
            when incremental_level = 1 then 'level 1'
            else 'control file, spfile' end kind,
       to_char(max(completion_time), 'YYYY-MM-DD HH24:MI') last_end,
       (sysdate - max(completion_time)) * 24 hours,
       count(*) pieces_7d
  from v$backup_set
 where completion_time > sysdate - 7
 group by case when backup_type = 'L' then 'archived logs'
               when incremental_level = 0 then 'level 0'
               when incremental_level = 1 then 'level 1'
               else 'control file, spfile' end
 order by 2 desc;
prompt
prompt == the archived logs not in a backup (still on disk)
col name for a70
col first_time for a16
select thread#, sequence#, to_char(first_time, 'YYYY-MM-DD HH24:MI') first_time,
       round(blocks * block_size / 1048576) mb, name
  from v$archived_log
 where backup_count = 0 and deleted = 'NO' and status = 'A' and standby_dest = 'NO'
 order by thread#, sequence#;
select count(*) "χωρίς backup", nvl(round(sum(blocks * block_size) / 1048576), 0) "MB",
       nvl(round((sysdate - min(first_time)) * 24, 1), 0) "hours, the oldest"
  from v$archived_log
 where backup_count = 0 and deleted = 'NO' and status = 'A' and standby_dest = 'NO';
prompt
prompt == the recovery area
select round(space_limit / 1073741824, 2) limit_gb, round(space_used / 1073741824, 2) used_gb,
       round(space_reclaimable / 1073741824, 2) reclaimable_gb
  from v$recovery_file_dest;
exit
SQL

echo
echo "== RMAN: what needs a backup (7 days), what is obsolete"
rman target / <<'RMAN' | grep -vE '^(Recovery Manager|Copyright|RMAN> *$|$)'
report need backup;
report obsolete;
RMAN

if [ -n "$VALIDATE" ]; then
  echo "== restore database validate (some minutes)"
  rman target / <<'RMAN' | tail -25
restore database validate;
restore archivelog from time 'sysdate-1' validate;
RMAN
fi

echo
echo "== $DEST: $(du -sh "$DEST" 2>/dev/null | cut -f1); /backup free: $(df -h --output=avail /backup 2>/dev/null | tail -1 | tr -d ' ')"
ls -lt "$DEST"/logs/*.log 2>/dev/null | head -5
F=$(grep -l FAILED "$DEST"/logs/*.log 2>/dev/null | tail -3)
if [ -n "$F" ]; then echo "== FAILED in: $F"; else echo "== no FAILED in the logs"; fi
