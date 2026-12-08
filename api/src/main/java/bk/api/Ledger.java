package bk.api;

import java.math.BigDecimal;
import java.sql.Connection;
import java.sql.SQLException;
import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * The general ledger (db/GL_*.sql), under /api/ledger. Everything that writes goes through GL_CORE (its errors
 * GL-4xx as 400, with their words). M: the role MANAGER.
 *
 * <pre>
 *   GET  /api/ledger/companies                    the companies (their years)
 *   POST /api/ledger/companies {name, afm, employer_id}   a new one (M)
 *   POST /api/ledger/companies/{id} {name, afm, employer_id}   its data, its employer of the payroll (M)
 *   GET  /api/ledger/accounts                     the chart: each account, its level, its kind, whether lines go
 *                                                 on it (postable: active, no children)
 *   POST /api/ledger/accounts {code, descr, kind}  a new one: its parent the code before its last part (M)
 *   POST /api/ledger/accounts/{code} {descr, active, kind}   (M)
 *   GET  /api/ledger/journals                     POST /api/ledger/journals {code, descr} (M)
 *   GET  /api/ledger/periods?company=             its years and their periods 0-13 (O open, C closed)
 *   POST /api/ledger/years {company_id, year}     a year opened: its periods 0-13 (M)
 *   POST /api/ledger/periods {company_id, year, period, status}   a period closed (C) or opened again (O) (M)
 *   GET  /api/ledger/years?company=               its years: their periods open, their entries, closed or not
 *   POST /api/ledger/years/{year}/close {company_id, stock}   the year closed (gl_core.close_year: its results to
 *                                                 42, its balance sheet, the next year opened; stock: the stock
 *                                                 of the end, for the cost of the goods sold) (M)
 *   POST /api/ledger/years/{year}/reopen {company_id}   the closing undone by reversals (M)
 *   GET  /api/ledger/statement?company=&year=&kind=B|R&to=13   the balance sheet (B) or the results (R), the
 *                                                 year before beside (gl_report.statement)
 *   GET  /api/ledger/entries?company=&year=&period=&journal=&status=&account=   the entries (the last 500)
 *   GET  /api/ledger/entries/{id}                 one: its lines
 *   POST /api/ledger/entries {company_id, journal, entry_date, period, descr, lines: [{account, debit, credit,
 *                                                 descr}], post}   a new one: a draft, or posted (post: true) (M);
 *                                                 with source (another system: MM:TPY:12 ...): once, its entry
 *                                                 standing (posted, not reversed) or its draft back as it is
 *                                                 (existing: true); after a reversal a new one, source #2, #3 ...
 *   GET  /api/ledger/entries?company=&source=     the entries of a source (with its #2, #3 ...)
 *   POST /api/ledger/entries/{id} {entry_date, period, descr, lines, post}   a draft again, all its lines (M)
 *   POST /api/ledger/entries/{id}/post            posted: its number (M)
 *   POST /api/ledger/entries/{id}/remove          a draft deleted (M)
 *   POST /api/ledger/entries/{id}/reverse {entry_date}   a posted one reversed: a new entry, posted (M)
 *   GET  /api/ledger/trial?company=&year=&from=1&to=12&level=   the trial balance: each account up to the level
 *                                                 (none: all), its balance before the period from, its debits and
 *                                                 credits from to, its balance
 *   GET  /api/ledger/card?company=&year=&from=1&to=12&account=   the ledger: each account with lines (under the
 *                                                 account given, or all), its balance before the period from, its
 *                                                 lines from to with the balance after each one, its sums
 *   GET  /api/ledger/daybook?company=&year=&from=1&to=12&journal=   the journal book: the entries posted in the
 *                                                 periods (of a journal, or all), in their order, with their lines
 *   GET  /api/ledger/payroll?company=             the runs of the payroll of its employer, their entries (accrual,
 *                                                 payment) standing
 *   POST /api/ledger/payroll/{run}/post           a paid run into the books: what is missing of its entries (M)
 *   POST /api/ledger/payroll/post {company_id}    every paid run of its employer not yet in the books (M)
 *   GET  /api/ledger/payroll-map?company=         each item of the payroll (and each kind): its accounts, of all the
 *                                                 companies and of this one, and those it gets
 *   POST /api/ledger/payroll-map {company_id, item_code, kind, debit, credit}   (company_id none: of all; no
 *                                                 debit and credit: taken away) (M)
 *   GET  /api/ledger/check                        the rows of GL_CHECK (none: all is right)
 *   GET  /api/ledger/currencies                   the currencies of the bank but the base one (a second currency)
 *   GET  /api/ledger/rate?currency=&day=          the rate of a currency on a day (of 1 €, from the rates of the bank)
 *   GET  /api/ledger/fx?company=&day=&account=   the balances in the foreign currencies on a day: each account and
 *                                                 currency, in it and in €, at the rate of the day, the difference
 *   POST /api/ledger/fx {company_id, day, account}   their exchange differences written (gl_core.fx_differences) (M)
 *   GET  /api/ledger/vat-codes                    the codes of the VAT: side (S sales, P purchases), rate, account
 *   POST /api/ledger/vat-codes {code, descr, side, rate, account, active}   a new one or changed (M)
 *   GET  /api/ledger/vat?company=&year=&from=1&to=12   the VAT of the periods: each code its net value and its VAT
 *                                                 (gl_core.vat_rows), the lines without a code on its accounts, the
 *                                                 settlements of the year (their entries) and the last period settled
 *   POST /api/ledger/vat/settle {company_id, year, from, to, account}   the VAT settled up to the period to
 *                                                 (gl_core.vat_settle: to 54.00.99, or the account given) (M)
 *   GET  /api/ledger/bank?company=&to=            the bank into the books: its accounts of the bank (and those it
 *                                                 may add), the account against each kind of movement, the movements
 *                                                 not yet in the books up to the day to (gl_core.bank_pending), its
 *                                                 last entries of the bank
 *   POST /api/ledger/bank/accounts {company_id, account_id | iban, gl_code, from_date, active}   an account of the
 *                                                 bank on its account of the chart (gl_code none: taken away) (M)
 *   POST /api/ledger/bank/map {company_id, op, gl_code}   the account against a kind of movement (company_id
 *                                                 none: of all; gl_code none: taken away) (M)
 *   POST /api/ledger/bank/post {company_id, to, post}   the movements up to the day into the books
 *                                                 (gl_core.post_bank; post false: drafts) (M)
 *   GET  /api/ledger/cost-centers?company=        its cost centers and its keys of allocation (parts CODE=PCT;...)
 *   POST /api/ledger/cost-centers {company_id, code, descr, active}   a center new or changed (M)
 *   POST /api/ledger/cost-centers/keys {company_id, code, descr, parts}   a key new or changed ("ADM=50;SAL=50";
 *                                                 parts none: taken away) (M)
 *   GET  /api/ledger/cost-centers/trial?company=&year=&from=1&to=12&center=   the results by center: each
 *                                                 account of an expense or a revenue its sums (center: an id, or
 *                                                 none for the lines without one; blank: all)
 *   GET  /api/ledger/cost-centers/lines?company=&year=&from=&to=&center=&account=   the card of a center
 *   GET  /api/ledger/reports                      where the reports of the ledger open (GL_BALANCE, GL_TRIAL,
 *                                                 GL_DAYBOOK, GL_LEDGER of the Reports Server): the rwservlet of
 *                                                 bk_setting REPORTS_URL and its format (none: not set)
 *
 * A line in a foreign currency (lines: {currency, amount_cur, rate}): in the books in € (its debit or credit; none:
 * the amount / the rate, its side by the sign); the realized exchange differences written by themselves.
 *
 * A line of an expense or a revenue with its cost center (lines: {cost_center}: a code of the company) or split by a
 * key of allocation (lines: {cc_key}: one line a center); seen again: cost_center of each line.
 *
 * A line with a code of the VAT (lines: {vat_code, vat_amount}): its net value; its VAT by itself on the next line
 * (on the account of the code, the same side; vat_amount none: the value x the rate). Seen again: their vat_code, and
 * vat_role B (the value) or V (its VAT).
 *
 * The second currency of a company (currency2 of companies: its entries again in it, gl_core.set_currency2): an entry
 * its rate2 (of its day, from the rates of the bank; given: that one), each line its debit2 and credit2; the trial
 * balance, the ledger, the journal book and the statements with their sums in it too (the fields with a 2).
 * </pre>
 */
final class Ledger {
    private static final String ENTRY_COLS = "select id, company_id, journal_code, year, period, no, entry_date, "
            + "descr, status, reverses_id, reversed_by, source, created_by, created_at, posted_by, posted_at, debit, "
            + "credit, lines, currency2, rate2, debit2, credit2 from gl_entry_v";

    private Ledger() {
    }

    static Object route(Connection c, Auth.User u, boolean get, String[] p, Map<String, String> q,
                        Map<String, Object> in) throws SQLException {
        String what = p.length > 1 ? p[1] : "";
        switch (what) {
            case "companies" -> {
                if (get && p.length == 2) {
                    return Db.rows(c, "select c.id, c.name, c.afm, c.employer_id, e.name employer, c.currency2, "
                            + "(select listagg(distinct year, ',') within group (order by year) from gl_period g "
                            + "where g.company_id = c.id) years from gl_company c "
                            + "left join py_employer e on e.id = c.employer_id order by c.id");
                }
                if (!get && p.length == 3) {
                    need(u);
                    Db.exec(c, "begin gl_core.set_company(?, ?, ?, ?); end;", Http.id(p[2]), Http.text(in, "name", true),
                            Http.text(in, "afm", false), Http.longValue(in, "employer_id"));
                    currency2(c, Http.id(p[2]), in);
                    return Db.row(c, "select id, name, afm, employer_id, currency2 from gl_company where id = ?",
                            Http.id(p[2]));
                }
                if (!get && p.length == 2) {
                    need(u);
                    long id = Db.fn(c, "gl_core.new_company(?, ?, ?)", Http.text(in, "name", true),
                            Http.text(in, "afm", false), Http.longValue(in, "employer_id"));
                    currency2(c, id, in);
                    return Db.row(c, "select id, name, afm, employer_id, currency2 from gl_company where id = ?", id);
                }
            }
            case "accounts" -> {
                if (get && p.length == 2) {
                    return accounts(c);
                }
                if (!get && p.length == 2) {
                    need(u);
                    Db.exec(c, "begin gl_core.new_account(?, ?, ?); end;", Http.text(in, "code", true),
                            Http.text(in, "descr", true), Http.text(in, "kind", false));
                    return accounts(c);
                }
                if (!get && p.length == 3) {
                    need(u);
                    Db.exec(c, "begin gl_core.set_account(?, ?, ?, ?); end;", p[2], Http.text(in, "descr", true),
                            Http.text(in, "active", false), Http.text(in, "kind", false));
                    return accounts(c);
                }
            }
            case "currencies" -> {
                if (get && p.length == 2) {
                    return Db.rows(c, "select code, name, decimals from bk_currency where active = 'Y' "
                            + "and code <> bk_core.base_currency order by code");
                }
            }
            case "rate" -> {
                if (get && p.length == 2) {
                    String cur = Http.text(new java.util.HashMap<>(q), "currency", true);
                    Map<String, Object> r = new LinkedHashMap<>();
                    r.put("currency", cur.toUpperCase());
                    r.put("rate", Db.row(c, "select gl_core.rate2_of(?, ?) rate from dual", cur,
                            Http.date(q, "day", LocalDate.now())).get("rate"));
                    return r;
                }
            }
            case "fx" -> {
                if (p.length == 2) {
                    long company;
                    LocalDate day;
                    String acc;
                    Object made = null;
                    if (get) {
                        company = Http.id(q.getOrDefault("company", ""));
                        day = Http.date(q, "day", LocalDate.now());
                        acc = blank(q.getOrDefault("account", "").trim());
                    } else {
                        need(u);
                        company = required(in, "company_id");
                        day = Http.dateValue(in, "day");
                        if (day == null) {
                            throw new Http.Fail(400, "missing", "day: YYYY-MM-DD");
                        }
                        acc = Http.text(in, "account", false);
                        made = Db.row(c, "select gl_core.fx_differences(?, ?, ?, ?) id from dual", company, day, acc,
                                u.username()).get("id");
                    }
                    Map<String, Object> r = new LinkedHashMap<>();
                    r.put("day", day.toString());
                    r.put("made", made);
                    r.put("rows", Db.rows(c, "select f.account_code, a.descr, f.currency, f.balance_cur, f.balance, "
                            + "f.rate, f.at_rate, f.diff from table(gl_core.fx_balances(?, ?, ?)) f "
                            + "join gl_account a on a.code = f.account_code", company, day, acc));
                    return r;
                }
            }
            case "reports" -> {
                if (get && p.length == 2) {
                    Map<String, Object> r = new LinkedHashMap<>();
                    r.put("url", Db.row(c, "select max(value) v from bk_setting where name = 'REPORTS_URL'").get("v"));
                    Object fmt = Db.row(c, "select max(value) v from bk_setting where name = 'REPORTS_FORMAT'").get("v");
                    r.put("format", fmt == null ? "PDF" : fmt);
                    return r;
                }
            }
            case "journals" -> {
                if (get && p.length == 2) {
                    return Db.rows(c, "select code, descr from gl_journal order by code");
                }
                if (!get && p.length == 2) {
                    need(u);
                    Db.exec(c, "begin gl_core.new_journal(?, ?); end;", Http.text(in, "code", true),
                            Http.text(in, "descr", true));
                    return Db.rows(c, "select code, descr from gl_journal order by code");
                }
            }
            case "periods" -> {
                if (get && p.length == 2) {
                    return periods(c, Http.id(q.getOrDefault("company", "")));
                }
                if (!get && p.length == 2) {
                    need(u);
                    long company = required(in, "company_id");
                    Db.exec(c, "begin gl_core.set_period(?, ?, ?, ?); end;", company, Http.longValue(in, "year"),
                            Http.longValue(in, "period"), Http.text(in, "status", true));
                    return periods(c, company);
                }
            }
            case "years" -> {
                if (get && p.length == 2) {
                    return years(c, Http.id(q.getOrDefault("company", "")));
                }
                if (!get && p.length == 2) {
                    need(u);
                    Long company = Http.longValue(in, "company_id");
                    Db.exec(c, "begin gl_core.open_year(?, ?); end;", company, Http.longValue(in, "year"));
                    return periods(c, company == null ? 0 : company);
                }
                if (!get && p.length == 4 && "close".equals(p[3])) {
                    need(u);
                    long company = required(in, "company_id");
                    long made = Db.fn(c, "gl_core.close_year(?, ?, ?, ?)", company, Http.id(p[2]),
                            Http.decimal(in, "stock", null), u.username());
                    return Map.of("made", made, "years", years(c, company));
                }
                if (!get && p.length == 4 && "reopen".equals(p[3])) {
                    need(u);
                    long company = required(in, "company_id");
                    long made = Db.fn(c, "gl_core.reopen_year(?, ?, ?)", company, Http.id(p[2]), u.username());
                    return Map.of("made", made, "years", years(c, company));
                }
            }
            case "statement" -> {
                if (get && p.length == 2) {
                    return statement(c, q);
                }
            }
            case "entries" -> {
                return entries(c, u, get, p, q, in);
            }
            case "trial" -> {
                if (get && p.length == 2) {
                    return trial(c, q);
                }
            }
            case "card" -> {
                if (get && p.length == 2) {
                    return card(c, q);
                }
            }
            case "daybook" -> {
                if (get && p.length == 2) {
                    return daybook(c, q);
                }
            }
            case "payroll" -> {
                if (get && p.length == 2) {
                    return payrollRuns(c, Http.id(q.getOrDefault("company", "")));
                }
                if (!get && p.length == 3 && "post".equals(p[2])) {
                    need(u);
                    long company = required(in, "company_id");
                    int made = 0;
                    for (Map<String, Object> r : payrollRuns(c, company)) {
                        if ("P".equals(r.get("status")) && (r.get("accrual_id") == null || r.get("payment_id") == null)) {
                            made += (int) Db.fn(c, "gl_core.post_payroll(?, ?)", r.get("run_id"), u.username());
                        }
                    }
                    return Map.of("made", made, "runs", payrollRuns(c, company));
                }
                if (!get && p.length == 4 && "post".equals(p[3])) {
                    need(u);
                    long made = Db.fn(c, "gl_core.post_payroll(?, ?)", Http.id(p[2]), u.username());
                    return Map.of("made", made);
                }
            }
            case "payroll-map" -> {
                if (get && p.length == 2) {
                    return payrollMap(c, Http.id(q.getOrDefault("company", "")));
                }
                if (!get && p.length == 2) {
                    need(u);
                    Long company = Http.longValue(in, "company_id");
                    Db.exec(c, "begin gl_core.set_py_map(?, ?, ?, ?, ?); end;", company, Http.longValue(in, "item_code"),
                            Http.text(in, "kind", false), Http.text(in, "debit", false), Http.text(in, "credit", false));
                    return payrollMap(c, company == null ? 0 : company);
                }
            }
            case "vat-codes" -> {
                if (get && p.length == 2) {
                    return vatCodes(c);
                }
                if (!get && p.length == 2) {
                    need(u);
                    Db.exec(c, "begin gl_core.set_vat(?, ?, ?, ?, ?, ?); end;", Http.text(in, "code", true),
                            Http.text(in, "descr", true), Http.text(in, "side", true), Http.decimal(in, "rate", null),
                            Http.text(in, "account", false), Http.text(in, "active", false));
                    return vatCodes(c);
                }
            }
            case "vat" -> {
                if (get && p.length == 2) {
                    return vat(c, Http.id(q.getOrDefault("company", "")),
                            Http.number(q, "year", LocalDate.now().getYear(), 2000, 2100),
                            Http.number(q, "from", 1, 1, 12), Http.number(q, "to", 12, 1, 12), null);
                }
                if (!get && p.length == 3 && "settle".equals(p[2])) {
                    need(u);
                    long company = required(in, "company_id");
                    long year = required(in, "year");
                    long to = required(in, "to");
                    Long from = Http.longValue(in, "from");
                    Object made = Db.row(c, "select gl_core.vat_settle(?, ?, ?, ?, nvl(?, '54.00.99'), ?) id from dual",
                            company, year, to, from, Http.text(in, "account", false), u.username()).get("id");
                    return vat(c, company, (int) year, from == null ? (int) to : from.intValue(), (int) to, made);
                }
            }
            case "bank" -> {
                if (get && p.length == 2) {
                    return bank(c, Http.id(q.getOrDefault("company", "")), Http.date(q, "to", null), null);
                }
                if (!get && p.length == 3 && "accounts".equals(p[2])) {
                    need(u);
                    long company = required(in, "company_id");
                    Long account = Http.longValue(in, "account_id");
                    String iban = Http.text(in, "iban", false);
                    if (account == null && iban != null) {
                        Map<String, Object> a = Db.row(c, "select id from bk_account where iban = upper(replace(?, ' '))",
                                iban);
                        if (a == null) {
                            throw new Http.Fail(400, "not_found", "Δεν υπάρχει λογαριασμός με IBAN " + iban);
                        }
                        account = ((Number) a.get("id")).longValue();
                    }
                    if (account == null) {
                        throw new Http.Fail(400, "missing", "account_id ή iban");
                    }
                    Db.exec(c, "begin gl_core.set_bank(?, ?, ?, ?, nvl(?, 'Y')); end;", account, company,
                            Http.text(in, "gl_code", false), Http.dateValue(in, "from_date"),
                            Http.text(in, "active", false));
                    return bank(c, company, null, null);
                }
                if (!get && p.length == 3 && "map".equals(p[2])) {
                    need(u);
                    Long company = Http.longValue(in, "company_id");
                    Db.exec(c, "begin gl_core.set_bank_map(?, ?, ?); end;", company, Http.text(in, "op", true),
                            Http.text(in, "gl_code", false));
                    return bank(c, company == null ? 0 : company, null, null);
                }
                if (!get && p.length == 3 && "post".equals(p[2])) {
                    need(u);
                    long company = required(in, "company_id");
                    LocalDate to = Http.dateValue(in, "to");
                    long made = Db.fn(c, "gl_core.post_bank(?, ?, ?, ?)", company, to,
                            Boolean.FALSE.equals(in.get("post")) ? "N" : "Y", u.username());
                    return bank(c, company, to, made);
                }
            }
            case "cost-centers" -> {
                if (get && p.length == 2) {
                    return costCenters(c, Http.id(q.getOrDefault("company", "")));
                }
                if (get && p.length == 3 && "trial".equals(p[2])) {
                    return ccTrial(c, q);
                }
                if (get && p.length == 3 && "lines".equals(p[2])) {
                    return ccLines(c, q);
                }
                if (!get && p.length == 2) {
                    need(u);
                    long company = required(in, "company_id");
                    Db.exec(c, "begin gl_core.set_cost_center(?, ?, ?, nvl(?, 'Y')); end;", company,
                            Http.text(in, "code", true), Http.text(in, "descr", true), Http.text(in, "active", false));
                    return costCenters(c, company);
                }
                if (!get && p.length == 3 && "keys".equals(p[2])) {
                    need(u);
                    long company = required(in, "company_id");
                    Db.exec(c, "begin gl_core.set_cc_key(?, ?, ?, ?); end;", company, Http.text(in, "code", true),
                            Http.text(in, "descr", false), Http.text(in, "parts", false));
                    return costCenters(c, company);
                }
            }
            case "check" -> {
                if (get && p.length == 2) {
                    return Db.rows(c, "select what, ref, detail from gl_check order by what, ref");
                }
            }
            default -> {
                // below
            }
        }
        throw new Http.Fail(404, "not_found", "Δεν υπάρχει: /api/" + String.join("/", p));
    }

    /** the second currency of a company, when given and not the one it has: its entries again in it */
    private static void currency2(Connection c, long company, Map<String, Object> in) throws SQLException {
        if (!in.containsKey("currency2")) {
            return;
        }
        String cur = Http.text(in, "currency2", false);
        Map<String, Object> now = Db.row(c, "select currency2 from gl_company where id = ?", company);
        String had = now == null ? null : (String) now.get("currency2");
        if (!java.util.Objects.equals(blank(cur), had)) {
            Db.exec(c, "begin gl_core.set_currency2(?, ?); end;", company, blank(cur));
        }
    }

    /** a whole number of a POST that must be there */
    private static long required(Map<String, Object> in, String name) {
        Long v = Http.longValue(in, name);
        if (v == null) {
            throw new Http.Fail(400, "missing", name);
        }
        return v;
    }

    private static void need(Auth.User u) {
        if (!u.is("MANAGER")) {
            throw new Http.Fail(403, "forbidden", "Χρειάζεται ρόλος MANAGER");
        }
    }

    private static List<Map<String, Object>> accounts(Connection c) throws SQLException {
        return Db.rows(c, "select a.code, a.parent_code, a.descr, a.kind, a.active, gl_core.level_of(a.code) lvl, "
                + "gl_core.postable(a.code) postable, "
                + "(select count(*) from gl_line l where l.account_code = a.code) lines "
                + "from gl_account a order by nlssort(a.code, 'NLS_SORT=BINARY')");
    }

    private static List<Map<String, Object>> periods(Connection c, long company) throws SQLException {
        return Db.rows(c, "select p.year, p.period, p.status, "
                + "(select count(*) from gl_entry e where e.company_id = p.company_id and e.year = p.year "
                + "and e.period = p.period and e.status = 'P') posted, "
                + "(select count(*) from gl_entry e where e.company_id = p.company_id and e.year = p.year "
                + "and e.period = p.period and e.status = 'D') drafts "
                + "from gl_period p where p.company_id = ? order by p.year desc, p.period", company);
    }

    private static List<Map<String, Object>> years(Connection c, long company) throws SQLException {
        return Db.rows(c, "select year, periods, open_periods, posted, drafts, closed from gl_year_v "
                + "where company_id = ? order by year desc", company);
    }

    /** the balance sheet (kind B) or the results (R) of a year up to a period, the year before beside */
    private static Map<String, Object> statement(Connection c, Map<String, String> q) throws SQLException {
        long company = Http.id(q.getOrDefault("company", ""));
        long year = Http.id(q.getOrDefault("year", ""));
        String kind = "R".equals(q.get("kind")) ? "R" : "B";
        long to = Http.id(q.getOrDefault("to", "13"));
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("company", Db.row(c, "select id, name, afm, currency2 from gl_company where id = ?", company));
        r.put("year", year);
        r.put("kind", kind);
        r.put("to", to);
        r.put("closed", Db.row(c, "select gl_core.year_closed(?, ?) closed from dual", company, year).get("closed"));
        r.put("rows", Db.rows(c, "select seq, side, style, lvl, code, descr, amount, prior_amount, amount2, prior2 "
                + "from table(gl_report.statement(?, ?, ?, ?)) order by seq", company, year, kind, to));
        return r;
    }

    private static Object entries(Connection c, Auth.User u, boolean get, String[] p, Map<String, String> q,
                                  Map<String, Object> in) throws SQLException {
        if (get && p.length == 2) {
            long company = Http.id(q.getOrDefault("company", ""));
            String source = q.getOrDefault("source", "").trim();
            if (!source.isEmpty()) {
                return Db.rows(c, ENTRY_COLS + " e where company_id = ? and (source = ? or source like ? || '#%') "
                        + "order by id", company, source, source);
            }
            String year = q.getOrDefault("year", "").trim();
            String period = q.getOrDefault("period", "").trim();
            String journal = q.getOrDefault("journal", "").trim();
            String status = q.getOrDefault("status", "").trim();
            String account = q.getOrDefault("account", "").trim();
            return Db.rows(c, ENTRY_COLS + " e where company_id = ? "
                    + "and (? is null or year = to_number(?)) and (? is null or period = to_number(?)) "
                    + "and (? is null or journal_code = ?) and (? is null or status = ?) "
                    + "and (? is null or exists (select 1 from gl_line l where l.entry_id = e.id "
                    + "and (l.account_code = ? or l.account_code like ? || '.%'))) "
                    + "order by entry_date desc, id desc fetch first 500 rows only",
                    company, blank(year), blank(year), blank(period), blank(period), blank(journal), blank(journal),
                    blank(status), blank(status), blank(account), blank(account), blank(account));
        }
        if (get && p.length == 3) {
            return entry(c, Http.id(p[2]));
        }
        if (!get && p.length == 2) {
            need(u);
            String source = Http.text(in, "source", false);
            Long company = Http.longValue(in, "company_id");
            if (source != null) {
                // once: the entry of the source standing, or its draft, as it is (another system asks again)
                Map<String, Object> was = Db.row(c, "select max(id) id from gl_entry e where company_id = ? "
                        + "and (source = ? or source like ? || '#%') and (status = 'D' or (status = 'P' and not exists "
                        + "(select 1 from gl_entry r where r.reverses_id = e.id))) and reverses_id is null",
                        company, source, source);
                if (was != null && was.get("id") != null) {
                    Map<String, Object> r = new LinkedHashMap<>(entry(c, ((Number) was.get("id")).longValue()));
                    r.put("existing", true);
                    return r;
                }
                source = (String) Db.row(c, "select gl_core.next_source(?, ?) s from dual", company, source).get("s");
            }
            long id = Db.fn(c, "gl_core.new_entry(?, ?, ?, ?, ?, ?, ?, ?)", company,
                    Http.text(in, "journal", true), Http.dateValue(in, "entry_date"), Http.text(in, "descr", true),
                    Http.longValue(in, "period"), u.username(), source, Http.decimal(in, "rate2", null));
            lines(c, id, in);
            if (Boolean.TRUE.equals(in.get("post"))) {
                Db.exec(c, "begin gl_core.post(?, ?); end;", id, u.username());
            }
            return entry(c, id);
        }
        if (!get && p.length == 3) {
            need(u);
            long id = Http.id(p[2]);
            Db.exec(c, "begin gl_core.set_entry(?, ?, ?, ?, ?); end;", id, Http.dateValue(in, "entry_date"),
                    Http.text(in, "descr", true), Http.longValue(in, "period"), Http.decimal(in, "rate2", null));
            lines(c, id, in);
            if (Boolean.TRUE.equals(in.get("post"))) {
                Db.exec(c, "begin gl_core.post(?, ?); end;", id, u.username());
            }
            return entry(c, id);
        }
        if (!get && p.length == 4 && "post".equals(p[3])) {
            need(u);
            Db.exec(c, "begin gl_core.post(?, ?); end;", Http.id(p[2]), u.username());
            return entry(c, Http.id(p[2]));
        }
        if (!get && p.length == 4 && "remove".equals(p[3])) {
            need(u);
            Db.exec(c, "begin gl_core.remove_entry(?); end;", Http.id(p[2]));
            return Map.of("ok", true);
        }
        if (!get && p.length == 4 && "reverse".equals(p[3])) {
            need(u);
            long id = Db.fn(c, "gl_core.reverse(?, ?, ?)", Http.id(p[2]), Http.dateValue(in, "entry_date"),
                    u.username());
            return entry(c, id);
        }
        throw new Http.Fail(404, "not_found", "Δεν υπάρχει: /api/" + String.join("/", p));
    }

    private static String blank(String s) {
        return s == null || s.isEmpty() ? null : s;
    }

    /** the lines of an entry, in their order: each through gl_core.add_line */
    @SuppressWarnings("unchecked")
    private static void lines(Connection c, long id, Map<String, Object> in) throws SQLException {
        Object v = in.get("lines");
        if (v == null) {
            return;
        }
        if (!(v instanceof List<?> l) || l.stream().anyMatch(x -> !(x instanceof Map))) {
            throw new Http.Fail(400, "bad_lines",
                    "lines: a list of {account, debit, credit, descr, currency, amount_cur, rate, vat_code, vat_amount, "
                    + "cost_center, cc_key}");
        }
        for (Map<String, Object> line : (List<Map<String, Object>>) l) {
            Db.exec(c, "begin gl_core.add_line(?, ?, ?, ?, ?, null, null, ?, ?, ?, ?, ?, ?, ?); end;", id,
                    Http.text(line, "account", true), Http.decimal(line, "debit", BigDecimal.ZERO),
                    Http.decimal(line, "credit", BigDecimal.ZERO), Http.text(line, "descr", false),
                    Http.text(line, "currency", false), Http.decimal(line, "amount_cur", null),
                    Http.decimal(line, "rate", null), Http.text(line, "vat_code", false),
                    Http.decimal(line, "vat_amount", null), Http.text(line, "cost_center", false),
                    Http.text(line, "cc_key", false));
        }
    }

    private static Map<String, Object> entry(Connection c, long id) throws SQLException {
        Map<String, Object> e = Db.row(c, ENTRY_COLS + " where id = ?", id);
        if (e == null) {
            throw new Http.Fail(404, "not_found", "Δεν υπάρχει άρθρο " + id);
        }
        Map<String, Object> r = new LinkedHashMap<>(e);
        r.put("lines_of", Db.rows(c, "select l.line_no, l.account_code, a.descr account_descr, l.debit, l.credit, "
                + "l.descr, l.debit2, l.credit2, l.currency, l.amount_cur, l.rate, l.vat_code, l.vat_role, "
                + "cc.code cost_center, a.kind account_kind from gl_line l "
                + "join gl_account a on a.code = l.account_code "
                + "left join gl_cost_center cc on cc.id = l.cost_center_id where l.entry_id = ? "
                + "order by l.line_no", id));
        return r;
    }

    private static List<Map<String, Object>> vatCodes(Connection c) throws SQLException {
        return Db.rows(c, "select v.code, v.descr, v.side, v.rate, v.account_code, a.descr account_descr, v.active, "
                + "(select count(*) from gl_line l where l.vat_code = v.code and l.vat_role = 'B') lines "
                + "from gl_vat v left join gl_account a on a.code = v.account_code "
                + "order by decode(v.side, 'S', 1, 2), v.rate desc, v.code");
    }

    /** the VAT of the periods of a year: by code, the lines without one, the settlements of the year */
    private static Map<String, Object> vat(Connection c, long company, int year, int from, int to, Object made)
            throws SQLException {
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("company", Db.row(c, "select id, name, afm, currency2 from gl_company where id = ?", company));
        r.put("year", year);
        r.put("from", from);
        r.put("to", to);
        r.put("made", made);
        r.put("rows", Db.rows(c, "select side, code, account_code, descr, rate, base, vat "
                + "from table(gl_core.vat_rows(?, ?, ?, ?))", company, year, from, to));
        r.put("settled_to", Db.row(c, "select gl_core.vat_settled(?, ?) v from dual", company, year).get("v"));
        r.put("settlements", Db.rows(c, "select e.id, e.journal_code, e.no, e.entry_date, e.period, e.descr, e.source, "
                + "(select x.id from gl_entry x where x.reverses_id = e.id) reversed_by from gl_entry e "
                + "where e.company_id = ? and e.year = ? and e.status = 'P' and e.source like 'VAT:%' "
                + "order by e.entry_date, e.id", company, year));
        return r;
    }

    /** the most movements of the bank still to go into the books that are shown */
    private static final int MAX_PENDING = 500;

    /**
     * the bank into the books of a company: its accounts of the bank (and those it may add: of its employer, of the
     * customers with its ΑΦΜ), the account against each kind of movement, the movements still to go in (up to a day),
     * its last entries of the bank
     */
    private static Map<String, Object> bank(Connection c, long company, LocalDate to, Object made) throws SQLException {
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("company", Db.row(c, "select id, name, afm, employer_id from gl_company where id = ?", company));
        r.put("to", to);
        r.put("made", made);
        r.put("accounts", Db.rows(c, "select b.account_id, a.iban, a.name, a.currency, a.balance, p.kind product_kind, "
                + "b.gl_code, g.descr gl_descr, b.from_date, b.active, "
                + "(select count(*) from bk_line l where l.account_id = b.account_id) lines "
                + "from gl_bank b join bk_account a on a.id = b.account_id join bk_product p on p.id = a.product_id "
                + "left join gl_account g on g.code = b.gl_code where b.company_id = ? order by a.iban", company));
        r.put("candidates", Db.rows(c, "select a.id account_id, a.iban, a.name, a.currency, a.balance, p.kind product_kind "
                + "from bk_account a join bk_product p on p.id = a.product_id "
                + "where p.kind in ('CUR', 'SAV') and a.status <> 'C' "
                + "and not exists (select 1 from gl_bank b where b.account_id = a.id) "
                + "and (a.id in (select e.account_id from py_employer e join gl_company g on g.employer_id = e.id "
                + "where g.id = ?) or a.id in (select h.account_id from bk_holder h join bk_customer k "
                + "on k.id = h.customer_id join gl_company g on g.afm = k.afm where g.id = ?)) order by a.iban",
                company, company));
        r.put("map", Db.rows(c, "select k.op, k.descr, g.gl_code all_code, o.gl_code own_code, "
                + "gl_core.bank_account(?, k.op) gl_code from (values ('DEP', 'Κατάθεση μετρητών'), "
                + "('WDR', 'Ανάληψη μετρητών'), ('TRI', 'Μεταφορά προς τον λογαριασμό'), "
                + "('TRO', 'Μεταφορά από τον λογαριασμό'), ('INC', 'Εισερχόμενο έμβασμα'), "
                + "('OUT', 'Εξερχόμενο έμβασμα'), ('PUR', 'Αγορά με κάρτα'), ('FEE', 'Προμήθεια τράπεζας'), "
                + "('INT', 'Πιστωτικοί τόκοι'), ('TAX', 'Φόρος τόκων'), ('IEX', 'Χρεωστικοί τόκοι')) k (op, descr) "
                + "left join gl_bank_map g on g.company_id is null and g.op = k.op "
                + "left join gl_bank_map o on o.company_id = ? and o.op = k.op", company, company));
        Map<String, Object> n = Db.row(c, "select count(*) lines, count(distinct entry_id) entries "
                + "from table(gl_core.bank_pending(?, ?))", company, to);
        r.put("pending_lines", n.get("lines"));
        r.put("pending_entries", n.get("entries"));
        r.put("pending", Db.rows(c, "select entry_id, line_id, book_date, kind, descr, account_id, iban, gl_code, op, "
                + "contra_code, internal, debit, credit, currency, amount_cur "
                + "from table(gl_core.bank_pending(?, ?)) fetch first " + MAX_PENDING + " rows only", company, to));
        r.put("entries", Db.rows(c, "select e.id, e.journal_code, e.no, e.entry_date, e.descr, e.status, e.source, "
                + "(select x.id from gl_entry x where x.reverses_id = e.id) reversed_by, "
                + "(select sum(l.debit) from gl_line l where l.entry_id = e.id) amount from gl_entry e "
                + "where e.company_id = ? and e.source like 'BK:%' order by e.entry_date desc, e.id desc "
                + "fetch first 50 rows only", company));
        return r;
    }

    /** the cost centers of a company (their lines), its keys of allocation (their centers as CODE=PCT;...) */
    private static Map<String, Object> costCenters(Connection c, long company) throws SQLException {
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("centers", Db.rows(c, "select c.id, c.code, c.descr, c.active, "
                + "(select count(*) from gl_line l where l.cost_center_id = c.id) lines "
                + "from gl_cost_center c where c.company_id = ? order by c.code", company));
        r.put("keys", Db.rows(c, "select k.id, k.code, k.descr, "
                + "listagg(c.code || '=' || rtrim(to_char(p.pct, 'FM990.9999'), '.'), ';') within group (order by p.pct desc, c.code) parts "
                + "from gl_cc_key k left join gl_cc_key_part p on p.key_id = k.id "
                + "left join gl_cost_center c on c.id = p.center_id where k.company_id = ? "
                + "group by k.id, k.code, k.descr order by k.code", company));
        return r;
    }

    /** a center of the query: its id, none (blank) all, "none" the lines without one */
    private static final String CC_OF = "(? is null or (? = 'none' and v.center_id is null) "
            + "or to_char(v.center_id) = ?)";

    /**
     * the results by cost center of the periods of a year: each center (and the lines without one), each account of
     * an expense or a revenue its debits, its credits, its amount (an expense debit - credit, a revenue the other way)
     */
    private static Map<String, Object> ccTrial(Connection c, Map<String, String> q) throws SQLException {
        long company = Http.id(q.getOrDefault("company", ""));
        int year = Http.number(q, "year", LocalDate.now().getYear(), 2000, 2100);
        int from = Http.number(q, "from", 1, 0, 13);
        int to = Http.number(q, "to", 12, 0, 13);
        String cc = blank(q.get("center"));
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("company", Db.row(c, "select id, name, afm from gl_company where id = ?", company));
        r.put("year", year);
        r.put("from", from);
        r.put("to", to);
        r.put("center", cc);
        r.put("rows", Db.rows(c, "select v.center_id, v.center_code, v.center_descr, v.kind, v.account_code, "
                + "v.account_descr, sum(v.debit) debit, sum(v.credit) credit, sum(v.amount) amount, count(*) lines "
                + "from gl_cc_v v where v.company_id = ? and v.year = ? and v.period between ? and ? and " + CC_OF
                + " group by v.center_id, v.center_code, v.center_descr, v.kind, v.account_code, v.account_descr "
                + "order by v.center_code nulls last, decode(v.kind, 'R', 1, 2), "
                + "nlssort(v.account_code, 'NLS_SORT=BINARY')", company, year, from, to, cc, cc, cc));
        return r;
    }

    /** the lines of a cost center (none: "none") on an account (none: all) in the periods of a year */
    private static Map<String, Object> ccLines(Connection c, Map<String, String> q) throws SQLException {
        long company = Http.id(q.getOrDefault("company", ""));
        int year = Http.number(q, "year", LocalDate.now().getYear(), 2000, 2100);
        int from = Http.number(q, "from", 1, 0, 13);
        int to = Http.number(q, "to", 12, 0, 13);
        String cc = blank(q.get("center"));
        String acc = blank(q.get("account"));
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("year", year);
        r.put("from", from);
        r.put("to", to);
        r.put("center", cc);
        r.put("account", acc);
        r.put("lines", Db.rows(c, "select v.entry_id, v.journal_code, v.no, v.entry_date, v.period, v.entry_descr, "
                + "v.line_no, v.account_code, v.account_descr, v.kind, v.debit, v.credit, v.amount, v.descr, "
                + "v.center_code from gl_cc_v v where v.company_id = ? and v.year = ? and v.period between ? and ? "
                + "and " + CC_OF + " and (? is null or v.account_code = ?) "
                + "order by v.entry_date, v.journal_code, v.no, v.line_no fetch first " + MAX_LINES + " rows only",
                company, year, from, to, cc, cc, cc, acc, acc));
        return r;
    }

    /** the runs of the payroll of the employer of a company, the numbers of their entries standing */
    private static List<Map<String, Object>> payrollRuns(Connection c, long company) throws SQLException {
        return Db.rows(c, "select v.run_id, v.year, v.month, v.type_code, v.type_descr, v.status, v.net, v.accrual_id, "
                + "a.journal_code || ' / ' || a.no accrual_no, v.payment_id, b.journal_code || ' / ' || b.no payment_no "
                + "from gl_py_run_v v left join gl_entry a on a.id = v.accrual_id left join gl_entry b on b.id = v.payment_id "
                + "where v.company_id = ? order by v.year desc, v.month desc, v.run_id desc", company);
    }

    /** each item of the payroll that goes into the books (and each kind): its accounts of all, of the company, its own */
    private static List<Map<String, Object>> payrollMap(Connection c, long company) throws SQLException {
        return Db.rows(c, "with w as ("
                + "select i.code item_code, cast(null as varchar2(1)) kind, i.descr, "
                + "case when i.code in (select net_item from py_type) then 'N' else i.kind end of_kind, 1 grp "
                + "from py_item i where i.kind in ('E', 'D', 'C') or i.code in (select net_item from py_type) "
                + "union all select null, k.kind, k.descr, k.kind, 0 from (values ('E', 'Κάθε άλλη αποδοχή'), "
                + "('D', 'Κάθε άλλη κράτηση'), ('C', 'Κάθε άλλη εισφορά εργοδότη'), ('N', 'Καθαρά που πληρώθηκαν')) "
                + "k (kind, descr)) "
                + "select w.item_code, w.kind, w.descr, w.of_kind, g.debit_code all_debit, g.credit_code all_credit, "
                + "o.debit_code own_debit, o.credit_code own_credit, "
                + "gl_core.py_account(?, w.item_code, w.of_kind, 'D') debit, "
                + "gl_core.py_account(?, w.item_code, w.of_kind, 'C') credit "
                + "from w left join gl_py_map g on g.company_id is null and nvl(g.item_code, -1) = nvl(w.item_code, -1) "
                + "and nvl(g.kind, '-') = nvl(w.kind, '-') "
                + "left join gl_py_map o on o.company_id = ? and nvl(o.item_code, -1) = nvl(w.item_code, -1) "
                + "and nvl(o.kind, '-') = nvl(w.kind, '-') "
                + "order by w.grp, decode(w.of_kind, 'E', 1, 'D', 2, 'C', 3, 4), w.item_code", company, company, company);
    }

    /** the most lines of a ledger or a journal book (more: the first ones, and truncated) */
    private static final int MAX_LINES = 5000;
    /** an account and those under it (the code given: none, all) */
    private static final String UNDER = "(? is null or l.account_code = ? or l.account_code like ? || '.%' "
            + "or (length(?) = 1 and substr(l.account_code, 1, 1) = ?))";

    private static BigDecimal dec(Object v) {
        return v == null ? BigDecimal.ZERO : (BigDecimal) v;
    }

    /** the ledger: each account, its balance before, its lines with the balance after each one */
    private static Map<String, Object> card(Connection c, Map<String, String> q) throws SQLException {
        long company = Http.id(q.getOrDefault("company", ""));
        int year = Http.number(q, "year", LocalDate.now().getYear(), 2000, 2100);
        int from = Http.number(q, "from", 0, 0, 13);
        int to = Http.number(q, "to", 13, 0, 13);
        String acc = blank(q.getOrDefault("account", "").trim());
        Object[] under = {acc, acc, acc, acc, acc};
        List<Map<String, Object>> before = Db.rows(c, "select l.account_code, sum(l.debit - l.credit) opening, "
                + "nvl(sum(l.debit2), 0) - nvl(sum(l.credit2), 0) opening2 "
                + "from gl_line l join gl_entry e on e.id = l.entry_id "
                + "where e.company_id = ? and e.year = ? and e.status = 'P' and e.period < ? and " + UNDER
                + " group by l.account_code", concat(new Object[] {company, year, from}, under));
        List<Map<String, Object>> lines = Db.rows(c, "select l.account_code, e.id entry_id, e.entry_date, "
                + "e.journal_code, e.no, e.period, e.descr, l.descr line_descr, l.debit, l.credit, l.debit2, l.credit2, "
                + "l.currency, l.amount_cur, l.rate "
                + "from gl_line l join gl_entry e on e.id = l.entry_id "
                + "where e.company_id = ? and e.year = ? and e.status = 'P' and e.period between ? and ? and " + UNDER
                + " order by nlssort(l.account_code, 'NLS_SORT=BINARY'), e.entry_date, e.period, e.journal_code, "
                + "e.no, l.line_no fetch first " + (MAX_LINES + 1) + " rows only",
                concat(new Object[] {company, year, from, to}, under));
        boolean truncated = lines.size() > MAX_LINES;
        if (truncated) {
            lines = lines.subList(0, MAX_LINES);
        }
        // (each account: those with a balance before, those with lines; in the order of the chart)
        Map<String, Map<String, Object>> cards = new java.util.TreeMap<>();
        for (Map<String, Object> b : before) {
            if (dec(b.get("opening")).signum() != 0 || dec(b.get("opening2")).signum() != 0) {
                Map<String, Object> k = cards.computeIfAbsent((String) b.get("account_code"), x -> newCard(x));
                k.put("opening", b.get("opening"));
                k.put("opening2", b.get("opening2"));
            }
        }
        for (Map<String, Object> l : lines) {
            Map<String, Object> k = cards.computeIfAbsent((String) l.get("account_code"), x -> newCard(x));
            @SuppressWarnings("unchecked")
            List<Map<String, Object>> ls = (List<Map<String, Object>>) k.get("lines");
            ls.add(l);
        }
        Map<String, String> names = new java.util.HashMap<>();
        for (Map<String, Object> a : Db.rows(c, "select code, descr from gl_account")) {
            names.put((String) a.get("code"), (String) a.get("descr"));
        }
        // (each sum in the base currency and in the second one: [0] [1])
        BigDecimal[] td = {BigDecimal.ZERO, BigDecimal.ZERO};
        BigDecimal[] tc = {BigDecimal.ZERO, BigDecimal.ZERO};
        BigDecimal[] to_ = {BigDecimal.ZERO, BigDecimal.ZERO};
        String[] sfx = {"", "2"};
        for (Map<String, Object> k : cards.values()) {
            k.put("descr", names.get((String) k.get("code")));
            @SuppressWarnings("unchecked")
            List<Map<String, Object>> ls = (List<Map<String, Object>>) k.get("lines");
            for (int i = 0; i < 2; i++) {
                String x = sfx[i];
                BigDecimal bal = dec(k.get("opening" + x));
                BigDecimal d = BigDecimal.ZERO;
                BigDecimal cr = BigDecimal.ZERO;
                for (Map<String, Object> l : ls) {
                    d = d.add(dec(l.get("debit" + x)));
                    cr = cr.add(dec(l.get("credit" + x)));
                    bal = bal.add(dec(l.get("debit" + x))).subtract(dec(l.get("credit" + x)));
                    l.put("balance" + x, bal);
                }
                k.put("debit" + x, d);
                k.put("credit" + x, cr);
                k.put("balance" + x, bal);
                td[i] = td[i].add(d);
                tc[i] = tc[i].add(cr);
                to_[i] = to_[i].add(dec(k.get("opening" + x)));
            }
        }
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("company", Db.row(c, "select id, name, afm, currency2 from gl_company where id = ?", company));
        r.put("year", year);
        r.put("from", from);
        r.put("to", to);
        r.put("account", acc);
        r.put("account_descr", acc == null ? null : names.get(acc));
        r.put("truncated", truncated);
        r.put("cards", new java.util.ArrayList<>(cards.values()));
        r.put("total", Map.of("opening", to_[0], "debit", td[0], "credit", tc[0],
                "balance", to_[0].add(td[0]).subtract(tc[0]), "opening2", to_[1], "debit2", td[1], "credit2", tc[1],
                "balance2", to_[1].add(td[1]).subtract(tc[1])));
        return r;
    }

    private static Map<String, Object> newCard(String code) {
        Map<String, Object> k = new LinkedHashMap<>();
        k.put("code", code);
        k.put("descr", null);
        k.put("opening", BigDecimal.ZERO);
        k.put("opening2", BigDecimal.ZERO);
        k.put("lines", new java.util.ArrayList<Map<String, Object>>());
        return k;
    }

    private static Object[] concat(Object[] a, Object[] b) {
        Object[] r = java.util.Arrays.copyOf(a, a.length + b.length);
        System.arraycopy(b, 0, r, a.length, b.length);
        return r;
    }

    /** the journal book: the entries posted, in their order, each with its lines */
    private static Map<String, Object> daybook(Connection c, Map<String, String> q) throws SQLException {
        long company = Http.id(q.getOrDefault("company", ""));
        int year = Http.number(q, "year", LocalDate.now().getYear(), 2000, 2100);
        int from = Http.number(q, "from", 0, 0, 13);
        int to = Http.number(q, "to", 13, 0, 13);
        String journal = blank(q.getOrDefault("journal", "").trim());
        List<Map<String, Object>> rows = Db.rows(c, "select e.id, e.entry_date, e.journal_code, e.no, e.period, "
                + "e.descr, e.reverses_id, l.line_no, l.account_code, a.descr account_descr, l.descr line_descr, "
                + "l.debit, l.credit, l.debit2, l.credit2, l.currency, l.amount_cur, l.rate, e.rate2 "
                + "from gl_entry e join gl_line l on l.entry_id = e.id "
                + "join gl_account a on a.code = l.account_code "
                + "where e.company_id = ? and e.year = ? and e.status = 'P' and e.period between ? and ? "
                + "and (? is null or e.journal_code = ?) "
                + "order by e.entry_date, e.period, e.journal_code, e.no, l.line_no "
                + "fetch first " + (MAX_LINES + 1) + " rows only", company, year, from, to, journal, journal);
        boolean truncated = rows.size() > MAX_LINES;
        if (truncated) {
            rows = rows.subList(0, MAX_LINES);
        }
        List<Map<String, Object>> entries = new java.util.ArrayList<>();
        Map<String, Object> e = null;
        BigDecimal td = BigDecimal.ZERO;
        BigDecimal tc = BigDecimal.ZERO;
        BigDecimal td2 = BigDecimal.ZERO;
        BigDecimal tc2 = BigDecimal.ZERO;
        for (Map<String, Object> x : rows) {
            if (e == null || !e.get("id").equals(x.get("id"))) {
                e = new LinkedHashMap<>();
                for (String k : List.of("id", "entry_date", "journal_code", "no", "period", "descr", "reverses_id", "rate2")) {
                    e.put(k, x.get(k));
                }
                e.put("lines", new java.util.ArrayList<Map<String, Object>>());
                entries.add(e);
            }
            Map<String, Object> l = new LinkedHashMap<>();
            for (String k : List.of("line_no", "account_code", "account_descr", "line_descr", "debit", "credit",
                    "debit2", "credit2", "currency", "amount_cur", "rate")) {
                l.put(k, x.get(k));
            }
            @SuppressWarnings("unchecked")
            List<Map<String, Object>> ls = (List<Map<String, Object>>) e.get("lines");
            ls.add(l);
            td = td.add(dec(x.get("debit")));
            tc = tc.add(dec(x.get("credit")));
            td2 = td2.add(dec(x.get("debit2")));
            tc2 = tc2.add(dec(x.get("credit2")));
        }
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("company", Db.row(c, "select id, name, afm, currency2 from gl_company where id = ?", company));
        r.put("year", year);
        r.put("from", from);
        r.put("to", to);
        r.put("journal", journal);
        r.put("truncated", truncated);
        r.put("entries", entries);
        r.put("total", Map.of("debit", td, "credit", tc, "debit2", td2, "credit2", tc2));
        return r;
    }

    /** the trial balance of a company in a year, its periods from to, each account up to a level */
    private static Map<String, Object> trial(Connection c, Map<String, String> q) throws SQLException {
        long company = Http.id(q.getOrDefault("company", ""));
        int year = Http.number(q, "year", LocalDate.now().getYear(), 2000, 2100);
        int from = Http.number(q, "from", 0, 0, 13);
        int to = Http.number(q, "to", 13, 0, 13);
        int level = Http.number(q, "level", 99, 1, 99);
        List<Map<String, Object>> rows = Db.rows(c, "with mv as ("
                + "select l.account_code, "
                + "sum(case when e.period < ? then l.debit - l.credit else 0 end) opening, "
                + "sum(case when e.period >= ? then l.debit else 0 end) debit, "
                + "sum(case when e.period >= ? then l.credit else 0 end) credit, "
                + "sum(case when e.period < ? then nvl(l.debit2, 0) - nvl(l.credit2, 0) else 0 end) opening2, "
                + "sum(case when e.period >= ? then nvl(l.debit2, 0) else 0 end) debit2, "
                + "sum(case when e.period >= ? then nvl(l.credit2, 0) else 0 end) credit2 "
                + "from gl_line l join gl_entry e on e.id = l.entry_id "
                + "where e.company_id = ? and e.year = ? and e.status = 'P' and e.period <= ? "
                + "group by l.account_code) "
                + "select a.code, a.descr, a.kind, gl_core.level_of(a.code) lvl, gl_core.postable(a.code) postable, "
                + "sum(mv.opening) opening, sum(mv.debit) debit, sum(mv.credit) credit, "
                + "sum(mv.opening + mv.debit - mv.credit) balance, sum(mv.opening2) opening2, sum(mv.debit2) debit2, "
                + "sum(mv.credit2) credit2, sum(mv.opening2 + mv.debit2 - mv.credit2) balance2 "
                + "from gl_account a join mv on mv.account_code = a.code or mv.account_code like a.code || '.%' "
                + "or (length(a.code) = 1 and substr(mv.account_code, 1, 1) = a.code) "
                + "where gl_core.level_of(a.code) <= ? "
                + "group by a.code, a.descr, a.kind "
                + "order by nlssort(a.code, 'NLS_SORT=BINARY')", from, from, from, from, from, from, company, year, to,
                level);
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("company", Db.row(c, "select id, name, afm, currency2 from gl_company where id = ?", company));
        r.put("year", year);
        r.put("from", from);
        r.put("to", to);
        r.put("level", level);
        r.put("rows", rows);
        // (the sums: of the groups, each line once)
        r.put("total", Db.row(c, "select nvl(sum(case when e.period < ? then l.debit - l.credit end), 0) opening, "
                + "nvl(sum(case when e.period >= ? then l.debit end), 0) debit, "
                + "nvl(sum(case when e.period >= ? then l.credit end), 0) credit, "
                + "nvl(sum(case when e.period < ? then nvl(l.debit2, 0) - nvl(l.credit2, 0) end), 0) opening2, "
                + "nvl(sum(case when e.period >= ? then l.debit2 end), 0) debit2, "
                + "nvl(sum(case when e.period >= ? then l.credit2 end), 0) credit2 "
                + "from gl_line l join gl_entry e on e.id = l.entry_id "
                + "where e.company_id = ? and e.year = ? and e.status = 'P' and e.period <= ?",
                from, from, from, from, from, from, company, year, to));
        return r;
    }
}
