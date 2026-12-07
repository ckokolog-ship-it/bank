-- BK_REPORT.sql -- the rows of the reports of the bank (reports/mkreports.py), and their Greek (the XML of a
-- report is ASCII, as the forms: its title, headings and words come from here when it runs).
--
--   P_KIND S  the statement of an account (BK_STATEMENT): its lines of the period by their book date, the
--             value date of each, debit, credit, the running balance; before them its balance before the period
--   P_KIND C  the statement of a credit card (BK_CC_STATEMENT, P_FROM .. P_TO its period): its lines as the
--             statement of an account, but the running balance what is owed (charges less payments); in the
--             heading the minimum to pay and its day
--   P_KIND L  the schedule of a loan (BK_LN_SCHEDULE): its installments due in the period, the interest as debit,
--             the principal as credit, the balance the principal left; before them its principal (less what was
--             paid of it before the period); under the title its principal, months, rate and day
--   P_KIND B  the cash of a branch (BK_BR_CASH; P_ACCOUNT the code of the branch as a number: 2 for 0002): its
--             cash in and out of each day of the period by channel (the counter, its ATMs), in euro (the CASH
--             lines in base); the running balance the cash of the branch; before them its cash before the period
--   P_KIND I  its interest (BK_INTEREST): the stretches of the period (balance x rate x days / days of the year)
--             as credit, the capitalizations as debit (gross; its tax in the words), the running balance: the
--             interest accrued and not capitalized yet; before them the accrued before the period
--
--   BK_VOUCHER  the voucher of one entry, as PAY_40 of Report Builder: ΓΡΑΜΜΑΤΙΟ ΕΙΣΠΡΑΞΗΣ / ΕΝΤΑΛΜΑ ΠΛΗΡΩΜΗΣ /
--             ΣΥΜΨΗΦΙΣΤΙΚΗ ΕΓΓΡΑΦΗ; its head as lines of a fixed width; its lines; the total in words in euro and in
--             drachmas (1 € = 340,750 δρχ.); the signatures; the attached (voucher_rows, voucher_text, attach_rows)
--
-- report_rows: the rows with what was before each one in the period (PRIOR_*) and up to it (CUM_*): the first
-- PRIOR_ of a page is its "from the carry-over" (από μεταφορά), the last CUM_ and BALANCE its "to the carry-over"
-- (σε μεταφορά). With no row in the period: one row, the balance before it. The interest of an account is
-- counted when it is needed (bk_core.accrue): the form accrues it before it opens the report.
create or replace package bk_report as
  type t_rrow is record (
    seq            number,
    ldate          date,
    doc_text       varchar2(40),     -- S: the value date; I: the last day of the stretch
    descr          varchar2(300),
    debit          number,
    credit         number,
    balance        number,
    prior_debit    number,           -- the totals of the period before this row
    prior_credit   number,
    prior_balance  number,
    cum_debit      number,           -- ... with it
    cum_credit     number);
  type t_rrows is table of t_rrow;
  function report_rows(p_kind varchar2, p_account_id number, p_from date, p_to date) return t_rrows pipelined;
  -- the title of a report (its account: IBAN, holder, product) and the words of it
  function title(p_kind varchar2, p_account_id number) return varchar2;
  function label(p_key varchar2, p_kind varchar2 default null) return varchar2;
  -- the line under the title: the period (C: the statement of that day, its minimum and its due date)
  function period(p_kind varchar2, p_account_id number, p_from date, p_to date) return varchar2;
  -- the branch of the account, on the right of that line (B: none, it is in the title)
  function branch(p_kind varchar2, p_account_id number) return varchar2;

  -- the voucher of an entry (BK_VOUCHER), as PAY_40 of Report Builder (the vouchers of the years of 9i): its title by
  -- its kind (a receipt: ΓΡΑΜΜΑΤΙΟ ΕΙΣΠΡΑΞΗΣ; a payment: ΕΝΤΑΛΜΑ ΠΛΗΡΩΜΗΣ; else ΣΥΜΨΗΦΙΣΤΙΚΗ ΕΓΓΡΑΦΗ) with its number of
  -- the year; the lines of its head written by a function as text of a fixed width (voucher_text LINE0..LINE8); its
  -- lines, two rows each (the lines of the cash: hidden by the report, as the accounts 38 of PAY_40); the total, in
  -- words in euro and in drachmas; the attached: the other entries of its account that day (attach_rows)
  type t_vrow is record (
    seq            number,
    code           varchar2(34 char),     -- the IBAN of the account, or the code of the account of the bank (BK_GL)
    descr          varchar2(300 char),    -- the holder, or the name of the account of the bank
    descr2         varchar2(300 char),    -- the product and its currency (its second row)
    cur            varchar2(3 char),      -- the currency of the line, when not the base one
    debit_cur      number,                -- ... its amounts in it
    credit_cur     number,
    rate           varchar2(30 char),     -- ... and the rate of the day of it (of 1 in the base currency: as FX_RATE)
    debit          number,                -- in euro (the base amounts of the line)
    credit         number,
    is_cash        varchar2(1 char),      -- Y: the cash of the bank (printed as the others: its debit in the running totals)
    prior_debit    number,
    prior_credit   number,
    cum_debit      number,
    cum_credit     number,
    amount         number,                -- its amount in euro (its debit or its credit), as tr_debit of PAY_40
    amount_grd     number,                -- ... in whole drachmas
    axia           varchar2(30 char));    -- its second row: Χ (debit) or Π (credit), and the currency and amount in it
  type t_vrows is table of t_vrow;
  function voucher_rows(p_entry_id number) return t_vrows pipelined;
  -- its words: BANK, BANK_FULL, BANK_ID, L_STORE, STORE, L_DEPT, DEPT, TITLE, DATE, NO, SERIES, PARNO, BOOKED,
  -- LINE0..LINE8 (the head, fixed width: a font of a fixed width), AITIOL, H_ACC, H_DESCR, H_AXIA, H_EUR, H_DRX,
  -- TOTAL, WORDS_EUR, WORDS_GRD, SIGN1, SIGN2, PLACE, CHECKED, ID, RECEIVED, FROM_CARRY, TO_CARRY, CONTINUES, PAGE,
  -- OF, and of the attached ATT_TITLE, ATT_DATE, ATT_NO, ATT_DOC, ATT_NET, ATT_TAX, ATT_TOTAL, ATT_SUMS
  function voucher_text(p_key varchar2, p_entry_id number) return varchar2;
  -- the attached (Κατάσταση Συνημμένων Παραστατικών): the other entries of its account on its day, each its net,
  -- its fees and taxes, its total; attach_count: how many (0: the report leaves the part out)
  type t_arow is record (
    seq            number,
    adate          date,
    entry_id       number,
    doc            varchar2(100 char),
    kind           varchar2(3 char),
    net            number,
    tax            number,
    total          number);
  type t_arows is table of t_arow;
  function attach_rows(p_entry_id number) return t_arows pipelined;
  function attach_count(p_entry_id number) return number;
  -- the vouchers to print, as R_2 of PAY_40 (one a page): one entry (p_entry), or (winning over it) those of a day (dd/mm/yyyy), of a
  -- branch or all, from a number to a number; each with its date and its total in euro and in drachmas
  type t_lrow is record (
    entry_id       number,
    book_date      date,
    total          number,
    total_grd      number);
  type t_lrows is table of t_lrow;
  function voucher_list(p_entry number, p_day varchar2 default null, p_branch varchar2 default null,
                        p_from number default null, p_to number default null) return t_lrows pipelined;
  -- an amount in Greek words (ολογράφως): EUR «Χίλια διακόσια τριάντα τέσσερα ευρώ και πενήντα λεπτά»; GRD (whole
  -- drachmas, feminine) «Χίλιες τριακόσιες είκοσι μία δραχμές»
  function amount_words(p_amount number, p_currency varchar2 default 'EUR') return varchar2;
