#!/bin/bash
# fra_check.sh -- the space of the archived logs of BANK (Data Guard: db1, db2, db3, dbdr), as oracle; run every hour
# by a timer of systemd (backup/rman_setup.sh), and by hand (docs/ODIGIES_BACKUP.md §6a):
#
#   sudo -iu oracle /usr/local/bin/fra_check.sh          only reads: what is wrong, [!] and exit 1
#   sudo -iu oracle /usr/local/bin/fra_check.sh --fix    and puts right what is safe to put right
#
# What went wrong in December 2026: the disk of dbdr filled (its archived logs in $ORACLE_HOME/dbs, outside the
# recovery area: log_archive_dest_1 empty; its policy wanted a backup it never sees), its instance stopped, db1 kept
# every log for it until its own recovery area was full: ORA-00257, every application stopped. Asked here:
#   1. the disk of the recovery area: [!] from 85%;
#   2. the recovery area: [!] when what cannot be freed (used - reclaimable) passes 85% of its limit, and when its
#      limit is more than the disk can give (used + free): the disk fills before the database frees anything;
#   3. log_archive_dest_1: USE_DB_RECOVERY_FILE_DEST (empty: the logs can go to $ORACLE_HOME/dbs);
#   4. archived logs in $ORACLE_HOME/dbs: none;
#   5. the policy of RMAN: the primary deletes logs applied on all standby AND in a backup; a standby those applied
#      (it sees no backup: db3 and dbdr have no /backup);
#   6. on the primary: the broker (show configuration: SUCCESS) -- a standby down or behind is seen here.
# --fix: 3 (set), the limit of 2 (lowered to 80% of what the disk can give, never under what is used + 1 GB), 4 and 5
# on a standby (RMAN deletes from $ORACLE_HOME/dbs only the logs the policy allows: applied). Never rm; never the
# policy of the primary loosened; nothing of the broker changed (6 only says).
set -uo pipefail
FIX=
[ "${1:-}" = --fix ] && FIX=1
[ "$(id -un)" = oracle ] || { echo "== as oracle: sudo -iu oracle $(readlink -f "$0") $*" >&2; exit 1; }
export ORACLE_HOME=${ORACLE_HOME:-/u01/app/oracle/product/26ai/dbhome_1}
export ORACLE_SID=${ORACLE_SID:-BANK} PATH=$ORACLE_HOME/bin:$PATH
# the answers of sqlplus, RMAN and dgmgrl in English (they are matched below), whatever the language of the host
export NLS_LANG=AMERICAN_AMERICA.AL32UTF8
H=$(hostname -s)
WARN=0
warn() { echo "== [!] $*"; WARN=$((WARN + 1)); }
ok() { echo "== ok: $*"; }
q() { # one value of sqlplus
  printf 'set heading off feedback off pages 0 lines 400\n%s\n' "$1" | sqlplus -s / as sysdba | sed '/^[[:space:]]*$/d' | head -1 | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}
x() { # one statement of sqlplus, its error shown
  printf 'whenever sqlerror exit failure\nset feedback off\n%s\n' "$1" | sqlplus -s / as sysdba
}

ROLE=$(q 'select database_role from v$database;')
case $ROLE in
  PRIMARY|'PHYSICAL STANDBY') ;;
  *) echo "== [!] $H: BANK does not answer ($(grep -m1 -o 'ORA-[0-9]*' <<<"$ROLE" || echo "$ROLE")): sudo systemctl start oracle-bank"
     logger -t fra_check -p user.warning "$H: BANK does not answer" 2>/dev/null || true
     exit 1 ;;
esac
echo "== $H: BANK $ROLE$([ -n "$FIX" ] && echo ', --fix')"

# 1 and 2: the disk and the recovery area
FRA=$(q 'select name from v$recovery_file_dest;')
read -r LIMIT USED RECL <<<"$(q 'select space_limit || chr(32) || space_used || chr(32) || space_reclaimable from v$recovery_file_dest;')"
if [ -z "$FRA" ] || [ ! -d "$FRA" ] || [ -z "${LIMIT:-}" ]; then
  warn "no recovery area (db_recovery_file_dest: '$FRA')"
else
  read -r AVAIL PCT <<<"$(df -B1 --output=avail,pcent "$FRA" | tail -1 | tr -d '%')"
  G() { echo $(( $1 / 1073741824 )); }
  if [ "$PCT" -ge 85 ]; then warn "the disk of $FRA: $PCT% full ($(G "$AVAIL") GB free)"; else ok "the disk of $FRA: $PCT% ($(G "$AVAIL") GB free)"; fi
  HOLD=$(( (USED - RECL) * 100 / LIMIT ))
  if [ "$HOLD" -ge 85 ]; then
    warn "the recovery area: $HOLD% of $(G "$LIMIT") GB held (used $(G "$USED") GB, reclaimable $(G "$RECL") GB): logs a standby has not received?"
  else
    ok "the recovery area: $HOLD% of $(G "$LIMIT") GB held (used $(G "$USED") GB, reclaimable $(G "$RECL") GB)"
  fi
  CAN=$(( USED + AVAIL ))                               # what the disk can give to the recovery area
  if [ "$LIMIT" -gt $(( CAN * 9 / 10 )) ]; then
    NEW=$(( CAN * 8 / 10 / 1073741824 ))
    if [ -n "$FIX" ] && [ $(( NEW * 1073741824 )) -gt $(( USED + 1073741824 )) ]; then
      x "alter system set db_recovery_file_dest_size = ${NEW}G scope = both;" && ok "the limit of the recovery area: $(G "$LIMIT") -> ${NEW} GB (the disk gives $(G "$CAN") GB)"
    else
      warn "the limit of the recovery area ($(G "$LIMIT") GB) is more than the disk gives ($(G "$CAN") GB): the disk fills first$([ -z "$FIX" ] && echo ' (--fix: '"$NEW"' GB)')"
    fi
  else
    ok "the limit of the recovery area ($(G "$LIMIT") GB) fits the disk ($(G "$CAN") GB)"
  fi
