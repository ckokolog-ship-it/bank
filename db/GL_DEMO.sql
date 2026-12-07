-- GL_DEMO.sql -- books to try (GL_*): a trading company with entries at random in the year of the open day of the
-- bank, from 1/1 up to it -- its opening, invoices of sales (goods and services, ΦΠΑ 24%: each its code of the VAT,
-- the VAT by itself) and of purchases and expenses, receipts from customers, payments to suppliers, rent,
-- electricity, telephone, fees of the bank, cash; some drafts in its last month and one reversal; the VAT of each
-- month before the last settled and paid; its cost centers (ADM SAL WH, a key GEN), each month an entry by them.
-- Then each employer of the payroll gets a company (if it has none), its year opened, its paid runs into its books,
-- its account of the bank too (its other movements, GL_BANK). All through GL_CORE (its rules as always), GL_CHECK
-- after.
-- Its purchases from abroad in USD and its sales abroad in GBP, at the rates of the bank, most of them paid later at
-- the rate of that day (the exchange differences by themselves); its second currency none (that of a company, not
-- used: taken away, if the demo of before set it). Names and numbers made up. Again: the company of the demo is not
-- filled a second time (its lines in foreign currencies only when it has none); the payroll only what is missing.
--
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@BK_DB @GL_DEMO.sql        (after PY_DEMO.sql, for the payroll)
set serveroutput on size unlimited
set feedback off
declare
  d      date := bk_core.open_day;
  y      number := extract(year from bk_core.open_day);
  co     number;
  e      number;
  n      number;
  made   number := 0;
  fxp    number;
  drafts number := 0;
  day_   date;
  net    number;
  vat    number;
  type t_names is table of varchar2(60 char);
  customers t_names := t_names('Πελάτης Άλφα (lab)', 'Πελάτης Βήτα (lab)', 'Πελάτης Γάμμα (lab)', 'Πελάτης Δέλτα (lab)',
                               'Πελάτης Έψιλον (lab)', 'Πελάτης Ζήτα (lab)');
  suppliers t_names := t_names('Προμηθευτής Ένα (lab)', 'Προμηθευτής Δύο (lab)', 'Προμηθευτής Τρία (lab)');
  -- a day of the month m at random, up to the open day
  function a_day(m number) return date is
    first_ date := to_date(y || '-' || m || '-01', 'YYYY-MM-DD');
    last_  date := least(last_day(first_), d);
  begin
    return first_ + trunc(dbms_random.value(0, last_ - first_ + 1));
  end;
  function amount(lo number, hi number) return number is
  begin
    return round(dbms_random.value(lo, hi), 2);
  end;
  function pick(p t_names) return varchar2 is
  begin
    return p(trunc(dbms_random.value(1, p.count + 1)));
  end;
  -- an entry: its lines (account, debit, credit) as a list; posted (or a draft)
  procedure entry_(p_journal varchar2, p_day date, p_descr varchar2, p_lines sys.odcivarchar2list,
                   p_post boolean default true) is
    i pls_integer := 1;
  begin
    e := gl_core.new_entry(co, p_journal, p_day, p_descr, case when p_journal = 'OPN' then 0 end, 'demo');
    while i < p_lines.count loop
      gl_core.add_line(e, p_lines(i), to_number(p_lines(i + 1), '999999999D99', 'NLS_NUMERIC_CHARACTERS=''.,'''),
                       to_number(p_lines(i + 2), '999999999D99', 'NLS_NUMERIC_CHARACTERS=''.,'''));
      i := i + 3;
    end loop;
    if p_post then
      gl_core.post(e, 'demo');
      made := made + 1;
    else
      drafts := drafts + 1;
    end if;
  end;
  -- an invoice: its net value on p_acc with a code of the VAT (its VAT by itself), the partner p_partner the total;
  -- of a sale (S) the partner debited, of a purchase (P) credited
  procedure invoice_(p_journal varchar2, p_day date, p_descr varchar2, p_partner varchar2, p_acc varchar2,
                     p_net number, p_code varchar2) is
    tot number;
    sale boolean := p_code like 'S%';
  begin
    e := gl_core.new_entry(co, p_journal, p_day, p_descr, null, 'demo');
    gl_core.add_line(e, p_acc, case when sale then 0 else p_net end, case when sale then p_net else 0 end,
                     p_vat_code => p_code);
    select sum(debit + credit) into tot from gl_line where entry_id = e;
    gl_core.add_line(e, p_partner, case when sale then tot else 0 end, case when sale then 0 else tot end);
    gl_core.post(e, 'demo');
    made := made + 1;
  end;
  function t(v number) return varchar2 is
  begin
    return to_char(v, 'FM999999990D00', 'NLS_NUMERIC_CHARACTERS=''.,''');
  end;
