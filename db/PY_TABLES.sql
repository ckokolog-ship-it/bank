-- PY_TABLES.sql -- the payroll (PY_*), in the schema of the bank: its employers and employees are customers of the
-- bank, it pays the net into their accounts with bk_core.transfer (an entry, a voucher, BK_CHECK as always).
--
-- All of it by parameters, in models:
--   * PY_MODEL       a model of payroll (the private sector with ΕΦΚΑ, the public sector, a company with its own
--                    agreement ...): its types and their formulas, its own parameters (PY_MODEL_PARAM: over those of
--                    PY_PARAM), its tables of values (PY_LOOKUP: a salary by category and step ...). An employer has
--                    one; an employee another one if it is not that of its employer
--   * PY_CONTRACT    the agreement on the pay of an employee (its salary, from when to when): all starts from it;
--                    PY_CONTRACT_VAR its other values, as many as its model needs (a category, a step, years ...)
--   * PY_ITEM        the items (a number and a description): earnings, deductions, contributions of the employer,
--                    and those for information (gross, taxable, net)
--   * PY_TYPE        the types of payroll (regular, overtime, bonus, Christmas, Easter, leave allowance); each its
--                    own calculation: PY_TYPE_ITEM, a formula for each of its items (py_core checks it: what it may
--                    say, the order from what each one reads, no circle)
--   * PY_PARAM       the parameters of a year (ΕΦΚΑ, its ceiling, the tax of a bonus, the increase of the gifts ...)
--   * PY_TAX_SCALE   the scale of the tax of a year by the children, PY_TAX_REDUCTION its reduction
--   * PY_RUN         a payroll of a month of an employer, of a type (a month: as many as needed); PY_RUN_INPUT what
--                    a month gives an employee (hours of overtime, the amount of a bonus, the ratio of a gift);
--                    PY_RESULT the amounts of each item, with the formula they came from
-- A second run is safe: what exists stays (UNINSTALL.sql removes everything).

create table if not exists py_model (
  code        number(4)     constraint py_model_pk primary key,
  descr       varchar2(100 char) not null
);
insert into py_model (code, descr)
select 1, 'Ιδιωτικός τομέας – ΕΦΚΑ' from dual where not exists (select 1 from py_model where code = 1);
commit;

create table if not exists py_param (
  name        varchar2(30)  not null,
  year        number(4)     not null,
  value       number        not null,
  descr       varchar2(200 char),
  source      varchar2(400 char),            -- where it was taken from (to be checked)
  constraint py_param_pk primary key (name, year)
);

-- the parameters of a model: over those of PY_PARAM of the same name (for it only)
create table if not exists py_model_param (
  model_code  number(4)     not null constraint py_model_param_model_fk references py_model,
  name        varchar2(30)  not null,
  year        number(4)     not null,
  value       number        not null,
  descr       varchar2(200 char),
  source      varchar2(400 char),
  constraint py_model_param_pk primary key (model_code, name, year)
);

-- the tables of values of a model: a value by one key or two (numbers: a category 1 2 3 ..., a step ...), of a year
-- on (the last one up to the year of the run); T('NAME', key1[, key2]) of the formulas
create table if not exists py_lookup (
  model_code  number(4)     not null constraint py_lookup_model_fk references py_model,
  name        varchar2(30)  not null,
  year        number(4)     not null,
  key1        number        not null,
  key2        number        default 0 not null,
  value       number        not null,
  descr       varchar2(200 char),
  constraint py_lookup_pk primary key (model_code, name, year, key1, key2)
);

create table if not exists py_tax_scale (
  year        number(4)     not null,
  children    number(2)     not null,        -- (more children than the last row: the last row)
  band_from   number(12,2)  not null,        -- the band from this amount (of the year) up to the next one
  rate        number(6,4)   not null,        -- 0.09 = 9%
  constraint py_tax_scale_pk primary key (year, children, band_from)
);

create table if not exists py_tax_reduction (
  year        number(4)     not null,
  children    number(2)     not null,        -- (more: the last row and PY_PARAM FMY_RED_EXTRA for each one more)
  amount      number(12,2)  not null,
  constraint py_tax_reduction_pk primary key (year, children)
);