end bk_report;
/

create or replace package body bk_report as
  -- the drachmas of euros: the fixed rate of 1/1/2002, whole drachmas (a constant: before every function of the
  -- body -- after one, only functions and procedures may come, PLS-00103)
  c_drx constant number := 340.75;
  -- (kept for one entry, the voucher being printed: its words, the number of its attached)
  type t_txt is table of varchar2(4000 char) index by varchar2(30 char);
  g_txt t_txt;
  g_txt_entry number;
  g_att_entry number;
  g_att_count number;
  -- (for 30 seconds: a run of the report; the next one, after a change of the entry, reads it anew)
  g_kept_at date;
  c_keep constant number := 30 / 86400;


  function money(p number, p_scale pls_integer default 2) return varchar2 is
  begin
    return to_char(p, 'FM999G999G990D' || rpad('0', p_scale, '0'), 'NLS_NUMERIC_CHARACTERS='',.''');
  end;

  function kind_text(p_kind varchar2, p_op varchar2) return varchar2 is
  begin
    return case when p_op = 'FEE' then 'Προμήθεια'
                else case p_kind when 'DEP' then 'Κατάθεση' when 'WDR' then 'Ανάληψη' when 'TRF' then 'Μεταφορά'
                                 when 'OUT' then 'Σε άλλη τράπεζα' when 'INC' then 'Από άλλη τράπεζα'
                                 when 'INT' then 'Τόκοι' when 'REV' then 'Αντιλογισμός' when 'PUR' then 'Αγορά με κάρτα'
                                 when 'FEE' then 'Προμήθεια' else p_kind end end;
  end;

  function report_rows(p_kind varchar2, p_account_id number, p_from date, p_to date) return t_rrows pipelined is
    r t_rrow;
    prev number := 0;
    dsum number := 0;
    csum number := 0;
    n pls_integer := 0;
    a number;
    k varchar2(1) := upper(p_kind);
    sg number := case when upper(p_kind) in ('C', 'B') then -1 else 1 end;  -- (C: what is owed; B: in less out)
    br varchar2(4) := case when upper(p_kind) = 'B' then lpad(to_char(p_account_id), 4, '0') end;

    procedure out_(p_date date, p_doc varchar2, p_descr varchar2, p_debit number, p_credit number) is
    begin
      n := n + 1;
      r.seq := n;
      r.ldate := p_date;
      r.doc_text := p_doc;
      r.descr := substr(p_descr, 1, 300);
      r.debit := p_debit;
      r.credit := p_credit;
      r.prior_debit := dsum;
      r.prior_credit := csum;
      r.prior_balance := prev;
      dsum := dsum + nvl(p_debit, 0);
      csum := csum + nvl(p_credit, 0);
      if k = 'L' then
        prev := prev - nvl(p_credit, 0);                   -- (L: the principal left)
      else
        prev := prev + sg * (nvl(p_credit, 0) - nvl(p_debit, 0));
      end if;
      r.balance := prev;
      r.cum_debit := dsum;
      r.cum_credit := csum;
    end;
  begin
    if k = 'B' then
      select count(*) into a from bk_branch where code = br;
      if a = 0 then
        raise_application_error(-20160, 'BK-160: Δεν υπάρχει υποκατάστημα ' || br);
      end if;
    else
      select count(*) into a from bk_account where id = p_account_id;
      if a = 0 then
        raise_application_error(-20108, 'BK-108: Δεν υπάρχει λογαριασμός ' || p_account_id);
      end if;
    end if;
    if k = 'B' then
      -- its cash before the period (in: the debit of CASH; out: its credit; in euro), then each day by channel
      select nvl(sum(l.base_debit - l.base_credit), 0) into prev
      from bk_line l join bk_entry e on e.id = l.entry_id
      where l.gl_code = 'CASH' and e.branch_code = br and e.book_date < trunc(p_from);
      for x in (select e.book_date, e.channel, sum(l.base_debit) cash_in, sum(l.base_credit) cash_out,
                       count(distinct e.id) n
                from bk_line l join bk_entry e on e.id = l.entry_id
                where l.gl_code = 'CASH' and e.branch_code = br and e.book_date between trunc(p_from) and trunc(p_to)
                group by e.book_date, e.channel
                order by e.book_date, e.channel) loop
        out_(x.book_date, case x.channel when 'BR' then 'Γκισέ' else x.channel end,
             x.n || case when x.n = 1 then ' κίνηση' else ' κινήσεις' end || ' μετρητών',
             nullif(x.cash_in, 0), nullif(x.cash_out, 0));
        pipe row (r);
      end loop;
    elsif k in ('S', 'C') then
      -- its balance before the period (its lines by their book date), then its lines of the period
      select sg * nvl(sum(l.credit - l.debit), 0) into prev
      from bk_line l join bk_entry e on e.id = l.entry_id
      where l.account_id = p_account_id and e.book_date < trunc(p_from);
      for x in (select e.book_date, e.value_date, e.kind, l.op, e.descr, e.id, l.debit, l.credit,
                       e.orig_amount, e.orig_currency, e.fx_rate,
                       (select 'Y' from bk_entry v where v.reversal_of = e.id) reversed
                from bk_line l join bk_entry e on e.id = l.entry_id
                where l.account_id = p_account_id and e.book_date between trunc(p_from) and trunc(p_to)
                order by e.book_date, e.id, l.id) loop
        out_(x.book_date, to_char(x.value_date, 'DD/MM/YYYY'),
             '#' || x.id || ' ' || case when x.kind = 'PUR' and x.descr is not null and nvl(x.op, '-') <> 'FEE' then x.descr     -- (Αγορά: ...)
                                        else kind_text(x.kind, x.op) || case when x.descr is not null then ': ' || x.descr end end
             -- (in another currency: the amount it was in, at its rate)
             || case when x.orig_currency is not null and nvl(x.op, '-') <> 'FEE' then ' (' || money(x.orig_amount) || ' '
                       || x.orig_currency || ' × ' || rtrim(rtrim(money(x.fx_rate, 6), '0'), ',') || ')' end
             || case when x.reversed = 'Y' then ' (αντιλογίστηκε)' end,
             nullif(x.debit, 0), nullif(x.credit, 0));
        pipe row (r);
      end loop;
    elsif k = 'I' then
      -- the interest accrued before the period (its stretches that ended before it, less what was capitalized),
      -- then its stretches and its capitalizations of the period, by their day
      select nvl(sum(interest), 0) into prev from bk_accrual where account_id = p_account_id and day_to < trunc(p_from);
      select prev - nvl(sum(gross), 0) into prev from bk_capital where account_id = p_account_id and day < trunc(p_from);
      for x in (select day_from d, 0 o, day_to, balance, rate, days, year_days, interest, null gross, null tax
                from bk_accrual where account_id = p_account_id and day_to >= trunc(p_from) and day_from <= trunc(p_to)
                union all
                select day, 1, null, null, null, null, null, null, gross, tax
                from bk_capital where account_id = p_account_id and day between trunc(p_from) and trunc(p_to)
                order by 1, 2) loop
        if x.o = 0 then
          out_(x.d, to_char(x.day_to, 'DD/MM/YYYY'),
               money(x.balance) || ' € × ' || rtrim(rtrim(money(x.rate, 4), '0'), ',') || '% × ' || x.days || '/' || x.year_days,
               null, x.interest);
        else
          out_(x.d, null, 'Κεφαλαιοποίηση: φόρος ' || money(x.tax) || ' €, καθαρός ' || money(x.gross - x.tax) || ' €',
               x.gross, null);
        end if;
        pipe row (r);
      end loop;
    elsif k = 'L' then
      select count(*) into a from bk_loan where account_id = p_account_id;
      if a = 0 then
        raise_application_error(-20155, 'BK-155: Ο λογαριασμός ' || p_account_id || ' δεν είναι δανείου');
      end if;
      -- its principal, less the principal of the installments before the period
      select l.principal - nvl((select sum(s.principal) from bk_ln_schedule s
                                where s.account_id = l.account_id and s.due_date < trunc(p_from)), 0)
      into prev from bk_loan l where l.account_id = p_account_id;
      for x in (select n, due_date, rate, principal, interest, payment, balance, status, paid, paid_on, late_fee, late_booked
                from bk_ln_schedule where account_id = p_account_id and due_date between trunc(p_from) and trunc(p_to)
                order by n) loop
        out_(x.due_date, 'Δόση ' || x.n,
             money(x.payment) || ' € · ' || rtrim(rtrim(money(x.rate, 4), '0'), ',') || '% · '
             || case x.status when 'D' then 'θα έρθει' when 'O' then 'οφείλεται'
                              when 'L' then 'σε καθυστέρηση' || case when x.late_fee > 0 then ', τέλος ' || money(x.late_fee) || ' €' end
                                            || case when x.late_booked > 0 then ', τόκοι υπερημερίας ' || money(x.late_booked) || ' €' end
                              else 'πληρώθηκε ' || to_char(x.paid_on, 'DD/MM/YYYY')
                                   || case when x.late_fee > 0 then ' (με τέλος ' || money(x.late_fee) || ' €)' end end
             || case when x.status in ('O', 'L') and x.paid > 0 then ', πληρώθηκαν ' || money(x.paid) || ' €' end,
             nullif(x.interest, 0), x.principal);
        pipe row (r);
      end loop;
    else
      raise_application_error(-20145, 'BK-145: Καρτέλα (S), τόκοι (I), κίνηση κάρτας (C), δάνειο (L) ή ταμείο (B)');
    end if;
    if n = 0 then
      -- nothing in the period: the balance before it, alone
      out_(trunc(p_from), null, label('OPEN', k), null, null);
      pipe row (r);
    end if;
    return;
  end;

  function title(p_kind varchar2, p_account_id number) return varchar2 is
    t varchar2(300);
  begin
    if upper(p_kind) = 'B' then
      select 'Ταμείο υποκαταστήματος ' || b.code || '  ·  ' || b.name || nvl2(b.city, '  ·  ' || b.city, null) into t
      from bk_branch b where b.code = lpad(to_char(p_account_id), 4, '0');
      return t;
    end if;
    select a.iban || '  ·  ' || a.holder || '  ·  ' || a.product_name || '  ·  ' || a.currency into t
    from bk_account_v a where a.id = p_account_id;
    return case upper(p_kind) when 'I' then 'Τόκοι λογαριασμού ' when 'C' then 'Κίνηση πιστωτικής κάρτας '
                              when 'L' then 'Πρόγραμμα αποπληρωμής δανείου '
                              else 'Καρτέλα λογαριασμού ' end || t;
  exception
    when no_data_found then
      return p_account_id;
  end;

  function label(p_key varchar2, p_kind varchar2 default null) return varchar2 is
    i boolean := upper(p_kind) = 'I';
  begin
    if upper(p_kind) = 'L' then
      return case upper(p_key)
        when 'DATE' then 'Λήξη' when 'DOC' then 'Δόση' when 'DESCR' then 'Ποσό · επιτόκιο · κατάσταση'
        when 'DEBIT' then 'Τόκος' when 'CREDIT' then 'Κεφάλαιο' when 'BALANCE' then 'Υπόλοιπο κεφαλαίου'
        when 'OPEN' then 'Κεφάλαιο στην αρχή' when 'CLOSE' then 'Κεφάλαιο στο τέλος'
        else label(p_key) end;
    end if;
    if upper(p_kind) = 'B' then
      return case upper(p_key)
        when 'DATE' then 'Ημέρα' when 'DOC' then 'Κανάλι' when 'DESCR' then 'Κινήσεις'
        when 'DEBIT' then 'Εισπράξεις' when 'CREDIT' then 'Πληρωμές' when 'BALANCE' then 'Ταμείο'
        when 'OPEN' then 'Ταμείο στην αρχή' when 'CLOSE' then 'Ταμείο στο τέλος'
        else label(p_key) end;
    end if;
    if upper(p_kind) = 'C' then
      return case upper(p_key)
        when 'DATE' then 'Ημερομηνία' when 'DOC' then 'Αξία' when 'DESCR' then 'Περιγραφή'
        when 'DEBIT' then 'Χρεώσεις' when 'CREDIT' then 'Πληρωμές' when 'BALANCE' then 'Οφειλή'
        when 'OPEN' then 'Προηγούμενο υπόλοιπο' when 'CLOSE' then 'Νέο υπόλοιπο'
        else label(p_key) end;
    end if;
    return case upper(p_key)
      when 'DATE' then case when i then 'Από' else 'Λογισμός' end
      when 'DOC' then case when i then 'Έως' else 'Αξία' end
      when 'DESCR' then case when i then 'Υπόλοιπο × επιτόκιο × ημέρες / έτος' else 'Περιγραφή' end
      when 'DEBIT' then case when i then 'Κεφαλαιοποίηση' else 'Χρέωση' end
      when 'CREDIT' then case when i then 'Τόκος' else 'Πίστωση' end
      when 'BALANCE' then case when i then 'Δεδουλευμένοι' else 'Υπόλοιπο' end
      when 'FROM_CARRY' then 'Από μεταφορά'
      when 'TO_CARRY' then 'Σε μεταφορά'
      when 'TOTALS' then 'Σύνολα περιόδου'
      when 'OPEN' then case when i then 'Δεδουλευμένοι πριν από την περίοδο' else 'Από προηγούμενη περίοδο' end
      when 'CLOSE' then case when i then 'Δεδουλευμένοι στο τέλος' else 'Γενικό υπόλοιπο' end
      when 'PAGE' then 'Σελίδα'
      when 'PERIOD' then 'Διάστημα'
      else p_key end;
  end;

  function period(p_kind varchar2, p_account_id number, p_from date, p_to date) return varchar2 is
    s bk_cc_statement%rowtype;
    lim number;
    l bk_loan%rowtype;
    rt varchar2(1);
  begin
    if upper(p_kind) = 'L' then
      begin
        select * into l from bk_loan where account_id = p_account_id;
        select x.rate_type into rt from bk_ln_product x join bk_account a on a.product_id = x.product_id where a.id = p_account_id;
        return 'Κεφάλαιο ' || money(l.principal) || ' € σε ' || l.months || ' μήνες, από ' || to_char(l.start_date, 'DD/MM/YYYY')
               || '  ·  ' || case rt when 'V' then 'κυμαινόμενο' else 'σταθερό' end || ' επιτόκιο, τώρα '
               || rtrim(rtrim(money(l.rate, 4), '0'), ',') || '%  ·  δόση στις ' || l.pay_day || ' του μήνα'
               || case when l.status = 'C' then '  ·  εξοφλήθηκε' end;
      exception
        when no_data_found then
          null;
      end;
    end if;
    if upper(p_kind) = 'C' then
      begin
        select * into s from bk_cc_statement where account_id = p_account_id and stmt_date = trunc(p_to);
        select credit_limit into lim from bk_ccard where account_id = p_account_id;
        return 'Κίνηση της ' || to_char(s.stmt_date, 'DD/MM/YYYY') || ' (από ' || to_char(s.period_from, 'DD/MM/YYYY')
               || ')  ·  Ελάχιστη καταβολή ' || money(s.min_due) || ' € ως ' || to_char(s.due_date, 'DD/MM/YYYY')
               || '  ·  Όριο ' || money(lim) || ' €';
      exception
        when no_data_found then
          null;
      end;
    end if;
    return label('PERIOD') || ': ' || to_char(p_from, 'DD/MM/YYYY') || ' - ' || to_char(p_to, 'DD/MM/YYYY')
           || case when upper(p_kind) = 'B' then '  ·  σε ευρώ' end;
  end;

  -- 0..999 in words: neuter (ευρώ, εκατομμύρια: «τρία», «διακόσια») or feminine (χιλιάδες, δραχμές: «τρεις»,
  -- «διακόσιες»). Sized in letters (CHAR): a Greek letter is 2 bytes
  function words3(p number, p_fem boolean) return varchar2 is
    type t_w is table of varchar2(20 char) index by pls_integer;
    u t_w;
    tn t_w;
    h t_w;
    hh pls_integer := trunc(p / 100);
    r pls_integer := mod(p, 100);
    w varchar2(200 char);
  begin
    u(1) := 'ένα'; u(2) := 'δύο'; u(3) := 'τρία'; u(4) := 'τέσσερα'; u(5) := 'πέντε'; u(6) := 'έξι'; u(7) := 'επτά';
    u(8) := 'οκτώ'; u(9) := 'εννέα'; u(10) := 'δέκα'; u(11) := 'έντεκα'; u(12) := 'δώδεκα'; u(13) := 'δεκατρία';
    u(14) := 'δεκατέσσερα'; u(15) := 'δεκαπέντε'; u(16) := 'δεκαέξι'; u(17) := 'δεκαεπτά'; u(18) := 'δεκαοκτώ';
    u(19) := 'δεκαεννέα';
    if p_fem then
      u(1) := 'μία'; u(3) := 'τρεις'; u(4) := 'τέσσερις'; u(13) := 'δεκατρείς'; u(14) := 'δεκατέσσερις';
    end if;
    tn(2) := 'είκοσι'; tn(3) := 'τριάντα'; tn(4) := 'σαράντα'; tn(5) := 'πενήντα'; tn(6) := 'εξήντα';
    tn(7) := 'εβδομήντα'; tn(8) := 'ογδόντα'; tn(9) := 'ενενήντα';
    h(2) := 'διακόσι'; h(3) := 'τριακόσι'; h(4) := 'τετρακόσι'; h(5) := 'πεντακόσι'; h(6) := 'εξακόσι';
    h(7) := 'επτακόσι'; h(8) := 'οκτακόσι'; h(9) := 'εννιακόσι';
    if hh = 1 then
      w := case when r = 0 then 'εκατό' else 'εκατόν' end;
    elsif hh > 1 then
      w := h(hh) || case when p_fem then 'ες' else 'α' end;
    end if;
    if r > 0 then
      w := w || case when w is not null then ' ' end
             || case when r < 20 then u(r)
                     else tn(trunc(r / 10)) || case when mod(r, 10) > 0 then ' ' || u(mod(r, 10)) end end;
    end if;
    return w;
  end;

  function amount_words(p_amount number, p_currency varchar2 default 'EUR') return varchar2 is
    grd boolean := upper(p_currency) = 'GRD';         -- drachmas: whole, and feminine (μία, τρεις, διακόσιες, χίλιες)
    a number := case when upper(p_currency) = 'GRD' then round(abs(nvl(p_amount, 0))) else round(abs(nvl(p_amount, 0)), 2) end;
    e number := trunc(a);
    c pls_integer := round((a - trunc(a)) * 100);
    tr number := trunc(e / 1e12);                       -- (up to 999 τρισεκατομμύρια; more: BK-178)
    b pls_integer := trunc(mod(e, 1e12) / 1e9);
    m pls_integer := trunc(mod(e, 1e9) / 1e6);
    th pls_integer := trunc(mod(e, 1e6) / 1000);
    rest pls_integer := mod(e, 1000);
    w varchar2(1000 char);

    procedure add_(p varchar2) is
    begin
      if p is not null then
        w := w || case when w is not null then ' ' end || p;
      end if;
    end;
  begin
    if e >= 1e15 then
      raise_application_error(-20178, 'BK-178: Πολύ μεγάλο ποσό για ολογράφως');
    end if;
    if tr > 0 then
      add_(words3(tr, false) || case when tr = 1 then ' τρισεκατομμύριο' else ' τρισεκατομμύρια' end);
    end if;
    if b > 0 then
      add_(words3(b, false) || case when b = 1 then ' δισεκατομμύριο' else ' δισεκατομμύρια' end);
    end if;
    if m > 0 then
      add_(words3(m, false) || case when m = 1 then ' εκατομμύριο' else ' εκατομμύρια' end);
    end if;
    if th = 1 then
      add_(case when grd then 'χίλιες' else 'χίλια' end);
    elsif th > 1 then
      add_(words3(th, true) || ' χιλιάδες');
    end if;
    add_(words3(rest, grd));
    if w is null then
      w := 'μηδέν';
    end if;
    if grd then
      w := w || case when e = 1 then ' δραχμή' else ' δραχμές' end;
    else
      w := w || ' ευρώ';
      if c > 0 then
        w := w || ' και ' || words3(c, false) || case when c = 1 then ' λεπτό' else ' λεπτά' end;
      end if;
    end if;
    return upper(substr(w, 1, 1)) || substr(w, 2);
  end;

  -- the account of the customer of an entry: its first line of an account (none: null)
  function voucher_account(p_entry_id number) return number is
    a number;
  begin
    select min(account_id) keep (dense_rank first order by id) into a
    from bk_line where entry_id = p_entry_id and account_id is not null;
    return a;
  end;

  function voucher_rows(p_entry_id number) return t_vrows pipelined is
    r t_vrow;
    n pls_integer := 0;
    a number;
    base varchar2(3 char);
    bd date;
    rt number;
  begin
    select count(*) into a from bk_entry where id = p_entry_id;
    if a = 0 then
      raise_application_error(-20177, 'BK-177: Δεν υπάρχει εγγραφή ' || p_entry_id);
    end if;
    select nvl(max(value), 'EUR') into base from bk_setting where name = 'BASE_CURRENCY';
    select book_date into bd from bk_entry where id = p_entry_id;
    r.cum_debit := 0;
    r.cum_credit := 0;
    -- (only columns in the select: the words in PL/SQL -- a function of the body only is not seen by SQL, PLS-00231)
    for x in (select nvl(v.iban, l.gl_code) code, l.account_id, l.gl_code, v.holder, v.product_name, g.name gl_name,
                     l.currency, l.debit, l.credit,
                     nvl(l.base_debit, l.debit) base_debit, nvl(l.base_credit, l.credit) base_credit
              from bk_line l
              left join bk_account_v v on v.id = l.account_id
              left join bk_gl g on g.code = l.gl_code
              where l.entry_id = p_entry_id
              order by case when nvl(l.base_debit, l.debit) > 0 then 0 else 1 end, l.id) loop
      n := n + 1;
      r.seq := n;
      r.code := x.code;
      r.descr := substr(case when x.account_id is not null then x.holder else x.gl_name end, 1, 300);
      r.descr2 := substr(case when x.account_id is not null then x.product_name || '  ·  ' || x.currency
                              else 'Λογαριασμός της τράπεζας' end, 1, 300);
      r.cur := case when x.currency <> base then x.currency end;
      r.debit_cur := case when x.currency <> base then nullif(x.debit, 0) end;
      r.credit_cur := case when x.currency <> base then nullif(x.credit, 0) end;
      -- (the mid rate of its day, as the line was written with; none: of its amounts)
      r.rate := null;
      if x.currency <> base then
        begin
          rt := bk_core.fx_rate(x.currency, bd);
        exception
          when others then
            rt := case when x.base_debit + x.base_credit > 0
                       then round((x.debit + x.credit) / (x.base_debit + x.base_credit), 6) end;
        end;
        r.rate := case when rt is not null then 'ΙΣΟΤ. ' || rtrim(rtrim(money(rt, 6), '0'), ',') end;
      end if;
      r.debit := nullif(x.base_debit, 0);
      r.credit := nullif(x.base_credit, 0);
      r.is_cash := case when x.gl_code = 'CASH' then 'Y' else 'N' end;
      r.prior_debit := r.cum_debit;
      r.prior_credit := r.cum_credit;
      r.cum_debit := r.cum_debit + nvl(r.debit, 0);
      r.cum_credit := r.cum_credit + nvl(r.credit, 0);
      r.amount := nvl(r.debit, 0) + nvl(r.credit, 0);
      r.amount_grd := round(r.amount * c_drx);
      r.axia := substr(case when r.debit is not null then 'Χ' else 'Π' end
                       || case when r.cur is not null
                               then ' ' || r.cur || ' ' || to_char(nvl(r.debit_cur, r.credit_cur), 'FM999G999G990D00') end, 1, 30);
      pipe row (r);
    end loop;
    return;
  end;

  -- the line n (0..8) of the head of the voucher: text of a fixed width, as the P_Line0..8 of PAY_40 (rpad)
  function voucher_line(p_n pls_integer, e bk_entry%rowtype, g varchar2) return varchar2 is
    acc number := voucher_account(e.id);
    cust bk_customer%rowtype;
    iban varchar2(34 char);
    t varchar2(400 char);
  begin
    if acc is not null then
      select a.iban into iban from bk_account a where a.id = acc;
      select c.* into cust from bk_customer c
      where c.id = (select h.customer_id from bk_holder h where h.account_id = acc and h.role = 'P');
    end if;
    case p_n
      when 0 then
        return 'ΠΕΛΑΤΗΣ: ' || nvl(cust.name, '-');
      when 1 then
        -- (up to about 80 letters: the width of the line in Report Builder; the 89 of before lost the Α.Φ.Μ.)
        return rpad('Κωδ. Πελάτη: ' || nvl(to_char(cust.id), '-'), 18) || rpad('Αρ. Λογ/σμού: ' || nvl(iban, '-'), 43)
               || 'Α.Φ.Μ.: ' || nvl(cust.afm, '-');
      when 2 then
        return case g when 'R' then 'Η κατάθεση έγινε από :' when 'P' then 'Τα χρήματα παρέλαβε :' else 'Η εγγραφή αφορά :' end;
      when 3 then
        return rpad('ΕΓΚΡ :  ' || e.created_by || ' ' || to_char(e.created_at, 'dd/mm/yyyy hh24:mi'), 44) || ' '
               || 'ΚΑΝΑΛΙ: ' || case e.channel when 'BR' then 'Γκισέ' when 'WEB' then 'e-banking' when 'ATM' then 'ATM'
                                               when 'SYS' then 'Τράπεζα' else e.channel end;
      when 4 then
        t := rpad('ΑΞΙΑ :  ' || to_char(e.value_date, 'dd/mm/yyyy'), 44);
        if e.orig_currency is not null then
          t := t || ' ' || 'ΝΟΜΙΣΜΑ: ' || money(e.orig_amount) || ' ' || e.orig_currency || ' x '
               || rtrim(rtrim(money(e.fx_rate, 6), '0'), ',');
        elsif e.reversal_of is not null then
          t := t || ' ' || 'ΑΝΤΙΛΟΓΙΣΜΟΣ ΤΗΣ #' || e.reversal_of;
        end if;
        return t;
      when 5 then
        if e.branch_code is null then
          return null;
        end if;
        select 'ΥΠ/ΚΑ:  ' || b.code || ' ' || b.name || nvl2(b.city, ', ' || b.city, null) into t
        from bk_branch b where b.code = e.branch_code;
        return t;
      when 6 then
        return nvl(e.descr, kind_text(e.kind, e.kind));
      -- the headings of the columns as text, as PAY_40: of a fixed width, over the fields of the rows (mkreports.py:
      -- VCOLS in characters of the same width)
      -- (each whole in the 80 letters of a line of the head: cut there, the last heading was lost)
      when 7 then
        return rpad('ΚΩΔΙΚΟΣ ΛΟΓΑΡΙΑΣΜΟΥ', 38) || rpad('ΝΟΜΙΣΜΑ ΛΟΓ/ΣΜΟΥ', 38) || 'ΕΥΡΩ';
      when 8 then
        return rpad('    ΠΕΡΙΓΡΑΦΗ', 26) || rpad('ΝΟΜ.', 5) || lpad('ΧΡΕΩΣΗ', 12) || lpad('ΠΙΣΤΩΣΗ', 12)
               || lpad('ΧΡΕΩΣΗ', 13) || lpad('ΠΙΣΤΩΣΗ', 12);
      else
        return null;
    end case;
  exception
    when no_data_found then
      return null;
  end;

  -- the words in euro by the function of Christos (FN_SPELL_NUMBER.sql, his of the years of 9i), when it is there
  -- (dynamic: BK_REPORT does not depend on it); else amount_words
  function words_eur(p_amount number) return varchar2 is
    t varchar2(1000 char);
  begin
    execute immediate 'begin :t := fn_spell_number(:n); end;' using out t, in p_amount;
    return t;
  exception
    when others then
      return amount_words(p_amount);
  end;

  function voucher_text0(p_key varchar2, p_entry_id number) return varchar2 is
    e bk_entry%rowtype;
    acc number;
    k varchar2(20 char) := upper(p_key);
    g varchar2(1 char);
    t varchar2(400 char);
    n number;
  begin
    case k
      when 'TOTAL' then return 'ΣΥΝΟΛΟ';
      when 'SIGN2' then return 'Ο ΤΑΜΙΑΣ';
      when 'CHECKED' then return 'ΕΛΕΓΧΘΗΚΕ';
      when 'ID' then return 'Στοιχεία ταυτ.: ____________________';
      when 'AITIOL' then return 'Α Ι Τ Ι Ο Λ Ο Γ Ι Α';
      when 'FROM_CARRY' then return 'ΑΠΟ ΜΕΤΑΦΟΡΑ';
      when 'TO_CARRY' then return 'ΣΕ ΜΕΤΑΦΟΡΑ';
      when 'CONTINUES' then return 'ΤΟ ΠΑΡΑΣΤΑΤΙΚΟ ΣΥΝΕΧΙΖΕΤΑΙ ΣΤΗΝ ΕΠΟΜΕΝΗ ΣΕΛΙΔΑ';
      when 'PAGE' then return 'ΣΕΛΙΔΑ:';
      when 'OF' then return 'ΑΠΟ';
      when 'ATT_DATE' then return 'Ημ/νία';
      when 'ATT_NO' then return 'Αρ. Πράξης';
      when 'ATT_DOC' then return 'Παραστατικό';
      when 'ATT_NET' then return 'Καθαρή Αξία';
      when 'ATT_TAX' then return 'Προμ. / Φόρος';
      when 'ATT_TOTAL' then return 'Σύνολο';
      when 'ATT_SUMS' then return 'Σύνολα:';
      -- the head of the form (a bank of the lab: no name of a real one)
      when 'BANK' then return 'ΤΡΑΠΕΖΑ LAB';
      when 'BANK_FULL' then return 'ΤΡΑΠΕΖΑ LAB Α.Ε. (ΕΡΓΑΣΤΗΡΙΟ)';
      when 'BANK_ID' then return 'ΑΦΜ 000000000 ΓΕΜΗ 000000000';
      when 'L_STORE' then return 'ΚΑΤΑΣΤΗΜΑ:';
      when 'L_DEPT' then return 'ΤΜΗΜΑ:';
      when 'H_ACC' then return 'ΛΟΓΑΡΙΑΣΜΟΣ';
      when 'H_DESCR' then return 'ΠΕΡΙΓΡΑΦΗ';
      when 'H_AXIA' then return 'Χ/Π';
      -- the columns of a line (no drachmas): ΧΡΕΩΣΗ, ΠΙΣΤΩΣΗ, ΠΡΟΟΔ. over ΧΡΕΩΣΗ and ΠΙΣΤΩΣΗ, ΥΠΟΛΟΙΠΟ
      when 'H_DEBIT' then return 'ΧΡΕΩΣΗ';
      when 'H_CREDIT' then return 'ΠΙΣΤΩΣΗ';
      when 'H_PROOD' then return 'ΠΡΟΟΔ.';
      when 'H_BAL' then return 'ΥΠΟΛΟΙΠΟ';
      -- (the 2nd row of the headings: under ΠΡΟΟΔ., the running totals of each line)
      when 'H_RUN_D' then return 'ΧΡΕΩΣΗ';
      when 'H_RUN_C' then return 'ΠΙΣΤΩΣΗ';
      -- (their debit under ΠΡΟΟΔ. ΧΡΕΩΣΗ, their credit under ΠΡΟΟΔ. ΠΙΣΤΩΣΗ)
      -- (short: in a PDF of a font of 10 a inch, «(ΧΡΕΩΣΗ / ΠΙΣΤΩΣΗ)» after them was REP-1814 in F_RUN_SUMS; debit
      -- and credit are said by the headings of their columns)
      when 'PG_SUMS' then return 'ΣΥΝΟΛΑ ΣΕΛΙΔΑΣ';
      when 'RUN_SUMS' then return 'ΠΡΟΟΔΕΥΤΙΚΑ ΣΥΝΟΛΑ';
      when 'L_DEBIT' then return 'ΧΡΕΩΣΗ:';
      when 'L_CREDIT' then return 'ΠΙΣΤΩΣΗ:';
      else null;
    end case;
    select * into e from bk_entry where id = p_entry_id;
    -- (no branch, e-banking or ATM of another: that of its account -- ΚΑΤΑΣΤΗΜΑ, ΥΠ/ΚΑ, the place)
    if e.branch_code is null then
      acc := voucher_account(e.id);            -- (a function of the body: in a variable first, not in SQL)
      select max(a.branch_code) into e.branch_code from bk_account a where a.id = acc;
    end if;
    g := case when e.kind in ('DEP', 'INC') then 'R' when e.kind in ('WDR', 'OUT', 'PUR') then 'P' else 'S' end;
    case k
      when 'TITLE' then
        -- its number of the year among those of its group (as ΓΡΑΜΜΑΤΙΟ ΕΙΣΠΡΑΞΗΣ: 49): given when it was written and
        -- kept in it (BK_TABLES: bk_entry_voucher_no) -- not a count of the entries of the year at each print
        n := e.voucher_no;
        return case g when 'R' then 'ΓΡΑΜΜΑΤΙΟ ΕΙΣΠΡΑΞΗΣ' when 'P' then 'ΕΝΤΑΛΜΑ ΠΛΗΡΩΜΗΣ' else 'ΣΥΜΨΗΦΙΣΤΙΚΗ ΕΓΓΡΑΦΗ' end
               || ': ' || n;
      when 'STORE' then
        select max(b.code || ' ' || upper(b.name)) into t from bk_branch b where b.code = e.branch_code;
        return t;
      when 'DEPT' then
        return case g when 'R' then 'ΤΑΜΕΙΟ - ΕΙΣΠΡΑΞΕΙΣ' when 'P' then 'ΤΑΜΕΙΟ - ΠΛΗΡΩΜΕΣ'
                      else 'ΛΟΓΙΣΤΗΡΙΟ - ΣΥΜΨΗΦΙΣΜΟΙ' end;
      when 'DATE' then
        return 'ΗΜ/ΝΙΑ: ' || to_char(e.book_date, 'dd/mm/yyyy');
      when 'NO' then
        return 'ΑΡ. ΚΑΤΑΧΩΡΗΣΗΣ: ' || e.id;
      when 'BOOKED' then
        return 'Ημ/νία Καταχώρησης: ' || to_char(e.book_date, 'dd/mm/yyyy');
      when 'SERIES' then
        -- the code of the reason by the kind, as CF_AitiolFormula of PAY_40 (there by the account: 14, 3, 15)
        -- (short, as «ΣΕΙΡΑ: Z2 ΑΙΤΙΟΛΟΓΙΑ: ΛΔ»: longer, it ran into ΑΡ. ΠΑΡ/ΚΟΥ)
        return 'ΣΕΙΡΑ: ' || e.kind || ' ΑΙΤΙΟΛΟΓΙΑ: ' || case g when 'R' then '14' when 'P' then '3' else '15' end;
      when 'PARNO' then
        return 'ΑΡ. ΠΑΡ/ΚΟΥ: ' || e.id;
      when 'WORDS_EUR' then
        select nvl(sum(nvl(base_debit, debit)), 0) into n from bk_line where entry_id = e.id;
        return substr('ΠΟΣΟ ΟΛΟΓΡΑΦΩΣ ΕΥΡΩ   : ' || words_eur(n), 1, 400);
      when 'WORDS_GRD' then
        select nvl(sum(nvl(base_debit, debit)), 0) into n from bk_line where entry_id = e.id;
        return substr('ΠΟΣΟ ΟΛΟΓΡΑΦΩΣ ΔΡΑΧΜΕΣ: ' || amount_words(round(n * c_drx), 'GRD'), 1, 400);
      when 'SIGN1' then
        return case g when 'R' then 'Ο ΚΑΤΑΘΕΤΗΣ' when 'P' then 'Ο ΛΑΒΩΝ' else 'Ο ΣΥΝΤΑΞΑΣ' end;
      when 'RECEIVED' then
        return case g when 'P' then 'ΕΛΑΒΑ ΤΟ ΠΑΡΑΠΑΝΩ ΠΟΣΟ' end;
      when 'PLACE' then
        select max(upper(nvl(b.city, b.name))) into t from bk_branch b where b.code = e.branch_code;
        return nvl(t, 'ΤΟΠΟΣ') || ':';                  -- (its day: a field of the date, as ΑΘΗΝΑ: of PAY_40)
      when 'ATT_TITLE' then
        return 'Κατάσταση Συνημμένων Παραστατικών του ' || e.id || ' :';
      else
        if k like 'LINE_' then
          -- (at most 80 letters: one row of its field -- in two, REP-1814)
          return substr(voucher_line(to_number(substr(k, 5)), e, g), 1, case when k = 'LINE6' then 160 else 80 end);
        end if;
        return p_key;
    end case;
  exception
    when no_data_found then
      return null;
  end;

  -- the words in what the client can show: a letter its character set has not (Report Builder on Windows,
  -- EL8MSWIN1253: an emoji, an arrow of a description) was ORA-12713 in a formula of the voucher; now a «?». The
  -- set of the client from USERENV LANGUAGE (AMERICAN_GREECE.AL32UTF8: the same as the database, as it was)
  function voucher_text1(p_key varchar2, p_entry_id number) return varchar2 is
    t varchar2(4000 char) := voucher_text0(p_key, p_entry_id);
    cs varchar2(64 char) := substr(sys_context('userenv', 'language'), instr(sys_context('userenv', 'language'), '.') + 1);
    db varchar2(64 char);
  begin
    if t is null then
      return t;
    end if;
    -- a letter of 4 bytes (an emoji: past the 65.536 of the BMP): «?» always -- the PL/SQL of Report Builder
    -- takes none even with AL32UTF8 on both sides (ORA-12713 in cf_v_line6formula again after the conversion)
    -- (each letter: the words are short, a few hundred letters at most)
    declare
      o varchar2(4000 char);
      c varchar2(4 char);
    begin
      select value into db from nls_database_parameters where parameter = 'NLS_CHARACTERSET';
      for i in 1 .. length(t) loop
        c := substr(t, i, 1);
        -- (and a letter the Greek of Windows has not, EL8MSWIN1253: «?» -- the «×» of the rate of the line 4 was
        -- ORA-12713 in cf_v_line4formula, the Builder with AL32UTF8: no conversion for it before)
        o := o || case when lengthb(c) > 3 then '?'
                       when ascii(c) < 128 then c
                       when nvl(convert(convert(c, 'EL8MSWIN1253', db), db, 'EL8MSWIN1253'), '?') <> c then '?'
                       else c end;
      end loop;
      t := o;
    end;
    if cs is null or cs = db then
      return t;
    end if;
    return convert(convert(t, cs, db), db, cs);
  exception
    when others then
      return t;
  end;

  -- the words of a voucher, kept for its entry (a voucher asks some 50 of them, each with its own selects: once each)
  function voucher_text(p_key varchar2, p_entry_id number) return varchar2 is
    k varchar2(30 char) := upper(p_key);
  begin
    if g_txt_entry is null or g_txt_entry <> p_entry_id or sysdate - g_kept_at >= c_keep then
      g_txt.delete;
      g_txt_entry := p_entry_id;
      g_att_entry := null;
      g_kept_at := sysdate;
    end if;
    if not g_txt.exists(k) then
      g_txt(k) := voucher_text1(p_key, p_entry_id);
    end if;
    return g_txt(k);
  end;

  -- the other entries of the account of an entry on its day (none for an entry of the bank alone)
  function attach_rows(p_entry_id number) return t_arows pipelined is
    r t_arow;
    acc number := voucher_account(p_entry_id);
    d date;
    n pls_integer := 0;
  begin
    if acc is null then
      return;
    end if;
    select book_date into d from bk_entry where id = p_entry_id;
    for x in (select e.id, e.book_date, e.kind,
                     sum(case when l.account_id = acc then nvl(l.base_debit, l.debit) + nvl(l.base_credit, l.credit) else 0 end) amount,
                     sum(case when l.gl_code in ('FEE', 'TAX') then nvl(l.base_debit, l.debit) + nvl(l.base_credit, l.credit) else 0 end) tax
              from bk_entry e join bk_line l on l.entry_id = e.id
              where e.book_date = d and e.id <> p_entry_id
                and exists (select 1 from bk_line z where z.entry_id = e.id and z.account_id = acc)
              group by e.id, e.book_date, e.kind
              order by e.id) loop
      n := n + 1;
      r.seq := n;
      r.adate := x.book_date;
      r.entry_id := x.id;
      r.doc := substr(kind_text(x.kind, x.kind), 1, 100);
      r.kind := x.kind;
      r.tax := nullif(x.tax, 0);
      r.net := x.amount - nvl(r.tax, 0);
      r.total := x.amount;
      pipe row (r);
    end loop;
    return;
  exception
    when no_data_found then
      return;
  end;

  function voucher_list(p_entry number, p_day varchar2 default null, p_branch varchar2 default null,
                        p_from number default null, p_to number default null) return t_lrows pipelined is
    r t_lrow;
    d date := case when p_day is not null then to_date(p_day, 'dd/mm/yyyy') end;
  begin
    if p_entry is null and d is null then
      raise_application_error(-20179, 'BK-179: Παραστατικό (P_ENTRY) ή ημέρα (P_DAY, ηη/μμ/εεεε)');
    end if;
    -- (two selects, not one with an OR: «id = :p OR book_date = :d» took no index -- all of BK_ENTRY and BK_LINE
    -- read, twice a voucher (Q_1, Q_2): the slow one. A day wins over the entry: the report has an entry at first)
    if d is null then
      for x in (select e.id, e.book_date, sum(nvl(l.base_debit, l.debit)) total
                from bk_entry e join bk_line l on l.entry_id = e.id
                where e.id = p_entry
                group by e.id, e.book_date) loop
        r.entry_id := x.id;
        r.book_date := x.book_date;
        r.total := nvl(x.total, 0);
        r.total_grd := round(r.total * c_drx);
        pipe row (r);
      end loop;
      return;
    end if;
    for x in (select e.id, e.book_date, sum(nvl(l.base_debit, l.debit)) total
              from bk_entry e join bk_line l on l.entry_id = e.id
              where e.book_date = d and (p_branch is null or e.branch_code = p_branch)
                and e.id between nvl(p_from, e.id) and nvl(p_to, e.id)
              group by e.id, e.book_date
              order by e.id) loop
      r.entry_id := x.id;
      r.book_date := x.book_date;
      r.total := nvl(x.total, 0);
      r.total_grd := round(r.total * c_drx);
      pipe row (r);
    end loop;
    return;
  end;

  -- (the format trigger of M_2_GRPFR2 asks it at each formatting of a page: once an entry, kept)
  function attach_count(p_entry_id number) return number is
    n number := 0;
  begin
    if g_att_entry = p_entry_id and sysdate - g_kept_at < c_keep then
      return g_att_count;
    end if;
    for x in (select 1 from table(attach_rows(p_entry_id))) loop
      n := n + 1;
    end loop;
    g_att_entry := p_entry_id;
    g_att_count := n;
    g_kept_at := sysdate;
    return n;
  end;

  function branch(p_kind varchar2, p_account_id number) return varchar2 is
    t varchar2(100);
  begin
    if upper(p_kind) = 'B' then
      return null;
    end if;
    select 'Υποκ. ' || b.code || ' · ' || b.name into t
    from bk_account a join bk_branch b on b.code = a.branch_code where a.id = p_account_id;
    return substr(t, 1, 40);
  exception
    when no_data_found then
      return null;
  end;
end bk_report;
/
