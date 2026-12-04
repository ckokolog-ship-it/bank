-- PY_DEMO.sql -- a payroll to try: an employer (a customer of the bank, a business account with money in it), 3
-- employees (their accounts), their contracts; in the month of the open day of the bank a regular payroll for all,
-- overtime for one, a bonus for another; calculated, their payslips printed, paid (the net into their accounts);
-- PY_CHECK and BK_CHECK after them (both 0). Again: another employer, the same. Then a second model (the
-- structure of the public sector, its numbers ενδεικτικά): its employer, 2 employees, a regular payroll; it
-- copied once (model 3: a scale of its own, a formula from the next year).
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

-- A second model: the structure of a payroll of the public sector (ενιαίο μισθολόγιο: a basic salary by category
-- and step, a family allowance by the children, 12 salaries a year), all of it as data -- its numbers ΕΝΔΕΙΚΤΙΚΑ
-- (not of the law: to be set from the law before they are used). Its employer, 2 employees with no salary in their
-- contracts: their category (KAT 1 ΠΕ, 3 ΔΕ) and their step (MK) instead; a regular payroll, paid, the checks
declare
  d     date := bk_core.open_day;
  y     number := extract(year from bk_core.open_day);
  m     number := extract(month from bk_core.open_day);
  er    number;
  acc   number;
  e     number;
  emp   number;
  con   number;
  r     number;
  n     number;
