#!/bin/bash
# dr_proof.sh -- the proof of a drill of the DR site (docs/ODIGIES_ERGASTIRIO.md §12), on forms1 as chris: before the
# switchover the data of each application noted (the last id of its main tables, and how many rows up to it); after it,
# on the other site, the same rows asked again: nothing lost. The files of the appointments (X-rays, videos, PDF) read
# too, their first and last 2000 bytes each, and their lengths against what was uploaded: the LOBs came over whole.
#
#   dr_proof save        the note, in ~/.dr_proof (only counts and ids: no data of anyone)
#   dr_proof compare     the same rows now, against the note: OK, or what is missing; and where each database is now
#                        (host, PRIMARY): after dr_switch to-dr, dbdr
#
# dr_switch runs both by itself (save before to-dr, compare after it and after back). Rows written after the note do
# not count (the applications go on writing): only the rows up to the noted id, which must all still be there, the
# same. Through the wallet of the domain, as oracle (/@BK_DB, /@MM_DB, ...: no password); an alias not in the wallet
# (an application not installed): left out, said so. The tests: DR_PROOF_SQLPLUS <alias> (the SQL on its stdin).
set -uo pipefail
die() { echo "== $*" >&2; exit 1; }
MODE=${1:-}
case $MODE in save|compare) ;; *) sed -n '2,15p' "$0"; exit 2 ;; esac
NOTE=${DR_PROOF_FILE:-$HOME/.dr_proof}

# alias:table:id column -- the main tables of each application (rows never deleted by it: cancelled, hidden)
TABLES=(
  BK_DB:bk_entry:id BK_DB:bk_account:id
  MM_DB:mm_doc:id
  PROPO_DB:propo_ticket:ticket_id
  EE_DB:ee_entry:id
  RV_DB:rv_appt:id RV_DB:rv_payment:id RV_DB:rv_file:id
)
# the files of the appointments: the ready ones (not U: an upload not whole yet may be thrown away), their lengths
# as uploaded, as stored, and a hash of their first and last 2000 bytes (read from the LOB: on the standby too)
RV_FILE_EXTRA="nvl(sum(bytes),0) || ':' || nvl(sum(dbms_lob.getlength(content)),0) || ':' ||
  nvl(sum(ora_hash(dbms_lob.substr(content, 2000, 1)) +
      ora_hash(dbms_lob.substr(content, 2000, greatest(1, dbms_lob.getlength(content) - 1999)))), 0)"

if [ -n "${DR_PROOF_SQLPLUS:-}" ]; then
  sql() { "$DR_PROOF_SQLPLUS" "$1"; }
else
  [ "$(hostname -s)" = forms1 ] || die "this is $(hostname): dr_proof runs on forms1 (its wallet)"
  [ "$(id -un)" != root ] || die "as chris, not as root (sudo is asked when needed)"
  OH=$(sudo awk -F: '/^[A-Za-z0-9_]+:\// && $2 != "" {print $2; exit}' /etc/oratab)
  DOMAIN_CFG=/u01/app/oracle/config/domains/forms_domain/config/fmwconfig
  sql() {
    sudo -u oracle env ORACLE_HOME="$OH" TNS_ADMIN="$DOMAIN_CFG" NLS_LANG=AMERICAN_AMERICA.AL32UTF8 \
      "$OH/bin/sqlplus" -s -L "/@$1"
  }
fi
# one value from an alias: the SQL on stdin; its first line of output, or failure (an ORA-, no alias)
ask() {
  local out rc=0
  out=$( { printf 'whenever sqlerror exit failure\nset heading off feedback off pages 0 verify off lines 400\n'; cat
           printf 'exit\n'; } | sql "$1" 2>&1) || rc=1
  if [ $rc -ne 0 ] || grep -qE 'ORA-|SP2-|TNS-' <<< "$out"; then
    grep -oE '(ORA|SP2|TNS)-[0-9]+[^"]*' <<< "$out" | head -1 >&2
    return 1
  fi
  awk 'NF {gsub(/^[ \t]+|[ \t]+$/, ""); print; exit}' <<< "$out"
}
# the fingerprint of a table up to an id: how many rows (and, for the files, their lengths and hashes)
print_of() {
  local alias=$1 table=$2 col=$3 upto=$4 extra="'-'" where=""
  [[ " ${TABLES[*]} " == *" $alias:$table:$col "* && $upto =~ ^[0-9]+$ ]] || { echo "not of dr_proof: $*" >&2; return 1; }
  if [ "$table" = rv_file ]; then extra=$RV_FILE_EXTRA; where=" and status <> 'U'"; fi
  ask "$alias" <<EOF
select count(*) || ':' || $extra from $table where $col <= $upto$where;
EOF
}
where_is() {
  ask "$1" <<'EOF' || echo "?"
select sys_context('userenv', 'server_host') || ' ' || sys_context('userenv', 'database_role') from dual;
EOF
}

declare -A SKIP=()
case $MODE in
save)
  TMP=$(mktemp "$NOTE.XXXXXX") || die "can not write beside $NOTE"
  trap 'rm -f "$TMP"' EXIT
  printf '# dr_proof %s\n' "$(date '+%F %T')" > "$TMP"
  for t in "${TABLES[@]}"; do
    IFS=: read -r alias table col <<< "$t"
    [ -z "${SKIP[$alias]:-}" ] || continue
    if ! upto=$(ask "$alias" <<< "select nvl(max($col), 0) from $table;"); then
      echo "== $alias: left out (not in the wallet, or the application not installed)"; SKIP[$alias]=1; continue
    fi
    fp=$(print_of "$alias" "$table" "$col" "$upto") || die "$alias $table: not read"
    printf '%s %s %s %s %s\n' "$alias" "$table" "$col" "$upto" "$fp" >> "$TMP"
    printf '   %-9s %-13s up to %-10s %s\n' "$alias" "$table" "$upto" "${fp%%:*} rows"
  done
  chmod 600 "$TMP" && mv "$TMP" "$NOTE" && trap - EXIT
  echo "== noted: $NOTE (after the switchover: dr_proof compare)"
  ;;
compare)
  [ -s "$NOTE" ] || die "no note ($NOTE): dr_proof save first, before the switchover"
  echo "== against the note of $(sed -n '1s/^# dr_proof //p' "$NOTE")"
  BAD=0
  declare -A SEEN=()
  while read -r alias table col upto fp; do
    case $alias in ''|'#'*) continue ;; esac
    if [ -z "${SEEN[$alias]:-}" ]; then SEEN[$alias]=1; echo "   $alias: $(where_is "$alias")"; fi
    if ! now=$(print_of "$alias" "$table" "$col" "$upto"); then
      echo "   [!] $alias $table: not read"; BAD=1; continue
    fi
    if [ "$now" = "$fp" ]; then
      printf '   OK  %-9s %-13s %s rows up to %s\n' "$alias" "$table" "${fp%%:*}" "$upto"
    else
      printf '   [!] %-9s %-13s up to %s: %s then, %s now\n' "$alias" "$table" "$upto" "$fp" "$now"; BAD=1
    fi
  done < "$NOTE"
  if [ "$BAD" = 0 ]; then echo "== nothing lost: every noted row there, the files whole"
  else echo "== [!] not the same: above (a file of the appointments: its lengths, as uploaded:as stored:hash)"; exit 1; fi
  ;;
esac