-- the scales of a model: by a key (as the children: more than the last one, the last one), of a year on, each band
-- from an amount up to the next one with its rate; SCALE('NAME', x[, key]) each band its rate on its part of x,
-- BAND('NAME', x[, key]) the rate (or an amount) of the band x is in
create table if not exists py_scale (
  model_code  number(4)     not null constraint py_scale_model_fk references py_model,
  name        varchar2(30)  not null,
  year        number(4)     not null,
  key1        number        default 0 not null,
  band_from   number        not null,
  rate        number        not null,
  descr       varchar2(200 char),
  constraint py_scale_pk primary key (model_code, name, year, key1, band_from)
);

create table if not exists py_item (
  code        number(4)     constraint py_item_pk primary key,
  descr       varchar2(60 char) not null,
  kind        varchar2(1)   not null constraint py_item_kind_ck check (kind in ('E', 'D', 'C', 'I')),
  -- E earning, D deduction of the employee, C contribution of the employer, I for information (gross, net ...)
  rounding    varchar2(1)   default 'T' not null constraint py_item_rounding_ck check (rounding in ('T', 'R'))
  -- its amount, and each ROUND of its formulas, to the cent: T cut (TRUNC, as the payroll offices), R rounded
);

create table if not exists py_type (
  code        number(2)     constraint py_type_pk primary key,
  descr       varchar2(60 char) not null,
  net_item    number(4)     default 900 not null,  -- its item of the net: what is paid into the account
  model_code  number(4)     default 1 not null constraint py_type_model_fk references py_model
);

create table if not exists py_type_item (
  type_code   number(2)     not null constraint py_type_item_type_fk references py_type,
  item_code   number(4)     not null constraint py_type_item_item_fk references py_item,
  valid_from  date          default date '2000-01-01' not null,   -- from this day on (to the next one of it)
  formula     varchar2(1000 char),            -- (none: the item out of the type from this day)
  seq         number(4),                      -- its order (py_core.check_type: after those it reads)
  constraint py_type_item_pk primary key (type_code, item_code, valid_from)
);

create table if not exists py_employer (
  id          number generated by default on null as identity constraint py_employer_pk primary key,
  name        varchar2(100 char) not null,
  afm         varchar2(9),
  account_id  number        not null constraint py_employer_acc_fk references bk_account,  -- it pays from here
  model_code  number(4)     default 1 not null constraint py_employer_model_fk references py_model
);

create table if not exists py_employee (
  id          number generated by default on null as identity constraint py_employee_pk primary key,
  employer_id number        not null constraint py_employee_er_fk references py_employer,
  name        varchar2(100 char) not null,
  afm         varchar2(9),
  amka        varchar2(11),
  children    number(2)     default 0 not null,
  account_id  number        not null constraint py_employee_acc_fk references bk_account,  -- its net here
  model_code  number(4)     constraint py_employee_model_fk references py_model   -- (none: that of its employer)
);

create table if not exists py_contract (
  id          number generated by default on null as identity constraint py_contract_pk primary key,
  employee_id number        not null constraint py_contract_emp_fk references py_employee,
  valid_from  date          not null,
  valid_to    date,
  salary      number(12,2)  constraint py_contract_sal_ck check (salary > 0),   -- of a month (none: its model
                                             -- finds it, from the values of the contract)
  weekly_hours number(4,1)  default 40 not null
);
create index if not exists py_contract_emp_ix on py_contract (employee_id, valid_from);

-- the other values of a contract: C('NAME') of the formulas (a category, a step, years of service ...)
create table if not exists py_contract_var (
  contract_id number        not null constraint py_contract_var_con_fk references py_contract,
  name        varchar2(30)  not null,
  value       number        not null,
  constraint py_contract_var_pk primary key (contract_id, name)
);

create table if not exists py_run (
  id          number generated by default on null as identity constraint py_run_pk primary key,
  employer_id number        not null constraint py_run_er_fk references py_employer,
  year        number(4)     not null,
  month       number(2)     not null constraint py_run_month_ck check (month between 1 and 12),
  type_code   number(2)     not null constraint py_run_type_fk references py_type,
  status      varchar2(1)   default 'O' not null constraint py_run_status_ck check (status in ('O', 'C', 'P')),
  -- O open (its inputs), C calculated, P paid (no more changes)
  created_at  date          default sysdate not null
);

