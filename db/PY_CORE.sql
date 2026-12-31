-- PY_CORE.sql -- the package of the payroll (PY_TABLES.sql): its formulas checked and calculated, its tax by the
-- scale, its runs (a month of an employer, of a type) calculated and paid through the bank.
--
-- A formula (PY_TYPE_ITEM) may say only:
--   [100]                  the amount of the item 100 of the same type (calculated before it: its order by them)
--   SALARY                 the salary of the contract of the employee (a month), HOURS_WEEK its hours of a week,
--                          CHILDREN its children
--   WORKED_HOURS, NIGHT_HOURS, SUNDAY_HOURS
--                          its hours of the month of the run (PY_TIME): all, of the night, of Sundays
--   OVT_HOURS_YEAR         its hours of overtime of the year before this run (input HOURS of its runs of the year
--                          calculated or paid before it: the limit of the year, P('OVT_LIMIT'))
--   SERVICE_DAYS, SERVICE_YEARS
--                          its days, its whole years of service (from its first contract) at the end of the month
--                          of the run, or at the end of its contract if before it
--   IN_WY('SICK_D')        an input of its runs of its working year (from the last anniversary of its first
--                          contract) calculated or paid before this run: the days of the year already taken
--   SERVICE_CY             the calendar year of its service the run is in (1 that of its first contract, 2 the next ...)
--   CY_MONTHS              its months of service in the calendar year of the run (to its end, or to the end of its
--                          contract): 12 but in the year it came and the year it left
--   IN_Y('LEAVE_D'), IN_Y('LEAVE_D', 3)
--                          an input of its runs of the calendar year before this one (calculated or paid); with a
--                          month: of its runs of the months up to it
--   LAST_Y(615)            the amount of the item 615 in its last run of the same type of the year before (0: none)
--   MONTH                  the month of the run
--   OWED_BACK              what the employee still owes from its runs before this one (calculated or paid): their
--                          nets below 0 (back pay less than before: back deductions, not paid) less what was kept
--                          of it since (the item 260 of its runs, Συμψηφισμός αναδρομικών)
--   IN_12M('MAT_D')        the same of its runs of the 12 months before the month of this run (and of this month,
--                          before it)
--   P('EFKA_ERG')          a parameter of the year of the run (of its model, PY_MODEL_PARAM; else PY_PARAM)
--   C('MK'), C('MK', 1)    a value of the contract of the employee (PY_CONTRACT_VAR); missing: an error, or the
--                          number after it
--   T('BASIC', k1[, k2])   a value of a table of the model (PY_LOOKUP) of the year of the run, by its keys (each a
--                          formula itself: T('BASIC', C('CATEGORY'), C('MK')))
--   IN('HOURS'), IN('RATIO', 1)
--                          what the run gives the employee (PY_RUN_INPUT); not given: 0, or the number after it
--   SCALE('X', x[, key])   a scale of the model (PY_SCALE) of the year of the run on x: each band its rate on the
--                          part of x in it (a tax, a contribution by bands ...); its key (as the children): the last
--                          one up to it
--   BAND('X', x[, key])    the same scale: the rate (or the amount) of the band x is in
--   FMY(x), FMY_AVG(x)     the tax of the year on x by the scale (less its reduction), its average rate
--   numbers, + - * / ( ) , < > =, ROUND LEAST GREATEST ABS TRUNC NVL, CASE WHEN THEN ELSE END AND OR NOT
-- nothing else (no quote, no comment, no name of a table): checked when it is saved, run with bind variables.
create or replace package py_core as
  procedure fail(p_no pls_integer, p_text varchar2);
  -- a parameter of a year (the last one up to it)
  function param(p_name varchar2, p_year number, p_model number default null) return number;
  -- a value of a table of a model (PY_LOOKUP), of the year (the last one up to it), by its keys (from SQL too: T of
  -- the formulas; its name as the formula gives it, after a _)
  function lookup(p_model number, p_year number, p_name varchar2, p_key1 number, p_key2 number default 0)
    return number;
  function lookup_of(p_model number, p_year number, p_name varchar2, p_key1 number, p_key2 number default 0)
    return number;
  -- the models: a new one, its parameters, its tables, its types and its items (what a model needs, all of it as
  -- data: no code)
  -- a scale of a model (PY_SCALE) of the year on an amount: S each band its rate on its part of it, B the rate of
  -- its band (from SQL: SCALE and BAND of the formulas; the name after a _)
  function scale(p_model number, p_year number, p_name varchar2, p_amount number, p_key number default 0,
                 p_kind varchar2 default 'S') return number;
  function scale_of(p_model number, p_year number, p_name varchar2, p_amount number, p_key number default 0)
    return number;
  function band_of(p_model number, p_year number, p_name varchar2, p_amount number, p_key number default 0)
    return number;
  procedure set_scale(p_model number, p_name varchar2, p_year number, p_key number, p_band_from number, p_rate number,
                      p_descr varchar2 default null);
  procedure new_model(p_code number, p_descr varchar2);
  -- a model copied to a new one: its parameters, tables, scales, its types (their codes + p_type_offset) with all
  -- their formulas (each day of them), checked; the new one then changed on its own
  procedure copy_model(p_from number, p_to number, p_descr varchar2, p_type_offset number);
  procedure set_model_param(p_model number, p_name varchar2, p_year number, p_value number, p_descr varchar2 default null,
                            p_source varchar2 default null);
  procedure set_lookup(p_model number, p_name varchar2, p_year number, p_key1 number, p_key2 number, p_value number,
                       p_descr varchar2 default null);
  procedure new_type(p_code number, p_descr varchar2, p_model number, p_net_item number default 900);
  procedure new_item(p_code number, p_descr varchar2, p_kind varchar2);
  -- the tax of a year on an annual amount by the scale of its children, less its reduction (from SQL too)
  -- (an age: the young ones, YOUTH_TO, YOUTH1_AGE, YOUTH1_RATE, YOUTH2_AGE, YOUTH2_RATE -- the bands of the scale
  -- under YOUTH_TO at no more than the rate of their age)
  function fmy_annual(p_amount number, p_year number, p_children number, p_age number default null) return number;
  -- a calculator of a salary of a month: its ΕΦΚΑ of the employee, its tax (its taxable x the pays of a year, the tax
  -- of the year / them), its gross of a net (the least gross of whole cents with that net or more); a rate of the
  -- ΕΦΚΑ of its own (p_rate, % of the employee: another branch), else EFKA_ERG
  function calc_efka(p_year number, p_gross number, p_model number default 1, p_rate number default null) return number;
  function calc_tax(p_year number, p_gross number, p_periods number, p_children number, p_age number default null,
                    p_model number default 1, p_rate number default null) return number;
  function calc_gross(p_year number, p_net number, p_periods number, p_children number, p_age number default null,
                      p_model number default 1, p_rate number default null) return number;
  function fmy_avg(p_amount number, p_year number, p_children number) return number;
  -- (the same for the formulas, the year and the children first: FMY(x), FMY_AVG(x))
  function fmy_of(p_year number, p_children number, p_amount number) return number;
  function fmy_avg_of(p_year number, p_children number, p_amount number) return number;
  -- the formulas: checked (what they say), a type checked whole (each item after what it reads, no circle: SEQ)
  procedure check_formula(p_formula varchar2);
  procedure check_type(p_type_code number);
  procedure set_formula(p_type_code number, p_item_code number, p_formula varchar2, p_valid_from date default null);
  -- a formula put as it is (checked alone, not its type: py_core.check_type after all of them -- a model loaded)
  procedure add_formula(p_type_code number, p_item_code number, p_formula varchar2, p_valid_from date);
  -- the items of a type on a day (those with a formula then)
  function type_items(p_type_code number, p_day date) return number;
  -- the runs: opened (the employees of the employer with a contract in the month), what they are given,
  -- calculated (again while not paid), paid (the net of each into its account: bk_core.transfer)
  function new_run(p_employer_id number, p_year number, p_month number, p_type_code number) return number;
  procedure set_input(p_run_id number, p_employee_id number, p_name varchar2, p_value number);
  procedure calculate(p_run_id number);
  procedure pay(p_run_id number);
  -- the calculator: a type on an employee that is not (no run, nothing saved): its salary, hours of the week,
  -- children, years of service, what the month gives it as 'NAME=value;...' (IN('NAME'); C.NAME a value of its
  -- contract; NIGHT_HOURS, SUNDAY_HOURS, WORKED_HOURS, OVT_HOURS_YEAR, SERVICE_DAYS, SERVICE_CY, CY_MONTHS, OWED_BACK
  -- themselves; IN_Y.NAME, IN_WY.NAME, IN_12M.NAME, LAST_Y.n its runs before: none given, 0). Its payslip as
  -- 'item=amount;...' in the order of the type
  function simulate(p_type_code number, p_year number, p_month number, p_salary number, p_hours_week number,
                    p_children number, p_service_years number, p_inputs varchar2 default null) return varchar2;
  -- the same backwards: the value of p_var (SALARY, or an input) that gives the net p_net (its net item)
  function solve(p_type_code number, p_year number, p_month number, p_salary number, p_hours_week number,
                 p_children number, p_service_years number, p_inputs varchar2, p_var varchar2, p_net number)
    return number;
  -- the employers and the employees (their accounts in the bank: the employer pays from its, each gets its net in
  -- its), the contracts (from a day on: the one before ends the day before)
  function new_employer(p_name varchar2, p_afm varchar2, p_account_id number, p_model number default 1) return number;
  function new_employee(p_employer_id number, p_name varchar2, p_afm varchar2, p_amka varchar2, p_children number,
                        p_account_id number, p_model number default null) return number;
  procedure update_employee(p_employee_id number, p_name varchar2, p_afm varchar2, p_amka varchar2,
                            p_children number);
  procedure set_contract(p_employee_id number, p_valid_from date, p_salary number, p_weekly_hours number default 40);
  -- a value of a contract (none: taken away)
  procedure set_contract_var(p_contract_id number, p_name varchar2, p_value number);
  -- the hours of work: in and out (a date and a time each; a night across midnight), taken away; the hours of an
  -- employee from a day to another (not with it): W all, N of the night (NIGHT_FROM .. NIGHT_TO), S of Sundays
  -- hours in and out (PY-330..333); p_source: of another system (MM:SHIFT:15), once: the one there is given back
  function add_time(p_employee_id number, p_in date, p_out date, p_source varchar2 default null) return number;
  procedure remove_time(p_time_id number);
  function time_hours(p_employee_id number, p_from date, p_to date, p_kind varchar2 default 'W') return number;
  -- (the formula as SQL: its bind variables, for the tests of the formulas)
  function to_sql(p_formula varchar2) return varchar2;
  -- ROUND of the formulas (to_sql: py_core.rnd(:RMODE, ...)), by the rounding of the item: 1 rounded, else cut
  function rnd(p_mode number, p_x number, p_d number default 0) return number deterministic;
  -- the rounding of an item: T cut (TRUNC), R rounded (ROUND)
  procedure set_rounding(p_item_code number, p_rounding varchar2);
