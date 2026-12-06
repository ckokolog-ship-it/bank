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
  function new_entry(p_company_id number, p_journal varchar2, p_date date, p_descr varchar2,
                     p_period number default null, p_user varchar2 default null, p_source varchar2 default null)
    return number;
  -- a draft again: its date, its period, its description, no lines (add_line again)
  procedure set_entry(p_id number, p_date date, p_descr varchar2, p_period number default null);
  procedure add_line(p_entry_id number, p_account varchar2, p_debit number, p_credit number,
                     p_descr varchar2 default null);
  procedure post(p_id number, p_user varchar2 default null);
  procedure remove_entry(p_id number);
  -- a reversal of a posted entry: a new one, posted, on a day (none: that of the entry)
  function reverse(p_id number, p_date date default null, p_user varchar2 default null) return number;
end gl_core;
/

create or replace package body gl_core as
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

  function new_entry(p_company_id number, p_journal varchar2, p_date date, p_descr varchar2,
                     p_period number default null, p_user varchar2 default null, p_source varchar2 default null)
    return number is
    id_ number;
    per number := period_of(p_date, p_period);
    n number;
  begin
    company_ok(p_company_id);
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
    insert into gl_entry (company_id, journal_code, year, period, entry_date, descr, status, source, created_by)
    values (p_company_id, p_journal, extract(year from p_date), per, trunc(p_date), trim(p_descr), 'D', p_source,
            nvl(p_user, sys_context('userenv', 'client_identifier')))
    returning id into id_;
    return id_;
  end;

  procedure set_entry(p_id number, p_date date, p_descr varchar2, p_period number default null) is
    e gl_entry%rowtype := draft(p_id);
    per number := period_of(p_date, p_period);
  begin
    if trim(p_descr) is null then
      fail(47, 'Το άρθρο θέλει αιτιολογία');
    end if;
    period_open(e.company_id, extract(year from p_date), per);
    delete from gl_line where entry_id = p_id;
    update gl_entry set entry_date = trunc(p_date), year = extract(year from p_date), period = per, descr = trim(p_descr)
    where id = p_id;
  end;

  procedure add_line(p_entry_id number, p_account varchar2, p_debit number, p_credit number,
                     p_descr varchar2 default null) is
    e gl_entry%rowtype := draft(p_entry_id);
    d number := round(nvl(p_debit, 0), 2);
    c number := round(nvl(p_credit, 0), 2);
    n number;
  begin
    select count(*) into n from gl_account where code = trim(p_account);
    if n = 0 then
      fail(50, 'Δεν υπάρχει ο λογαριασμός ' || p_account);
    end if;
    if postable(trim(p_account)) = 'N' then
      fail(51, 'Ο λογαριασμός ' || trim(p_account) || ' δεν κινείται (έχει αναλυτικούς ή είναι ανενεργός)');
    end if;
    if d < 0 or c < 0 then
      fail(52, 'Χρέωση και πίστωση: όχι αρνητικά (αντίστροφα: στην άλλη στήλη)');
    end if;
    if (d = 0 and c = 0) or (d <> 0 and c <> 0) then
      fail(53, 'Κάθε γραμμή: χρέωση ή πίστωση, μία από τις δύο');
    end if;
    select nvl(max(line_no), 0) + 1 into n from gl_line where entry_id = p_entry_id;
    insert into gl_line (entry_id, line_no, account_code, debit, credit, descr)
    values (p_entry_id, n, trim(p_account), d, c, p_descr);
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
    update gl_entry set reverses_id = p_id where id = id_;
    for l in (select account_code, debit, credit, descr from gl_line where entry_id = p_id order by line_no) loop
      insert into gl_line (entry_id, line_no, account_code, debit, credit, descr)
      select id_, nvl(max(line_no), 0) + 1, l.account_code, l.credit, l.debit, l.descr from gl_line where entry_id = id_;
    end loop;
    post(id_, p_user);
    return id_;
  end;
end gl_core;
/

-- an entry with its sums and the entry that reversed it
create or replace view gl_entry_v as
select e.id, e.company_id, e.journal_code, e.year, e.period, e.no, e.entry_date, e.descr, e.status, e.reverses_id,
       r.id reversed_by, e.source, e.created_by, e.created_at, e.posted_by, e.posted_at,
       (select nvl(sum(l.debit), 0) from gl_line l where l.entry_id = e.id) debit,
       (select nvl(sum(l.credit), 0) from gl_line l where l.entry_id = e.id) credit,
       (select count(*) from gl_line l where l.entry_id = e.id) lines
from gl_entry e left join gl_entry r on r.reverses_id = e.id;

-- what is wrong (none: all is right)
create or replace view gl_check as
select 'BALANCE' what, to_char(e.id) ref, 'debits ' || nvl(sum(l.debit), 0) || ', credits ' || nvl(sum(l.credit), 0)
       || ', lines ' || count(l.id) detail
from gl_entry e left join gl_line l on l.entry_id = e.id
where e.status = 'P'
group by e.id
having nvl(sum(l.debit), 0) <> nvl(sum(l.credit), 0) or count(l.id) < 2
union all
select 'ACCOUNT', l.entry_id || '/' || l.line_no, 'on ' || l.account_code || ', an account with children'
from gl_line l
where exists (select 1 from gl_account c where c.parent_code = l.account_code)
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