create table if not exists py_run_input (
  run_id      number        not null constraint py_run_input_run_fk references py_run,
  employee_id number        not null constraint py_run_input_emp_fk references py_employee,
  name        varchar2(30)  not null,
  value       number        not null,
  constraint py_run_input_pk primary key (run_id, employee_id, name)
);

create table if not exists py_run_emp (
  run_id      number        not null constraint py_run_emp_run_fk references py_run,
  employee_id number        not null constraint py_run_emp_emp_fk references py_employee,
  contract_id number        not null constraint py_run_emp_con_fk references py_contract,
  entry_id    number        constraint py_run_emp_entry_fk references bk_entry,   -- its net paid (bk_core.transfer)
  constraint py_run_emp_pk primary key (run_id, employee_id)
);

create table if not exists py_result (
  run_id      number        not null,
  employee_id number        not null,
  item_code   number(4)     not null constraint py_result_item_fk references py_item,
  amount      number(12,2)  not null,
  formula     varchar2(1000 char) not null,     -- the one it came from (the type may change later)
  seq         number(4),                        -- its order in the calculation
  constraint py_result_pk primary key (run_id, employee_id, item_code),
  constraint py_result_emp_fk foreign key (run_id, employee_id) references py_run_emp
);

-- the hours of work: when an employee came in and went out, a date and a time each (a night: in today at 23:00, out
-- tomorrow at 06:00 -- 7 hours, never negative); of a month the payroll takes its hours, its hours of night (from
-- NIGHT_FROM to NIGHT_TO of PY_PARAM) and of Sundays (py_core.time_hours: WORKED_HOURS, NIGHT_HOURS, SUNDAY_HOURS of
-- the formulas). One in after one out: no two at once (py_core.add_time, PY_CHECK)
create table if not exists py_time (
  id          number generated by default on null as identity constraint py_time_pk primary key,
  employee_id number        not null constraint py_time_emp_fk references py_employee,
  time_in     date          not null,
  time_out    date          not null,
  constraint py_time_ck check (time_out > time_in and time_out - time_in <= 1)
);
create index if not exists py_time_emp_ix on py_time (employee_id, time_in);

-- (the tables of before: their model 1; a salary of a contract may be missing; the formulas from a day on)
declare
  procedure add_col(p_table varchar2, p_column varchar2, p_def varchar2) is
    n number;
  begin
    select count(*) into n from user_tab_columns where table_name = upper(p_table) and column_name = upper(p_column);
    if n = 0 then
      execute immediate 'alter table ' || p_table || ' add (' || p_column || ' ' || p_def || ')';
    end if;
  end;
begin
  add_col('py_type', 'model_code', 'number(4) default 1 not null constraint py_type_model_fk references py_model');
  add_col('py_employer', 'model_code', 'number(4) default 1 not null constraint py_employer_model_fk references py_model');
  add_col('py_employee', 'model_code', 'number(4) constraint py_employee_model_fk references py_model');
  for c in (select column_name from user_tab_columns
            where table_name = 'PY_CONTRACT' and column_name = 'SALARY' and nullable = 'N') loop
    execute immediate 'alter table py_contract modify (salary null)';
  end loop;
  -- (the formulas of a type from a day on: its key with the day; an item out from a day: no formula)
  add_col('py_type_item', 'valid_from', 'date default date ''2000-01-01'' not null');
  add_col('py_result', 'seq', 'number(4)');
  add_col('py_item', 'rounding', q'[varchar2(1) default 'T' not null constraint py_item_rounding_ck check (rounding in ('T', 'R'))]');
  -- (the hours another system sends, once each: its source, e.g. MM:SHIFT:15 of the mini market)
  add_col('py_time', 'source', 'varchar2(60) constraint py_time_source_uk unique');
  for c in (select count(*) n from user_cons_columns where constraint_name = 'PY_TYPE_ITEM_PK' having count(*) = 2) loop
    execute immediate 'alter table py_type_item drop constraint py_type_item_pk drop index';
    execute immediate 'alter table py_type_item add constraint py_type_item_pk '
                      || 'primary key (type_code, item_code, valid_from)';
  end loop;
  for c in (select column_name from user_tab_columns
            where table_name = 'PY_TYPE_ITEM' and column_name = 'FORMULA' and nullable = 'N') loop
    execute immediate 'alter table py_type_item modify (formula null)';
  end loop;
end;
/
