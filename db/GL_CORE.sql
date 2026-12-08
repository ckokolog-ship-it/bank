-- GL_CORE.sql -- the package of the general ledger (GL_TABLES.sql): its companies, its chart of accounts, its
-- years and periods, its entries (a draft, posted, reversed). Its errors GL-4xx (the REST shows their words).
--
-- The rules:
--   * an account: its code 5, 54, 54.03, 54.03.00 (a group of one digit, an account of two, then its parts after
--     a dot); its parent the code before its last part, and it must exist; a child only under an account with no
--     lines; its kind from its parent (else from its group)
--   * an entry: in a year opened for its company (its periods 0-13), in a period open; its period that of its date
--     (0 only on 1/1, 13 only on 31/12); at least two lines, the debits equal to the credits, each line on an
--     account active and with no children. Posted: its number in its journal and year (the next one), never
--     changed again; a reversal: a new entry posted, its lines the other way
--   * a year closed (close_year): its results to 42, its balance sheet to 89.01, the next year opened from 89.00;
--     its periods closed; undone (reopen_year) by reversals, the next year not closed
--   * the second currency of a company: each entry its rate of its day, each line in it too; its debits equal to
--     its credits in it as well (the rounding on its largest line, when posted)
--   * a line in a foreign currency (paid in it): its currency, its amount in it, its rate (of the day from the bank,
--     or given); in the books in the base currency (its amount / its rate, or given). The exchange differences
--     (81.00.00 a loss, 81.02.00 a gain) by themselves: when an entry brings the balance of an account in a currency
--     to zero (realized: source FXP:<entry>), at a day asked (fx_differences: the balances in the currencies at the
--     rate of that day) and at the closing of a year (its step FX); only the accounts of the groups 0-5
--   * the VAT (GL_VAT): a line of a net value with its code, its VAT by itself on the next line (on the account of
--     the code, on the same side); the VAT of the periods by code (vat_rows); settled up to a period to 54.00.99
--     (vat_settle: each account of the VAT to zero, an entry GEN on the last day of the period, source VAT:<year>:<to>)
--   * the bank (GL_BANK): the movements of an account of the bank of a company into its books by themselves
--     (post_bank: each entry of the bank an entry BNK, source BK:<entry>); against each the account of its kind
--     (GL_BANK_MAP); a transfer between two of its own accounts only on them; not the payments of its payroll
--   * the cost centers (GL_COST_CENTER) of a company: a line of an expense or a revenue its center, or split by a key
--     of allocation (GL_CC_KEY: each center its percentage); GL_CC_V its posted lines of expenses and revenues
create or replace package gl_core as
  procedure fail(p_no pls_integer, p_text varchar2);
  -- the parent of a code (null: a group), its level (1 a group, 2 an account, 3 ...)
  function parent_of(p_code varchar2) return varchar2 deterministic;
  function level_of(p_code varchar2) return number deterministic;
  -- the kind of a group: 1-3 A, 4 Q, 5 L, 6 X, 7 R, 8 S, 0 O
  function kind_of_group(p_code varchar2) return varchar2 deterministic;
  -- Y: lines may go on it (active, no children)
  function postable(p_code varchar2) return varchar2;

  function new_company(p_name varchar2, p_afm varchar2, p_employer_id number default null) return number;
  procedure new_account(p_code varchar2, p_descr varchar2, p_kind varchar2 default null);
  procedure set_account(p_code varchar2, p_descr varchar2, p_active varchar2 default 'Y', p_kind varchar2 default null);
  procedure new_journal(p_code varchar2, p_descr varchar2);
  -- a year of a company: its periods 0-13, open (those missing)
  procedure open_year(p_company_id number, p_year number);
  procedure set_period(p_company_id number, p_year number, p_period number, p_status varchar2);

  -- an entry: a draft (its lines then with add_line)
  -- (the second currency of the company: its rate of the day, from the bank, or p_rate2)
  function new_entry(p_company_id number, p_journal varchar2, p_date date, p_descr varchar2,
                     p_period number default null, p_user varchar2 default null, p_source varchar2 default null,
                     p_rate2 number default null)
    return number;
  -- a draft again: its date, its period, its description, no lines (add_line again)
  procedure set_entry(p_id number, p_date date, p_descr varchar2, p_period number default null,
                      p_rate2 number default null);
  -- (in the second currency: its amount at the rate of the entry, or p_debit2 / p_credit2)
  -- (in a foreign currency p_currency: its amount in it p_amount_cur, above 0 a debit, below a credit; its rate
  -- p_rate, none: of the day of the entry; in the base currency p_debit / p_credit, none: the amount / the rate)
  -- (with a code of the VAT p_vat_code: the line its net value, its VAT by itself on the next line, on the account of
  -- the code and on the same side; its amount p_vat_amount, none: the value x the rate, rounded to the cent)
  -- (an expense or a revenue: its cost center p_cost_center (a code of the company), or split by a key of allocation
  -- p_cc_key: one line a center of the key, its amounts by its percentage, the rounding on the largest one)
  procedure add_line(p_entry_id number, p_account varchar2, p_debit number, p_credit number,
                     p_descr varchar2 default null, p_debit2 number default null, p_credit2 number default null,
                     p_currency varchar2 default null, p_amount_cur number default null, p_rate number default null,
                     p_vat_code varchar2 default null, p_vat_amount number default null,
                     p_cost_center varchar2 default null, p_cc_key varchar2 default null);
  procedure post(p_id number, p_user varchar2 default null);
  procedure remove_entry(p_id number);
  -- a reversal of a posted entry: a new one, posted, on a day (none: that of the entry)
  function reverse(p_id number, p_date date default null, p_user varchar2 default null) return number;

  -- a company again: its name, its ΑΦΜ, its employer of the payroll
  procedure set_company(p_id number, p_name varchar2, p_afm varchar2, p_employer_id number default null);
  -- the accounts of an item of the payroll (or of a kind: E D C N), of a company (none: of all); no debit: taken away
  procedure set_py_map(p_company_id number, p_item_code number, p_kind varchar2, p_debit varchar2, p_credit varchar2);
  -- the accounts of an item for a company: its own, else of all; of the item, else of its kind (D: debit, C: credit)
  function py_account(p_company_id number, p_item_code number, p_kind varchar2, p_side varchar2) return varchar2;
  -- the entry of a source still standing (posted, not reversed; none: null)
  function source_entry(p_company_id number, p_source varchar2) return number;
  -- a paid run of the payroll into the books of the company of its employer: its accrual (journal PAY, the last day
  -- of its month: each item on its accounts) and its payment (journal BNK, the day of its entries in the bank: the
  -- net), each once (again only when reversed); the entries made (0 1 2)
  function post_payroll(p_run_id number, p_user varchar2 default null) return number;

  -- the closing of a year (journal CLS, 31/12, period 13), as the Greek chart without the group 9; each step an
  -- entry (none when it has nothing to move), its source CLOSE:<year>:<step>:
  --   1  the cost of the goods sold, only with the stock of the end (p_stock): the group 2 to the general account
  --      of the operations (80.00), the stock of the end back on 20.00.00
  --   2  the accounts of the groups 6 and 7 to 80.00
  --   3  80 and 81-85 to the results of the year (86.99.00)
  --   4  86 to the results to be distributed (88.00.00)
  --   5  88 to the balance carried forward: a profit to 42.00.00, a loss to 42.01.00
  --   B  the balance sheet of the closing: each account of the groups 0-5 to zero, against 89.01 (a balance in a
  --      foreign currency with it, the opening again)
  -- before them FX: the exchange differences of the balances in the foreign currencies at the rates of 31/12
  -- (journal GEN, period 13; fx_differences)
  -- then the next year opened, its opening (journal OPN, 1/1, period 0, source OPEN:<year+1>): the same accounts
  -- again, against 89.00; the periods of the year closed. No drafts in the year; the year before closed first
  -- (when it has entries). The entries made.
  function close_year(p_company_id number, p_year number, p_stock number default null, p_user varchar2 default null)
    return number;
  -- the closing undone: the opening of the next year and the entries of the closing reversed (the next year not
  -- closed; its period 0 open), the periods of the year open again; the entries reversed
  function reopen_year(p_company_id number, p_year number, p_user varchar2 default null) return number;
  -- Y: the year is closed (its balance sheet of the closing standing)
  function year_closed(p_company_id number, p_year number) return varchar2;

  -- the rate of a currency on a day (of 1 in the base currency, from BK_FX_RATE): of that day, else the last before
  -- it, else the first after it; the base currency 1
  function rate2_of(p_currency varchar2, p_day date) return number;
  -- the second currency of a company (none: null): its entries again in it, each at the rate of its day (a
  -- reversal as what it reverses); not with a year closed (its closing carries what it was)
  procedure set_currency2(p_company_id number, p_currency varchar2);

  -- the balances of the accounts (0-5) in the foreign currencies on a day (of its year): each account and currency,
  -- its balance in it (debit - credit), in the base currency, the rate of the day, at it, the difference
  type t_fx is record (
    account_code varchar2(30),
    currency     varchar2(3),
    balance_cur  number,
    balance      number,
    rate         number,
    at_rate      number,
    diff         number);
  type t_fxs is table of t_fx;
  -- (p_entry_id: only those of its lines at zero in the currency, the realized differences of it)
  function fx_balances(p_company_id number, p_day date, p_account varchar2 default null,
                       p_entry_id number default null) return t_fxs pipelined;
  -- their differences written (journal GEN, that day; source FX:<day>): the entry, or null (none)
  function fx_differences(p_company_id number, p_day date, p_account varchar2 default null,
                          p_user varchar2 default null) return number;

  -- a code of the VAT, new or changed: its words, its side (S sales, P purchases and expenses), its rate (0-100), the
  -- account of its VAT (none only at 0%), active or not (Y N)
  procedure set_vat(p_code varchar2, p_descr varchar2, p_side varchar2, p_rate number, p_account varchar2,
                    p_active varchar2 default 'Y');
  -- the VAT of the periods p_from-p_to (1-12) of a year: each code its net value and its VAT (of the sales: credit -
  -- debit, of the purchases: debit - credit; a reversal with its sign, a credit note below zero); then each account of
  -- the VAT with lines without a code (CODE none: entered by hand), not those of a settlement, of the closing and of
  -- the opening
  type t_vat is record (
    side         varchar2(1),
    code         varchar2(6),
    account_code varchar2(30),
    descr        varchar2(200 char),
    rate         number,
    base         number,
    vat          number);
  type t_vats is table of t_vat;
  function vat_rows(p_company_id number, p_year number, p_from number default 1, p_to number default 12)
    return t_vats pipelined;
  -- the settlement of the VAT (εκκαθάριση) up to a period (1-12): each account of the VAT its balance at its end to
  -- zero, against the account of the settlement (54.00.99: credit, the VAT to pay; debit, a credit to carry). An
  -- entry GEN on the last day of the period, source VAT:<year>:<to>; only after the last one standing (again: its
  -- reversal first). P_FROM only for its words (a quarter: 1-3). The entry, or null (nothing to settle)
  function vat_settle(p_company_id number, p_year number, p_to number, p_from number default null,
                      p_account varchar2 default '54.00.99', p_user varchar2 default null) return number;
  -- the last period settled in a year (the settlement standing; none: 0)
  function vat_settled(p_company_id number, p_year number) return number;

  -- an account of the bank (of deposits: CUR SAV) into the books of a company: its account of the chart (38.03.00 ...),
  -- its movements from a day (none: the first day of the first year opened of the company), active or not (Y N). No
  -- account of the chart: taken away (what was posted from it stays)
  procedure set_bank(p_account_id number, p_company_id number, p_gl_code varchar2, p_from date default null,
                     p_active varchar2 default 'Y');
  -- the account against a kind of movement of the bank (GL_BANK_MAP: DEP WDR TRI TRO INC OUT PUR FEE INT TAX IEX), of
  -- a company (none: of all); no account: taken away
  procedure set_bank_map(p_company_id number, p_op varchar2, p_gl_code varchar2);
  -- the account against a kind of movement for a company: its own, else of all
  function bank_account(p_company_id number, p_op varchar2) return varchar2;
  -- the movements of the bank not yet in the books of a company (up to a day; none: all): each line of an entry of
  -- the bank on one of its accounts (active, from its day), as the company sees it (DEBIT: money in, CREDIT: money out,
  -- in the base currency; a foreign currency: CURRENCY and AMOUNT_CUR, above 0 in), its kind (OP), the account
  -- against it (CONTRA_CODE); INTERNAL Y: a transfer between its own accounts (nothing against it, the difference of
  -- the rates on 81). Not the payments of its payroll (post_payroll: PYPAY)
  type t_bank is record (
    entry_id     number,
    line_id      number,
    book_date    date,
    kind         varchar2(3),
    descr        varchar2(200 char),
    account_id   number,
    iban         varchar2(34),
    gl_code      varchar2(30),
    op           varchar2(3),
    contra_code  varchar2(30),
    internal     varchar2(1),
    debit        number,
    credit       number,
    currency     varchar2(3),
    amount_cur   number);
  type t_banks is table of t_bank;
  function bank_pending(p_company_id number, p_to date default null) return t_banks pipelined;
  -- those movements into the books: each entry of the bank an entry BNK on its day (source BK:<entry>, again only when
  -- reversed), its lines on the accounts of the bank and each against its account; posted (p_post Y) or drafts (N: to
  -- change the accounts against them first). All or none; the entries made
  function post_bank(p_company_id number, p_to date default null, p_post varchar2 default 'Y',
                     p_user varchar2 default null) return number;

  -- a cost center of a company, new or changed: its code (A-Z 0-9 _ -, up to 10), its words, active or not (Y N)
  procedure set_cost_center(p_company_id number, p_code varchar2, p_descr varchar2, p_active varchar2 default 'Y');
  -- a key of allocation of a company, new or changed: its centers and their percentages as 'ADM=50;SAL=30;WH=20' (100
  -- in all, each center active); no centers: taken away (the lines split by it stay)
  procedure set_cc_key(p_company_id number, p_code varchar2, p_descr varchar2, p_parts varchar2);

  -- a source of a company not used yet: the source itself the first time, after a reversal <source>#2, #3 ... (the
  -- entries other systems send through the REST, once each: MM:<doc> ...)
  function next_source(p_company_id number, p_source varchar2) return varchar2;