fi

# 3: where the logs are written
D1=$(q "select value from v\$parameter where name = 'log_archive_dest_1';")
if grep -qi 'USE_DB_RECOVERY_FILE_DEST' <<<"$D1"; then
  ok "log_archive_dest_1: $D1"
elif [ -z "$D1" ] && [ -n "$FIX" ]; then
  x "alter system set log_archive_dest_1 = 'LOCATION=USE_DB_RECOVERY_FILE_DEST VALID_FOR=(ALL_LOGFILES,ALL_ROLES)' scope = both;" \
    && ok "log_archive_dest_1 set: LOCATION=USE_DB_RECOVERY_FILE_DEST"
else
  warn "log_archive_dest_1: '${D1}' (not USE_DB_RECOVERY_FILE_DEST$([ -z "$D1" ] && [ -z "$FIX" ] && echo ': --fix sets it'))"
fi

# 5: the policy of RMAN (before 4: the delete of 4 follows it)
POL=$(q "select value from v\$rman_configuration where name = 'ARCHIVELOG DELETION POLICY';")
if [ "$ROLE" = PRIMARY ]; then
  if grep -qi 'APPLIED ON ALL STANDBY BACKED UP' <<<"$POL"; then ok "the policy: $POL"
  else warn "the policy of the primary: '${POL:-none}' (TO APPLIED ON ALL STANDBY BACKED UP 1 TIMES TO DEVICE TYPE DISK: sudo bash ~/rman_setup.sh)"; fi
else
  if [ "$(tr -s ' ' <<<"$POL" | tr a-z A-Z)" = 'TO APPLIED ON ALL STANDBY' ]; then
    ok "the policy: $POL"
  elif [ -n "$FIX" ]; then
    echo 'configure archivelog deletion policy to applied on all standby;' | rman target / | grep -E 'RMAN-|ORA-|new RMAN configuration'
    ok "the policy of the standby: TO APPLIED ON ALL STANDBY"
  else
    warn "the policy of the standby: '${POL:-none}' (it sees no backup: its logs never deleted; --fix: TO APPLIED ON ALL STANDBY)"
  fi
fi

# 4: archived logs left in $ORACLE_HOME/dbs
N=$(find "$ORACLE_HOME/dbs" -maxdepth 1 -name 'arch*' -type f 2>/dev/null | wc -l)
if [ "$N" = 0 ]; then
  ok "no archived logs in $ORACLE_HOME/dbs"
elif [ -n "$FIX" ] && [ "$ROLE" != PRIMARY ]; then
  echo "== $N archived logs in $ORACLE_HOME/dbs: RMAN deletes those the policy allows (applied)"
  rman target / <<RMAN | grep -E 'deleted|RMAN-0813|RMAN-0|ORA-' | tail -5
crosscheck archivelog like '$ORACLE_HOME/dbs/arch%';
delete noprompt expired archivelog like '$ORACLE_HOME/dbs/arch%';
delete noprompt archivelog like '$ORACLE_HOME/dbs/arch%';
RMAN
  N=$(find "$ORACLE_HOME/dbs" -maxdepth 1 -name 'arch*' -type f 2>/dev/null | wc -l)
  [ "$N" = 0 ] && ok "$ORACLE_HOME/dbs: none left" || echo "== $N left in $ORACLE_HOME/dbs (not applied yet: the next run)"
else
  warn "$N archived logs in $ORACLE_HOME/dbs (outside the recovery area: never freed by themselves$([ "$ROLE" != PRIMARY ] && echo '; --fix'))"
fi

# 6: the broker, on the primary
if [ "$ROLE" = PRIMARY ]; then
  CONF=$(dgmgrl -silent / "show configuration" 2>&1)
  ST=$(grep -A1 -i 'Configuration Status' <<<"$CONF" | tail -1 | awk '{print $1}')
  if [ "$ST" = SUCCESS ]; then
    ok "Data Guard: SUCCESS"
  else
    warn "Data Guard: ${ST:-no answer}"
    grep -B1 -E 'ORA-[0-9]+' <<<"$CONF" | sed 's/^/     /'
    echo "     (a standby down: its disk and startup mount there; behind: dgmgrl \"show database <name>\")"
  fi
fi

if [ "$WARN" -gt 0 ]; then
  logger -t fra_check -p user.warning "$H: $WARN warnings (sudo -iu oracle /usr/local/bin/fra_check.sh)" 2>/dev/null || true
  echo "== $H: $WARN [!]"
  exit 1
fi
echo "== $H: all well"
