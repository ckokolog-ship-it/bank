-- PY_CORE.sql -- the package of the payroll (PY_TABLES.sql): its formulas checked and calculated, its tax by the
-- scale, its runs (a month of an employer, of a type) calculated and paid through the bank.
--
-- A formula (PY_TYPE_ITEM) may say only:
--   [100]                  the amount of the item 100 of the same type (calculated before it: its order by them)
--   SALARY                 the salary of the contract of the employee (a month), HOURS_WEEK its hours of a week,
--                          CHILDREN its children
--   P('EFKA_ERG')          a parameter of the year of the run (PY_PARAM)
--   IN('HOURS'), IN('RATIO', 1)
--                          what the run gives the employee (PY_RUN_INPUT); not given: 0, or the number after it
--   FMY(x), FMY_AVG(x)     the tax of the year on x by the scale (less its reduction), its average rate
--   numbers, + - * / ( ) , < > =, ROUND LEAST GREATEST ABS TRUNC NVL, CASE WHEN THEN ELSE END AND OR NOT
-- nothing else (no quote, no comment, no name of a table): checked when it is saved, run with bind variables.
create or replace package py_core as
  procedure fail(p_no pls_integer, p_text varchar2);
  -- a parameter of a year (the last one up to it)
  function param(p_name varchar2, p_year number) return number;
  -- the tax of a year on an annual amount by the scale of its children, less its reduction (from SQL too)
  function fmy_annual(p_amount number, p_year number, p_children number) return number;
  function fmy_avg(p_amount number, p_year number, p_children number) return number;
  -- (the same for the formulas, the year and the children first: FMY(x), FMY_AVG(x))
  function fmy_of(p_year number, p_children number, p_amount number) return number;
  function fmy_avg_of(p_year number, p_children number, p_amount number) return number;
  -- the formulas: checked (what they say), a type checked whole (each item after what it reads, no circle: SEQ)
  procedure check_formula(p_formula varchar2);
  procedure check_type(p_type_code number);
  procedure set_formula(p_type_code number, p_item_code number, p_formula varchar2);
  -- the runs: opened (the employees of the employer with a contract in the month), what they are given,
  -- calculated (again while not paid), paid (the net of each into its account: bk_core.transfer)
  function new_run(p_employer_id number, p_year number, p_month number, p_type_code number) return number;
  procedure set_input(p_run_id number, p_employee_id number, p_name varchar2, p_value number);
  procedure calculate(p_run_id number);
  procedure pay(p_run_id number);
  -- (the formula as SQL: its bind variables, for the tests of the formulas)
  function to_sql(p_formula varchar2) return varchar2;
