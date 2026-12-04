-- PY_DEMO.sql -- a payroll to try: an employer (a customer of the bank, a business account with money in it), 3
-- employees (their accounts), their contracts; in the month of the open day of the bank a regular payroll for all,
-- overtime for one, a bonus for another; calculated, their payslips printed, paid (the net into their accounts);
-- PY_CHECK and BK_CHECK after them (both 0). Again: another employer, the same.
--
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@BK_DB @PY_DEMO.sql
set serveroutput on size unlimited
set feedback off
declare
  d     date := bk_core.open_day;
  y     number := extract(year from bk_core.open_day);
  m     number := extract(month from bk_core.open_day);
  er    number;
  acc   number;
  e     number;
  type t_ids is table of number index by pls_integer;
  emp   t_ids;
  r1    number;
  r2    number;
  r3    number;
  n     number;
  sat   date;
  procedure slip(p_run number) is
  begin
    for s in (select employee_id, employee, type_descr, item_code, item_descr, kind, amount
              from py_payslip_v where run_id = p_run order by employee_id, seq) loop
      dbms_output.put_line('   ' || rpad(s.employee, 22) || rpad(s.type_descr, 12) || lpad(s.item_code, 4) || ' '
                           || rpad(s.item_descr, 22) || s.kind || lpad(to_char(s.amount, 'FM999G990D00'), 12));
    end loop;
  end;
begin
  if sys_context('userenv', 'language') not like '%.AL32UTF8' then
    raise_application_error(-20001, 'Χωρίς NLS_LANG: NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus ... (client: '
                            || sys_context('userenv', 'language') || ')');
  end if;
  bk_core.set_branch_context('0001');
  -- the employer: its business account, the money of the payroll in it
  e := bk_core.new_customer('Εργοδότης Δοκιμής Μισθοδοσίας (lab)');
  acc := bk_core.open_account('BUS', e);
  n := bk_core.deposit(acc, 20000, 'Κεφάλαιο μισθοδοσίας (lab)');
  insert into py_employer (name, account_id) values ('Εργοδότης Δοκιμής Μισθοδοσίας (lab)', acc) returning id into er;
  -- its employees: their accounts, their contracts (salary of a month)
  for i in 1 .. 3 loop
    e := bk_core.new_customer(case i when 1 then 'Μαρία Εργαζόμενη (lab)' when 2 then 'Νίκος Εργαζόμενος (lab)'
                                     else 'Ελένη Εργαζόμενη (lab)' end);
    acc := bk_core.open_account('CUR', e);
    insert into py_employee (employer_id, name, children, account_id)
    values (er, case i when 1 then 'Μαρία Εργαζόμενη' when 2 then 'Νίκος Εργαζόμενος' else 'Ελένη Εργαζόμενη' end,
            i - 1, acc)
    returning id into emp(i);
    insert into py_contract (employee_id, valid_from, salary)
    values (emp(i), trunc(d, 'YYYY'), case i when 1 then 1200 when 2 then 1850 else 3400 end);
  end loop;
  -- the hours of the 1st: a night from the first Saturday of the month, 23:00, to the Sunday, 06:00 (7 hours of the
  -- night, 6 of them of the Sunday: its increase in its regular payroll); the Saturday by 1/1/2000, one
  sat := trunc(d, 'MM') + mod(7 - mod(trunc(d, 'MM') - date '2000-01-01', 7), 7);
  n := py_core.add_time(emp(1), sat + 23 / 24, sat + 1 + 6 / 24);
  -- the month: regular for all, overtime apart (5 hours of υπερεργασία, 10 of overtime) for the 2nd, a bonus (500) for the 3rd
  r1 := py_core.new_run(er, y, m, 1);
  r2 := py_core.new_run(er, y, m, 2);
  py_core.set_input(r2, emp(2), 'HOURS', 10);
  py_core.set_input(r2, emp(2), 'HOURS_UE', 5);
  delete from py_run_emp where run_id = r2 and employee_id <> emp(2);
  r3 := py_core.new_run(er, y, m, 3);
  py_core.set_input(r3, emp(3), 'AMOUNT', 500);
  delete from py_run_emp where run_id = r3 and employee_id <> emp(3);
  for r in (select column_value id from table(sys.odcinumberlist(r1, r2, r3))) loop
    py_core.calculate(r.id);
    dbms_output.put_line('== μισθοδοσία ' || r.id);
    slip(r.id);
    py_core.pay(r.id);
  end loop;
  commit;
  select count(*) into n from py_check;
  dbms_output.put_line('== PY_CHECK: ' || n || case when n = 0 then ' -- όλα συμφωνούν' else ' διαφορές:' end);
  for c in (select what, ref, detail from py_check where rownum <= 20) loop
    dbms_output.put_line('   ' || c.what || ' ' || c.ref || ': ' || c.detail);
  end loop;
  select count(*) into n from bk_check;
  dbms_output.put_line('== BK_CHECK: ' || n);
end;
/
