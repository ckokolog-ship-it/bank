#!/bin/bash
# time_voucher.sh -- on forms1, as oracle: where the seconds of a voucher (BK_VOUCHER) go. Each part on its own:
#   1. the database: each select and each word of the voucher (bk_report), in a new session as the report has it
#   2. the Reports Server: the same voucher through rwservlet, twice (the 1st may start an engine), and showenv
#   3. the engine of the Reports Server: its settings in rwserver.conf (minEngine 0 / maxIdle: an engine started anew)
#
#   ./time_voucher.sh            the last entry
#   ./time_voucher.sh 9421       that one
set -u
cd "$(dirname "$0")" || exit 1
D=${DOMAIN_HOME:-/u01/app/oracle/config/domains/forms_domain}
export TNS_ADMIN=${TNS_ADMIN:-$D/config/fmwconfig}
export NLS_LANG=AMERICAN_GREECE.AL32UTF8
USERID=${USERID:-/@BK_DB}
E=${1:-}
[ -f BK_VOUCHER.xml ] || { echo "== no BK_VOUCHER.xml: python3 mkreports.py"; exit 1; }
KEYS=$(grep -o "voucher_text('[A-Z_0-9]*'" BK_VOUCHER.xml | sed "s/.*('//; s/'//" | sort -u | tr '\n' ' ')

echo "== 1. the database (hundredths of a second: 100 = 1 s)"
sqlplus -s -l "$USERID" <<SQL
set serveroutput on size unlimited feedback off verify off
declare
  e number := nullif('$E', '');
  t0 pls_integer;
  n number;
  s varchar2(4000);
  tot pls_integer := 0;
  procedure took(p varchar2) is
    d pls_integer := dbms_utility.get_time - t0;
  begin
    tot := tot + d;
    dbms_output.put_line(rpad(p, 40) || lpad(d, 6) || case when d >= 50 then '   <== slow' end);
  end;
begin
  if e is null then
    select max(id) into e from bk_entry;
  end if;
  dbms_output.put_line('entry ' || e);
  t0 := dbms_utility.get_time;
  select count(*) into n from table(bk_report.voucher_list(e));
  took('voucher_list');
  t0 := dbms_utility.get_time;
  select count(*) into n from table(bk_report.voucher_list(e)) v, table(bk_report.voucher_rows(v.entry_id)) r;
  took('Q_1 (voucher_list x voucher_rows): ' || n);
  t0 := dbms_utility.get_time;
  select count(*) into n from table(bk_report.voucher_list(e)) v, table(bk_report.attach_rows(v.entry_id)) a;
  took('Q_2 (attach_rows): ' || n);
  t0 := dbms_utility.get_time;
  n := bk_report.attach_count(e);
  took('attach_count');
  for k in (select column_value k from table(sys.odcivarchar2list($(for k in $KEYS; do printf "'%s'," "$k"; done | sed 's/,$//')))) loop
    t0 := dbms_utility.get_time;
    s := bk_report.voucher_text(k.k, e);
    took('voucher_text ' || k.k);
  end loop;
  dbms_output.put_line(rpad('== the database, all', 40) || lpad(tot, 6));
end;
/
exit
SQL

echo "== 2. the Reports Server (seconds)"
URL=$(sqlplus -s -l "$USERID" <<'SQL' | tr -d '[:space:]'
set heading off feedback off pagesize 0
select value from bk_setting where name = 'REPORTS_URL';
exit
SQL
)
if [ -z "$URL" ]; then
  echo "   no REPORTS_URL (db/SET_REPORTS_URL.sql)"
else
  [ -n "$E" ] || E=$(sqlplus -s -l "$USERID" <<'SQL' | tr -d '[:space:]'
set heading off feedback off pagesize 0
select max(id) from bk_entry;
exit
SQL
)
  BASE=${URL%%\?*}
  printf '   showenv (no report)       %s\n' "$(curl -s -o /dev/null -w '%{time_total}' "$BASE/showenv")"
  for i in 1 2; do
    printf '   BK_VOUCHER %s PDF, run %s   %s\n' "$E" "$i" \
      "$(curl -s -o /tmp/time_voucher.pdf -w '%{time_total} (http %{http_code}, %{size_download} bytes)' \
         "$URL&report=BK_VOUCHER.rdf&destype=cache&desformat=PDF&P_ENTRY=$E")"
  done
  printf '   BK_VOUCHER %s HTML         %s\n' "$E" \
    "$(curl -s -o /dev/null -w '%{time_total}' "$URL&report=BK_VOUCHER.rdf&destype=cache&desformat=HTML&P_ENTRY=$E")"
  # (5484 bytes in 0.005 s: no run of an engine is that fast -- a page of an error of Reports, http 200 too. What it is)
  if [ "$(head -c 4 /tmp/time_voucher.pdf 2> /dev/null)" = "%PDF" ]; then
    echo "   (a PDF: $(grep -ac '/Type */Page[^s]' /tmp/time_voucher.pdf) pages)"
  else
    echo "   NOT a PDF -- what the Reports Server sent:"
    sed -e 's/<[^>]*>/ /g' -e 's/&nbsp;/ /g' /tmp/time_voucher.pdf | tr -s ' \t' ' ' | grep -v '^ *$' | head -15 \
      | sed 's/^/     /'
  fi
  echo "   $URL&report=BK_VOUCHER.rdf&destype=cache&desformat=PDF&P_ENTRY=$E"
  rm -f /tmp/time_voucher.pdf
fi

echo "== 3. the engine of the Reports Server (rwserver.conf)"
find "$D" -name rwserver.conf 2> /dev/null | while read -r f; do
  echo "   $f"
  grep -E '<engine |<job |<cache ' "$f" | sed 's/^[[:space:]]*/     /'
done
echo "== the database small and the run slow: the Reports Server (an engine started for it: minEngine=\"1\";"
echo "   PDF much slower than HTML: its fonts). Send all of this back"