end py_core;
/
create or replace package body py_core as
  type t_num is table of number index by varchar2(40);

  procedure fail(p_no pls_integer, p_text varchar2) is
  begin
    raise_application_error(-20300 - p_no, 'PY-' || to_char(300 + p_no) || ': ' || p_text);
  end;

  function param(p_name varchar2, p_year number) return number is
    v number;
  begin
    select max(value) keep (dense_rank last order by year) into v
    from py_param where name = upper(p_name) and year <= p_year;
    if v is null then
      fail(1, 'Δεν υπάρχει η παράμετρος ' || p_name || ' για το ' || p_year);
    end if;
    return v;
  end;

  function fmy_annual(p_amount number, p_year number, p_children number) return number is
    y number;
    c number;
    tax number := 0;
    red number;
    cmax number;
    x number := nvl(p_amount, 0);
  begin
    if x <= 0 then
      return 0;
    end if;
    select max(year) into y from py_tax_scale where year <= p_year;
    if y is null then
      fail(2, 'Δεν υπάρχει κλίμακα φόρου για το ' || p_year);
    end if;
    select max(children) into c from py_tax_scale where year = y and children <= greatest(nvl(p_children, 0), 0);
    -- each band: its rate on the part of the amount in it
    for b in (select band_from, rate, lead(band_from) over (order by band_from) band_to
              from py_tax_scale where year = y and children = c order by band_from) loop
      if x > b.band_from then
        tax := tax + b.rate * (least(x, nvl(b.band_to, x)) - b.band_from);
      end if;
    end loop;
    -- the reduction by the children (more than the last row: FMY_RED_EXTRA each), less FMY_RED_PCT of the amount
    -- over FMY_RED_FROM
    select max(children) into cmax from py_tax_reduction where year = y;
    select amount into red from py_tax_reduction
    where year = y and children = least(greatest(nvl(p_children, 0), 0), cmax);
    if nvl(p_children, 0) > cmax then
      red := red + (p_children - cmax) * param('FMY_RED_EXTRA', p_year);
    end if;
    red := greatest(0, red - greatest(0, x - param('FMY_RED_FROM', p_year)) * param('FMY_RED_PCT', p_year));
    return round(greatest(0, tax - red), 2);
  exception
    when no_data_found then
      fail(2, 'Δεν υπάρχει μείωση φόρου για το ' || p_year);
  end;

  function fmy_avg(p_amount number, p_year number, p_children number) return number is
  begin
    return case when nvl(p_amount, 0) > 0 then fmy_annual(p_amount, p_year, p_children) / p_amount else 0 end;
  end;

  function fmy_of(p_year number, p_children number, p_amount number) return number is
  begin
    return fmy_annual(p_amount, p_year, p_children);
  end;

  function fmy_avg_of(p_year number, p_children number, p_amount number) return number is
  begin
    return fmy_avg(p_amount, p_year, p_children);
  end;

  -- what a formula may say: all of it taken away piece by piece, nothing must be left
  procedure check_formula(p_formula varchar2) is
    f varchar2(4000 char) := upper(p_formula);
  begin
    if p_formula is null or trim(p_formula) is null then
      fail(10, 'Κενός τύπος');
    end if;
    if instr(f, '--') > 0 or instr(f, '/*') > 0 or instr(f, ';') > 0 then
      fail(11, 'Ο τύπος δεν δέχεται σχόλια ή ;: ' || p_formula);
    end if;
    f := regexp_replace(f, q'[P\('[A-Z][A-Z0-9_]{0,29}'\)]', ' ');
    f := regexp_replace(f, q'[IN\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]+(\.[0-9]+)?)?\)]', ' ');
    f := regexp_replace(f, '\[[0-9]{1,4}\]', ' ');
    -- (twice: two words one after the other share the character between them)
    for w in 1 .. 2 loop
      f := regexp_replace(f, '(^|[^A-Z0-9_])(ROUND|LEAST|GREATEST|ABS|TRUNC|NVL|CASE|WHEN|THEN|ELSE|END|AND|OR|NOT'
                             || '|SALARY|HOURS_WEEK|CHILDREN|FMY_AVG|FMY)([^A-Z0-9_]|$)', '\1 \3');
    end loop;
    f := regexp_replace(f, '[0-9]+(\.[0-9]+)?', ' ');
    f := regexp_replace(f, '[-+*/(),<>=[:space:]]', '');
    if f is not null then
      fail(12, 'Ο τύπος έχει κάτι που δεν επιτρέπεται («' || substr(f, 1, 30) || '»): ' || p_formula);
    end if;
  end;

  -- the formula as SQL: [100] :I_100, P('X') :P_X, IN('X', d) nvl(:N_X, d), SALARY :SALARY ..., FMY(x) a function
  -- of the package with the year and the children
  function to_sql(p_formula varchar2) return varchar2 is
    f varchar2(4000 char) := upper(p_formula);
  begin
    check_formula(p_formula);
    f := regexp_replace(f, q'[P\('([A-Z][A-Z0-9_]{0,29})'\)]', ':P_\1');
    f := regexp_replace(f, q'[IN\('([A-Z][A-Z0-9_]{0,29})'\s*,\s*([0-9]+(\.[0-9]+)?)\)]', 'nvl(:N_\1, \2)');
    f := regexp_replace(f, q'[IN\('([A-Z][A-Z0-9_]{0,29})'\)]', 'nvl(:N_\1, 0)');
    f := regexp_replace(f, '\[([0-9]{1,4})\]', ':I_\1');
    f := regexp_replace(f, '(^|[^A-Z0-9_:])FMY_AVG\(', '\1py_core.fmy_avg_of(:YEAR, :CHILDREN, ');
    f := regexp_replace(f, '(^|[^A-Z0-9_:])FMY\(', '\1py_core.fmy_of(:YEAR, :CHILDREN, ');
    for w in 1 .. 2 loop
      f := regexp_replace(f, '(^|[^A-Z0-9_:])(SALARY|HOURS_WEEK|CHILDREN)([^A-Z0-9_]|$)', '\1:\2\3');
    end loop;
    return f;
  end;

  -- the binds of a formula as SQL: each name once
  function binds(p_sql varchar2) return sys.odcivarchar2list is
    r sys.odcivarchar2list := sys.odcivarchar2list();
    n pls_integer := 1;
    b varchar2(40);
    seen t_num;
  begin
    loop
      b := regexp_substr(p_sql, ':[A-Z][A-Z0-9_]*', 1, n);
      exit when b is null;
      if not seen.exists(b) then
        seen(b) := 1;
        r.extend;
        r(r.count) := b;
      end if;
      n := n + 1;
    end loop;
    return r;
  end;

  -- the value of a formula: its binds from the values given (items, inputs, parameters, the contract)
  function eval(p_sql varchar2, v t_num) return number is
    c integer := dbms_sql.open_cursor;
    b sys.odcivarchar2list := binds(p_sql);
    r number;
    n integer;
  begin
    dbms_sql.parse(c, 'select ' || p_sql || ' from dual', dbms_sql.native);
    for i in 1 .. b.count loop
      dbms_sql.bind_variable(c, b(i), case when v.exists(b(i)) then v(b(i)) end);
    end loop;
    dbms_sql.define_column(c, 1, r);
    n := dbms_sql.execute_and_fetch(c);
    dbms_sql.column_value(c, 1, r);
    dbms_sql.close_cursor(c);
    return r;
  exception
    when others then
      if dbms_sql.is_open(c) then
        dbms_sql.close_cursor(c);
      end if;
      raise;
  end;

  -- a type whole: each formula checked and tried, the items it reads of the same type, its order after them
  procedure check_type(p_type_code number) is
    type t_items is table of varchar2(4000 char) index by pls_integer;
    f t_items;
    done t_num;
    v t_num;
    s pls_integer := 0;
    moved boolean;
    ok boolean;
    k pls_integer;
    ref_ varchar2(10);
    n pls_integer;
    sq varchar2(4000 char);
  begin
    for x in (select item_code, formula from py_type_item where type_code = p_type_code) loop
      f(x.item_code) := upper(x.formula);
      sq := to_sql(x.formula);
      -- tried with all of it 1, of the last year (an error of SQL in it: now, not in a payroll)
      for i in 1 .. binds(sq).count loop
        v(binds(sq)(i)) := 1;
      end loop;
      v(':YEAR') := 9999;
      begin
        v('X') := eval(sq, v);
      exception
        when others then
          fail(13, 'Ο τύπος του ' || x.item_code || ' δεν τρέχει: ' || sqlerrm || ' -- ' || x.formula);
      end;
      n := 1;
      loop
        ref_ := regexp_substr(f(x.item_code), '\[([0-9]{1,4})\]', 1, n, null, 1);
        exit when ref_ is null;
        select count(*) into k from py_type_item where type_code = p_type_code and item_code = to_number(ref_);
        if k = 0 then
          fail(14, 'Ο τύπος του ' || x.item_code || ' διαβάζει το [' || ref_ || '], που δεν είναι στον τύπο '
                   || p_type_code);
        end if;
        n := n + 1;
      end loop;
    end loop;
    -- the order: an item after all of those it reads; one left with nothing to move: a circle
    loop
      moved := false;
      k := f.first;
      while k is not null loop
        if not done.exists(to_char(k)) then
          ok := true;
          n := 1;
          loop
            ref_ := regexp_substr(f(k), '\[([0-9]{1,4})\]', 1, n, null, 1);
            exit when ref_ is null;
            if not done.exists(to_char(to_number(ref_))) then
              ok := false;
            end if;
            n := n + 1;
          end loop;
          if ok then
            s := s + 1;
            done(to_char(k)) := s;
            update py_type_item set seq = s where type_code = p_type_code and item_code = k;
            moved := true;
          end if;
        end if;
        k := f.next(k);
      end loop;
      exit when not moved;
    end loop;
    k := f.first;
    while k is not null loop
      if not done.exists(to_char(k)) then
        fail(15, 'Κύκλος στους τύπους του τύπου μισθοδοσίας ' || p_type_code || ': το ' || k
                 || ' διαβάζει (μέσω άλλων) τον εαυτό του');
      end if;
      k := f.next(k);
    end loop;
  end;

  procedure set_formula(p_type_code number, p_item_code number, p_formula varchar2) is
  begin
    check_formula(p_formula);
    merge into py_type_item t
    using (select p_type_code type_code, p_item_code item_code from dual) s
    on (t.type_code = s.type_code and t.item_code = s.item_code)
    when matched then update set t.formula = p_formula
    when not matched then insert (type_code, item_code, formula) values (s.type_code, s.item_code, p_formula);
    check_type(p_type_code);
  end;

  function run_row(p_run_id number) return py_run%rowtype is
    r py_run%rowtype;
  begin
    select * into r from py_run where id = p_run_id;
    return r;
  exception
    when no_data_found then
      fail(20, 'Δεν υπάρχει μισθοδοσία ' || p_run_id);
  end;

  function new_run(p_employer_id number, p_year number, p_month number, p_type_code number) return number is
    id_ number;
    d1 date := to_date(p_year || '-' || p_month || '-01', 'YYYY-MM-DD');
    d2 date := last_day(to_date(p_year || '-' || p_month || '-01', 'YYYY-MM-DD'));
  begin
    check_type(p_type_code);
    insert into py_run (employer_id, year, month, type_code) values (p_employer_id, p_year, p_month, p_type_code)
    returning id into id_;
    -- its employees: those with a contract in the month (the last one of them)
    insert into py_run_emp (run_id, employee_id, contract_id)
    select id_, e.id, max(c.id) keep (dense_rank last order by c.valid_from)
    from py_employee e join py_contract c on c.employee_id = e.id
    where e.employer_id = p_employer_id and c.valid_from <= d2 and (c.valid_to is null or c.valid_to >= d1)
    group by e.id;
    return id_;
  end;

  procedure set_input(p_run_id number, p_employee_id number, p_name varchar2, p_value number) is
  begin
    if run_row(p_run_id).status = 'P' then
      fail(21, 'Η μισθοδοσία ' || p_run_id || ' έχει πληρωθεί');
    end if;
    if not regexp_like(upper(p_name), '^[A-Z][A-Z0-9_]{0,29}$') then
      fail(22, 'Όνομα εισόδου: λατινικά κεφαλαία, ψηφία, _ (' || p_name || ')');
    end if;
    merge into py_run_input t
    using (select p_run_id run_id, p_employee_id employee_id, upper(p_name) name from dual) s
    on (t.run_id = s.run_id and t.employee_id = s.employee_id and t.name = s.name)
    when matched then update set t.value = p_value
    when not matched then insert (run_id, employee_id, name, value) values (s.run_id, s.employee_id, s.name, p_value);
  end;

  procedure calculate(p_run_id number) is
    r py_run%rowtype := run_row(p_run_id);
    v t_num;
    sq varchar2(4000 char);
    b sys.odcivarchar2list;
    a number;
  begin
    if r.status = 'P' then
      fail(21, 'Η μισθοδοσία ' || p_run_id || ' έχει πληρωθεί');
    end if;
    check_type(r.type_code);
    delete from py_result where run_id = p_run_id;
    for e in (select re.employee_id, c.salary, c.weekly_hours, emp.children
              from py_run_emp re join py_contract c on c.id = re.contract_id
              join py_employee emp on emp.id = re.employee_id
              where re.run_id = p_run_id order by re.employee_id) loop
      v.delete;
      v(':SALARY') := e.salary;
      v(':HOURS_WEEK') := e.weekly_hours;
      v(':CHILDREN') := e.children;
      v(':YEAR') := r.year;
      for i in (select name, value from py_run_input where run_id = p_run_id and employee_id = e.employee_id) loop
        v(':N_' || i.name) := i.value;
      end loop;
      for t in (select item_code, formula from py_type_item where type_code = r.type_code order by seq) loop
        sq := to_sql(t.formula);
        b := binds(sq);
        for i in 1 .. b.count loop
          if b(i) like ':P\_%' escape '\' and not v.exists(b(i)) then
            v(b(i)) := param(substr(b(i), 4), r.year);
          end if;
        end loop;
        begin
          a := round(nvl(eval(sq, v), 0), 2);
        exception
          when others then
            fail(23, 'Μισθοδοσία ' || p_run_id || ', εργαζόμενος ' || e.employee_id || ', στοιχείο ' || t.item_code
                     || ': ' || sqlerrm);
        end;
        v(':I_' || t.item_code) := a;
        insert into py_result (run_id, employee_id, item_code, amount, formula)
        values (p_run_id, e.employee_id, t.item_code, a, t.formula);
      end loop;
    end loop;
    update py_run set status = 'C' where id = p_run_id;
  end;

  procedure pay(p_run_id number) is
    r py_run%rowtype := run_row(p_run_id);
    acc number;
    td varchar2(60 char);
    e_ number;
  begin
    if r.status <> 'C' then
      fail(24, 'Η μισθοδοσία ' || p_run_id || ': πρώτα υπολογισμός (κατάσταση ' || r.status || ')');
    end if;
    select account_id into acc from py_employer where id = r.employer_id;
    select descr into td from py_type where code = r.type_code;
    for x in (select re.employee_id, emp.account_id, res.amount
              from py_run_emp re join py_employee emp on emp.id = re.employee_id
              join py_type t on t.code = r.type_code
              join py_result res on res.run_id = re.run_id and res.employee_id = re.employee_id
                                and res.item_code = t.net_item
              where re.run_id = p_run_id and re.entry_id is null and res.amount > 0
              order by re.employee_id) loop
      e_ := bk_core.transfer(acc, x.account_id, x.amount,
                             'Μισθοδοσία ' || td || ' ' || lpad(r.month, 2, '0') || '/' || r.year, null, 'WEB');
      update py_run_emp set entry_id = e_ where run_id = p_run_id and employee_id = x.employee_id;
    end loop;
    update py_run set status = 'P' where id = p_run_id;
  end;