end gl_core;
/

create or replace package body gl_core as
  function fx_write(p_company_id number, p_day date, p_account varchar2, p_entry_id number, p_source varchar2,
                    p_descr varchar2, p_period number, p_user varchar2) return number;

  procedure fail(p_no pls_integer, p_text varchar2) is
  begin
    raise_application_error(-20400 - p_no, 'GL-' || to_char(400 + p_no) || ': ' || p_text);
  end;

  function parent_of(p_code varchar2) return varchar2 deterministic is
  begin
    if p_code is null or length(p_code) = 1 then
      return null;
    elsif instr(p_code, '.') = 0 then
      return substr(p_code, 1, 1);
    end if;
    return substr(p_code, 1, instr(p_code, '.', -1) - 1);
  end;

  function level_of(p_code varchar2) return number deterministic is
  begin
    if length(p_code) = 1 then
      return 1;
    end if;
    return 2 + length(p_code) - length(replace(p_code, '.'));
  end;

  function kind_of_group(p_code varchar2) return varchar2 deterministic is
  begin
    return case substr(p_code, 1, 1) when '0' then 'O' when '4' then 'Q' when '5' then 'L' when '6' then 'X'
                                     when '7' then 'R' when '8' then 'S' else 'A' end;
  end;

  function postable(p_code varchar2) return varchar2 is
    n number;
  begin
    select count(*) into n from gl_account a
    where a.code = p_code and a.active = 'Y'
      and not exists (select 1 from gl_account c where c.parent_code = a.code);
    return case when n > 0 then 'Y' else 'N' end;
  end;

  procedure kind_ok(p_kind varchar2) is
  begin
    if p_kind is not null and p_kind not in ('A', 'L', 'Q', 'X', 'R', 'S', 'O') then
      fail(3, 'Είδος λογαριασμού: A ενεργητικό, L υποχρεώσεις, Q καθαρή θέση, X έξοδα, R έσοδα, S αποτελέσματα, O τάξεως');
    end if;
  end;

  function new_company(p_name varchar2, p_afm varchar2, p_employer_id number default null) return number is
    id_ number;
    n number;
  begin
    if trim(p_name) is null then
      fail(1, 'Η εταιρεία θέλει επωνυμία');
    end if;
    if p_afm is not null and not regexp_like(p_afm, '^[0-9]{9}$') then
      fail(2, 'ΑΦΜ: 9 ψηφία');
    end if;
    if p_employer_id is not null then
      select count(*) into n from py_employer where id = p_employer_id;
      if n = 0 then
        fail(4, 'Δεν υπάρχει εργοδότης ' || p_employer_id);
      end if;
      select count(*) into n from gl_company where employer_id = p_employer_id;
      if n > 0 then
        fail(5, 'Ο εργοδότης ' || p_employer_id || ' έχει ήδη εταιρεία');
      end if;
    end if;
    insert into gl_company (name, afm, employer_id) values (trim(p_name), p_afm, p_employer_id)
    returning id into id_;
    return id_;
  end;

  procedure new_account(p_code varchar2, p_descr varchar2, p_kind varchar2 default null) is
    code_ varchar2(30) := trim(p_code);
    parent_ varchar2(30) := parent_of(code_);
    pkind varchar2(1);
    n number;
  begin
    if code_ is null or not regexp_like(code_, '^([0-9]|[0-9]{2}(\.[0-9]{1,6})*)$') then
      fail(10, 'Κωδικός λογαριασμού: ομάδα 0-9, λογαριασμός δύο ψηφίων, μετά τα μέρη του με τελεία (π.χ. 54.03.00)');
    end if;
    if trim(p_descr) is null then
      fail(11, 'Ο λογαριασμός θέλει περιγραφή');
    end if;
    kind_ok(p_kind);
    select count(*) into n from gl_account where code = code_;
    if n > 0 then
      fail(12, 'Υπάρχει ήδη ο λογαριασμός ' || code_);
    end if;
    if parent_ is not null then
      select max(kind) into pkind from gl_account where code = parent_;
      if pkind is null then
        fail(13, 'Δεν υπάρχει ο λογαριασμός ' || parent_ || ' (πρώτα αυτός)');
      end if;
      select count(*) into n from gl_line where account_code = parent_;
      if n > 0 then
        fail(14, 'Ο λογαριασμός ' || parent_ || ' έχει κινήσεις: δεν παίρνει αναλυτικούς');
      end if;
    end if;
    insert into gl_account (code, parent_code, descr, kind)
    values (code_, parent_, trim(p_descr), coalesce(p_kind, pkind, kind_of_group(code_)));
  end;

  procedure set_account(p_code varchar2, p_descr varchar2, p_active varchar2 default 'Y', p_kind varchar2 default null) is
  begin
    if trim(p_descr) is null then
      fail(11, 'Ο λογαριασμός θέλει περιγραφή');
    end if;
    if nvl(p_active, 'Y') not in ('Y', 'N') then
      fail(15, 'Ενεργός: Y ή N');
    end if;
    kind_ok(p_kind);
    update gl_account set descr = trim(p_descr), active = nvl(p_active, 'Y'), kind = nvl(p_kind, kind)
    where code = trim(p_code);
    if sql%rowcount = 0 then
      fail(16, 'Δεν υπάρχει ο λογαριασμός ' || p_code);
    end if;
  end;

  procedure new_journal(p_code varchar2, p_descr varchar2) is
    n number;
  begin
    if p_code is null or not regexp_like(upper(trim(p_code)), '^[A-Z0-9]{1,6}$') then
      fail(20, 'Κωδικός ημερολογίου: έως 6 λατινικά γράμματα ή ψηφία');
    end if;
    if trim(p_descr) is null then
      fail(21, 'Το ημερολόγιο θέλει περιγραφή');
    end if;
    select count(*) into n from gl_journal where code = upper(trim(p_code));
    if n > 0 then
      fail(22, 'Υπάρχει ήδη το ημερολόγιο ' || upper(trim(p_code)));
    end if;
    insert into gl_journal (code, descr) values (upper(trim(p_code)), trim(p_descr));
  end;

  procedure company_ok(p_company_id number) is
    n number;
  begin
    select count(*) into n from gl_company where id = p_company_id;
    if n = 0 then
      fail(6, 'Δεν υπάρχει εταιρεία ' || p_company_id);
    end if;
  end;

  procedure open_year(p_company_id number, p_year number) is
  begin
    company_ok(p_company_id);
    if p_year is null or p_year not between 2000 and 2100 then
      fail(30, 'Χρήση: έτος 2000-2100');
    end if;
    for p in 0 .. 13 loop
      insert into gl_period (company_id, year, period, status)
      select p_company_id, p_year, p, 'O' from dual
      where not exists (select 1 from gl_period where company_id = p_company_id and year = p_year and period = p);
    end loop;
  end;

  procedure set_period(p_company_id number, p_year number, p_period number, p_status varchar2) is
    n number;
  begin
    if p_status not in ('O', 'C') then
      fail(31, 'Περίοδος: O ανοιχτή ή C κλειστή');
    end if;
    update gl_period set status = p_status where company_id = p_company_id and year = p_year and period = p_period;
    if sql%rowcount = 0 then
      fail(32, 'Δεν υπάρχει η περίοδος ' || p_period || ' της χρήσης ' || p_year || ' (άνοιγμα χρήσης)');
    end if;
    if p_status = 'C' then
      select count(*) into n from gl_entry
      where company_id = p_company_id and year = p_year and period = p_period and status = 'D';
      if n > 0 then
        fail(33, 'Η περίοδος ' || p_period || '/' || p_year || ' έχει ' || n || ' πρόχειρα άρθρα: καταχώριση ή διαγραφή πρώτα');
      end if;
    end if;
  end;

  -- the period of a date (0 only on 1/1, 13 only on 31/12)
  function period_of(p_date date, p_period number) return number is
  begin
    if p_date is null then
      fail(40, 'Το άρθρο θέλει ημερομηνία');
    end if;
    if p_period is null then
      return extract(month from p_date);
    elsif p_period = 0 and to_char(p_date, 'MMDD') <> '0101' then
      fail(41, 'Περίοδος 0 (άνοιγμα): μόνο με ημερομηνία 1/1');
    elsif p_period = 13 and to_char(p_date, 'MMDD') <> '1231' then
      fail(41, 'Περίοδος 13 (κλείσιμο): μόνο με ημερομηνία 31/12');
    elsif p_period between 1 and 12 and p_period <> extract(month from p_date) then
      fail(41, 'Η περίοδος ' || p_period || ' δεν είναι ο μήνας της ημερομηνίας');
    elsif p_period not between 0 and 13 then
      fail(41, 'Περίοδος: 0-13');
    end if;
    return p_period;
  end;

  procedure period_open(p_company_id number, p_year number, p_period number) is
    s varchar2(1);
  begin
    select max(status) into s from gl_period where company_id = p_company_id and year = p_year and period = p_period;
    if s is null then
      fail(42, 'Η χρήση ' || p_year || ' δεν έχει ανοίξει για την εταιρεία');
    elsif s = 'C' then
      fail(43, 'Η περίοδος ' || p_period || '/' || p_year || ' είναι κλειστή');
    end if;
  end;

  -- an entry, locked; a draft (else an error)
  function draft(p_id number) return gl_entry%rowtype is
    e gl_entry%rowtype;
  begin
    begin
      select * into e from gl_entry where id = p_id for update;
    exception
      when no_data_found then
        fail(44, 'Δεν υπάρχει άρθρο ' || p_id);
    end;
    if e.status <> 'D' then
      fail(45, 'Το άρθρο ' || e.journal_code || '/' || e.no || ' είναι καταχωρημένο: δεν αλλάζει (αντιλογισμός)');
    end if;
    return e;
  end;

  function rate2_of(p_currency varchar2, p_day date) return number is
    v number;
  begin
    if p_currency is null then
      return null;
    end if;
    if upper(p_currency) = bk_core.base_currency then
      return 1;
    end if;
    select max(mid) keep (dense_rank last order by day) into v
    from bk_fx_rate where currency = upper(p_currency) and day <= trunc(p_day);
    if v is null then
      select max(mid) keep (dense_rank first order by day) into v
      from bk_fx_rate where currency = upper(p_currency) and day > trunc(p_day);
    end if;
    if v is null then
      fail(80, 'Δεν υπάρχει ισοτιμία του ' || p_currency || ' (ισοτιμίες της τράπεζας)');
    end if;
    return v;
  end;

  -- the decimals of a currency
  function decimals2(p_currency varchar2) return number is
    v number;
  begin
    select max(decimals) into v from bk_currency where code = p_currency;
    return nvl(v, 2);
  end;

  function new_entry(p_company_id number, p_journal varchar2, p_date date, p_descr varchar2,
                     p_period number default null, p_user varchar2 default null, p_source varchar2 default null,
                     p_rate2 number default null)
    return number is
    id_ number;
    per number := period_of(p_date, p_period);
    n number;
    cur2 varchar2(3);
  begin
    company_ok(p_company_id);
    if p_rate2 <= 0 then
      fail(81, 'Ισοτιμία: θετικός αριθμός');
    end if;
    select currency2 into cur2 from gl_company where id = p_company_id;
    select count(*) into n from gl_journal where code = p_journal;
    if n = 0 then
      fail(46, 'Δεν υπάρχει ημερολόγιο ' || p_journal);
    end if;
    if trim(p_descr) is null then
      fail(47, 'Το άρθρο θέλει αιτιολογία');
    end if;
    period_open(p_company_id, extract(year from p_date), per);
    if p_source is not null then
      select count(*) into n from gl_entry where company_id = p_company_id and source = p_source;
      if n > 0 then
        fail(48, 'Υπάρχει ήδη άρθρο από ' || p_source);
      end if;
    end if;
    insert into gl_entry (company_id, journal_code, year, period, entry_date, descr, status, source, created_by,
                          currency2, rate2)
    values (p_company_id, p_journal, extract(year from p_date), per, trunc(p_date), trim(p_descr), 'D', p_source,
            nvl(p_user, sys_context('userenv', 'client_identifier')), cur2,
            case when cur2 is not null then nvl(p_rate2, rate2_of(cur2, p_date)) end)
    returning id into id_;
    return id_;
  end;

  procedure set_entry(p_id number, p_date date, p_descr varchar2, p_period number default null,
                      p_rate2 number default null) is
    e gl_entry%rowtype := draft(p_id);
    per number := period_of(p_date, p_period);
    cur2 varchar2(3);
  begin
    if trim(p_descr) is null then
      fail(47, 'Το άρθρο θέλει αιτιολογία');
    end if;
    if p_rate2 <= 0 then
      fail(81, 'Ισοτιμία: θετικός αριθμός');
    end if;
    period_open(e.company_id, extract(year from p_date), per);
    select currency2 into cur2 from gl_company where id = e.company_id;
    delete from gl_line where entry_id = p_id;
    update gl_entry set entry_date = trunc(p_date), year = extract(year from p_date), period = per, descr = trim(p_descr),
                        currency2 = cur2, rate2 = case when cur2 is not null then nvl(p_rate2, rate2_of(cur2, p_date)) end
    where id = p_id;
  end;

  -- a line (add_line: with its VAT on the next one); its line number
  function put_line(p_entry_id number, p_account varchar2, p_debit number, p_credit number, p_descr varchar2,
                    p_debit2 number, p_credit2 number, p_currency varchar2, p_amount_cur number, p_rate number,
                    p_vat_code varchar2, p_vat_role varchar2) return number is
    e gl_entry%rowtype := draft(p_entry_id);
    d number := round(nvl(p_debit, 0), 2);
    c number := round(nvl(p_credit, 0), 2);
    n number;
    dec2 number := decimals2(e.currency2);
    cur varchar2(3) := upper(trim(p_currency));
    amt number;
    rt number;
  begin
    select count(*) into n from gl_account where code = trim(p_account);
    if n = 0 then
      fail(50, 'Δεν υπάρχει ο λογαριασμός ' || p_account);
    end if;
    if postable(trim(p_account)) = 'N' then
      fail(51, 'Ο λογαριασμός ' || trim(p_account) || ' δεν κινείται (έχει αναλυτικούς ή είναι ανενεργός)');
    end if;
    if cur = bk_core.base_currency then
      cur := null;
    end if;
    if cur is not null then
      select count(*) into n from bk_currency where code = cur;
      if n = 0 then
        fail(87, 'Δεν υπάρχει νόμισμα ' || cur);
      end if;
      if p_amount_cur is null then
        fail(86, 'Γραμμή σε ' || cur || ': το ποσό σε ' || cur);
      end if;
      if p_rate <= 0 then
        fail(81, 'Ισοτιμία: θετικός αριθμός');
      end if;
      rt := nvl(p_rate, rate2_of(cur, e.entry_date));
      amt := round(abs(p_amount_cur), decimals2(cur));
      if d = 0 and c = 0 then
        -- (in the base currency: its amount at its rate, on the side of its sign)
        if p_amount_cur > 0 then
          d := round(amt / rt, 2);
        else
          c := round(amt / rt, 2);
        end if;
      end if;
    end if;
    if d < 0 or c < 0 then
      fail(52, 'Χρέωση και πίστωση: όχι αρνητικά (αντίστροφα: στην άλλη στήλη)');
    end if;
    if (d = 0 and c = 0) or (d <> 0 and c <> 0) then
      fail(53, 'Κάθε γραμμή: χρέωση ή πίστωση, μία από τις δύο');
    end if;
    select nvl(max(line_no), 0) + 1 into n from gl_line where entry_id = p_entry_id;
    insert into gl_line (entry_id, line_no, account_code, debit, credit, descr, debit2, credit2, currency, amount_cur, rate,
                         vat_code, vat_role)
    values (p_entry_id, n, trim(p_account), d, c, p_descr,
            case when e.currency2 is not null then round(nvl(p_debit2, d * e.rate2), dec2) end,
            case when e.currency2 is not null then round(nvl(p_credit2, c * e.rate2), dec2) end,
            cur, amt, rt, p_vat_code, p_vat_role);
    return n;
  end;

  -- a code of the VAT that may go on a line (it exists, active)
  function vat_of(p_code varchar2) return gl_vat%rowtype is
    v gl_vat%rowtype;
  begin
    select * into v from gl_vat where code = upper(trim(p_code));
    if v.active <> 'Y' then
      fail(90, 'Ο κωδικός ΦΠΑ ' || v.code || ' είναι ανενεργός');
    end if;
    return v;
  exception
    when no_data_found then
      fail(90, 'Δεν υπάρχει κωδικός ΦΠΑ ' || p_code);
  end;

  -- a line with its VAT (add_line), its cost center (none: null) on the line of the value
  procedure add_line1(p_entry_id number, p_account varchar2, p_debit number, p_credit number, p_descr varchar2,
                      p_debit2 number, p_credit2 number, p_currency varchar2, p_amount_cur number, p_rate number,
                      p_vat_code varchar2, p_vat_amount number, p_center_id number) is
    v gl_vat%rowtype;
    n number;
    d number;
    c number;
    vat number;
  begin
    if trim(p_vat_code) is null then
      if p_vat_amount is not null then
        fail(94, 'Ποσό ΦΠΑ χωρίς κωδικό ΦΠΑ');
      end if;
      n := put_line(p_entry_id, p_account, p_debit, p_credit, p_descr, p_debit2, p_credit2, p_currency, p_amount_cur,
                    p_rate, null, null);
      if p_center_id is not null then
        update gl_line set cost_center_id = p_center_id where entry_id = p_entry_id and line_no = n;
      end if;
      return;
    end if;
    v := vat_of(p_vat_code);
    if trim(p_account) = v.account_code then
      fail(93, 'Ο κωδικός ΦΠΑ μπαίνει στη γραμμή της καθαρής αξίας, όχι στον λογαριασμό του ΦΠΑ ' || v.account_code
               || ' (η γραμμή του ΦΠΑ γράφεται μόνη της)');
    end if;
    if p_vat_amount < 0 then
      fail(94, 'Ποσό ΦΠΑ: όχι αρνητικό (στο πιστωτικό η γραμμή είναι στην άλλη στήλη)');
    end if;
    if v.rate = 0 and p_vat_amount <> 0 then
      fail(94, 'Ο κωδικός ΦΠΑ ' || v.code || ' είναι 0%: χωρίς ποσό ΦΠΑ');
    end if;
    n := put_line(p_entry_id, p_account, p_debit, p_credit, p_descr, p_debit2, p_credit2, p_currency, p_amount_cur,
                  p_rate, v.code, 'B');
    if p_center_id is not null then
      update gl_line set cost_center_id = p_center_id where entry_id = p_entry_id and line_no = n;
    end if;
    select debit, credit into d, c from gl_line where entry_id = p_entry_id and line_no = n;
    vat := nvl(round(p_vat_amount, 2), round((d + c) * v.rate / 100, 2));
    -- (its VAT on the same side: of a sale a credit, of a purchase a debit; of a credit note the other way)
    if vat > 0 then
      n := put_line(p_entry_id, v.account_code, case when d > 0 then vat else 0 end, case when c > 0 then vat else 0 end,
                    p_descr, null, null, null, null, null, v.code, 'V');
    end if;
  end;

  -- a cost center of a company, active (its id)
  function center_of(p_company_id number, p_code varchar2) return number is
    v gl_cost_center%rowtype;
  begin
    select * into v from gl_cost_center where company_id = p_company_id and code = upper(trim(p_code));
    if v.active <> 'Y' then
      fail(35, 'Το κέντρο κόστους ' || v.code || ' είναι ανενεργό');
    end if;
    return v.id;
  exception
    when no_data_found then
      fail(35, 'Η εταιρεία δεν έχει κέντρο κόστους ' || upper(trim(p_code)));
  end;

  procedure add_line(p_entry_id number, p_account varchar2, p_debit number, p_credit number,
                     p_descr varchar2 default null, p_debit2 number default null, p_credit2 number default null,
                     p_currency varchar2 default null, p_amount_cur number default null, p_rate number default null,
                     p_vat_code varchar2 default null, p_vat_amount number default null,
                     p_cost_center varchar2 default null, p_cc_key varchar2 default null) is
    co number;
    k number;
    kind_ varchar2(1);
    type t_parts is table of number index by pls_integer;
    centers t_parts;
    pcts t_parts;
    i pls_integer;
    -- (a part of an amount: by its percentage, the first (the largest) the rest)
    function part(x number, p_dec number default 2) return number is
      t number := 0;
    begin
      if x is null then
        return null;
      end if;
      if i > 1 then
        return round(x * pcts(i) / 100, p_dec);
      end if;
      for j in 2 .. pcts.count loop
        t := t + round(x * pcts(j) / 100, p_dec);
      end loop;
      return x - t;
    end;
  begin
    if trim(p_cost_center) is null and trim(p_cc_key) is null then
      add_line1(p_entry_id, p_account, p_debit, p_credit, p_descr, p_debit2, p_credit2, p_currency, p_amount_cur, p_rate,
                p_vat_code, p_vat_amount, null);
      return;
    end if;
    if trim(p_cost_center) is not null and trim(p_cc_key) is not null then
      fail(39, 'Κέντρο κόστους ή κλειδί κατανομής: ένα από τα δύο');
    end if;
    select company_id into co from gl_entry where id = p_entry_id;
    select max(kind) into kind_ from gl_account where code = trim(p_account);
    if kind_ is not null and kind_ not in ('X', 'R') then
      fail(36, 'Κέντρο κόστους μόνο σε λογαριασμό εξόδων ή εσόδων (όχι ' || trim(p_account) || ')');
    end if;
    if trim(p_cost_center) is not null then
      add_line1(p_entry_id, p_account, p_debit, p_credit, p_descr, p_debit2, p_credit2, p_currency, p_amount_cur, p_rate,
                p_vat_code, p_vat_amount, center_of(co, p_cost_center));
      return;
    end if;
    select max(id) into k from gl_cc_key where company_id = co and code = upper(trim(p_cc_key));
    if k is null then
      fail(38, 'Η εταιρεία δεν έχει κλειδί κατανομής ' || upper(trim(p_cc_key)));
    end if;
    select p.center_id, p.pct bulk collect into centers, pcts
    from gl_cc_key_part p join gl_cost_center c on c.id = p.center_id
    where p.key_id = k order by p.pct desc, c.code;
    if centers.count = 0 then
      fail(38, 'Το κλειδί κατανομής ' || upper(trim(p_cc_key)) || ' δεν έχει κέντρα');
    end if;
    select count(*) into i from gl_cc_key_part p join gl_cost_center c on c.id = p.center_id
    where p.key_id = k and c.active <> 'Y';
    if i > 0 then
      fail(35, 'Το κλειδί κατανομής ' || upper(trim(p_cc_key)) || ' έχει ανενεργό κέντρο κόστους');
    end if;
    for j in 1 .. centers.count loop
      i := j;
      -- (a part of nothing (a small amount): none)
      if nvl(part(p_debit), 0) + nvl(part(p_credit), 0) <> 0 or nvl(part(p_amount_cur, 4), 0) <> 0 then
        add_line1(p_entry_id, p_account, part(p_debit), part(p_credit), p_descr, part(p_debit2), part(p_credit2),
                  p_currency, part(p_amount_cur, 4), p_rate, p_vat_code, part(p_vat_amount), centers(j));
      end if;
    end loop;
  end;

  -- the second currency of an entry: its debits equal to its credits (the rounding of its lines on the largest one
  -- of the side short of it); more than the rounding: an error
  procedure even2(p_id number) is
    d number;
    c number;
    n number;
    k number;
    x varchar2(3);
  begin
    select nvl(sum(debit2), 0), nvl(sum(credit2), 0), count(*), max(e.currency2)
      into d, c, n, x
    from gl_line l join gl_entry e on e.id = l.entry_id where l.entry_id = p_id and e.currency2 is not null;
    if d = c or n = 0 then
      return;
    end if;
    if abs(d - c) > n * power(10, -decimals2(x)) then
      fail(59, 'Στο δεύτερο νόμισμα χρεώσεις ' || to_char(d, 'FM999G999G999G990D00', 'NLS_NUMERIC_CHARACTERS='',.''')
               || ' και πιστώσεις ' || to_char(c, 'FM999G999G999G990D00', 'NLS_NUMERIC_CHARACTERS='',.''')
               || ': δεν ισοσκελίζεται');
    end if;
    select max(id) keep (dense_rank first order by case when d < c then debit else credit end desc, line_no) into k
    from gl_line where entry_id = p_id and (case when d < c then debit else credit end) > 0;
    if d < c then
      update gl_line set debit2 = debit2 + (c - d) where id = k;
    else
      update gl_line set credit2 = credit2 + (d - c) where id = k;
    end if;
  end;

  procedure post(p_id number, p_user varchar2 default null) is
    e gl_entry%rowtype := draft(p_id);
    n number;
    d number;
    c number;
    no_ number;
  begin
    select count(*), nvl(sum(debit), 0), nvl(sum(credit), 0) into n, d, c from gl_line where entry_id = p_id;
    if n < 2 then
      fail(54, 'Το άρθρο θέλει δύο γραμμές τουλάχιστον');
    end if;
    if d <> c then
      fail(55, 'Χρεώσεις ' || to_char(d, 'FM999G999G999G990D00', 'NLS_NUMERIC_CHARACTERS='',.''')
               || ' και πιστώσεις ' || to_char(c, 'FM999G999G999G990D00', 'NLS_NUMERIC_CHARACTERS='',.''')
               || ': δεν ισοσκελίζεται');
    end if;
    for l in (select account_code from gl_line where entry_id = p_id and gl_core.postable(account_code) = 'N') loop
      fail(51, 'Ο λογαριασμός ' || l.account_code || ' δεν κινείται (έχει αναλυτικούς ή είναι ανενεργός)');
    end loop;
    period_open(e.company_id, e.year, e.period);
    even2(p_id);
    merge into gl_counter k
    using (select e.company_id company_id, e.journal_code journal_code, e.year year from dual) x
    on (k.company_id = x.company_id and k.journal_code = x.journal_code and k.year = x.year)
    when matched then update set k.last_no = k.last_no + 1
    when not matched then insert (company_id, journal_code, year, last_no) values (x.company_id, x.journal_code, x.year, 1);
    select last_no into no_ from gl_counter
    where company_id = e.company_id and journal_code = e.journal_code and year = e.year;
    update gl_entry set status = 'P', no = no_, posted_at = systimestamp,
                        posted_by = nvl(p_user, sys_context('userenv', 'client_identifier'))
    where id = p_id;
    -- the realized exchange differences: an account of it in a currency at zero in it (not of a reversal, nor of
    -- an entry of differences or of the closing)
    if e.reverses_id is null and nvl(e.source, '-') not like 'FX%' and nvl(e.source, '-') not like 'CLOSE:%'
       and nvl(e.source, '-') not like 'OPEN:%' then
      select count(*) into n from gl_line where entry_id = p_id and currency is not null;
      if n > 0 then
        n := fx_write(e.company_id, e.entry_date, null, p_id, next_source(e.company_id, 'FXP:' || p_id),
                      'Συναλλαγματικές διαφορές από το άρθρο ' || e.journal_code || '/' || no_, e.period, p_user);
      end if;
    end if;
  end;

  procedure remove_entry(p_id number) is
    e gl_entry%rowtype := draft(p_id);
  begin
    delete from gl_line where entry_id = p_id;
    delete from gl_entry where id = p_id;
  end;

  function reverse(p_id number, p_date date default null, p_user varchar2 default null) return number is
    e gl_entry%rowtype;
    id_ number;
    n number;
  begin
    begin
      select * into e from gl_entry where id = p_id;
    exception
      when no_data_found then
        fail(44, 'Δεν υπάρχει άρθρο ' || p_id);
    end;
    if e.status <> 'P' then
      fail(56, 'Αντιλογισμός μόνο καταχωρημένου άρθρου (το πρόχειρο: διαγραφή)');
    end if;
    select count(*) into n from gl_entry where reverses_id = p_id;
    if n > 0 then
      fail(57, 'Το άρθρο ' || e.journal_code || '/' || e.no || ' έχει ήδη αντιλογιστεί');
    end if;
    select count(*) into n from gl_entry where id = e.reverses_id;
    if n > 0 then
      fail(58, 'Το άρθρο είναι αντιλογισμός: δεν αντιλογίζεται (νέο άρθρο)');
    end if;
    id_ := new_entry(e.company_id, e.journal_code, nvl(p_date, e.entry_date),
                     substr('Αντιλογισμός ' || e.journal_code || '/' || e.no || ': ' || e.descr, 1, 200),
                     case when p_date is null or p_date = e.entry_date then e.period end, p_user);
    -- (in the second currency as it was: its rate, its amounts)
    update gl_entry set reverses_id = p_id, currency2 = e.currency2, rate2 = e.rate2 where id = id_;
    for l in (select account_code, debit, credit, descr, debit2, credit2, currency, amount_cur, rate, vat_code, vat_role,
                     cost_center_id
              from gl_line where entry_id = p_id order by line_no) loop
      insert into gl_line (entry_id, line_no, account_code, debit, credit, descr, debit2, credit2, currency, amount_cur,
                           rate, vat_code, vat_role, cost_center_id)
      select id_, nvl(max(line_no), 0) + 1, l.account_code, l.credit, l.debit, l.descr, l.credit2, l.debit2, l.currency,
             l.amount_cur, l.rate, l.vat_code, l.vat_role, l.cost_center_id
      from gl_line where entry_id = id_;
    end loop;
    post(id_, p_user);
    -- (its realized exchange differences with it)
    n := source_entry(e.company_id, 'FXP:' || p_id);
    if n is not null then
      n := reverse(n, p_date, p_user);
    end if;
    return id_;
  end;
  procedure set_company(p_id number, p_name varchar2, p_afm varchar2, p_employer_id number default null) is
    n number;
  begin
    company_ok(p_id);
    if trim(p_name) is null then
      fail(1, 'Η εταιρεία θέλει επωνυμία');
    end if;
    if p_afm is not null and not regexp_like(p_afm, '^[0-9]{9}$') then
      fail(2, 'ΑΦΜ: 9 ψηφία');
    end if;
    if p_employer_id is not null then
      select count(*) into n from py_employer where id = p_employer_id;
      if n = 0 then
        fail(4, 'Δεν υπάρχει εργοδότης ' || p_employer_id);
      end if;
      select count(*) into n from gl_company where employer_id = p_employer_id and id <> p_id;
      if n > 0 then
        fail(5, 'Ο εργοδότης ' || p_employer_id || ' έχει ήδη εταιρεία');
      end if;
    end if;
    update gl_company set name = trim(p_name), afm = p_afm, employer_id = p_employer_id where id = p_id;
  end;

  procedure set_py_map(p_company_id number, p_item_code number, p_kind varchar2, p_debit varchar2, p_credit varchar2) is
    n number;
  begin
    if (p_item_code is null) = (p_kind is null) then
      fail(63, 'Αντιστοίχιση: ένα στοιχείο ή ένα είδος (E αποδοχές, D κρατήσεις, C εισφορές εργοδότη, N καθαρά)');
    end if;
    if p_kind is not null and p_kind not in ('E', 'D', 'C', 'N') then
      fail(63, 'Είδος: E αποδοχές, D κρατήσεις, C εισφορές εργοδότη, N καθαρά');
    end if;
    if p_company_id is not null then
      company_ok(p_company_id);
    end if;
    if p_item_code is not null then
      select count(*) into n from py_item where code = p_item_code;
      if n = 0 then
        fail(64, 'Δεν υπάρχει στοιχείο μισθοδοσίας ' || p_item_code);
      end if;
    end if;
    delete from gl_py_map
    where nvl(company_id, 0) = nvl(p_company_id, 0) and nvl(item_code, -1) = nvl(p_item_code, -1)
      and nvl(kind, '-') = nvl(p_kind, '-');
    if p_debit is null and p_credit is null then
      return;
    end if;
    for a in (select column_value code from table(sys.odcivarchar2list(trim(p_debit), trim(p_credit)))) loop
      if a.code is null or postable(a.code) = 'N' then
        fail(65, 'Αντιστοίχιση: ο λογαριασμός ' || nvl(a.code, '(κενός)') || ' δεν υπάρχει ή δεν κινείται');
      end if;
    end loop;
    insert into gl_py_map (company_id, item_code, kind, debit_code, credit_code)
    values (p_company_id, p_item_code, p_kind, trim(p_debit), trim(p_credit));
  end;

  function py_account(p_company_id number, p_item_code number, p_kind varchar2, p_side varchar2) return varchar2 is
    v varchar2(30);
  begin
    select max(case when p_side = 'D' then debit_code else credit_code end)
           keep (dense_rank first order by case when item_code is not null then 0 else 1 end,
                                         case when company_id is not null then 0 else 1 end)
      into v
    from gl_py_map
    where (company_id = p_company_id or company_id is null)
      and (item_code = p_item_code or (item_code is null and kind = p_kind));
    return v;
  end;

  function source_entry(p_company_id number, p_source varchar2) return number is
    v number;
  begin
    select max(e.id) into v from gl_entry e
    where e.company_id = p_company_id and e.status = 'P' and (e.source = p_source or e.source like p_source || '#%')
      and not exists (select 1 from gl_entry r where r.reverses_id = e.id);
    return v;
  end;

  -- a source not used: the first time itself, after a reversal with #2, #3 ...
  function next_source(p_company_id number, p_source varchar2) return varchar2 is
    n number;
  begin
    select count(*) into n from gl_entry
    where company_id = p_company_id and (source = p_source or source like p_source || '#%');
    return case when n = 0 then p_source else p_source || '#' || (n + 1) end;
  end;

  function post_payroll(p_run_id number, p_user varchar2 default null) return number is
    type t_amounts is table of number index by varchar2(30);
    r py_run%rowtype;
    co number;
    what_ varchar2(200 char);
    net_item number;
    amounts t_amounts;
    k varchar2(30);
    d varchar2(30);
    c varchar2(30);
    e number;
    made number := 0;
    paid number;
    day_ date;
  begin
    begin
      select * into r from py_run where id = p_run_id;
    exception
      when no_data_found then
        fail(60, 'Δεν υπάρχει μισθοδοσία ' || p_run_id);
    end;
    if r.status <> 'P' then
      fail(61, 'Η μισθοδοσία ' || p_run_id || ' δεν έχει πληρωθεί: πρώτα πληρωμή (τα ποσά της τότε δεν αλλάζουν)');
    end if;
    select max(id) into co from gl_company where employer_id = r.employer_id;
    if co is null then
      fail(62, 'Ο εργοδότης της μισθοδοσίας ' || p_run_id || ' δεν έχει εταιρεία στη λογιστική (Εταιρείες: εργοδότης)');
    end if;
    select t.descr || ' ' || lpad(r.month, 2, '0') || '/' || r.year, t.net_item
      into what_, net_item
    from py_type t where t.code = r.type_code;

    -- the accrual: each item of the kinds E D C, its sum in the run, on its accounts (a negative one the other way)
    if source_entry(co, 'PY:' || p_run_id) is null then
      for x in (select res.item_code, i.kind, sum(res.amount) amount
                from py_result res join py_item i on i.code = res.item_code
                where res.run_id = p_run_id and i.kind in ('E', 'D', 'C')
                group by res.item_code, i.kind
                having sum(res.amount) <> 0) loop
        d := py_account(co, x.item_code, x.kind, 'D');
        c := py_account(co, x.item_code, x.kind, 'C');
        if d is null or c is null then
          fail(66, 'Το στοιχείο ' || x.item_code || ' δεν έχει λογαριασμούς (Αντιστοίχιση στοιχείων)');
        end if;
        amounts(d) := case when amounts.exists(d) then amounts(d) else 0 end + x.amount;
        amounts(c) := case when amounts.exists(c) then amounts(c) else 0 end - x.amount;
      end loop;
      if amounts.count > 0 then
        e := new_entry(co, 'PAY', last_day(to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD')),
                       'Μισθοδοσία ' || what_, null,
                       p_user, next_source(co, 'PY:' || p_run_id));
        -- (the debits first, then the credits; each in the order of the chart)
        for pass in 1 .. 2 loop
          k := amounts.first;
          while k is not null loop
            if pass = 1 and round(amounts(k), 2) > 0 then
              add_line(e, k, amounts(k), 0);
            elsif pass = 2 and round(amounts(k), 2) < 0 then
              add_line(e, k, 0, -amounts(k));
            end if;
            k := amounts.next(k);
          end loop;
        end loop;
        post(e, p_user);
        made := made + 1;
      end if;
    end if;

    -- the payment: the net that went into the accounts of the employees, on the day of its entries in the bank
    if source_entry(co, 'PYPAY:' || p_run_id) is null then
      select nvl(sum(n.amount), 0), max(b.book_date) into paid, day_
      from py_run_emp re
      join py_result n on n.run_id = re.run_id and n.employee_id = re.employee_id and n.item_code = net_item
      join bk_entry b on b.id = re.entry_id
      where re.run_id = p_run_id;
      if paid > 0 then
        d := py_account(co, net_item, 'N', 'D');
        c := py_account(co, net_item, 'N', 'C');
        if d is null or c is null then
          fail(66, 'Τα καθαρά (στοιχείο ' || net_item || ') δεν έχουν λογαριασμούς (Αντιστοίχιση στοιχείων)');
        end if;
        e := new_entry(co, 'BNK', day_, 'Πληρωμή μισθοδοσίας ' || what_, null, p_user,
                       next_source(co, 'PYPAY:' || p_run_id));
        add_line(e, d, paid, 0);
        add_line(e, c, 0, paid);
        post(e, p_user);
        made := made + 1;
      end if;
    end if;
    return made;
  end;

  function year_closed(p_company_id number, p_year number) return varchar2 is
  begin
    return case when source_entry(p_company_id, 'CLOSE:' || p_year || ':B') is not null then 'Y' else 'N' end;
  end;

  function money(v number) return varchar2 is
  begin
    return to_char(v, 'FM999G999G999G990D00', 'NLS_NUMERIC_CHARACTERS='',.''');
  end;

  -- a step of the closing: each account under one of the prefixes (not the target) its balance of the year to zero,
  -- the target the difference (two sided: its debit and its credit apart, as the balance sheet 89); the entry posted,
  -- or none (null) when nothing has a balance
  function transfer(p_company_id number, p_year number, p_step varchar2, p_descr varchar2,
                    p_prefixes sys.odcivarchar2list, p_target varchar2, p_two_sided boolean, p_user varchar2)
    return number is
    e number;
    d number := 0;
    c number := 0;
    d2 number := 0;
    c2 number := 0;
    cur varchar2(3);
  begin
    -- (in the second currency: the balance of each one as it is, not at a rate again; in a foreign currency: its
    -- balance in it with it, each currency a line, when on the same side as the one in the base currency)
    for a in (select l.account_code code, l.currency cur, sum(l.debit) - sum(l.credit) bal,
                     nvl(sum(l.debit2), 0) - nvl(sum(l.credit2), 0) bal2,
                     nvl(sum(case when l.debit > 0 then l.amount_cur else -l.amount_cur end), 0) fbal
              from gl_line l join gl_entry x on x.id = l.entry_id
              where x.company_id = p_company_id and x.year = p_year and x.status = 'P' and l.account_code <> p_target
                and exists (select 1 from table(p_prefixes) p where l.account_code like p.column_value || '%')
              group by l.account_code, l.currency
              having sum(l.debit) - sum(l.credit) <> 0
              order by nlssort(l.account_code, 'NLS_SORT=BINARY'), l.currency nulls first) loop
      if e is null then
        e := new_entry(p_company_id, 'CLS', to_date(p_year || '-12-31', 'YYYY-MM-DD'), p_descr, 13, p_user,
                       next_source(p_company_id, 'CLOSE:' || p_year || ':' || p_step));
      end if;
      cur := case when a.cur is not null and sign(a.fbal) = sign(a.bal) then a.cur end;
      if a.bal > 0 then
        add_line(e, a.code, 0, a.bal, null, 0, a.bal2, cur, -a.fbal, case when cur is not null then round(a.fbal / a.bal, 8) end);
        c := c + a.bal;
        c2 := c2 + a.bal2;
      else
        add_line(e, a.code, -a.bal, 0, null, -a.bal2, 0, cur, -a.fbal, case when cur is not null then round(a.fbal / a.bal, 8) end);
        d := d - a.bal;
        d2 := d2 - a.bal2;
      end if;
    end loop;
    if e is null then
      return null;
    end if;
    if p_two_sided then
      if c > 0 then
        add_line(e, p_target, c, 0, null, c2, 0);
      end if;
      if d > 0 then
        add_line(e, p_target, 0, d, null, 0, d2);
      end if;
    elsif c > d then
      add_line(e, p_target, c - d, 0, null, c2 - d2, 0);
    elsif d > c then
      add_line(e, p_target, 0, d - c, null, 0, d2 - c2);
    end if;
    post(e, p_user);
    return e;
  end;

  function close_year(p_company_id number, p_year number, p_stock number default null, p_user varchar2 default null)
    return number is
    n number;
    e number;
    made number := 0;
    total number := 0;
    total2 number := 0;
    d number := 0;
    c number := 0;
    d2 number := 0;
    c2 number := 0;
  begin
    company_ok(p_company_id);
    select count(*) into n from gl_period where company_id = p_company_id and year = p_year;
    if n = 0 then
      fail(42, 'Η χρήση ' || p_year || ' δεν έχει ανοίξει για την εταιρεία');
    end if;
    if year_closed(p_company_id, p_year) = 'Y' then
      fail(70, 'Η χρήση ' || p_year || ' έχει ήδη κλείσει (αναίρεση κλεισίματος πρώτα)');
    end if;
    select count(*) into n from gl_entry where company_id = p_company_id and year = p_year and status = 'D';
    if n > 0 then
      fail(71, 'Η χρήση ' || p_year || ' έχει ' || n || ' πρόχειρα άρθρα: καταχώριση ή διαγραφή πρώτα');
    end if;
    select count(*) into n from gl_entry where company_id = p_company_id and year = p_year - 1 and status = 'P';
    if n > 0 and year_closed(p_company_id, p_year - 1) = 'N' then
      fail(72, 'Πρώτα το κλείσιμο της χρήσης ' || (p_year - 1));
    end if;
    if p_stock < 0 then
      fail(73, 'Απογραφή λήξης: όχι αρνητική');
    end if;
    -- the next year: no opening of its own standing
    select count(*) into n from gl_entry e
    where e.company_id = p_company_id and e.year = p_year + 1 and e.period = 0 and e.status = 'P'
      and e.reverses_id is null and not exists (select 1 from gl_entry r where r.reverses_id = e.id);
    if n > 0 then
      fail(74, 'Η χρήση ' || (p_year + 1) || ' έχει ήδη ' || n || ' άρθρα ανοίγματος (περίοδος 0): αντιλογισμός πρώτα');
    end if;

    -- FX: the balances in the foreign currencies at the rates of the end of the year
    if fx_write(p_company_id, to_date(p_year || '-12-31', 'YYYY-MM-DD'), null, null,
                next_source(p_company_id, 'CLOSE:' || p_year || ':FX'),
                'Συναλλαγματικές διαφορές αποτίμησης 31/12/' || p_year, 13, p_user) is not null then
      made := made + 1;
    end if;

    -- 1: the cost of the goods sold (with the stock of the end)
    if p_stock is not null then
      for a in (select l.account_code code, sum(l.debit) - sum(l.credit) bal,
                       nvl(sum(l.debit2), 0) - nvl(sum(l.credit2), 0) bal2
                from gl_line l join gl_entry x on x.id = l.entry_id
                where x.company_id = p_company_id and x.year = p_year and x.status = 'P' and l.account_code like '2%'
                group by l.account_code
                having sum(l.debit) - sum(l.credit) <> 0
                order by nlssort(l.account_code, 'NLS_SORT=BINARY')) loop
        if e is null then
          e := new_entry(p_company_id, 'CLS', to_date(p_year || '-12-31', 'YYYY-MM-DD'),
                         'Κόστος πωληθέντων: απογραφή λήξης ' || money(p_stock), 13, p_user,
                         next_source(p_company_id, 'CLOSE:' || p_year || ':1'));
        end if;
        if a.bal > 0 then
          add_line(e, a.code, 0, a.bal, null, 0, a.bal2);
        else
          add_line(e, a.code, -a.bal, 0, null, -a.bal2, 0);
        end if;
        total := total + a.bal;
        total2 := total2 + a.bal2;
      end loop;
      if e is null and p_stock > 0 then
        e := new_entry(p_company_id, 'CLS', to_date(p_year || '-12-31', 'YYYY-MM-DD'),
                       'Κόστος πωληθέντων: απογραφή λήξης ' || money(p_stock), 13, p_user,
                       next_source(p_company_id, 'CLOSE:' || p_year || ':1'));
      end if;
      if e is not null then
        if total > 0 then
          add_line(e, '80.00', total, 0, null, total2, 0);
        elsif total < 0 then
          add_line(e, '80.00', 0, -total, null, 0, -total2);
        end if;
        if p_stock > 0 then
          add_line(e, '20.00.00', p_stock, 0);
          add_line(e, '80.00', 0, p_stock);
        end if;
        post(e, p_user);
        made := made + 1;
      end if;
    end if;

    -- 2-5: the results, to the balance carried forward
    if transfer(p_company_id, p_year, '2', 'Μεταφορά των λογαριασμών 6 και 7 στη γενική εκμετάλλευση',
                sys.odcivarchar2list('6', '7'), '80.00', false, p_user) is not null then
      made := made + 1;
    end if;
    if transfer(p_company_id, p_year, '3', 'Αποτελέσματα χρήσης',
                sys.odcivarchar2list('80', '81', '82', '83', '84', '85'), '86.99.00', false, p_user) is not null then
      made := made + 1;
    end if;
    if transfer(p_company_id, p_year, '4', 'Καθαρά αποτελέσματα χρήσης προς διάθεση',
                sys.odcivarchar2list('86'), '88.00.00', false, p_user) is not null then
      made := made + 1;
    end if;
    select nvl(sum(l.debit) - sum(l.credit), 0) into total
    from gl_line l join gl_entry x on x.id = l.entry_id
    where x.company_id = p_company_id and x.year = p_year and x.status = 'P' and l.account_code like '88%';
    if transfer(p_company_id, p_year, '5', case when total <= 0 then 'Κέρδη χρήσης εις νέο' else 'Ζημίες χρήσης εις νέο' end,
                sys.odcivarchar2list('88'), case when total <= 0 then '42.00.00' else '42.01.00' end, false,
                p_user) is not null then
      made := made + 1;
    end if;

    -- B: the balance sheet of the closing
    e := transfer(p_company_id, p_year, 'B', 'Ισολογισμός κλεισίματος χρήσης ' || p_year,
                  sys.odcivarchar2list('0', '1', '2', '3', '4', '5'), '89.01', true, p_user);
    if e is null then
      fail(75, 'Η χρήση ' || p_year || ' δεν έχει υπόλοιπα για κλείσιμο');
    end if;
    made := made + 1;

    -- the opening of the next year: the same accounts again, against 89.00
    open_year(p_company_id, p_year + 1);
    n := new_entry(p_company_id, 'OPN', to_date((p_year + 1) || '-01-01', 'YYYY-MM-DD'),
                   'Ισολογισμός ανοίγματος χρήσης ' || (p_year + 1), 0, p_user,
                   next_source(p_company_id, 'OPEN:' || (p_year + 1)));
    for l in (select account_code, debit, credit, nvl(debit2, 0) debit2, nvl(credit2, 0) credit2, currency, amount_cur,
                     rate from gl_line
              where entry_id = e and account_code <> '89.01' order by line_no) loop
      add_line(n, l.account_code, l.credit, l.debit, null, l.credit2, l.debit2, l.currency, l.amount_cur, l.rate);
      d := d + l.credit;
      c := c + l.debit;
      d2 := d2 + l.credit2;
      c2 := c2 + l.debit2;
    end loop;
    if c > 0 then
      add_line(n, '89.00', c, 0, null, c2, 0);
    end if;
    if d > 0 then
      add_line(n, '89.00', 0, d, null, 0, d2);
    end if;
    post(n, p_user);
    made := made + 1;

    update gl_period set status = 'C' where company_id = p_company_id and year = p_year;
    return made;
  end;

  function reopen_year(p_company_id number, p_year number, p_user varchar2 default null) return number is
    steps constant sys.odcivarchar2list := sys.odcivarchar2list('B', '5', '4', '3', '2', '1', 'FX');
    e number;
    made number := 0;
  begin
    company_ok(p_company_id);
    if year_closed(p_company_id, p_year) = 'N' then
      fail(76, 'Η χρήση ' || p_year || ' δεν έχει κλείσει');
    end if;
    if year_closed(p_company_id, p_year + 1) = 'Y' then
      fail(77, 'Η χρήση ' || (p_year + 1) || ' έχει κλείσει: πρώτα η αναίρεση εκείνης');
    end if;
    update gl_period set status = 'O' where company_id = p_company_id and year = p_year;
    e := source_entry(p_company_id, 'OPEN:' || (p_year + 1));
    if e is not null then
      e := reverse(e, null, p_user);
      made := made + 1;
    end if;
    for i in 1 .. steps.count loop
      e := source_entry(p_company_id, 'CLOSE:' || p_year || ':' || steps(i));
      if e is not null then
        e := reverse(e, null, p_user);
        made := made + 1;
      end if;
    end loop;
    return made;
  end;

  procedure set_currency2(p_company_id number, p_currency varchar2) is
    cur2 varchar2(3) := upper(trim(p_currency));
    n number;
    r number;
    dec2 number;
  begin
    company_ok(p_company_id);
    if cur2 is not null then
      select count(*) into n from bk_currency where code = cur2 and active = 'Y';
      if n = 0 then
        fail(82, 'Δεν υπάρχει ενεργό νόμισμα ' || cur2 || ' (νομίσματα της τράπεζας)');
      end if;
      if cur2 = bk_core.base_currency then
        fail(82, 'Το ' || cur2 || ' είναι το βασικό νόμισμα: δεύτερο νόμισμα άλλο');
      end if;
    end if;
    select count(*) into n from gl_entry e
    where e.company_id = p_company_id and e.status = 'P' and e.source like 'CLOSE:%:B%'
      and not exists (select 1 from gl_entry x where x.reverses_id = e.id);
    if n > 0 then
      fail(83, 'Η εταιρεία έχει κλεισμένη χρήση: το δεύτερο νόμισμα αλλάζει μετά την αναίρεση του κλεισίματος');
    end if;
    update gl_company set currency2 = cur2 where id = p_company_id;
    dec2 := decimals2(cur2);
    -- each entry again: at the rate of its day; a reversal as what it reverses (before it: its id smaller)
    for e in (select id, entry_date, reverses_id from gl_entry where company_id = p_company_id order by id) loop
      if e.reverses_id is not null then
        update gl_entry x set (currency2, rate2) = (select o.currency2, o.rate2 from gl_entry o where o.id = e.reverses_id)
        where x.id = e.id;
        update gl_line l set (debit2, credit2) = (select o.credit2, o.debit2 from gl_line o
                                                  join gl_entry x on x.reverses_id = o.entry_id
                                                  where x.id = e.id and o.line_no = l.line_no)
        where l.entry_id = e.id;
      else
        r := rate2_of(cur2, e.entry_date);
        update gl_entry set currency2 = cur2, rate2 = r where id = e.id;
        update gl_line set debit2 = case when cur2 is not null then round(debit * r, dec2) end,
                           credit2 = case when cur2 is not null then round(credit * r, dec2) end
        where entry_id = e.id;
        even2(e.id);
      end if;
    end loop;
  end;
  function fx_balances(p_company_id number, p_day date, p_account varchar2 default null,
                       p_entry_id number default null) return t_fxs pipelined is
    r t_fx;
    acc varchar2(30) := trim(p_account);
  begin
    for x in (select l.account_code, l.currency,
                     sum(case when l.debit > 0 then l.amount_cur else -l.amount_cur end) f, sum(l.debit - l.credit) b
              from gl_line l join gl_entry e on e.id = l.entry_id
              where e.company_id = p_company_id and e.year = extract(year from p_day) and e.status = 'P'
                and e.entry_date <= trunc(p_day) and l.currency is not null
                and substr(l.account_code, 1, 1) between '0' and '5'
                and (acc is null or l.account_code = acc or l.account_code like acc || '.%'
                     or (length(acc) = 1 and substr(l.account_code, 1, 1) = acc))
                and (p_entry_id is null
                     or (l.account_code, l.currency) in (select account_code, currency from gl_line
                                                         where entry_id = p_entry_id and currency is not null))
              group by l.account_code, l.currency
              order by nlssort(l.account_code, 'NLS_SORT=BINARY'), l.currency) loop
      if p_entry_id is null or x.f = 0 then
        r.account_code := x.account_code;
        r.currency := x.currency;
        r.balance_cur := x.f;
        r.balance := x.b;
        r.rate := rate2_of(x.currency, p_day);
        r.at_rate := round(x.f / r.rate, 2);
        r.diff := r.at_rate - x.b;
        pipe row (r);
      end if;
    end loop;
    return;
  end;

  -- the exchange differences of the balances (all, or those of an entry at zero) written: each account in its
  -- currency (an amount 0 in it), the gains on 81.02.00, the losses on 81.00.00; the entry posted, or null
  function fx_write(p_company_id number, p_day date, p_account varchar2, p_entry_id number, p_source varchar2,
                    p_descr varchar2, p_period number, p_user varchar2) return number is
    e number;
    gain number := 0;
    loss number := 0;
  begin
    for r in (select * from table(fx_balances(p_company_id, p_day, p_account, p_entry_id)) where diff <> 0) loop
      if e is null then
        e := new_entry(p_company_id, 'GEN', p_day, p_descr, p_period, p_user, p_source);
      end if;
      if r.diff > 0 then
        add_line(e, r.account_code, r.diff, 0, 'Συναλλαγματική διαφορά ' || r.currency, null, null, r.currency, 0, r.rate);
        gain := gain + r.diff;
      else
        add_line(e, r.account_code, 0, -r.diff, 'Συναλλαγματική διαφορά ' || r.currency, null, null, r.currency, 0, r.rate);
        loss := loss - r.diff;
      end if;
    end loop;
    if e is null then
      return null;
    end if;
    if gain > 0 then
      add_line(e, '81.02.00', 0, gain);
    end if;
    if loss > 0 then
      add_line(e, '81.00.00', loss, 0);
    end if;
    post(e, p_user);
    return e;
  end;

  function fx_differences(p_company_id number, p_day date, p_account varchar2 default null,
                          p_user varchar2 default null) return number is
  begin
    company_ok(p_company_id);
    return fx_write(p_company_id, trunc(p_day), p_account, null,
                    next_source(p_company_id, 'FX:' || to_char(p_day, 'YYYY-MM-DD')),
                    'Συναλλαγματικές διαφορές αποτίμησης ' || to_char(p_day, 'DD/MM/YYYY'), null, p_user);
  end;

  procedure set_vat(p_code varchar2, p_descr varchar2, p_side varchar2, p_rate number, p_account varchar2,
                    p_active varchar2 default 'Y') is
    code_ varchar2(30) := upper(trim(p_code));
    acc varchar2(30) := trim(p_account);
  begin
    if code_ is null or not regexp_like(code_, '^[A-Z0-9]{1,6}$') then
      fail(91, 'Κωδικός ΦΠΑ: 1-6 λατινικά κεφαλαία ή ψηφία (π.χ. S24)');
    end if;
    if trim(p_descr) is null then
      fail(91, 'Ο κωδικός ΦΠΑ θέλει περιγραφή');
    end if;
    if nvl(upper(p_side), '-') not in ('S', 'P') then
      fail(91, 'Κωδικός ΦΠΑ: S πωλήσεις (εκροές) ή P αγορές - δαπάνες (εισροές)');
    end if;
    if p_rate is null or p_rate < 0 or p_rate > 100 then
      fail(91, 'Συντελεστής ΦΠΑ: 0 έως 100');
    end if;
    if nvl(upper(p_active), 'Y') not in ('Y', 'N') then
      fail(91, 'Ενεργός: Y ή N');
    end if;
    if acc is null and p_rate > 0 then
      fail(92, 'Ο κωδικός ΦΠΑ ' || code_ || ' (' || p_rate || '%) θέλει λογαριασμό ΦΠΑ (π.χ. 54.00.70)');
    end if;
    if acc is not null and postable(acc) = 'N' then
      fail(92, 'Ο λογαριασμός ' || acc || ' δεν υπάρχει ή δεν κινείται (έχει αναλυτικούς ή είναι ανενεργός)');
    end if;
    merge into gl_vat v
    using (select code_ code from dual) x on (v.code = x.code)
    when matched then update set v.descr = trim(p_descr), v.side = upper(p_side), v.rate = p_rate, v.account_code = acc,
                                 v.active = nvl(upper(p_active), 'Y')
    when not matched then insert (code, descr, side, rate, account_code, active)
                          values (code_, trim(p_descr), upper(p_side), p_rate, acc, nvl(upper(p_active), 'Y'));
  end;

  function vat_rows(p_company_id number, p_year number, p_from number default 1, p_to number default 12)
    return t_vats pipelined is
    f number := greatest(nvl(p_from, 1), 1);
    t number := least(nvl(p_to, 12), 12);
    r t_vat;
  begin
    -- each code: those active, and those with lines in the periods
    for x in (select v.side, v.code, v.account_code, v.descr, v.rate, v.active,
                     sum(case when l.vat_role = 'B' then case v.side when 'S' then l.credit - l.debit
                                                                     else l.debit - l.credit end end) base,
                     sum(case when l.vat_role = 'V' then case v.side when 'S' then l.credit - l.debit
                                                                     else l.debit - l.credit end end) vat,
                     count(l.id) lines
              from gl_vat v
              left join (gl_line l join gl_entry e on e.id = l.entry_id and e.company_id = p_company_id
                                                  and e.year = p_year and e.status = 'P' and e.period between f and t)
                on l.vat_code = v.code
              group by v.side, v.code, v.account_code, v.descr, v.rate, v.active
              having count(l.id) > 0 or v.active = 'Y'
              order by decode(v.side, 'S', 1, 2), v.rate desc, v.code) loop
      r.side := x.side;
      r.code := x.code;
      r.account_code := x.account_code;
      r.descr := x.descr;
      r.rate := x.rate;
      r.base := nvl(x.base, 0);
      r.vat := nvl(x.vat, 0);
      pipe row (r);
    end loop;
    -- the lines without a code on the accounts of the VAT (those of the codes, those of their lines of VAT)
    for x in (with acc as (
                select account_code, max(side) side
                from (select account_code, side from gl_vat where account_code is not null
                      union
                      select l.account_code, v.side from gl_line l join gl_vat v on v.code = l.vat_code
                      where l.vat_role = 'V')
                group by account_code)
              select acc.side, acc.account_code, a.descr,
                     sum(case acc.side when 'S' then l.credit - l.debit else l.debit - l.credit end) vat
              from gl_line l join acc on acc.account_code = l.account_code
              join gl_account a on a.code = l.account_code
              join gl_entry e on e.id = l.entry_id
              left join gl_entry o on o.id = e.reverses_id
              where e.company_id = p_company_id and e.year = p_year and e.status = 'P' and e.period between f and t
                and l.vat_code is null
                -- (not a settlement of the VAT, the closing, the opening, nor a reversal of one)
                and coalesce(e.source, o.source, '-') not like 'VAT:%'
                and coalesce(e.source, o.source, '-') not like 'CLOSE:%'
                and coalesce(e.source, o.source, '-') not like 'OPEN:%'
              group by acc.side, acc.account_code, a.descr
              having sum(l.debit - l.credit) <> 0
              order by decode(acc.side, 'S', 1, 2), acc.account_code) loop
      r.side := x.side;
      r.code := null;
      r.account_code := x.account_code;
      r.descr := x.descr;
      r.rate := null;
      r.base := null;
      r.vat := x.vat;
      pipe row (r);
    end loop;
    return;
  end;

  function vat_settled(p_company_id number, p_year number) return number is
    v number;
  begin
    select max(to_number(regexp_substr(e.source, '^VAT:[0-9]+:([0-9]+)', 1, 1, null, 1))) into v
    from gl_entry e
    where e.company_id = p_company_id and e.year = p_year and e.status = 'P' and e.source like 'VAT:' || p_year || ':%'
      and not exists (select 1 from gl_entry r where r.reverses_id = e.id);
    return nvl(v, 0);
  end;

  function vat_settle(p_company_id number, p_year number, p_to number, p_from number default null,
                      p_account varchar2 default '54.00.99', p_user varchar2 default null) return number is
    type t_bal is table of number index by varchar2(30);
    bal t_bal;
    acc varchar2(30) := nvl(trim(p_account), '54.00.99');
    f number := nvl(p_from, p_to);
    last_ number;
    tot number := 0;
    e number;
    k varchar2(30);
    words varchar2(200 char);
  begin
    company_ok(p_company_id);
    if p_to is null or p_to not between 1 and 12 or f not between 1 and p_to or trunc(p_to) <> p_to or trunc(f) <> f then
      fail(95, 'Εκκαθάριση ΦΠΑ: έως μια περίοδο 1-12 (από: 1 έως αυτή)');
    end if;
    if postable(acc) = 'N' then
      fail(92, 'Ο λογαριασμός ' || acc || ' δεν υπάρχει ή δεν κινείται (έχει αναλυτικούς ή είναι ανενεργός)');
    end if;
    last_ := vat_settled(p_company_id, p_year);
    if last_ >= p_to then
      fail(96, 'Ο ΦΠΑ του ' || p_year || ' έχει εκκαθαριστεί έως την περίοδο ' || last_
               || ': η επόμενη εκκαθάριση μετά από αυτή (ή πρώτα αντιλογισμός της)');
    end if;
    -- each account of the VAT, its balance at the end of the period (with the settlements before)
    for x in (with va as (
                select account_code from gl_vat where account_code is not null
                union
                select l.account_code from gl_line l where l.vat_role = 'V')
              select l.account_code, sum(l.debit - l.credit) bal
              from gl_line l join gl_entry e on e.id = l.entry_id
              where e.company_id = p_company_id and e.year = p_year and e.status = 'P' and e.period <= p_to
                and l.account_code in (select account_code from va) and l.account_code <> acc
              group by l.account_code
              having sum(l.debit - l.credit) <> 0) loop
      bal(x.account_code) := x.bal;
      tot := tot + x.bal;
    end loop;
    if bal.count = 0 then
      return null;
    end if;
    words := 'Εκκαθάριση ΦΠΑ ' || case when f < p_to then lpad(f, 2, '0') || '-' end || lpad(p_to, 2, '0') || '/' || p_year
             || case when tot < 0 then ' · για απόδοση ' || money(-tot)
                     when tot > 0 then ' · πιστωτικό υπόλοιπο ' || money(tot)
                     else ' · μηδενικό' end;
    e := new_entry(p_company_id, 'GEN', last_day(to_date(p_year || '-' || p_to || '-01', 'YYYY-MM-DD')), words, p_to,
                   p_user, next_source(p_company_id, 'VAT:' || p_year || ':' || p_to));
    -- (each account to zero; the debits first, each in the order of the chart)
    for pass in 1 .. 2 loop
      k := bal.first;
      while k is not null loop
        if pass = 1 and bal(k) < 0 then
          add_line(e, k, -bal(k), 0);
        elsif pass = 2 and bal(k) > 0 then
          add_line(e, k, 0, bal(k));
        end if;
        k := bal.next(k);
      end loop;
    end loop;
    if tot > 0 then
      add_line(e, acc, tot, 0);
    elsif tot < 0 then
      add_line(e, acc, 0, -tot);
    end if;
    post(e, p_user);
    return e;
  end;

  procedure set_bank(p_account_id number, p_company_id number, p_gl_code varchar2, p_from date default null,
                     p_active varchar2 default 'Y') is
    n number;
    from_ date := trunc(p_from);
  begin
    if trim(p_gl_code) is null then
      delete from gl_bank where account_id = p_account_id;
      return;
    end if;
    company_ok(p_company_id);
    select count(*) into n
    from bk_account a join bk_product p on p.id = a.product_id
    where a.id = p_account_id and p.kind in ('CUR', 'SAV');
    if n = 0 then
      fail(23, 'Δεν υπάρχει λογαριασμός καταθέσεων ' || p_account_id || ' στην τράπεζα (όψεως ή ταμιευτηρίου)');
    end if;
    if postable(trim(p_gl_code)) = 'N' then
      fail(24, 'Ο λογαριασμός ' || trim(p_gl_code) || ' δεν υπάρχει ή δεν κινείται');
    end if;
    if nvl(p_active, '-') not in ('Y', 'N') then
      fail(28, 'Ενεργός: Y ή N');
    end if;
    if from_ is null then
      select min(year) into n from gl_period where company_id = p_company_id;
      if n is null then
        fail(29, 'Η εταιρεία ' || p_company_id || ' δεν έχει ανοιχτή χρήση: πρώτα άνοιγμα χρήσης (ή ημερομηνία έναρξης)');
      end if;
      from_ := to_date(n || '-01-01', 'YYYY-MM-DD');
    end if;
    merge into gl_bank b
    using (select p_account_id account_id from dual) s on (b.account_id = s.account_id)
    when matched then update set company_id = p_company_id, gl_code = trim(p_gl_code), from_date = from_, active = p_active
    when not matched then insert (account_id, company_id, gl_code, from_date, active)
                          values (p_account_id, p_company_id, trim(p_gl_code), from_, p_active);
  end;

  procedure set_bank_map(p_company_id number, p_op varchar2, p_gl_code varchar2) is
    op_ varchar2(10) := upper(trim(p_op));
  begin
    if op_ is null or op_ not in ('DEP', 'WDR', 'TRI', 'TRO', 'INC', 'OUT', 'PUR', 'FEE', 'INT', 'TAX', 'IEX') then
      fail(25, 'Κίνηση τράπεζας: DEP WDR TRI TRO INC OUT PUR FEE INT TAX IEX');
    end if;
    if p_company_id is not null then
      company_ok(p_company_id);
    end if;
    delete from gl_bank_map where nvl(company_id, 0) = nvl(p_company_id, 0) and op = op_;
    if trim(p_gl_code) is null then
      return;
    end if;
    if postable(trim(p_gl_code)) = 'N' then
      fail(26, 'Αντιστοίχιση τράπεζας: ο λογαριασμός ' || trim(p_gl_code) || ' δεν υπάρχει ή δεν κινείται');
    end if;
    insert into gl_bank_map (company_id, op, gl_code) values (p_company_id, op_, trim(p_gl_code));
  end;

  function bank_account(p_company_id number, p_op varchar2) return varchar2 is
    v varchar2(30);
  begin
    select max(gl_code) keep (dense_rank first order by case when company_id is not null then 0 else 1 end)
      into v
    from gl_bank_map
    where (company_id = p_company_id or company_id is null) and op = p_op;
    return v;
  end;

  function bank_pending(p_company_id number, p_to date default null) return t_banks pipelined is
    r t_bank;
  begin
    for x in (
      with l as (
        select x.id entry_id, l.id line_id, x.book_date, x.kind, x.descr, l.account_id, a.iban, b.gl_code,
               -- (the bank credits the account: money in for the company, a debit in its books)
               nvl(l.base_credit, l.credit) - nvl(l.base_debit, l.debit) amount,
               l.credit - l.debit amount_cur, l.currency,
               case
                 when l.op is not null then l.op
                 when coalesce(o.kind, x.kind) = 'INT' then
                   -- (the interest: credited, its tax, else charged; a reversal as what it reverses)
                   case
                     when case when x.kind = 'REV' then l.debit else l.credit end > 0 then 'INT'
                     when exists (select 1 from bk_line t where t.entry_id = coalesce(o.id, x.id) and t.gl_code = 'TAX')
                       then 'TAX'
                     else 'IEX'
                   end
                 when coalesce(o.kind, x.kind) = 'PUR' then 'PUR'
                 when case when x.kind = 'REV' then l.debit else l.credit end > 0 then 'TRI'
                 else 'TRO'
               end op
        from gl_bank b
        join bk_account a on a.id = b.account_id
        join bk_line l on l.account_id = b.account_id
        join bk_entry x on x.id = l.entry_id
        left join bk_entry o on o.id = x.reversal_of
        where b.company_id = p_company_id and b.active = 'Y'
          and x.book_date >= b.from_date and (p_to is null or x.book_date <= trunc(p_to))
          and l.debit + l.credit > 0
          -- (not the payments of its payroll: post_payroll)
          and not exists (select 1 from py_run_emp re join py_run pr on pr.id = re.run_id
                          join gl_company c on c.employer_id = pr.employer_id
                          where c.id = p_company_id and re.entry_id in (x.id, o.id))
          -- (not those in its books: an entry of it standing, or a draft)
          and not exists (select 1 from gl_entry g
                          where g.company_id = p_company_id
                            and (g.source = 'BK:' || x.id or g.source like 'BK:' || x.id || '#%')
                            and (g.status = 'D' or not exists (select 1 from gl_entry v where v.reverses_id = g.id)))
      )
      select l.*,
             case when op in ('TRI', 'TRO')
                       and count(case when op = 'TRI' then 1 end) over (partition by entry_id) > 0
                       and count(case when op = 'TRO' then 1 end) over (partition by entry_id) > 0
                  then 'Y' else 'N' end internal
      from l
      order by book_date, entry_id, line_id) loop
      r.entry_id := x.entry_id;
      r.line_id := x.line_id;
      r.book_date := x.book_date;
      r.kind := x.kind;
      r.descr := x.descr;
      r.account_id := x.account_id;
      r.iban := x.iban;
      r.gl_code := x.gl_code;
      r.op := x.op;
      r.internal := x.internal;
      r.contra_code := case when x.internal = 'N' then bank_account(p_company_id, x.op) end;
      r.debit := greatest(x.amount, 0);
      r.credit := greatest(-x.amount, 0);
      r.currency := case when x.currency <> bk_core.base_currency then x.currency end;
      r.amount_cur := case when x.currency <> bk_core.base_currency then x.amount_cur end;
      pipe row (r);
    end loop;
    return;
  end;

  -- the words of a kind of movement of the bank
  function bank_words(p_op varchar2) return varchar2 is
  begin
    return case p_op
             when 'DEP' then 'Κατάθεση μετρητών'
             when 'WDR' then 'Ανάληψη μετρητών'
             when 'TRI' then 'Μεταφορά προς τον λογαριασμό'
             when 'TRO' then 'Μεταφορά από τον λογαριασμό'
             when 'INC' then 'Εισερχόμενο έμβασμα'
             when 'OUT' then 'Εξερχόμενο έμβασμα'
             when 'PUR' then 'Αγορά με κάρτα'
             when 'FEE' then 'Προμήθεια τράπεζας'
             when 'INT' then 'Πιστωτικοί τόκοι'
             when 'TAX' then 'Φόρος τόκων'
             when 'IEX' then 'Χρεωστικοί τόκοι'
             else p_op
           end;
  end;

  function post_bank(p_company_id number, p_to date default null, p_post varchar2 default 'Y',
                     p_user varchar2 default null) return number is
    e number;
    last_ number := -1;
    made number := 0;
    fx number := 0;
    -- (the entry before: the difference of the rates of a transfer between its own accounts on 81; posted)
    procedure done_ is
    begin
      if e is null then
        return;
      end if;
      fx := round(fx, 2);
      if fx > 0 then
        add_line(e, '81.02.00', 0, fx, 'Διαφορά ισοτιμίας μεταφοράς');
      elsif fx < 0 then
        add_line(e, '81.00.00', -fx, 0, 'Διαφορά ισοτιμίας μεταφοράς');
      end if;
      if p_post = 'Y' then
        post(e, p_user);
      end if;
    end;
  begin
    company_ok(p_company_id);
    if nvl(p_post, '-') not in ('Y', 'N') then
      fail(28, 'Καταχώριση: Y ή N (πρόχειρα)');
    end if;
    savepoint post_bank_;
    for r in (select * from table(bank_pending(p_company_id, p_to)) order by book_date, entry_id, line_id) loop
      if r.entry_id <> last_ then
        done_;
        e := new_entry(p_company_id, 'BNK', r.book_date,
                       substr('Τράπεζα: ' || nvl(r.descr, bank_words(r.op)), 1, 200), null, p_user,
                       next_source(p_company_id, 'BK:' || r.entry_id));
        last_ := r.entry_id;
        fx := 0;
        made := made + 1;
      end if;
      if r.internal = 'N' and r.contra_code is null then
        fail(27, bank_words(r.op) || ' (' || r.op || '): χωρίς λογαριασμό στην αντιστοίχιση της τράπεζας');
      end if;
      add_line(e, r.gl_code, r.debit, r.credit, substr(bank_words(r.op) || ' ' || r.iban, 1, 200), null, null,
               r.currency, r.amount_cur,
               case when r.currency is not null then abs(r.amount_cur) / (r.debit + r.credit) end);
      if r.internal = 'N' then
        add_line(e, r.contra_code, r.credit, r.debit, bank_words(r.op));
      else
        fx := fx + r.debit - r.credit;
      end if;
    end loop;
    done_;
    return made;
  exception
    when others then
      rollback to post_bank_;
      raise;
  end;

  procedure set_cost_center(p_company_id number, p_code varchar2, p_descr varchar2, p_active varchar2 default 'Y') is
    code_ varchar2(100) := upper(trim(p_code));
  begin
    company_ok(p_company_id);
    if code_ is null or not regexp_like(code_, '^[A-Z0-9_-]{1,10}$') then
      fail(34, 'Κωδικός κέντρου κόστους: έως 10 λατινικά γράμματα, ψηφία, _ ή -');
    end if;
    if trim(p_descr) is null then
      fail(34, 'Το κέντρο κόστους θέλει περιγραφή');
    end if;
    if nvl(p_active, '-') not in ('Y', 'N') then
      fail(34, 'Ενεργό: Y ή N');
    end if;
    merge into gl_cost_center c
    using (select p_company_id company_id, code_ code from dual) s on (c.company_id = s.company_id and c.code = s.code)
    when matched then update set descr = trim(p_descr), active = p_active
    when not matched then insert (company_id, code, descr, active) values (p_company_id, code_, trim(p_descr), p_active);
  end;

  procedure set_cc_key(p_company_id number, p_code varchar2, p_descr varchar2, p_parts varchar2) is
    code_ varchar2(100) := upper(trim(p_code));
    k number;
    tot number := 0;
    cc varchar2(100);
    pct number;
    n number;
  begin
    company_ok(p_company_id);
    if code_ is null or not regexp_like(code_, '^[A-Z0-9_-]{1,10}$') then
      fail(37, 'Κωδικός κλειδιού κατανομής: έως 10 λατινικά γράμματα, ψηφία, _ ή -');
    end if;
    select max(id) into k from gl_cc_key where company_id = p_company_id and code = code_;
    if trim(p_parts) is null then
      delete from gl_cc_key_part where key_id = k;
      delete from gl_cc_key where id = k;
      return;
    end if;
    if trim(p_descr) is null then
      fail(37, 'Το κλειδί κατανομής θέλει περιγραφή');
    end if;
    if k is null then
      insert into gl_cc_key (company_id, code, descr) values (p_company_id, code_, trim(p_descr)) returning id into k;
    else
      update gl_cc_key set descr = trim(p_descr) where id = k;
      delete from gl_cc_key_part where key_id = k;
    end if;
    for x in (select trim(regexp_substr(p_parts, '[^;]+', 1, level)) part from dual
              connect by level <= regexp_count(p_parts, '[^;]+')) loop
      if x.part is not null then
        if not regexp_like(x.part, '^[A-Za-z0-9_-]+ *= *[0-9]+([.,][0-9]+)?$') then
          fail(37, 'Κλειδί κατανομής: κέντρο=ποσοστό;κέντρο=ποσοστό (όχι «' || x.part || '»)');
        end if;
        cc := trim(regexp_substr(x.part, '^[^=]+'));
        pct := to_number(replace(trim(regexp_substr(x.part, '[^=]+$')), ',', '.'), '9999D9999',
                         'NLS_NUMERIC_CHARACTERS=''.,''');
        if pct <= 0 or pct > 100 then
          fail(37, 'Κλειδί κατανομής: ποσοστό πάνω από 0 και έως 100 (' || x.part || ')');
        end if;
        n := center_of(p_company_id, cc);
        select count(*) into tot from gl_cc_key_part where key_id = k and center_id = n;
        if tot > 0 then
          fail(37, 'Κλειδί κατανομής: το κέντρο ' || upper(cc) || ' δύο φορές');
        end if;
        insert into gl_cc_key_part (key_id, center_id, pct) values (k, n, pct);
      end if;
    end loop;
    select nvl(sum(pct), 0) into tot from gl_cc_key_part where key_id = k;
    if tot <> 100 then
      fail(37, 'Κλειδί κατανομής: τα ποσοστά κάνουν ' || to_char(tot, 'FM990D0999', 'NLS_NUMERIC_CHARACTERS='',.''')
               || ', όχι 100');
    end if;
  end;
end gl_core;
/

-- the runs of the payroll of the employers with a company, and their entries standing (accrual, payment)
create or replace view gl_py_run_v as
select c.id company_id, r.id run_id, r.year, r.month, r.type_code, t.descr type_descr, r.status,
       (select nvl(sum(n.amount), 0) from py_result n where n.run_id = r.id and n.item_code = t.net_item) net,
       gl_core.source_entry(c.id, 'PY:' || r.id) accrual_id,
       gl_core.source_entry(c.id, 'PYPAY:' || r.id) payment_id
from py_run r join py_type t on t.code = r.type_code
join gl_company c on c.employer_id = r.employer_id;

-- an entry with its sums and the entry that reversed it
create or replace view gl_entry_v as
select e.id, e.company_id, e.journal_code, e.year, e.period, e.no, e.entry_date, e.descr, e.status, e.reverses_id,
       r.id reversed_by, e.source, e.created_by, e.created_at, e.posted_by, e.posted_at,
       (select nvl(sum(l.debit), 0) from gl_line l where l.entry_id = e.id) debit,
       (select nvl(sum(l.credit), 0) from gl_line l where l.entry_id = e.id) credit,
       (select count(*) from gl_line l where l.entry_id = e.id) lines,
       e.currency2, e.rate2,
       (select sum(l.debit2) from gl_line l where l.entry_id = e.id) debit2,
       (select sum(l.credit2) from gl_line l where l.entry_id = e.id) credit2
from gl_entry e left join gl_entry r on r.reverses_id = e.id;

-- the years of each company: their periods open, their entries, closed or not
create or replace view gl_year_v as
select p.company_id, p.year, count(*) periods, sum(case when p.status = 'O' then 1 else 0 end) open_periods,
       (select count(*) from gl_entry e where e.company_id = p.company_id and e.year = p.year and e.status = 'P') posted,
       (select count(*) from gl_entry e where e.company_id = p.company_id and e.year = p.year and e.status = 'D') drafts,
       gl_core.year_closed(p.company_id, p.year) closed
from gl_period p
group by p.company_id, p.year;

-- what is wrong (none: all is right)
-- the posted lines of the expenses and the revenues (kinds X R) with their cost center (none: null): an expense its
-- amount debit - credit, a revenue credit - debit
create or replace view gl_cc_v as
select e.company_id, e.year, e.period, e.entry_date, e.id entry_id, e.journal_code, e.no, e.descr entry_descr,
       l.line_no, l.account_code, a.descr account_descr, a.kind, l.debit, l.credit, l.descr,
       case a.kind when 'X' then l.debit - l.credit else l.credit - l.debit end amount,
       c.id center_id, c.code center_code, c.descr center_descr
from gl_line l
join gl_entry e on e.id = l.entry_id
join gl_account a on a.code = l.account_code
left join gl_cost_center c on c.id = l.cost_center_id
where e.status = 'P' and a.kind in ('X', 'R');

create or replace view gl_check as
select 'BALANCE' what, to_char(e.id) ref, 'debits ' || nvl(sum(l.debit), 0) || ', credits ' || nvl(sum(l.credit), 0)
       || ', lines ' || count(l.id) detail
from gl_entry e left join gl_line l on l.entry_id = e.id
where e.status = 'P'
group by e.id
having nvl(sum(l.debit), 0) <> nvl(sum(l.credit), 0) or count(l.id) < 2
union all
select 'CURRENCY2', to_char(e.id), e.currency2 || ': debits ' || nvl(sum(l.debit2), 0) || ', credits '
       || nvl(sum(l.credit2), 0)
from gl_entry e join gl_line l on l.entry_id = e.id
where e.status = 'P' and e.currency2 is not null
group by e.id, e.currency2
having nvl(sum(l.debit2), 0) <> nvl(sum(l.credit2), 0) or count(l.debit2) <> count(*)
union all
select 'ACCOUNT', l.entry_id || '/' || l.line_no, 'on ' || l.account_code || ', an account with children'
from gl_line l
where exists (select 1 from gl_account c where c.parent_code = l.account_code)
union all
-- a line of VAT: right after the line of its net value, of the same code
select 'VAT', l.entry_id || '/' || l.line_no, 'a line of VAT ' || l.vat_code || ' not after its net value'
from gl_line l
where l.vat_role = 'V'
  and not exists (select 1 from gl_line b where b.entry_id = l.entry_id and b.line_no = l.line_no - 1
                                          and b.vat_role = 'B' and b.vat_code = l.vat_code)
union all
select 'CC', l.entry_id || '/' || l.line_no, 'the cost center ' || c.code || ' of another company, or not on an '
       || 'expense or a revenue (' || l.account_code || ')'
from gl_line l join gl_entry e on e.id = l.entry_id join gl_cost_center c on c.id = l.cost_center_id
join gl_account a on a.code = l.account_code
where c.company_id <> e.company_id or a.kind not in ('X', 'R')
union all
select 'PARENT', a.code, 'its parent ' || a.parent_code || ', the code says ' || nvl(gl_core.parent_of(a.code), '-')
from gl_account a
where decode(a.parent_code, gl_core.parent_of(a.code), 1, 0) = 0
union all
select 'PERIOD', to_char(e.id), 'year ' || e.year || ' period ' || e.period || ', its date '
       || to_char(e.entry_date, 'YYYY-MM-DD')
from gl_entry e
where e.year <> extract(year from e.entry_date)
   or (e.period between 1 and 12 and e.period <> extract(month from e.entry_date))
   or (e.period = 0 and to_char(e.entry_date, 'MMDD') <> '0101')
   or (e.period = 13 and to_char(e.entry_date, 'MMDD') <> '1231')
union all
select 'NUMBER', e.company_id || '/' || e.journal_code || '/' || e.year, 'posted ' || count(*) || ', numbers 1-'
       || max(e.no) || ', its counter ' || max(k.last_no)
from gl_entry e left join gl_counter k on k.company_id = e.company_id and k.journal_code = e.journal_code
                                       and k.year = e.year
where e.status = 'P'
group by e.company_id, e.journal_code, e.year
having count(*) <> max(e.no) or max(e.no) <> nvl(max(k.last_no), -1);
