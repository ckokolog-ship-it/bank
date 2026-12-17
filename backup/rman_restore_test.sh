#!/bin/bash
# rman_restore_test.sh -- a real restore of BANK from its backups in /backup/BANK, to a copy of its own (SID BKTEST)
# on another host, as oracle (docs/ODIGIES_BACKUP.md §9): the proof that the backups bring the database back, not
# only that they read (restore database validate). The control file from its last autobackup, the datafiles, the
# archived logs up to the last one in a backup, open RESETLOGS, every PDB opened and its main tables counted; then
# the copy dropped (its files only: never a backup).
#
#   rman_restore_test.sh --check     what it needs here: the Oracle home, /backup, the space (the size of the
#                                    datafiles, from the control file of the last autobackup) and the memory; nothing kept
#   rman_restore_test.sh             the restore, the checks, and the copy dropped
#   rman_restore_test.sh --keep      the same, the copy left open to look at (sqlplus / as sysdba with ORACLE_SID=BKTEST);
#                                    later: rman_restore_test.sh --drop
#   rman_restore_test.sh --drop      the copy dropped (one left by --keep, or by a run that stopped)
#
# RESTORE_UNTIL='YYYY-MM-DD HH24:MI:SS': to that time (else: through the last archived log in a backup). RESTORE_SGA:
# its SGA (1536M). A failure: its alert log kept in ~oracle/rman_restore_test.alert.log, and its end shown.
# RESTORE_DIR (default /u01/app/oracle/restore_test): its files, all of them; never on /backup (that disk is the
# backups'). Not on db1, db2 (the primary and its standby) nor rac1, rac2: db3 (on the i9, next to em1) is meant.
# The copy never reaches anyone: no listener (local_listener to a port with none, remote_listener empty), no triggers
# (the role triggers would start bank_rw, ee_rw, rv_rw: a copy opened RESETLOGS is a PRIMARY), no jobs, and its
# control file autobackup off before anything (with the DBID of BANK it would otherwise land in /backup/BANK).
set -uo pipefail
die() { echo "== $*" >&2; exit 1; }
MODE=${1:-run}
case $MODE in --check|run|--keep|--drop) ;; *) sed -n '2,21p' "$0"; exit 2 ;; esac
[ "$(id -un)" = oracle ] || die "as oracle: sudo -iu oracle $0 $*"
case $(hostname -s) in db1|db2|rac1|rac2) die "this is $(hostname -s): not next to BANK itself -- on db3" ;; esac