end py_core;
/

-- the check of the payroll: a row here is something that does not add up. Empty: in each calculated run each
-- employee all the items of its type, its net its earnings less its deductions, a paid net what went into its
-- account; each type checked (its order)
create or replace view py_check as
select 'ITEMS' what, re.run_id || '/' || re.employee_id ref, 'items ' || count(res.item_code) || ', of its type '
       || (select count(*) from py_type_item ti where ti.type_code = r.type_code) detail
from py_run r join py_run_emp re on re.run_id = r.id
left join py_result res on res.run_id = re.run_id and res.employee_id = re.employee_id
where r.status in ('C', 'P')
group by re.run_id, re.employee_id, r.type_code
having count(res.item_code) <> (select count(*) from py_type_item ti where ti.type_code = r.type_code)
union all
select 'NET', re.run_id || '/' || re.employee_id,
       'net ' || n.amount || ', earnings ' || nvl(sum(case when i.kind = 'E' then res.amount end), 0)
       || ' less deductions ' || nvl(sum(case when i.kind = 'D' then res.amount end), 0)
from py_run r join py_type t on t.code = r.type_code
join py_run_emp re on re.run_id = r.id
join py_result n on n.run_id = re.run_id and n.employee_id = re.employee_id and n.item_code = t.net_item
join py_result res on res.run_id = re.run_id and res.employee_id = re.employee_id
join py_item i on i.code = res.item_code
where r.status in ('C', 'P')
group by re.run_id, re.employee_id, n.amount
having n.amount <> nvl(sum(case when i.kind = 'E' then res.amount end), 0)
                   - nvl(sum(case when i.kind = 'D' then res.amount end), 0)
