-- PY_DEMO_MM.sql -- the staff of the mini market (lab) in the payroll: its employer «Mini market (lab)» (a customer of
-- the bank, a business account with the money of the payroll), its 9 people as employees (each a customer with an
-- account for the net), a contract each from 1/1 of the year of the open day (a cashier 950, a manager 1.250, the
-- administrator 1.600, 40 hours a week: ΕΝΔΕΙΚΤΙΚΑ, the lab). Again: nothing twice (by the names); a contract
-- already there stays. At the end the file /tmp/mm_py_map.sql: each user of the mini market and its employee
-- (mm_py.set_emp), to run in the database of the mini market. docs/ODIGIES_MISTHODOSIA_TYPOI.md §1.
--
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@BK_DB @PY_DEMO_MM.sql
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@MM_DB @/tmp/mm_py_map.sql
set serveroutput on size unlimited
set feedback off verify off
whenever sqlerror exit failure
declare
  y     number := extract(year from bk_core.open_day);
  er    number;
  acc   number;
  cu    number;
  emp   number;
  n     number;
  type t_p is record (username varchar2(30), name varchar2(100), salary number);
  type t_ps is table of t_p;
  ps    t_ps := t_ps(
    t_p('anna.r', 'Άννα Ρ. (lab)', 950), t_p('chris', 'chris (lab)', 1600), t_p('dimitra.r', 'Δήμητρα Ρ. (lab)', 950),
    t_p('eleni.a', 'Ελένη Α. (lab)', 950), t_p('giorgos.r', 'Γιώργος Ρ. (lab)', 950),
    t_p('katerina.a', 'Κατερίνα Α. (lab)', 1250), t_p('maria.k', 'Μαρία Κ. (lab)', 950),
    t_p('nikos.r', 'Νίκος Ρ. (lab)', 1250), t_p('petros.k', 'Πέτρος Κ. (lab)', 1250));
begin
  if sys_context('userenv', 'language') not like '%.AL32UTF8' then
    raise_application_error(-20001, 'Χωρίς NLS_LANG: NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus ...');
  end if;
  bk_core.set_branch_context('0001');
  -- the employer: once
  begin
    select id into er from py_employer where name = 'Mini market (lab)';
    dbms_output.put_line('== ο εργοδότης Mini market (lab): ' || er || ' (υπήρχε)');
  exception
    when no_data_found then
      cu := bk_core.new_customer('Mini market (lab)');
      acc := bk_core.open_account('BUS', cu);
      n := bk_core.deposit(acc, 30000, 'Κεφάλαιο μισθοδοσίας (lab)');
      er := py_core.new_employer('Mini market (lab)', null, acc, 1);
      dbms_output.put_line('== ο εργοδότης Mini market (lab): ' || er || ' (νέος, μοντέλο 1, 30.000 στον λογαριασμό)');
  end;
  -- its people: once each, a contract from 1/1 if it has none
  for k in 1 .. ps.count loop
    begin
      select id into emp from py_employee where employer_id = er and name = ps(k).name;
    exception
      when no_data_found then
        cu := bk_core.new_customer(ps(k).name);
        acc := bk_core.open_account('CUR', cu);
        emp := py_core.new_employee(er, ps(k).name, null, null, 0, acc);
    end;
    select count(*) into n from py_contract where employee_id = emp;
    if n = 0 then
      py_core.set_contract(emp, to_date(y || '-01-01', 'YYYY-MM-DD'), ps(k).salary, 40);
    end if;
    dbms_output.put_line('   ' || rpad(ps(k).username, 12) || lpad(emp, 6) || '  ' || ps(k).name);
  end loop;
  commit;
end;
/
-- each user of the mini market and its employee: a file for its database
set heading off pagesize 0 linesize 300 trimspool on termout off
spool /tmp/mm_py_map.sql
select 'set serveroutput on feedback off' from dual;
select 'begin mm_py.set_emp(''' || u.username || ''', ' || e.id || ', ''' || replace(e.name, ' (lab)') || '''); '
       || 'dbms_output.put_line(''   ' || rpad(u.username, 12) || ' -> ' || e.id || '''); '
       || 'exception when others then dbms_output.put_line(''   [!] ' || u.username || ': '' || sqlerrm); end;'
       || chr(10) || '/'
from py_employee e
join (select 'anna.r' username, 'Άννα Ρ. (lab)' name from dual union all select 'chris', 'chris (lab)' from dual
      union all select 'dimitra.r', 'Δήμητρα Ρ. (lab)' from dual union all select 'eleni.a', 'Ελένη Α. (lab)' from dual
      union all select 'giorgos.r', 'Γιώργος Ρ. (lab)' from dual union all select 'katerina.a', 'Κατερίνα Α. (lab)' from dual
      union all select 'maria.k', 'Μαρία Κ. (lab)' from dual union all select 'nikos.r', 'Νίκος Ρ. (lab)' from dual
      union all select 'petros.k', 'Πέτρος Κ. (lab)' from dual) u on u.name = e.name
join py_employer r on r.id = e.employer_id and r.name = 'Mini market (lab)'
order by u.username;
select 'commit;' from dual;
select 'prompt == οι ταμίες του mini market και οι εργαζόμενοί τους στη μισθοδοσία: έτοιμο' from dual;
select 'exit' from dual;
spool off
set termout on
prompt == /tmp/mm_py_map.sql: τώρα NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@MM_DB @/tmp/mm_py_map.sql
exit
