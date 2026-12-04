-- PY_DEMO_TIME.sql -- hours in and out (PY_TIME) to try: for each employee with a contract in the month of the open
-- day of the bank and no hours in it yet, a month of shifts through py_core.add_time (its checks: out after in, at
-- most 24 hours, never two at once):
--   * Monday to Friday 09:00 - 17:00
--   * every Wednesday an evening 15:00 - 23:00 instead (its last hour of the night: from NIGHT_FROM, 22:00)
--   * the employees of an odd id: every Saturday a night 22:00 - Sunday 06:00 (8 hours of the night, 6 of the Sunday)
--   * the employees of an even id: the first Sunday 08:00 - 16:00 (8 hours of the Sunday)
-- A second run: those with hours in the month are left as they are. Then their hours of the month printed (all, of
-- the night, of Sundays): a regular payroll of the month (type 1) takes the increases of the night and of the
-- Sundays from them (items 120, 125).
--
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@BK_DB @PY_DEMO_TIME.sql
set serveroutput on size unlimited
set feedback off
declare
  d1    date := trunc(bk_core.open_day, 'MM');
  d2    date := add_months(trunc(bk_core.open_day, 'MM'), 1);
  d     date;
  wd    number;            -- 0 Sunday .. 6 Saturday (by 2/1/2000, a Sunday: whatever the language)
  n     number;
  t     number;
  shifts number := 0;
  emps  number := 0;
  first_sunday boolean;
begin
  if sys_context('userenv', 'language') not like '%.AL32UTF8' then
    raise_application_error(-20001, 'Χωρίς NLS_LANG: NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus ... (client: '
                            || sys_context('userenv', 'language') || ')');
  end if;
  for e in (select distinct emp.id, emp.name
            from py_employee emp join py_contract c on c.employee_id = emp.id
            where c.valid_from < d2 and (c.valid_to is null or c.valid_to >= d1)
              and not exists (select 1 from py_time x where x.employee_id = emp.id
                              and x.time_in < d2 and x.time_out > d1)
            order by emp.id) loop
    emps := emps + 1;
    first_sunday := true;
    d := d1;
    while d < d2 loop
      wd := mod(d - date '2000-01-02', 7);
      if wd = 3 then
        t := py_core.add_time(e.id, d + 15 / 24, d + 23 / 24);
        shifts := shifts + 1;
      elsif wd between 1 and 5 then
        t := py_core.add_time(e.id, d + 9 / 24, d + 17 / 24);
        shifts := shifts + 1;
      elsif wd = 6 and mod(e.id, 2) = 1 and d + 1 < d2 then
        t := py_core.add_time(e.id, d + 22 / 24, d + 1 + 6 / 24);
        shifts := shifts + 1;
      elsif wd = 0 and mod(e.id, 2) = 0 and first_sunday then
        t := py_core.add_time(e.id, d + 8 / 24, d + 16 / 24);
        shifts := shifts + 1;
        first_sunday := false;
      end if;
      d := d + 1;
    end loop;
  end loop;
  commit;
  dbms_output.put_line('== ώρες ' || to_char(d1, 'MM/YYYY') || ': ' || shifts || ' βάρδιες σε ' || emps
                       || ' εργαζόμενους (όσοι είχαν ήδη ώρες τον μήνα: όπως ήταν)');
  dbms_output.put_line('   ' || rpad('εργαζόμενος', 28) || lpad('ώρες', 8) || lpad('νύχτας', 8) || lpad('Κυριακής', 10));
  for e in (select distinct emp.id, emp.name from py_employee emp join py_time x on x.employee_id = emp.id
            where x.time_in < d2 and x.time_out > d1 order by emp.id) loop
    dbms_output.put_line('   ' || rpad(e.id || ' ' || e.name, 28)
                         || lpad(to_char(py_core.time_hours(e.id, d1, d2, 'W'), 'FM9990D00'), 8)
                         || lpad(to_char(py_core.time_hours(e.id, d1, d2, 'N'), 'FM9990D00'), 8)
                         || lpad(to_char(py_core.time_hours(e.id, d1, d2, 'S'), 'FM9990D00'), 10));
  end loop;
  select count(*) into n from py_check where what = 'TIME';
  dbms_output.put_line('== PY_CHECK (TIME): ' || n);
end;
/