union all
select 'PAID', re.run_id || '/' || re.employee_id,
       'net ' || n.amount || ', into its account ' || nvl(sum(l.credit), 0)
from py_run r join py_type t on t.code = r.type_code
join py_run_emp re on re.run_id = r.id
join py_employee emp on emp.id = re.employee_id
join py_result n on n.run_id = re.run_id and n.employee_id = re.employee_id and n.item_code = t.net_item
left join bk_line l on l.entry_id = re.entry_id and l.account_id = emp.account_id
where r.status = 'P' and n.amount > 0
group by re.run_id, re.employee_id, n.amount
having n.amount <> nvl(sum(l.credit), 0)
union all
select 'TYPE', to_char(ti.type_code) || '/' || ti.item_code, 'not checked (py_core.check_type)'
from py_type_item ti where ti.seq is null;

-- the payslip: each item of an employee in a run, in the order of its type
create or replace view py_payslip_v as
select r.id run_id, r.year, r.month, r.type_code, t.descr type_descr, er.name employer, emp.id employee_id,
       emp.name employee, emp.afm, res.item_code, i.descr item_descr, i.kind, res.amount, ti.seq, res.formula
from py_run r join py_type t on t.code = r.type_code
join py_employer er on er.id = r.employer_id
join py_result res on res.run_id = r.id
join py_employee emp on emp.id = res.employee_id
join py_item i on i.code = res.item_code
left join py_type_item ti on ti.type_code = r.type_code and ti.item_code = res.item_code;