end py_core;
/
create or replace package body py_core as
  type t_num is table of number index by varchar2(40);
  type t_formula is record (item_code number, formula varchar2(4000 char), rmode number);
  type t_formulas is table of t_formula index by pls_integer;
  -- (check_type tries each formula with 1s: a value missing of a table then 0, not an error)
  g_try boolean := false;

  procedure fail(p_no pls_integer, p_text varchar2) is
  begin
    raise_application_error(-20300 - p_no, 'PY-' || to_char(300 + p_no) || ': ' || p_text);
  end;

  function param(p_name varchar2, p_year number, p_model number default null) return number is
    v number;
  begin
    if p_model is not null then
      select max(value) keep (dense_rank last order by year) into v
      from py_model_param where model_code = p_model and name = upper(p_name) and year <= p_year;
    end if;
    if v is null then
      select max(value) keep (dense_rank last order by year) into v
      from py_param where name = upper(p_name) and year <= p_year;
    end if;
    if v is null then
      fail(1, 'Δεν υπάρχει η παράμετρος ' || p_name || ' για το ' || p_year);
    end if;
    return v;
  end;

  function lookup(p_model number, p_year number, p_name varchar2, p_key1 number, p_key2 number default 0)
    return number is
    v number;
  begin
    select max(value) keep (dense_rank last order by year) into v
    from py_lookup
    where model_code = p_model and name = upper(p_name) and year <= p_year and key1 = p_key1
      and key2 = nvl(p_key2, 0);
    if v is null and not g_try then
      fail(5, 'Δεν υπάρχει τιμή στον πίνακα ' || upper(p_name) || ' του μοντέλου ' || p_model || ' για ' || p_key1
              || case when nvl(p_key2, 0) <> 0 then ' / ' || p_key2 end || ' (έτος ' || p_year || ')');
    end if;
    return nvl(v, 0);
  end;

  function lookup_of(p_model number, p_year number, p_name varchar2, p_key1 number, p_key2 number default 0)
    return number is
  begin
    return lookup(p_model, p_year, ltrim(p_name, '_'), p_key1, p_key2);
  end;

  function scale(p_model number, p_year number, p_name varchar2, p_amount number, p_key number default 0,
                 p_kind varchar2 default 'S') return number is
    y number;
    k number;
    r number := 0;
    x number := nvl(p_amount, 0);
  begin
    select max(year) into y from py_scale where model_code = p_model and name = upper(p_name) and year <= p_year;
    if y is not null then
      select max(key1) into k from py_scale
      where model_code = p_model and name = upper(p_name) and year = y and key1 <= nvl(p_key, 0);
    end if;
    if k is null then
      if g_try then
        return 0;
      end if;
      fail(6, 'Δεν υπάρχει κλίμακα ' || upper(p_name) || ' του μοντέλου ' || p_model || ' για το ' || p_year
              || case when nvl(p_key, 0) <> 0 then ' (κλειδί ' || p_key || ')' end);
    end if;
    for b in (select band_from, rate, lead(band_from) over (order by band_from) band_to
              from py_scale where model_code = p_model and name = upper(p_name) and year = y and key1 = k
              order by band_from) loop
      if upper(p_kind) = 'B' then
        if x >= b.band_from then
          r := b.rate;
        end if;
      elsif x > b.band_from then
        r := r + b.rate * (least(x, nvl(b.band_to, x)) - b.band_from);
      end if;
    end loop;
    return r;
  end;

  function scale_of(p_model number, p_year number, p_name varchar2, p_amount number, p_key number default 0)
    return number is
  begin
    return scale(p_model, p_year, ltrim(p_name, '_'), p_amount, p_key, 'S');
  end;

  function band_of(p_model number, p_year number, p_name varchar2, p_amount number, p_key number default 0)
    return number is
  begin
    return scale(p_model, p_year, ltrim(p_name, '_'), p_amount, p_key, 'B');
  end;

  function fmy_annual(p_amount number, p_year number, p_children number, p_age number default null) return number is
    y number;
    yto number;
    yrate number;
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
    -- the young ones: the bands under YOUTH_TO at no more than the rate of their age (none for that year: as all)
    if p_age is not null then
      begin
        yto := param('YOUTH_TO', p_year);
        yrate := case when p_age <= param('YOUTH1_AGE', p_year) then param('YOUTH1_RATE', p_year)
                      when p_age <= param('YOUTH2_AGE', p_year) then param('YOUTH2_RATE', p_year) end;
      exception
        when others then
          yrate := null;
      end;
    end if;
    -- each band: its rate on the part of the amount in it
    for b in (select band_from, rate, lead(band_from) over (order by band_from) band_to
              from py_tax_scale where year = y and children = c order by band_from) loop
      if x > b.band_from then
        tax := tax + case when yrate is not null and b.band_from < yto then least(b.rate, yrate) else b.rate end
                     * (least(x, nvl(b.band_to, x)) - b.band_from);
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

  function calc_efka(p_year number, p_gross number, p_model number default 1, p_rate number default null) return number is
  begin
    return round(least(greatest(nvl(p_gross, 0), 0), param('EFKA_CEIL', p_year, p_model))
                 * nvl(p_rate / 100, param('EFKA_ERG', p_year, p_model)), 2);
  end;

  function calc_tax(p_year number, p_gross number, p_periods number, p_children number, p_age number default null,
                    p_model number default 1, p_rate number default null) return number is
    n number := nvl(p_periods, 14);
  begin
    return round(fmy_annual((nvl(p_gross, 0) - calc_efka(p_year, p_gross, p_model, p_rate)) * n, p_year, p_children, p_age)
                 / n, 2);
  end;

  function calc_gross(p_year number, p_net number, p_periods number, p_children number, p_age number default null,
                      p_model number default 1, p_rate number default null) return number is
    lo number := 0;                  -- (cents)
    hi number := round(greatest(nvl(p_net, 0), 0) * 300);
    mid number;
  begin
    while lo < hi loop
      mid := trunc((lo + hi) / 2);
      if mid / 100 - calc_efka(p_year, mid / 100, p_model, p_rate)
         - calc_tax(p_year, mid / 100, p_periods, p_children, p_age, p_model, p_rate)
         >= p_net then
        hi := mid;
      else
        lo := mid + 1;
      end if;
    end loop;
    return lo / 100;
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
    f := regexp_replace(f, q'[IN_WY\('[A-Z][A-Z0-9_]{0,29}'\)]', ' ');
    f := regexp_replace(f, q'[IN_12M\('[A-Z][A-Z0-9_]{0,29}'\)]', ' ');
    f := regexp_replace(f, q'[IN_Y\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]{1,2})?\)]', ' ');
    f := regexp_replace(f, '(^|[^A-Z0-9_])LAST_Y\([0-9]{1,4}\)', '\1 ');
    f := regexp_replace(f, q'[IN\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]+(\.[0-9]+)?)?\)]', ' ');
    f := regexp_replace(f, q'[(^|[^A-Z0-9_])C\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]+(\.[0-9]+)?)?\)]', '\1 ');
    -- (T: its name and the comma after it; its keys and its ) the rest of the formula)
    f := regexp_replace(f, q'[(^|[^A-Z0-9_])T\('[A-Z][A-Z0-9_]{0,29}'\s*,]', '\1 ');
    f := regexp_replace(f, q'[(^|[^A-Z0-9_])(SCALE|BAND)\('[A-Z][A-Z0-9_]{0,29}'\s*,]', '\1 ');
    f := regexp_replace(f, '\[[0-9]{1,4}\]', ' ');
    -- (twice: two words one after the other share the character between them)
    for w in 1 .. 2 loop
      f := regexp_replace(f, '(^|[^A-Z0-9_])(ROUND|LEAST|GREATEST|ABS|TRUNC|NVL|CASE|WHEN|THEN|ELSE|END|AND|OR|NOT'
                             || '|SALARY|HOURS_WEEK|CHILDREN|WORKED_HOURS|NIGHT_HOURS|SUNDAY_HOURS|OVT_HOURS_YEAR'
                             || '|SERVICE_DAYS|SERVICE_YEARS|SERVICE_CY|CY_MONTHS|MONTH|OWED_BACK|FMY_AVG|FMY)'
                             || '([^A-Z0-9_]|$)', '\1 \3');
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
    f := regexp_replace(f, q'[IN_WY\('([A-Z][A-Z0-9_]{0,29})'\)]', ':W_\1');
    f := regexp_replace(f, q'[IN_12M\('([A-Z][A-Z0-9_]{0,29})'\)]', ':Y_\1');
    f := regexp_replace(f, q'[IN_Y\('([A-Z][A-Z0-9_]{0,29})'\s*,\s*([0-9]{1,2})\)]', ':K\2_\1');
    f := regexp_replace(f, q'[IN_Y\('([A-Z][A-Z0-9_]{0,29})'\)]', ':K_\1');
    f := regexp_replace(f, '(^|[^A-Z0-9_])LAST_Y\(([0-9]{1,4})\)', '\1:L_\2');
    f := regexp_replace(f, q'[IN\('([A-Z][A-Z0-9_]{0,29})'\s*,\s*([0-9]+(\.[0-9]+)?)\)]', 'nvl(:N_\1, \2)');
    f := regexp_replace(f, q'[IN\('([A-Z][A-Z0-9_]{0,29})'\)]', 'nvl(:N_\1, 0)');
    -- C('X', d): nvl(:CD_X, d) (missing: d); C('X'): :C_X (missing: an error, in calculate)
    f := regexp_replace(f, q'[(^|[^A-Z0-9_])C\('([A-Z][A-Z0-9_]{0,29})'\s*,\s*([0-9]+(\.[0-9]+)?)\)]',
                        '\1nvl(:CD_\2, \3)');
    f := regexp_replace(f, q'[(^|[^A-Z0-9_])C\('([A-Z][A-Z0-9_]{0,29})'\)]', '\1:C_\2');
    -- T('X', k1, k2): of the model and the year of the run; its name after a _ (no word of the formulas inside it:
    -- SALARY ... below only after something that is not a letter, a digit, a _ or a :)
    f := regexp_replace(f, q'[(^|[^A-Z0-9_])T\('([A-Z][A-Z0-9_]{0,29})'\s*,]',
                        '\1py_core.lookup_of(:MODEL, :YEAR, ''_\2'',');
    f := regexp_replace(f, q'[(^|[^A-Z0-9_])SCALE\('([A-Z][A-Z0-9_]{0,29})'\s*,]',
                        '\1py_core.scale_of(:MODEL, :YEAR, ''_\2'',');
    f := regexp_replace(f, q'[(^|[^A-Z0-9_])BAND\('([A-Z][A-Z0-9_]{0,29})'\s*,]',
                        '\1py_core.band_of(:MODEL, :YEAR, ''_\2'',');
    f := regexp_replace(f, '\[([0-9]{1,4})\]', ':I_\1');
    f := regexp_replace(f, '(^|[^A-Z0-9_:.])ROUND\(', '\1py_core.rnd(:RMODE, ');
    f := regexp_replace(f, '(^|[^A-Z0-9_:])FMY_AVG\(', '\1py_core.fmy_avg_of(:YEAR, :CHILDREN, ');
    f := regexp_replace(f, '(^|[^A-Z0-9_:])FMY\(', '\1py_core.fmy_of(:YEAR, :CHILDREN, ');
    for w in 1 .. 2 loop
      f := regexp_replace(f, '(^|[^A-Z0-9_:])(SALARY|HOURS_WEEK|CHILDREN|WORKED_HOURS|NIGHT_HOURS|SUNDAY_HOURS'
                             || '|OVT_HOURS_YEAR|SERVICE_DAYS|SERVICE_YEARS'
                             || '|SERVICE_CY|CY_MONTHS|MONTH|OWED_BACK)'
                             || '([^A-Z0-9_]|$)', '\1:\2\3');
    end loop;
    return f;
  end;

  function rnd(p_mode number, p_x number, p_d number default 0) return number deterministic is
  begin
    return case when p_mode = 1 then round(p_x, nvl(p_d, 0)) else trunc(p_x, nvl(p_d, 0)) end;
  end;

  procedure set_rounding(p_item_code number, p_rounding varchar2) is
  begin
    if upper(p_rounding) not in ('T', 'R') or p_rounding is null then
      fail(64, 'Στρογγυλοποίηση: T (αποκοπή) ή R (στρογγυλοποίηση)');
    end if;
    update py_item set rounding = upper(p_rounding) where code = p_item_code;
    if sql%rowcount = 0 then
      fail(17, 'Δεν υπάρχει το στοιχείο ' || p_item_code);
    end if;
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
  -- the formulas of a type on a day (of each item the last one from a day up to it; one with no formula: the item
  -- out from then), in their order (each after all of those it reads; one left with nothing to move: a circle);
  -- tried with all of it 1 when p_try (an error of SQL in one: now, not in a payroll)
  function formulas_at(p_type_code number, p_day date, p_try boolean) return t_formulas is
    type t_items is table of varchar2(4000 char) index by pls_integer;
    f t_items;
    r t_formulas;
    done t_num;
    v t_num;
    moved boolean;
    ok boolean;
    k pls_integer;
    ref_ varchar2(10);
    n pls_integer;
    sq varchar2(4000 char);
    bl sys.odcivarchar2list;
    md number;
  begin
    begin
      select model_code into md from py_type where code = p_type_code;
    exception
      when no_data_found then
        fail(16, 'Δεν υπάρχει τύπος μισθοδοσίας ' || p_type_code);
    end;
    for x in (select item_code, formula from (
                select item_code, max(formula) keep (dense_rank last order by valid_from) formula
                from py_type_item where type_code = p_type_code and valid_from <= p_day group by item_code)
              where formula is not null) loop
      f(x.item_code) := x.formula;
    end loop;
    k := f.first;
    while k is not null loop
      if p_try then
        sq := to_sql(f(k));
        bl := binds(sq);
        for i in 1 .. bl.count loop
          v(bl(i)) := 1;
        end loop;
        v(':YEAR') := 9999;
        v(':MODEL') := md;
        begin
          g_try := true;
          v('X') := eval(sq, v);
          g_try := false;
        exception
          when others then
            g_try := false;
            fail(13, 'Ο τύπος του ' || k || ' δεν τρέχει: ' || sqlerrm || ' -- ' || f(k));
        end;
      end if;
      n := 1;
      loop
        ref_ := regexp_substr(f(k), '\[([0-9]{1,4})\]', 1, n, null, 1);
        exit when ref_ is null;
        if not f.exists(to_number(ref_)) then
          fail(14, 'Ο τύπος του ' || k || ' διαβάζει το [' || ref_ || '], που δεν είναι στον τύπο ' || p_type_code
                   || ' στις ' || to_char(p_day, 'DD/MM/YYYY'));
        end if;
        n := n + 1;
      end loop;
      k := f.next(k);
    end loop;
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
            r(r.count + 1).item_code := k;
            r(r.count).formula := f(k);
            select case max(rounding) when 'R' then 1 else 0 end into r(r.count).rmode from py_item where code = k;
            done(to_char(k)) := r.count;
            moved := true;
          end if;
        end if;
        k := f.next(k);
      end loop;
      exit when not moved;
    end loop;
    if r.count < f.count then
      k := f.first;
      while k is not null loop
        if not done.exists(to_char(k)) then
          fail(15, 'Κύκλος στους τύπους του τύπου μισθοδοσίας ' || p_type_code || ': το ' || k
                   || ' διαβάζει (μέσω άλλων) τον εαυτό του');
        end if;
        k := f.next(k);
      end loop;
    end if;
    return r;
  end;

  function type_items(p_type_code number, p_day date) return number is
    n number;
  begin
    select count(*) into n from (
      select max(formula) keep (dense_rank last order by valid_from) formula
      from py_type_item where type_code = p_type_code and valid_from <= p_day group by item_code)
    where formula is not null;
    return n;
  end;

  -- a type whole: on each day one of its formulas starts, its formulas then checked and tried; the order of each
  -- (SEQ: in the formulas of its day)
  procedure check_type(p_type_code number) is
    r t_formulas;
  begin
    for d in (select distinct valid_from from py_type_item where type_code = p_type_code order by valid_from) loop
      r := formulas_at(p_type_code, d.valid_from, true);
      for i in 1 .. r.count loop
        update py_type_item set seq = i
        where type_code = p_type_code and item_code = r(i).item_code and valid_from = d.valid_from;
      end loop;
    end loop;
  end;

  procedure add_formula(p_type_code number, p_item_code number, p_formula varchar2, p_valid_from date) is
  begin
    if p_formula is not null then
      check_formula(p_formula);
    end if;
    merge into py_type_item t
    using (select p_type_code type_code, p_item_code item_code, nvl(trunc(p_valid_from), date '2000-01-01') valid_from
           from dual) s
    on (t.type_code = s.type_code and t.item_code = s.item_code and t.valid_from = s.valid_from)
    when matched then update set t.formula = p_formula, t.seq = null
    when not matched then insert (type_code, item_code, valid_from, formula)
      values (s.type_code, s.item_code, s.valid_from, p_formula);
  end;

  -- a formula of an item of a type from a day on (no day: the last one of the item, or from always); no formula: the
  -- item out of the type from that day (no day: out of it, all its formulas)
  procedure set_formula(p_type_code number, p_item_code number, p_formula varchar2, p_valid_from date default null) is
    d date := trunc(p_valid_from);
    n number;
  begin
    if p_formula is not null then
      check_formula(p_formula);
    end if;
    select count(*) into n from py_item where code = p_item_code;
    if n = 0 then
      fail(17, 'Δεν υπάρχει το στοιχείο ' || p_item_code);
    end if;
    if p_formula is null and d is null then
      delete from py_type_item where type_code = p_type_code and item_code = p_item_code;
    else
      if d is null then
        select nvl(max(valid_from), date '2000-01-01') into d
        from py_type_item where type_code = p_type_code and item_code = p_item_code;
      end if;
      merge into py_type_item t
      using (select p_type_code type_code, p_item_code item_code, d valid_from from dual) s
      on (t.type_code = s.type_code and t.item_code = s.item_code and t.valid_from = s.valid_from)
      when matched then update set t.formula = p_formula
      when not matched then insert (type_code, item_code, valid_from, formula)
        values (s.type_code, s.item_code, s.valid_from, p_formula);
    end if;
    check_type(p_type_code);
  end;

  procedure model_ok(p_model number) is
    n number;
  begin
    select count(*) into n from py_model where code = p_model;
    if n = 0 then
      fail(50, 'Δεν υπάρχει μοντέλο μισθοδοσίας ' || p_model);
    end if;
  end;

  function name_ok(p_name varchar2) return varchar2 is
  begin
    if not regexp_like(upper(p_name), '^[A-Z][A-Z0-9_]{0,29}$') then
      fail(22, 'Όνομα: λατινικά κεφαλαία, ψηφία, _ (' || p_name || ')');
    end if;
    return upper(p_name);
  end;

  procedure new_model(p_code number, p_descr varchar2) is
  begin
    if p_code is null or p_code <> trunc(p_code) or p_code not between 1 and 9999 or trim(p_descr) is null then
      fail(51, 'Μοντέλο: κωδικός 1 - 9999 και περιγραφή');
    end if;
    insert into py_model (code, descr) values (p_code, trim(p_descr));
  exception
    when dup_val_on_index then
      fail(52, 'Υπάρχει ήδη το μοντέλο ' || p_code);
  end;

  procedure copy_model(p_from number, p_to number, p_descr varchar2, p_type_offset number) is
  begin
    model_ok(p_from);
    new_model(p_to, p_descr);
    insert into py_model_param (model_code, name, year, value, descr, source)
    select p_to, name, year, value, descr, source from py_model_param where model_code = p_from;
    insert into py_lookup (model_code, name, year, key1, key2, value, descr)
    select p_to, name, year, key1, key2, value, descr from py_lookup where model_code = p_from;
    insert into py_scale (model_code, name, year, key1, band_from, rate, descr)
    select p_to, name, year, key1, band_from, rate, descr from py_scale where model_code = p_from;
    for t in (select code, descr, net_item from py_type where model_code = p_from order by code) loop
      new_type(t.code + nvl(p_type_offset, 0), t.descr, p_to, t.net_item);
      insert into py_type_item (type_code, item_code, valid_from, formula)
      select t.code + nvl(p_type_offset, 0), item_code, valid_from, formula from py_type_item where type_code = t.code;
      check_type(t.code + nvl(p_type_offset, 0));
    end loop;
  end;

  procedure set_model_param(p_model number, p_name varchar2, p_year number, p_value number, p_descr varchar2 default null,
                            p_source varchar2 default null) is
    nm varchar2(30) := name_ok(p_name);
  begin
    model_ok(p_model);
    if p_year is null or p_value is null then
      fail(53, 'Παράμετρος: έτος και τιμή');
    end if;
    merge into py_model_param t
    using (select p_model model_code, nm name, p_year year from dual) s
    on (t.model_code = s.model_code and t.name = s.name and t.year = s.year)
    when matched then update set t.value = p_value, t.descr = nvl(p_descr, t.descr), t.source = nvl(p_source, t.source)
    when not matched then insert (model_code, name, year, value, descr, source)
      values (s.model_code, s.name, s.year, p_value, p_descr, p_source);
  end;

  procedure set_lookup(p_model number, p_name varchar2, p_year number, p_key1 number, p_key2 number, p_value number,
                       p_descr varchar2 default null) is
    nm varchar2(30) := name_ok(p_name);
  begin
    model_ok(p_model);
    if p_year is null or p_key1 is null then
      fail(54, 'Πίνακας: έτος και κλειδί');
    end if;
    if p_value is null then
      delete from py_lookup where model_code = p_model and name = nm and year = p_year and key1 = p_key1
                              and key2 = nvl(p_key2, 0);
      return;
    end if;
    merge into py_lookup t
    using (select p_model model_code, nm name, p_year year, p_key1 key1, nvl(p_key2, 0) key2 from dual) s
    on (t.model_code = s.model_code and t.name = s.name and t.year = s.year and t.key1 = s.key1 and t.key2 = s.key2)
    when matched then update set t.value = p_value, t.descr = nvl(p_descr, t.descr)
    when not matched then insert (model_code, name, year, key1, key2, value, descr)
      values (s.model_code, s.name, s.year, s.key1, s.key2, p_value, p_descr);
  end;

  procedure set_scale(p_model number, p_name varchar2, p_year number, p_key number, p_band_from number, p_rate number,
                      p_descr varchar2 default null) is
    nm varchar2(30) := name_ok(p_name);
  begin
    model_ok(p_model);
    if p_year is null or p_band_from is null then
      fail(59, 'Κλίμακα: έτος και αρχή κλιμακίου');
    end if;
    if p_rate is null then
      delete from py_scale where model_code = p_model and name = nm and year = p_year and key1 = nvl(p_key, 0)
                             and band_from = p_band_from;
      return;
    end if;
    merge into py_scale t
    using (select p_model model_code, nm name, p_year year, nvl(p_key, 0) key1, p_band_from band_from from dual) s
    on (t.model_code = s.model_code and t.name = s.name and t.year = s.year and t.key1 = s.key1
        and t.band_from = s.band_from)
    when matched then update set t.rate = p_rate, t.descr = nvl(p_descr, t.descr)
    when not matched then insert (model_code, name, year, key1, band_from, rate, descr)
      values (s.model_code, s.name, s.year, s.key1, s.band_from, p_rate, p_descr);
  end;

  procedure new_type(p_code number, p_descr varchar2, p_model number, p_net_item number default 900) is
  begin
    model_ok(p_model);
    if p_code is null or p_code <> trunc(p_code) or p_code not between 1 and 99 or trim(p_descr) is null then
      fail(55, 'Τύπος μισθοδοσίας: κωδικός 1 - 99 και περιγραφή');
    end if;
    insert into py_type (code, descr, model_code, net_item) values (p_code, trim(p_descr), p_model, nvl(p_net_item, 900));
  exception
    when dup_val_on_index then
      fail(56, 'Υπάρχει ήδη ο τύπος μισθοδοσίας ' || p_code);
  end;

  procedure new_item(p_code number, p_descr varchar2, p_kind varchar2) is
  begin
    if p_code is null or p_code <> trunc(p_code) or p_code not between 1 and 9999 or trim(p_descr) is null
       or nvl(upper(p_kind), '-') not in ('E', 'D', 'C', 'I') then
      fail(57, 'Στοιχείο: κωδικός 1 - 9999, περιγραφή, είδος E (αποδοχή), D (κράτηση), C (εισφορά εργοδότη), '
               || 'I (πληροφοριακό)');
    end if;
    insert into py_item (code, descr, kind) values (p_code, trim(p_descr), upper(p_kind));
  exception
    when dup_val_on_index then
      fail(58, 'Υπάρχει ήδη το στοιχείο ' || p_code);
  end;

  procedure account_ok(p_account_id number) is
    n number;
  begin
    select count(*) into n from bk_account where id = p_account_id and status <> 'C';
    if n = 0 then
      fail(40, 'Δεν υπάρχει ανοιχτός λογαριασμός ' || p_account_id);
    end if;
  end;

  function new_employer(p_name varchar2, p_afm varchar2, p_account_id number, p_model number default 1) return number is
    id_ number;
  begin
    if trim(p_name) is null then
      fail(41, 'Ο εργοδότης θέλει όνομα');
    end if;
    account_ok(p_account_id);
    model_ok(nvl(p_model, 1));
    insert into py_employer (name, afm, account_id, model_code) values (trim(p_name), p_afm, p_account_id, nvl(p_model, 1))
    returning id into id_;
    return id_;
  end;

  function new_employee(p_employer_id number, p_name varchar2, p_afm varchar2, p_amka varchar2, p_children number,
                        p_account_id number, p_model number default null) return number is
    id_ number;
    n number;
  begin
    if p_model is not null then
      model_ok(p_model);
    end if;
    select count(*) into n from py_employer where id = p_employer_id;
    if n = 0 then
      fail(42, 'Δεν υπάρχει εργοδότης ' || p_employer_id);
    end if;
    if trim(p_name) is null then
      fail(43, 'Ο εργαζόμενος θέλει ονοματεπώνυμο');
    end if;
    if nvl(p_children, 0) < 0 then
      fail(44, 'Παιδιά: 0 ή περισσότερα');
    end if;
    account_ok(p_account_id);
    insert into py_employee (employer_id, name, afm, amka, children, account_id, model_code)
    values (p_employer_id, trim(p_name), p_afm, p_amka, nvl(p_children, 0), p_account_id, p_model)
    returning id into id_;
    return id_;
  end;

  procedure update_employee(p_employee_id number, p_name varchar2, p_afm varchar2, p_amka varchar2,
                            p_children number) is
  begin
    if trim(p_name) is null then
      fail(43, 'Ο εργαζόμενος θέλει ονοματεπώνυμο');
    end if;
    if nvl(p_children, 0) < 0 then
      fail(44, 'Παιδιά: 0 ή περισσότερα');
    end if;
    update py_employee set name = trim(p_name), afm = p_afm, amka = p_amka, children = nvl(p_children, 0)
    where id = p_employee_id;
    if sql%rowcount = 0 then
      fail(32, 'Δεν υπάρχει εργαζόμενος ' || p_employee_id);
    end if;
  end;

  procedure set_contract(p_employee_id number, p_valid_from date, p_salary number, p_weekly_hours number default 40) is
    n number;
  begin
    if p_valid_from is null or p_salary <= 0 or nvl(p_weekly_hours, 0) <= 0 then
      fail(45, 'Σύμβαση: από πότε, ώρες εβδομάδας πάνω από 0, μισθός (αν δίνεται) πάνω από 0');
    end if;
    begin
      select id into n from py_employee where id = p_employee_id for update;
    exception
      when no_data_found then
        fail(32, 'Δεν υπάρχει εργαζόμενος ' || p_employee_id);
    end;
    select count(*) into n from py_contract where employee_id = p_employee_id and valid_from >= trunc(p_valid_from);
    if n > 0 then
      fail(46, 'Υπάρχει ήδη σύμβαση από ' || to_char(p_valid_from, 'DD/MM/YYYY') || ' ή μετά');
    end if;
    update py_contract set valid_to = trunc(p_valid_from) - 1
    where employee_id = p_employee_id and (valid_to is null or valid_to >= trunc(p_valid_from));
    insert into py_contract (employee_id, valid_from, salary, weekly_hours)
    values (p_employee_id, trunc(p_valid_from), p_salary, p_weekly_hours);
  end;

  procedure set_contract_var(p_contract_id number, p_name varchar2, p_value number) is
    nm varchar2(30) := name_ok(p_name);
    n number;
  begin
    select count(*) into n from py_contract where id = p_contract_id;
    if n = 0 then
      fail(47, 'Δεν υπάρχει σύμβαση ' || p_contract_id);
    end if;
    if p_value is null then
      delete from py_contract_var where contract_id = p_contract_id and name = nm;
      return;
    end if;
    merge into py_contract_var t
    using (select p_contract_id contract_id, nm name from dual) s
    on (t.contract_id = s.contract_id and t.name = s.name)
    when matched then update set t.value = p_value
    when not matched then insert (contract_id, name, value) values (s.contract_id, s.name, p_value);
  end;

  function add_time(p_employee_id number, p_in date, p_out date, p_source varchar2 default null) return number is
    n number;
    id_ number;
  begin
    if trim(p_source) is not null then
      select max(id) into id_ from py_time where source = trim(p_source);
      if id_ is not null then
        return id_;                                      -- (sent again: the one it is)
      end if;
    end if;
    if p_in is null or p_out is null or p_out <= p_in then
      fail(30, 'Η έξοδος μετά την είσοδο (ημερομηνία και ώρα: μια νύχτα, 23:00 έως 06:00 της επόμενης)');
    end if;
    if p_out - p_in > 1 then
      fail(31, 'Πάνω από 24 ώρες μεταξύ εισόδου και εξόδου');
    end if;
    -- (the employee locked: two at once never both in)
    begin
      select id into n from py_employee where id = p_employee_id for update;
    exception
      when no_data_found then
        fail(32, 'Δεν υπάρχει εργαζόμενος ' || p_employee_id);
    end;
    select count(*) into n from py_time
    where employee_id = p_employee_id and time_in < p_out and time_out > p_in;
    if n > 0 then
      fail(33, 'Ο εργαζόμενος είναι ήδη μέσα εκείνες τις ώρες');
    end if;
    insert into py_time (employee_id, time_in, time_out, source) values (p_employee_id, p_in, p_out, trim(p_source))
    returning id into id_;
    return id_;
  end;

  procedure remove_time(p_time_id number) is
  begin
    delete from py_time where id = p_time_id;
    if sql%rowcount = 0 then
      fail(34, 'Δεν υπάρχει η ώρα ' || p_time_id);
    end if;
  end;

  function time_hours(p_employee_id number, p_from date, p_to date, p_kind varchar2 default 'W') return number is
    h number := 0;
    s date;
    e date;
    d date;
    nf number;
    nt number;
  begin
    if upper(p_kind) = 'N' then
      nf := param('NIGHT_FROM', extract(year from p_from));
      nt := param('NIGHT_TO', extract(year from p_from));
    end if;
    for t in (select time_in, time_out from py_time
              where employee_id = p_employee_id and time_in < p_to and time_out > p_from) loop
      s := greatest(t.time_in, p_from);
      e := least(t.time_out, p_to);
      if upper(p_kind) = 'W' then
        h := h + (e - s) * 24;
      elsif upper(p_kind) = 'N' then
        -- each night from the day before: from NIGHT_FROM of a day to NIGHT_TO of the next
        d := trunc(s) - 1;
        while d <= trunc(e) loop
          h := h + greatest(0, least(e, d + 1 + nt / 24) - greatest(s, d + nf / 24)) * 24;
          d := d + 1;
        end loop;
      elsif upper(p_kind) = 'S' then
        -- (a Sunday: 2/1/2000 was one, whatever the language of the session)
        d := trunc(s);
        while d <= trunc(e) loop
          if mod(d - date '2000-01-02', 7) = 0 then
            h := h + greatest(0, least(e, d + 1) - greatest(s, d)) * 24;
          end if;
          d := d + 1;
        end loop;
      else
        fail(35, 'Είδος ωρών: W, N ή S');
      end if;
    end loop;
    return round(h, 2);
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
    md number;
    n number;
  begin
    check_type(p_type_code);
    select model_code into md from py_type where code = p_type_code;
    select count(*) into n from py_employer where id = p_employer_id;
    if n = 0 then
      fail(42, 'Δεν υπάρχει εργοδότης ' || p_employer_id);
    end if;
    insert into py_run (employer_id, year, month, type_code) values (p_employer_id, p_year, p_month, p_type_code)
    returning id into id_;
    -- its employees: those of the model of its type (their own, else that of their employer) with a contract in the
    -- month (the last one of them)
    insert into py_run_emp (run_id, employee_id, contract_id)
    select id_, e.id, max(c.id) keep (dense_rank last order by c.valid_from)
    from py_employee e join py_employer er on er.id = e.employer_id
    join py_contract c on c.employee_id = e.id
    where e.employer_id = p_employer_id and nvl(e.model_code, er.model_code) = md
      and c.valid_from <= d2 and (c.valid_to is null or c.valid_to >= d1)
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
    md number;
    fs t_formulas;
    m1 date := to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD');
    s1 date;
    se date;
    cy date := to_date(r.year || '-01-01', 'YYYY-MM-DD');
    wy date;
  begin
    select model_code into md from py_type where code = r.type_code;
    if r.status = 'P' then
      fail(21, 'Η μισθοδοσία ' || p_run_id || ' έχει πληρωθεί');
    end if;
    check_type(r.type_code);
    -- its formulas: those of the first day of its month
    fs := formulas_at(r.type_code, to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'), false);
    delete from py_result where run_id = p_run_id;
    for e in (select re.employee_id, re.contract_id, c.salary, c.weekly_hours, c.valid_to, emp.children
              from py_run_emp re join py_contract c on c.id = re.contract_id
              join py_employee emp on emp.id = re.employee_id
              where re.run_id = p_run_id order by re.employee_id) loop
      v.delete;
      v(':SALARY') := e.salary;
      v(':HOURS_WEEK') := e.weekly_hours;
      v(':CHILDREN') := e.children;
      v(':MONTH') := r.month;
      v(':YEAR') := r.year;
      v(':MODEL') := md;
      -- the values of its contract: C('X'), C('X', d)
      for x in (select name, value from py_contract_var where contract_id = e.contract_id) loop
        v(':C_' || x.name) := x.value;
        v(':CD_' || x.name) := x.value;
      end loop;
      -- its hours of the month (PY_TIME)
      v(':WORKED_HOURS') := time_hours(e.employee_id, to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'),
                                       add_months(to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'), 1), 'W');
      v(':NIGHT_HOURS') := time_hours(e.employee_id, to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'),
                                      add_months(to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'), 1), 'N');
      v(':SUNDAY_HOURS') := time_hours(e.employee_id, to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'),
                                       add_months(to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'), 1), 'S');
      -- its overtime of the year before this run (its runs of the year calculated or paid before it)
      select nvl(sum(i.value), 0) into a
      from py_run_input i join py_run x on x.id = i.run_id
      where i.employee_id = e.employee_id and i.name = 'HOURS' and x.year = r.year and x.id <> p_run_id
        and x.status in ('C', 'P') and (x.month < r.month or (x.month = r.month and x.id < p_run_id));
      v(':OVT_HOURS_YEAR') := a;
      -- what it owes from its runs before (their nets below 0) less what was kept of it since (the item 260)
      select nvl(sum(case when res.item_code = t.net_item and res.amount < 0 then -res.amount
                          when res.item_code = 260 and res.item_code <> t.net_item then -res.amount else 0 end), 0)
      into a
      from py_result res join py_run x on x.id = res.run_id join py_type t on t.code = x.type_code
      where res.employee_id = e.employee_id and x.id <> p_run_id and x.status in ('C', 'P')
        and (x.year < r.year or (x.year = r.year and (x.month < r.month or (x.month = r.month and x.id < p_run_id))));
      v(':OWED_BACK') := greatest(0, a);
      -- its service: from its first contract to the end of the month (or of its contract, if before it); its
      -- working year from the last anniversary
      select min(valid_from) into s1 from py_contract where employee_id = e.employee_id;
      se := least(add_months(m1, 1), nvl(e.valid_to + 1, add_months(m1, 1)));
      v(':SERVICE_DAYS') := greatest(0, se - s1);
      v(':SERVICE_YEARS') := greatest(0, trunc(months_between(se, s1) / 12));
      wy := add_months(s1, 12 * trunc(months_between(se - 1, s1) / 12));
      -- its calendar year of service, its months of service in the year
      v(':SERVICE_CY') := greatest(0, r.year - extract(year from s1) + 1);
      v(':CY_MONTHS') := greatest(0, months_between(least(add_months(cy, 12), nvl(e.valid_to + 1, add_months(cy, 12))),
                                                    greatest(s1, cy)));
      for i in (select name, value from py_run_input where run_id = p_run_id and employee_id = e.employee_id) loop
        v(':N_' || i.name) := i.value;
      end loop;
      for j in 1 .. fs.count loop
        sq := to_sql(fs(j).formula);
        b := binds(sq);
        for i in 1 .. b.count loop
          if b(i) like ':P\_%' escape '\' and not v.exists(b(i)) then
            v(b(i)) := param(substr(b(i), 4), r.year, md);
          elsif b(i) like ':W\_%' escape '\' and not v.exists(b(i)) then
            -- IN_WY('X'): the input X of its runs of its working year before this one (calculated or paid)
            select nvl(sum(i.value), 0) into a
            from py_run_input i join py_run x on x.id = i.run_id
            where i.employee_id = e.employee_id and i.name = substr(b(i), 4) and x.id <> p_run_id
              and x.status in ('C', 'P')
              and to_date(x.year || '-' || x.month || '-01', 'YYYY-MM-DD') >= trunc(wy, 'MM')
              and (to_date(x.year || '-' || x.month || '-01', 'YYYY-MM-DD') < m1
                   or (x.year = r.year and x.month = r.month and x.id < p_run_id));
            v(b(i)) := a;
          elsif regexp_like(b(i), '^:K[0-9]*_') and not v.exists(b(i)) then
            -- IN_Y('X'[, m]): the input X of its runs of the calendar year before this one (calculated or paid), of
            -- the months up to m (none: 12)
            select nvl(sum(i.value), 0) into a
            from py_run_input i join py_run x on x.id = i.run_id
            where i.employee_id = e.employee_id and i.name = substr(b(i), instr(b(i), '_') + 1) and x.id <> p_run_id
              and x.status in ('C', 'P') and x.year = r.year
              and x.month <= nvl(to_number(regexp_substr(b(i), '^:K([0-9]+)_', 1, 1, null, 1)), 12)
              and (x.month < r.month or (x.month = r.month and x.id < p_run_id));
            v(b(i)) := a;
          elsif regexp_like(b(i), '^:L_[0-9]+$') and not v.exists(b(i)) then
            -- LAST_Y(n): the item n of its last run of the same type of the year before (calculated or paid)
            select nvl(max(res.amount) keep (dense_rank last order by x.month, x.id), 0) into a
            from py_run x join py_result res on res.run_id = x.id
            where x.type_code = r.type_code and x.year = r.year - 1 and x.status in ('C', 'P')
              and res.employee_id = e.employee_id and res.item_code = to_number(substr(b(i), 4));
            v(b(i)) := a;
          elsif b(i) like ':Y\_%' escape '\' and not v.exists(b(i)) then
            -- IN_12M('X'): the input X of its runs of the 12 months before (calculated or paid)
            select nvl(sum(i.value), 0) into a
            from py_run_input i join py_run x on x.id = i.run_id
            where i.employee_id = e.employee_id and i.name = substr(b(i), 4) and x.id <> p_run_id
              and x.status in ('C', 'P')
              and to_date(x.year || '-' || x.month || '-01', 'YYYY-MM-DD') >= add_months(m1, -12)
              and (to_date(x.year || '-' || x.month || '-01', 'YYYY-MM-DD') < m1
                   or (x.year = r.year and x.month = r.month and x.id < p_run_id));
            v(b(i)) := a;
          elsif b(i) like ':C\_%' escape '\' and not v.exists(b(i)) then
            fail(25, 'Μισθοδοσία ' || p_run_id || ', εργαζόμενος ' || e.employee_id || ', στοιχείο ' || fs(j).item_code
                     || ': η σύμβαση ' || e.contract_id || ' δεν έχει τιμή ' || substr(b(i), 4));
          end if;
        end loop;
        begin
          v(':RMODE') := fs(j).rmode;
          a := rnd(fs(j).rmode, nvl(eval(sq, v), 0), 2);
        exception
          when others then
            fail(23, 'Μισθοδοσία ' || p_run_id || ', εργαζόμενος ' || e.employee_id || ', στοιχείο ' || fs(j).item_code
                     || ': ' || sqlerrm);
        end;
        v(':I_' || fs(j).item_code) := a;
        insert into py_result (run_id, employee_id, item_code, amount, formula, seq)
        values (p_run_id, e.employee_id, fs(j).item_code, a, fs(j).formula, j);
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

  -- the calculator (simulate, solve): the values of the employee that is not, as calculate gives them of one
  procedure sim_base(p_type_code number, p_year number, p_month number, p_salary number, p_hours_week number,
                     p_children number, p_service_years number, p_inputs varchar2, v in out nocopy t_num,
                     fs out t_formulas, p_net out number) is
    md number;
    n pls_integer := 1;
    part varchar2(200 char);
    k varchar2(80 char);
    x number;
    y number := nvl(p_service_years, 0);
  begin
    begin
      select model_code, net_item into md, p_net from py_type where code = p_type_code;
    exception
      when no_data_found then
        fail(16, 'Δεν υπάρχει τύπος μισθοδοσίας ' || p_type_code);
    end;
    if p_month not between 1 and 12 or p_year not between 2000 and 9999 then
      fail(61, 'Ο μήνας: 1 έως 12, το έτος: 2000 έως 9999');
    end if;
    if nvl(p_hours_week, 0) <= 0 or nvl(p_salary, 0) < 0 or y < 0 or nvl(p_children, 0) < 0 then
      fail(61, 'Ο μισθός (0 και πάνω), οι ώρες της εβδομάδας (πάνω από 0), τα παιδιά και τα έτη υπηρεσίας (0 και πάνω)');
    end if;
    -- (its order as check_type finds it, without saving it: the calculator also runs in a query)
    fs := formulas_at(p_type_code, to_date(p_year || '-' || p_month || '-01', 'YYYY-MM-DD'), false);
    v.delete;
    v(':SALARY') := p_salary;
    v(':HOURS_WEEK') := p_hours_week;
    v(':CHILDREN') := nvl(p_children, 0);
    v(':MONTH') := p_month;
    v(':YEAR') := p_year;
    v(':MODEL') := md;
    v(':WORKED_HOURS') := 0;
    v(':NIGHT_HOURS') := 0;
    v(':SUNDAY_HOURS') := 0;
    v(':OVT_HOURS_YEAR') := 0;
    v(':OWED_BACK') := 0;
    v(':SERVICE_YEARS') := trunc(y);
    v(':SERVICE_DAYS') := round(y * 365.25);
    v(':SERVICE_CY') := trunc(y) + 1;
    v(':CY_MONTHS') := 12;
    loop
      part := trim(regexp_substr(p_inputs, '[^;]+', 1, n));
      exit when part is null and regexp_substr(p_inputs, '[^;]+', 1, n) is null;
      n := n + 1;
      continue when part is null;
      k := upper(trim(substr(part, 1, instr(part, '=') - 1)));
      begin
        x := to_number(trim(substr(part, instr(part, '=') + 1)), '9999999999999D999999', 'NLS_NUMERIC_CHARACTERS=''.,''');
      exception
        when others then
          x := null;
      end;
      if instr(part, '=') = 0 or x is null
         or not regexp_like(k, '^((C|IN_Y|IN_WY|IN_12M)\.)?[A-Z][A-Z0-9_]{0,29}$|^LAST_Y\.[0-9]{1,4}$') then
        fail(62, 'Τα δεδομένα του μήνα: ΟΝΟΜΑ=αριθμός, χωρισμένα με ; (όχι «' || part || '»)');
      end if;
      if k like 'C.%' then
        v(':C_' || substr(k, 3)) := x;
        v(':CD_' || substr(k, 3)) := x;
      elsif k like 'IN\_Y.%' escape '\' then
        v(':K_' || substr(k, 6)) := x;
        for m in 1 .. 12 loop
          v(':K' || m || '_' || substr(k, 6)) := x;
        end loop;
      elsif k like 'IN\_WY.%' escape '\' then
        v(':W_' || substr(k, 7)) := x;
      elsif k like 'IN\_12M.%' escape '\' then
        v(':Y_' || substr(k, 8)) := x;
      elsif k like 'LAST\_Y.%' escape '\' then
        v(':L_' || substr(k, 8)) := x;
      elsif k in ('WORKED_HOURS', 'NIGHT_HOURS', 'SUNDAY_HOURS', 'OVT_HOURS_YEAR', 'SERVICE_DAYS', 'SERVICE_CY',
                  'CY_MONTHS', 'OWED_BACK') then
        v(':' || k) := x;
      else
        v(':N_' || k) := x;
      end if;
    end loop;
  end;

  -- each item in its order (v: the values of sim_base; after it, also :I_ of each item)
  procedure sim_run(p_type_code number, fs t_formulas, v in out nocopy t_num) is
    sq varchar2(4000 char);
    b sys.odcivarchar2list;
  begin
    for j in 1 .. fs.count loop
      sq := to_sql(fs(j).formula);
      b := binds(sq);
      for i in 1 .. b.count loop
        if not v.exists(b(i)) then
          if b(i) like ':P\_%' escape '\' then
            v(b(i)) := param(substr(b(i), 4), v(':YEAR'), v(':MODEL'));
          elsif b(i) like ':C\_%' escape '\' then
            fail(25, 'Στοιχείο ' || fs(j).item_code || ': θέλει την τιμή της σύμβασης ' || substr(b(i), 4)
                     || ' (C.' || substr(b(i), 4) || '=... στα δεδομένα του μήνα)');
          elsif regexp_like(b(i), '^:(W|Y|L|K[0-9]*)_') then
            v(b(i)) := 0;
          end if;
        end if;
      end loop;
      begin
        v(':RMODE') := fs(j).rmode;
        v(':I_' || fs(j).item_code) := rnd(fs(j).rmode, nvl(eval(sq, v), 0), 2);
      exception
        when others then
          fail(23, 'Τύπος ' || p_type_code || ', στοιχείο ' || fs(j).item_code || ': ' || sqlerrm);
      end;
    end loop;
  end;

  function simulate(p_type_code number, p_year number, p_month number, p_salary number, p_hours_week number,
                    p_children number, p_service_years number, p_inputs varchar2 default null) return varchar2 is
    v t_num;
    fs t_formulas;
    net number;
    r varchar2(32767);
  begin
    sim_base(p_type_code, p_year, p_month, p_salary, p_hours_week, p_children, p_service_years, p_inputs, v, fs, net);
    sim_run(p_type_code, fs, v);
    for j in 1 .. fs.count loop
      r := r || case when j > 1 then ';' end || fs(j).item_code || '='
           || to_char(v(':I_' || fs(j).item_code), 'TM9', 'NLS_NUMERIC_CHARACTERS=''.,''');
    end loop;
    return r;
  end;

  function solve(p_type_code number, p_year number, p_month number, p_salary number, p_hours_week number,
                 p_children number, p_service_years number, p_inputs varchar2, p_var varchar2, p_net number)
    return number is
    base t_num;
    v t_num;
    fs t_formulas;
    net number;
    var varchar2(40) := case when upper(p_var) = 'SALARY' then ':SALARY' else ':N_' || upper(p_var) end;
    lo number := 0;                  -- (cents)
    hi number;
    mid number;
    function net_at(c number) return number is
    begin
      v := base;
      v(var) := c / 100;
      sim_run(p_type_code, fs, v);
      return case when v.exists(':I_' || net) then v(':I_' || net) else 0 end;
    end;
  begin
    if not regexp_like(upper(p_var), '^[A-Z][A-Z0-9_]{0,29}$') then
      fail(62, 'Το ποσό που ψάχνεται: SALARY ή ένα όνομα δεδομένου του μήνα');
    end if;
    sim_base(p_type_code, p_year, p_month, nvl(p_salary, 0), p_hours_week, p_children, p_service_years, p_inputs,
             base, fs, net);
    if nvl(p_net, 0) <= 0 then
      return 0;
    end if;
    hi := round(p_net * 200);
    for i in 1 .. 20 loop
      exit when net_at(hi) >= p_net;
      if i = 20 then
        fail(63, 'Δεν βρέθηκε ποσό που να δίνει καθαρά ' || p_net || ' με τον τύπο ' || p_type_code);
      end if;
      hi := hi * 2;
    end loop;
    while lo < hi loop
      mid := trunc((lo + hi) / 2);
      if net_at(mid) >= p_net then
        hi := mid;
      else
        lo := mid + 1;
      end if;
    end loop;
    return lo / 100;
  end;
end py_core;
/

-- the check of the payroll: a row here is something that does not add up. Empty: in each calculated run not yet
-- paid each employee all the items of its type as it is now (a paid one keeps the items and formulas it was paid
-- with: its type may change after it), its net its earnings less its deductions, a paid net what went into its
-- account; each type checked (its order); an employee of a run not yet paid of the model of its type, TIME: no
-- two hours of an employee at once
create or replace view py_check as
select 'ITEMS' what, re.run_id || '/' || re.employee_id ref, 'items ' || count(res.item_code) || ', of its type '
       || py_core.type_items(r.type_code, to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD')) detail
from py_run r join py_run_emp re on re.run_id = r.id
left join py_result res on res.run_id = re.run_id and res.employee_id = re.employee_id
where r.status = 'C'
group by re.run_id, re.employee_id, r.type_code, r.year, r.month
having count(res.item_code) <> py_core.type_items(r.type_code, to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'))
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
from py_type_item ti where ti.seq is null and ti.formula is not null
union all
select 'TIME', to_char(a.id) || '/' || b.id, 'employee ' || a.employee_id || ': in at the same time, '
       || to_char(a.time_in, 'YYYY-MM-DD HH24:MI') || ' and ' || to_char(b.time_in, 'YYYY-MM-DD HH24:MI')
from py_time a join py_time b on b.employee_id = a.employee_id and b.id > a.id
                              and b.time_in < a.time_out and b.time_out > a.time_in
union all
select 'MODEL', re.run_id || '/' || re.employee_id, 'the model of its type ' || t.model_code || ', of the employee '
       || nvl(e.model_code, er.model_code)
from py_run r join py_type t on t.code = r.type_code
join py_run_emp re on re.run_id = r.id
join py_employee e on e.id = re.employee_id
join py_employer er on er.id = e.employer_id
where r.status <> 'P' and nvl(e.model_code, er.model_code) <> t.model_code;

-- the payslip: each item of an employee in a run, in the order of its calculation
create or replace view py_payslip_v as
select r.id run_id, r.year, r.month, r.type_code, t.descr type_descr, er.name employer, emp.id employee_id,
       emp.name employee, emp.afm, res.item_code, i.descr item_descr, i.kind, res.amount,
       -- (its order in its calculation; of before it: that of the item in its type)
       nvl(res.seq, (select max(ti.seq) from py_type_item ti
                     where ti.type_code = r.type_code and ti.item_code = res.item_code)) seq, res.formula
from py_run r join py_type t on t.code = r.type_code
join py_employer er on er.id = r.employer_id
join py_result res on res.run_id = r.id
join py_employee emp on emp.id = res.employee_id
join py_item i on i.code = res.item_code;