begin
  bk_core.set_branch_context('0001');
  select count(*) into n from py_model where code = 2;
  if n = 0 then
    py_core.new_model(2, 'Δημόσιο – ενιαίο μισθολόγιο (παράδειγμα δομής)');
  end if;
  select count(*) into n from py_item where code = 170;
  if n = 0 then
    py_core.new_item(170, 'Οικογενειακή παροχή', 'E');
  end if;
  -- its parameters over those of all (ενδεικτικά), its table of the basic salary (ενδεικτικά)
  py_core.set_model_param(2, 'EFKA_ERG', 2026, 0.1112, 'Εισφορές υπαλλήλου (ενδεικτικά)', 'ΕΝΔΕΙΚΤΙΚΟ -- όχι του νόμου');
  py_core.set_model_param(2, 'EFKA_ERGOD', 2026, 0.1333, 'Εισφορές Δημοσίου (ενδεικτικά)', 'ΕΝΔΕΙΚΤΙΚΟ -- όχι του νόμου');
  py_core.set_model_param(2, 'FAM_CHILD', 2026, 50, 'Οικογενειακή παροχή ανά παιδί (ενδεικτικά)', 'ΕΝΔΕΙΚΤΙΚΟ -- όχι του νόμου');
  py_core.set_model_param(2, 'PAYS_YEAR', 2026, 12, 'Μισθοί του έτους', 'ΕΝΔΕΙΚΤΙΚΟ -- όχι του νόμου');
  for k in 1 .. 3 loop
    py_core.set_lookup(2, 'BASIKOS', 2026, 1, k, 1092 + (k - 1) * 46, 'ΠΕ, ΜΚ ' || k || ' (ενδεικτικά)');
    py_core.set_lookup(2, 'BASIKOS', 2026, 3, k, 858 + (k - 1) * 39, 'ΔΕ, ΜΚ ' || k || ' (ενδεικτικά)');
  end loop;
  -- its regular payroll (type 11): its formulas
  select count(*) into n from py_type where code = 11;
  if n = 0 then
    py_core.new_type(11, 'Τακτική (Δημόσιο)', 2);
    insert into py_type_item (type_code, item_code, formula)
    select 11, v.i, v.f from (values
      (100, q'[T('BASIKOS', C('KAT'), C('MK'))]'),
      (170, q'[CHILDREN * P('FAM_CHILD')]'),
      (200, q'[[100] + [170]]'),
      (210, q'[[200]]'),
      (310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
      (320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
      (350, q'[[200] - [310]]'),
      (400, q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
      (900, q'[[200] - [310] - [400]]'),
      (910, q'[[200] + [320]]')
    ) v (i, f);
    py_core.check_type(11);
  end if;
  -- its employer (model 2), its employees: a category and a step in their contracts, no salary
  e := bk_core.new_customer('Φορέας Δοκιμής Δημοσίου (lab)');
  acc := bk_core.open_account('BUS', e);
  n := bk_core.deposit(acc, 10000, 'Πίστωση μισθοδοσίας (lab)');
  er := py_core.new_employer('Φορέας Δοκιμής Δημοσίου (lab)', null, acc, 2);
  for i in 1 .. 2 loop
    e := bk_core.new_customer(case i when 1 then 'Γιώργος Υπάλληλος (lab)' else 'Άννα Υπάλληλος (lab)' end);
    acc := bk_core.open_account('CUR', e);
    emp := py_core.new_employee(er, case i when 1 then 'Γιώργος Υπάλληλος' else 'Άννα Υπάλληλος' end, null, null,
                                i, acc);
    py_core.set_contract(emp, trunc(d, 'YYYY'), null);
    select max(id) into con from py_contract where employee_id = emp;
    py_core.set_contract_var(con, 'KAT', case i when 1 then 1 else 3 end);
    py_core.set_contract_var(con, 'MK', case i when 1 then 3 else 2 end);
  end loop;
  r := py_core.new_run(er, y, m, 11);
  py_core.calculate(r);
  dbms_output.put_line('== μισθοδοσία ' || r || ' (μοντέλο 2, ενδεικτικά ποσά)');
  for s in (select employee, type_descr, item_code, item_descr, kind, amount
            from py_payslip_v where run_id = r order by employee_id, seq) loop
    dbms_output.put_line('   ' || rpad(s.employee, 22) || rpad(s.type_descr, 18) || lpad(s.item_code, 4) || ' '
                         || rpad(s.item_descr, 22) || s.kind || lpad(to_char(s.amount, 'FM999G990D00'), 12));
  end loop;
  py_core.pay(r);
  commit;
  select count(*) into n from py_check;
  dbms_output.put_line('== PY_CHECK: ' || n);
  for c in (select what, ref, detail from py_check where rownum <= 20) loop
    dbms_output.put_line('   ' || c.what || ' ' || c.ref || ': ' || c.detail);
  end loop;
  select count(*) into n from bk_check;
  dbms_output.put_line('== BK_CHECK: ' || n);
end;
/

-- The model 2 copied (once): model 3, its type 21; in it the family allowance by a scale of the model (50 for each
-- child: SCALE('FAM', CHILDREN)) and from the next year a formula of its own (from a day on); its types checked on
-- each day; what it has printed
declare
  n number;
  y number := extract(year from bk_core.open_day);
begin
  select count(*) into n from py_model where code = 3;
  if n = 0 then
    py_core.copy_model(2, 3, 'Δημόσιο – αντίγραφο του 2 (δοκιμή)', 10);
    py_core.set_scale(3, 'FAM', 2026, 0, 0, 50, 'ανά παιδί (ενδεικτικά)');
    py_core.set_formula(21, 170, q'[SCALE('FAM', CHILDREN)]');
    py_core.set_formula(21, 170, q'[SCALE('FAM', CHILDREN) + BAND('FAM', CHILDREN)]', to_date((y + 1) || '-01-01', 'YYYY-MM-DD'));
    commit;
  end if;
  dbms_output.put_line('== μοντέλο 3 (αντίγραφο του 2), τύπος 21');
  for f in (select item_code, valid_from, formula, seq from py_type_item where type_code = 21
            order by valid_from, seq) loop
    dbms_output.put_line('   ' || to_char(f.valid_from, 'DD/MM/YYYY') || lpad(f.item_code, 5) || lpad(f.seq, 4) || '  '
                         || f.formula);
  end loop;
  select count(*) into n from py_check;
  dbms_output.put_line('== PY_CHECK: ' || n);
end;
/