begin
  if sys_context('userenv', 'language') not like '%.AL32UTF8' then
    raise_application_error(-20001, 'Χωρίς NLS_LANG: NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus ... (client: '
                            || sys_context('userenv', 'language') || ')');
  end if;
  dbms_random.seed(y);
  select max(id) into co from gl_company where name = 'Εμπορική Δοκιμής (lab)';
  if co is null then
    co := gl_core.new_company('Εμπορική Δοκιμής (lab)', '999999990');
  end if;
  gl_core.open_year(co, y);
  -- no second currency (the demo of before set USD): its columns empty
  select count(*) into n from gl_company where id = co and currency2 is not null;
  if n > 0 then
    begin
      gl_core.set_currency2(co, null);
      dbms_output.put_line('== Εμπορική Δοκιμής (lab): χωρίς δεύτερο νόμισμα');
    exception
      when others then
        dbms_output.put_line('   δεύτερο νόμισμα: ' || sqlerrm);
    end;
  end if;
  select count(*) into n from gl_entry where company_id = co;
  if n > 0 then
    dbms_output.put_line('== η εταιρεία Εμπορική Δοκιμής (lab) έχει ήδη ' || n || ' άρθρα: δεν ξαναγεμίζει');
  else
    -- the opening: what it has, what it owes, its capital
    entry_('OPN', to_date(y || '-01-01', 'YYYY-MM-DD'), 'Άνοιγμα χρήσης ' || y, sys.odcivarchar2list(
      '38.03.00', '45000.00', '0', '38.00.00', '1500.00', '0', '14.03.00', '6000.00', '0', '14.00', '4500.00', '0',
      '20.00.00', '18000.00', '0', '30.00.00', '7400.00', '0',
      '50.00.00', '0', '9200.00', '54.00.99', '0', '1650.00', '40.00.00', '0', '60000.00', '42.00.00', '0', '11550.00'));
    for m in 1 .. extract(month from d) loop
      -- sales on credit: goods or services, ΦΠΑ 24%
      for k in 1 .. trunc(dbms_random.value(6, 11)) loop
        net := amount(150, 4200);
        if dbms_random.value < 0.6 then
          invoice_('SAL', a_day(m), 'Τιμολόγιο πώλησης εμπορευμάτων · ' || pick(customers), '30.00.00', '70.00.00',
                   net, 'S24');
        else
          invoice_('SAL', a_day(m), 'Τιμολόγιο παροχής υπηρεσιών · ' || pick(customers), '30.00.00', '73.00.00',
                   net, 'S24');
        end if;
      end loop;
      -- retail sales in cash, then the cash into the bank
      net := amount(300, 1500);
      vat := round(net * 0.24, 2);
      day_ := a_day(m);
      invoice_('SAL', day_, 'Λιανικές πωλήσεις μετρητοίς', '38.00.00', '70.01', net, 'S24');
      entry_('BNK', least(day_ + 1, d), 'Κατάθεση μετρητών στην τράπεζα', sys.odcivarchar2list(
        '38.03.00', t(net + vat), '0', '38.00.00', '0', t(net + vat)));
      -- receipts from customers
      for k in 1 .. trunc(dbms_random.value(4, 8)) loop
        net := amount(400, 5000);
        entry_('BNK', a_day(m), 'Είσπραξη από ' || pick(customers), sys.odcivarchar2list(
          '38.03.00', t(net), '0', '30.00.00', '0', t(net)));
      end loop;
      -- purchases of goods on credit
      for k in 1 .. trunc(dbms_random.value(3, 6)) loop
        net := amount(500, 3500);
        invoice_('PUR', a_day(m), 'Τιμολόγιο αγοράς εμπορευμάτων · ' || pick(suppliers), '50.00.00', '20.01', net, 'P24');
      end loop;
      -- the expenses of the month
      entry_('PUR', least(to_date(y || '-' || m || '-05', 'YYYY-MM-DD'), d), 'Ενοίκιο καταστήματος ' || lpad(m, 2, '0') || '/' || y,
        sys.odcivarchar2list('62.04.00', '1200.00', '0', '38.03.00', '0', '1200.00'));
      net := amount(180, 420);
      invoice_('PUR', a_day(m), 'Λογαριασμός ρεύματος', '50.00.00', '62.00.00', net, 'P6');
      net := amount(60, 140);
      invoice_('PUR', a_day(m), 'Λογαριασμός τηλεφώνου - internet', '38.03.00', '62.03.00', net, 'P24');
      if dbms_random.value < 0.6 then
        net := amount(40, 260);
        invoice_('PUR', a_day(m), 'Γραφική ύλη', '38.00.00', '64.07.00', net, 'P24');
      end if;
      if dbms_random.value < 0.4 then
        net := amount(300, 1200);
        invoice_('PUR', a_day(m), 'Αμοιβή λογιστή', '50.00.00', '61.00.00', net, 'P24');
      end if;
      -- payments to suppliers, fees of the bank
      for k in 1 .. trunc(dbms_random.value(2, 5)) loop
        net := amount(600, 4000);
        entry_('BNK', a_day(m), 'Πληρωμή σε ' || pick(suppliers), sys.odcivarchar2list(
          '50.00.00', t(net), '0', '38.03.00', '0', t(net)));
      end loop;
      net := amount(4, 25);
      entry_('BNK', least(last_day(to_date(y || '-' || m || '-01', 'YYYY-MM-DD')), d), 'Έξοδα τράπεζας',
        sys.odcivarchar2list('65.98.00', t(net), '0', '38.03.00', '0', t(net)));
    end loop;
    -- in the last month: two drafts (not in the trial balance), and an entry reversed
    e := gl_core.new_entry(co, 'SAL', d, 'Τιμολόγιο πώλησης (πρόχειρο) · ' || pick(customers), null, 'demo');
    gl_core.add_line(e, '70.00.00', 0, 500, p_vat_code => 'S24');
    gl_core.add_line(e, '30.00.00', 620, 0);
    drafts := drafts + 1;
    entry_('GEN', d, 'Διόρθωση (πρόχειρο)', sys.odcivarchar2list('64.98.00', '35.00', '0', '38.00.00', '0', '35.00'), false);
    invoice_('PUR', d, 'Τιμολόγιο αγοράς σε λάθος λογαριασμό · ' || pick(suppliers), '50.00.00', '64.98.00', 800, 'P24');
    n := gl_core.reverse(e, d, 'demo');
    made := made + 1;
    dbms_output.put_line('== Εμπορική Δοκιμής (lab): ' || made || ' άρθρα καταχωρημένα (ένας αντιλογισμός), '
                         || drafts || ' πρόχειρα, από 01/01 έως ' || to_char(d, 'DD/MM/YYYY'));
  end if;

  -- the foreign currencies: purchases from abroad in USD, sales abroad in GBP; most of them paid some weeks later at
  -- the rate of that day (its exchange difference by itself), the rest open (valued at the closing)
  select count(*) into n from gl_line l join gl_entry x on x.id = l.entry_id where x.company_id = co and l.currency is not null;
  if n = 0 then
    savepoint fx;
    begin
      n := 0;
      for m in 1 .. extract(month from d) loop
        for k in 1 .. 2 loop
          continue when k = 2 and mod(m, 2) = 0;
          net := amount(1500, 7000);
          day_ := a_day(m);
          if k = 1 then
            e := gl_core.new_entry(co, 'PUR', day_, 'Τιμολόγιο αγοράς εμπορευμάτων · Supplier Overseas (lab)', null, 'demo');
            gl_core.add_line(e, '50.01', null, null, null, null, null, 'USD', -net);
            select credit into vat from gl_line where entry_id = e and line_no = 1;
            gl_core.add_line(e, '20.01', vat, 0);
          else
            e := gl_core.new_entry(co, 'SAL', day_, 'Τιμολόγιο πώλησης εμπορευμάτων · Customer Abroad (lab)', null, 'demo');
            gl_core.add_line(e, '30.01', null, null, null, null, null, 'GBP', net);
            select debit into vat from gl_line where entry_id = e and line_no = 1;
            gl_core.add_line(e, '70.00.00', 0, vat);
          end if;
          gl_core.post(e, 'demo');
          n := n + 1;
          -- paid (received) 3-6 weeks later, if by the open day
          day_ := day_ + trunc(dbms_random.value(21, 43));
          if day_ <= d then
            if k = 1 then
              e := gl_core.new_entry(co, 'BNK', day_, 'Πληρωμή σε Supplier Overseas (lab)', null, 'demo');
              gl_core.add_line(e, '50.01', null, null, null, null, null, 'USD', net);
              select debit into vat from gl_line where entry_id = e and line_no = 1;
              gl_core.add_line(e, '38.03.00', 0, vat);
            else
              e := gl_core.new_entry(co, 'BNK', day_, 'Είσπραξη από Customer Abroad (lab)', null, 'demo');
              gl_core.add_line(e, '30.01', null, null, null, null, null, 'GBP', -net);
              select credit into vat from gl_line where entry_id = e and line_no = 1;
              gl_core.add_line(e, '38.03.00', vat, 0);
            end if;
            gl_core.post(e, 'demo');
            n := n + 1;
          end if;
        end loop;
      end loop;
      select count(*) into fxp from gl_entry where company_id = co and source like 'FXP:%';
      dbms_output.put_line('== Εμπορική Δοκιμής (lab): ' || n || ' άρθρα σε USD και GBP, ' || fxp
                           || ' με συναλλαγματική διαφορά');
    exception
      when others then
        rollback to fx;
        dbms_output.put_line('   ξένα νομίσματα (κανένα): ' || sqlerrm);
    end;
  end if;

  -- the VAT: each month before that of the open day settled (gl_core.vat_settle, to 54.00.99), what it brought to pay
  -- paid from the bank on the last day of the month after (if by the open day); the VAT of the year before (of the
  -- opening, on 54.00.99) in January. Only what is missing (also for books of the demo of before, their lines without
  -- codes: settled by their accounts)
  savepoint vat;
  begin
    n := 0;
    fxp := 0;
    -- (the year before: its credit on 54.00.99 of the opening, paid on the last day of January)
    select nvl(sum(l.credit - l.debit), 0) into net
    from gl_line l join gl_entry x on x.id = l.entry_id
    where x.company_id = co and x.year = y and x.period = 0 and x.status = 'P' and l.account_code = '54.00.99';
    day_ := to_date(y || '-01-31', 'YYYY-MM-DD');
    if net > 0 and day_ <= d and gl_core.source_entry(co, 'VATPAY:' || (y - 1) || ':12') is null then
      e := gl_core.new_entry(co, 'BNK', day_, 'Απόδοση ΦΠΑ 12/' || (y - 1), null, 'demo', 'VATPAY:' || (y - 1) || ':12');
      gl_core.add_line(e, '54.00.99', net, 0);
      gl_core.add_line(e, '38.03.00', 0, net);
      gl_core.post(e, 'demo');
      fxp := fxp + 1;
    end if;
    for m in 1 .. extract(month from d) - 1 loop
      if gl_core.vat_settled(co, y) < m then
        e := gl_core.vat_settle(co, y, m, m, '54.00.99', 'demo');
        n := n + case when e is not null then 1 else 0 end;
      end if;
      -- (what this settlement brought to pay: its credit on 54.00.99)
      select nvl(sum(l.credit - l.debit), 0) into net
      from gl_line l
      where l.entry_id = gl_core.source_entry(co, 'VAT:' || y || ':' || m) and l.account_code = '54.00.99';
      day_ := last_day(to_date(y || '-' || (m + 1) || '-01', 'YYYY-MM-DD'));
      if net > 0 and day_ <= d and gl_core.source_entry(co, 'VATPAY:' || y || ':' || m) is null then
        e := gl_core.new_entry(co, 'BNK', day_, 'Απόδοση ΦΠΑ ' || lpad(m, 2, '0') || '/' || y, null, 'demo',
                               'VATPAY:' || y || ':' || m);
        gl_core.add_line(e, '54.00.99', net, 0);
        gl_core.add_line(e, '38.03.00', 0, net);
        gl_core.post(e, 'demo');
        fxp := fxp + 1;
      end if;
    end loop;
    dbms_output.put_line('== Εμπορική Δοκιμής (lab): ' || n || ' εκκαθαρίσεις ΦΠΑ, ' || fxp || ' αποδόσεις ΦΠΑ');
  exception
    when others then
      rollback to vat;
      dbms_output.put_line('   ΦΠΑ (καμία εκκαθάριση): ' || sqlerrm);
  end;

  -- the cost centers (ADM SAL WH, the key GEN 50/30/20): each month up to the open day the services sold by the center
  -- of the sales (S0) and the materials of the month split by the key, in cash; once a month (source CC:<year>:<month>)
  savepoint cc;
  begin
    for c in (select 'ADM' code, 'Διοίκηση' descr from dual
              union all select 'SAL', 'Πωλήσεις' from dual
              union all select 'WH', 'Αποθήκη' from dual) loop
      select count(*) into n from gl_cost_center where company_id = co and code = c.code;
      if n = 0 then
        gl_core.set_cost_center(co, c.code, c.descr);
      end if;
    end loop;
    select count(*) into n from gl_cc_key where company_id = co and code = 'GEN';
    if n = 0 then
      gl_core.set_cc_key(co, 'GEN', 'Γενικά έξοδα', 'ADM=50;SAL=30;WH=20');
    end if;
    fxp := 0;
    for m in 1 .. extract(month from d) loop
      select count(*) into n from gl_entry where company_id = co and source like 'CC:' || y || ':' || m || '%';
      if n = 0 then
        day_ := least(last_day(to_date(y || '-' || m || '-01', 'YYYY-MM-DD')), d);
        net := amount(300, 900);
        vat := amount(120, 400);
        e := gl_core.new_entry(co, 'GEN', day_, 'Υπηρεσίες και υλικά ' || lpad(m, 2, '0') || '/' || y || ' (κέντρα κόστους)',
                               null, 'demo', 'CC:' || y || ':' || m);
        gl_core.add_line(e, '38.00.00', net, 0);
        gl_core.add_line(e, '73.00.00', 0, net, p_vat_code => 'S0', p_cost_center => 'SAL');
        gl_core.add_line(e, '64.08.00', vat, 0, p_cc_key => 'GEN');
        gl_core.add_line(e, '38.00.00', 0, vat);
        gl_core.post(e, 'demo');
        fxp := fxp + 1;
      end if;
    end loop;
    dbms_output.put_line('== Εμπορική Δοκιμής (lab): ' || fxp || ' άρθρα με κέντρα κόστους');
  exception
    when others then
      rollback to cc;
      dbms_output.put_line('   κέντρα κόστους (κανένα άρθρο): ' || sqlerrm);
  end;

  -- the payroll: each employer its company, its paid runs into its books
  for er in (select r.id, r.name, r.afm from py_employer r order by r.id) loop
    select max(id) into co from gl_company where employer_id = er.id;
    if co is null then
      co := gl_core.new_company(substr(er.name, 1, 100), case when regexp_like(er.afm, '^[0-9]{9}$') then er.afm end, er.id);
    end if;
    n := 0;
    for r in (select id, year from py_run where employer_id = er.id and status = 'P' order by id) loop
      gl_core.open_year(co, r.year);
      begin
        n := n + gl_core.post_payroll(r.id, 'demo');
      exception
        when others then
          dbms_output.put_line('   μισθοδοσία ' || r.id || ': ' || sqlerrm);
      end;
    end loop;
    dbms_output.put_line('== ' || er.name || ': ' || n || ' άρθρα μισθοδοσίας');
    -- its account of the bank into its books (GL_BANK, on 38.03.00): its movements up to the end of its last year
    -- opened, not the payments of the payroll (those of post_payroll)
    savepoint bank;
    begin
      select max(account_id) into fxp from py_employer where id = er.id;
      select max(year) into n from gl_period where company_id = co;
      if fxp is not null and n is not null then
        select count(*) into net from gl_bank where account_id = fxp;
        if net = 0 then
          gl_core.set_bank(fxp, co, '38.03.00');
        end if;
        n := gl_core.post_bank(co, to_date(n || '-12-31', 'YYYY-MM-DD'), 'Y', 'demo');
        dbms_output.put_line('   τράπεζα: ' || n || ' άρθρα από τις κινήσεις του λογαριασμού');
      end if;
    exception
      when others then
        rollback to bank;
        dbms_output.put_line('   τράπεζα (κανένα άρθρο): ' || sqlerrm);
    end;
  end loop;
  commit;
  select count(*) into n from gl_check;
  dbms_output.put_line('== GL_CHECK: ' || n);
end;
/