export ORACLE_HOME=${ORACLE_HOME:-/u01/app/oracle/product/26ai/dbhome_1}
export ORACLE_SID=BKTEST
export PATH=$ORACLE_HOME/bin:$PATH
export NLS_DATE_FORMAT='YYYY-MM-DD HH24:MI:SS'
SRC=${BK_BACKUP_DEST:-/backup/BANK}
R=${RESTORE_DIR:-/u01/app/oracle/restore_test}
R=${R%/}
case $R in /backup|/backup/*) die "RESTORE_DIR on /backup: no (the disk of the backups)" ;; esac
[[ $R =~ ^/[A-Za-z0-9_./-]+/[A-Za-z0-9_.-]+$ ]] && [[ $R != *..* ]] || die "RESTORE_DIR: an absolute path, two levels at least"
PFILE=$R/initBKTEST.ora
DEAD='(ADDRESS=(PROTOCOL=TCP)(HOST=127.0.0.1)(PORT=1599))'
[ -x "$ORACLE_HOME/bin/rman" ] || die "no Oracle home at $ORACLE_HOME (ORACLE_HOME=...): the restore needs the release of BANK"

sqlsys() { sqlplus -s -L / as sysdba; }
# one value: the SQL on stdin, its first line; failure on an ORA-
val() {
  local out
  out=$( { printf 'set heading off feedback off pages 0 verify off lines 400\n'; cat; printf 'exit\n'; } | sqlsys 2>&1)
  if grep -qE 'ORA-|SP2-' <<< "$out"; then grep -oE '(ORA|SP2)-[0-9]+.*' <<< "$out" | head -1 >&2; return 1; fi
  awk 'NF {gsub(/^[ \t]+|[ \t]+$/, ""); print; exit}' <<< "$out"
}
# the instance BKTEST up (STARTED, MOUNTED or OPEN): asked of itself -- no process name (on db3 the pmon was not seen,
# and a copy stayed up); an idle instance answers ORA-01034
running() {
  echo "select status from v\$instance;" | sqlsys 2>&1 | grep -qE '^ *(STARTED|MOUNTED|OPEN)'
}

# the copy dropped: the instance BKTEST stopped, and $R removed -- all its files are there (datafiles, tempfiles, logs,
# control file, archived logs, traces). Never DROP DATABASE: before the switch its control file names the files of
# BANK itself (on db3, those of the standby could be the same paths)
drop_copy() {
  if running; then echo "shutdown abort" | sqlsys >/dev/null; echo "== the instance BKTEST stopped"; fi
  # only a folder this script made (its mark inside): never one RESTORE_DIR named by mistake
  if [ -f "$R/.rman_restore_test" ]; then rm -rf --one-file-system "$R" && echo "== $R removed (the copy; the backups stay)"
  elif [ -e "$R" ]; then echo "== $R not made by rman_restore_test.sh (no mark): left as it is" >&2; fi
  rm -f "$ORACLE_HOME/dbs/hc_BKTEST.dat" "$ORACLE_HOME/dbs/lkBKTEST" 2>/dev/null
  return 0
}
if [ "$MODE" = --drop ]; then drop_copy; exit 0; fi

running && die "BKTEST already runs (a copy left?): $0 --drop first"
[ -e "$R" ] && die "$R exists (a copy left?): $0 --drop first"
[ -r "$SRC" ] || die "$SRC not readable: is /backup of em1 mounted here? (findmnt /backup; backup/nfs_client.sh)"
# the last autobackup of the control file: cf_c-<DBID>-<YYYYMMDD>-<NN>
CF=$(find "$SRC" -maxdepth 1 -name 'cf_c-*' -printf '%f\n' | sort -t- -k3,3 -k4,4 | tail -1)
[ -n "$CF" ] || die "no autobackup of the control file in $SRC (cf_c-*): a backup first (rman_setup.sh --now on the primary)"
CF=$SRC/$CF
echo "== $(date '+%F %T') $(hostname -s): BANK from $CF"

{ mkdir -p "$R"/fra && touch "$R/.rman_restore_test"; } || die "cannot create $R"
cat > "$PFILE" <<EOF
db_name=BANK
db_unique_name=BKTEST
control_files='$R/control01.ctl'
db_create_file_dest='$R'
db_recovery_file_dest='$R/fra'
db_recovery_file_dest_size=50G
diagnostic_dest='$R'
enable_pluggable_database=true
sga_target=${RESTORE_SGA:-1536M}
pga_aggregate_target=384M
local_listener='$DEAD'
remote_listener=''
job_queue_processes=0
_system_trig_enabled=false
EOF
# its alert log (in $R/diag: removed with the copy), kept in the home of oracle, and its end shown
ALERT_COPY=$HOME/rman_restore_test.alert.log
keep_alert() {
  local a
  a=$(find "$R/diag" -name 'alert_BKTEST.log' 2>/dev/null | head -1)
  [ -n "$a" ] || return 0
  cp "$a" "$ALERT_COPY" 2>/dev/null || return 0
  echo "== the end of its alert log (all of it: $ALERT_COPY):" >&2
  grep -vE '^\s*$' "$ALERT_COPY" | tail -40 | sed 's/^/   /' >&2
}
fail() {
  echo "== $*" >&2
  keep_alert
  if [ "$MODE" = --keep ]; then echo "== the copy left: $0 --drop" >&2; else drop_copy; fi
  exit 1
}

# 1. what the source said of itself (compatible, block size): its spfile from the same autobackup
# started: its status asked (STARTED), else all that sqlplus said
nomount() {
  local out st
  out=$(echo "startup nomount pfile=$PFILE" | sqlsys 2>&1)
  st=$(echo "select status from v\$instance;" | val 2>/dev/null) || st=""
  if [ "$st" != STARTED ]; then
    printf '%s\n' "$out" | sed 's/^/   /' >&2
    fail "the instance did not start (above; memory: free -m)"
  fi
}
nomount
rman target / <<RMAN >/dev/null || fail "the spfile from $CF did not restore"
restore spfile to pfile '$R/source.ora' from '$CF';
RMAN
for p in compatible db_block_size; do
  v=$(grep -iE "^\*?\.?$p=" "$R/source.ora" | head -1 | cut -d= -f2-)
  [ -n "$v" ] && echo "$p=$v" >> "$PFILE"
done
echo "shutdown abort" | sqlsys >/dev/null

# 2. the control file, mounted; first of all its autobackup off and its channels cleared (nothing to /backup/BANK)
nomount
rman target / <<RMAN || fail "the control file did not restore (above)"
restore controlfile from '$CF';
alter database mount;
configure controlfile autobackup off;
configure channel device type disk clear;
configure device type disk parallelism 2;
catalog start with '$SRC/BANK_' noprompt;
catalog start with '$SRC/cf_' noprompt;
RMAN

# 3. the space: each datafile as big as in its newest backup (v$datafile says 0 for a file not here), against $R
NEED=$(echo "select ceil(nvl(sum(b), 0) / 1048576) from (select file#, max(datafile_blocks * block_size)
  keep (dense_rank last order by checkpoint_change#) b from v\$backup_datafile where file# > 0 group by file#);" | val) \
  || fail "the size of the datafiles not read"
[ "${NEED:-0}" -gt 0 ] 2>/dev/null || fail "no datafile in the backups of $SRC (v\$backup_datafile): a level 0 first"
HAVE=$(df -Pm "$R" | awk 'NR == 2 {print $4}')
MEM=$(awk '/MemAvailable/ {print int($2 / 1024)}' /proc/meminfo)
printf '== needs %s MB (+ archived logs, they are deleted as applied); %s has %s MB free; memory %s MB available\n' \
  "$NEED" "$R" "$HAVE" "$MEM"
[ "$MEM" -gt 2500 ] || echo "== little memory: the copy wants about 2 GB (sga 1.5 GB, pga 384 MB)"
if [ "$MODE" = --check ]; then
  if [ "$HAVE" -gt $((NEED * 11 / 10 + 5120)) ]; then echo "== OK: there is room here"
  else echo "== NOT enough room in $R: another disk (RESTORE_DIR=...) or another host"; fi
  drop_copy >/dev/null; exit 0
fi
[ "$HAVE" -gt $((NEED * 11 / 10 + 5120)) ] || fail "not enough room in $R ($HAVE MB, needs $NEED MB and some): --check"

# 4. its own files: the change tracking off (its file is BANK's), no SYNC standby wanted, the online and standby
# logs renamed into $R
echo "alter database disable block change tracking;" | sqlsys >/dev/null
# the protection mode of Data Guard came with the control file (MAXIMUM AVAILABILITY): without a SYNC standby the
# open stops the instance (ORA-16072, on db3). The copy has none: MAXIMUM PERFORMANCE, in its control file only
echo "alter database set standby database to maximize performance;" | sqlsys | grep -E 'ORA-' \
  && fail "its protection mode not changed (above)"
RENAMES=$( { printf 'set heading off feedback off pages 0 lines 600\n'
  printf "select 'alter database rename file '''||member||''' to ''%s/redo_'||group#||'_'||rownum||'.log'';' from v\$logfile;\nexit\n" "$R"; } \
  | sqlsys | grep '^alter database rename file')
[ -n "$RENAMES" ] || fail "no logfile to rename (v\$logfile)"
printf '%s\n' "$RENAMES" | sqlsys | grep -E 'ORA-' && fail "the logs not renamed (above)"

# 5. the restore and the recovery, up to the last archived log in a backup (or RESTORE_UNTIL)
if [ -n "${RESTORE_UNTIL:-}" ]; then
  [[ $RESTORE_UNTIL =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]] || fail "RESTORE_UNTIL: YYYY-MM-DD HH24:MI:SS"
  UNTIL="set until time \"to_date('$RESTORE_UNTIL', 'YYYY-MM-DD HH24:MI:SS')\";"
else
  SEQ=$(echo "select max(sequence#) + 1 from v\$backup_redolog where thread# = 1 and resetlogs_change# = (select resetlogs_change# from v\$database);" | val)
  [[ $SEQ =~ ^[0-9]+$ ]] || fail "no archived log in a backup: a level 0 first"
  UNTIL="set until sequence $SEQ thread 1;"
fi
echo "== $UNTIL"
START=$(date +%s)
rman target / <<RMAN || fail "the restore or the recovery failed (above)"
catalog start with '$SRC/BANK_' noprompt;
catalog start with '$SRC/cf_' noprompt;
run {
  $UNTIL
  set newname for database to new;
  restore database;
  switch datafile all;
  switch tempfile all;
  recover database delete archivelog maxsize 20G;
}
RMAN
# before it opens: every file it names is in $R (none of BANK's)
OUT=$(echo "select count(*) from (select name f from v\$datafile union all select name from v\$tempfile
  union all select member from v\$logfile union all select value from v\$parameter where name = 'control_files')
  where f not like '$R/%';" | val) || fail "its files not read"
[ "$OUT" = 0 ] || fail "$OUT of its files are not in $R: not opened"
echo "alter database open resetlogs;" | sqlsys | grep -E 'ORA-' && fail "it did not open (above)"
echo "== restored and recovered in $(( ($(date +%s) - START) / 60 )) minutes"

# 6. the proof: every PDB opens, its main tables are there and have rows
sqlsys <<'SQL'
whenever sqlerror continue
set lines 200 pages 100 feedback off
alter pluggable database all open;
col name for a12
col open_mode for a12
select name, open_mode from v$pdbs order by con_id;
select to_char(resetlogs_time, 'YYYY-MM-DD HH24:MI:SS') opened_at, to_char(checkpoint_change#) scn from v$database;
SQL
BAD=0
PDBS=$(echo "select listagg(name, ' ') within group (order by con_id) from v\$pdbs where name <> 'PDB\$SEED';" | val) || PDBS=""
for P in $PDBS; do
  LINES=$( { printf 'alter session set container = %s;\nset heading off feedback off pages 0 lines 300 serveroutput on\n' "$P"
    cat <<'SQL'
declare n number; m number;
begin
  for t in (select owner, table_name, column_name from dba_tab_columns
             where (table_name, column_name) in (('BK_ENTRY','ID'),('BK_ACCOUNT','ID'),('MM_DOC','ID'),
                    ('PROPO_TICKET','TICKET_ID'),('EE_ENTRY','ID'),('RV_APPT','ID'),('RV_PAYMENT','ID'),('RV_FILE','ID'))
             order by 1, 2) loop
    execute immediate 'select count(*), max(' || t.column_name || ') from "' || t.owner || '"."' || t.table_name || '"'
      into n, m;
    dbms_output.put_line(rpad(t.owner || '.' || t.table_name, 28) || lpad(n, 10) || ' rows, last id ' || nvl(to_char(m), '-'));
  end loop;
end;
/
exit
SQL
  } | sqlsys 2>&1)
  if grep -q 'ORA-' <<< "$LINES"; then echo "== $P: $(grep -m1 -oE 'ORA-[0-9]+.*' <<< "$LINES")"; BAD=1
  else printf '== %s\n%s\n' "$P" "$(grep -v '^$' <<< "$LINES" | sed 's/^/   /')"; fi
done
[ -n "$PDBS" ] || BAD=1
if [ "$BAD" = 0 ]; then echo "== RESTORE OK: BANK came back from $SRC ($(hostname -s), $(date '+%F %T'))"
else echo "== RESTORE NOT OK: above"; fi

if [ "$MODE" = --keep ]; then
  echo "== the copy left open: ORACLE_SID=BKTEST sqlplus / as sysdba (no listener); then $0 --drop"
else
  drop_copy
fi
exit $BAD
