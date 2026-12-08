package bk.api;

import java.math.BigDecimal;
import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeParseException;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * The payroll (db/PY_*.sql), under /api/payroll. Everything that writes goes through PY_CORE (its errors PY-3xx as
 * 400, with their words); the net paid through BK_CORE (an entry of the bank). M: the role MANAGER.
 *
 * <pre>
 *   GET  /api/payroll/models                      the models of payroll (their types, employers)
 *   POST /api/payroll/models {code, descr}        a new one (M)
 *   POST /api/payroll/models/{code}/copy {code, descr, type_offset}   a copy: its parameters, tables, scales, its
 *                                                 types (their codes + type_offset) and all their formulas (M)
 *   GET  /api/payroll/models/{code}/export        the model whole as JSON (to another database: import)
 *   POST /api/payroll/models/import {...the export..., as_code, as_descr, type_offset}   a model from its JSON: a
 *                                                 new one (its items added if missing, the parameters it reads its
 *                                                 own), all or nothing (M)
 *   GET  /api/payroll/models/{code}/params?year=  its own parameters (over those of all)
 *   POST /api/payroll/models/{code}/params {name, year, value, descr, source}   (M)
 *   GET  /api/payroll/models/{code}/lookups?name=&year=   its tables of values (T of the formulas)
 *   POST /api/payroll/models/{code}/lookups {name, year, key1, key2, value, descr}   a value (none: taken away) (M)
 *   GET  /api/payroll/models/{code}/scales?name=&year=   its scales (SCALE, BAND of the formulas)
 *   POST /api/payroll/models/{code}/scales {name, year, key, band_from, rate, descr}   a band (no rate: taken away)
 *                                                 (M)
 *   GET  /api/payroll/items                       the items (code, description, kind E D C I)
 *   POST /api/payroll/items {code, descr, kind}   a new one (M)
 *   GET  /api/payroll/types?model=                the types of payroll, each with its items and their formulas
 *   POST /api/payroll/types {code, descr, model, net_item}   a new one of a model (M)
 *   POST /api/payroll/types/{code}/items/{item} {formula, valid_from}   a formula from a day on (no day: its last
 *                                                 one; no formula: the item out from the day, or out of the type):
 *                                                 checked, the order again (M)
 *   POST /api/payroll/types/{code}/items/{item}/try {formula, valid_from, employee_id, year, month, inputs: {NAME:
 *                                                 value}}   a formula tried on an employee in a month: its payslip
 *                                                 with it -- nothing kept (M)
 *   GET  /api/payroll/params?year=                the parameters of a year (the last of each up to it), their source
 *   POST /api/payroll/params {name, year, value, descr, source}   a parameter of a year (M)
 *   GET  /api/payroll/employers                   POST /api/payroll/employers {name, afm, account, model} (M)
 *   GET  /api/payroll/employees?employer=         POST /api/payroll/employees {employer_id, name, afm, amka,
 *                                                 children, account, model} (M)   (account: its IBAN or number;
 *                                                 model: none, that of its employer)
 *   GET  /api/payroll/employees/{id}              one: its contracts, their values
 *   POST /api/payroll/contracts/{id}/vars {name, value}   a value of a contract: C('NAME') (none: taken away) (M)
 *   POST /api/payroll/employees/{id} {name, afm, amka, children}   its data (M)
 *   POST /api/payroll/employees/{id}/contracts {valid_from, salary, weekly_hours}   a contract from a day on: the
 *                                                 one before it ends the day before (M)
 *   GET  /api/payroll/employees/{id}/time?from=&to=   its hours in and out, the hours of each, of the night, of
 *                                                 Sundays, and their sums
 *   POST /api/payroll/employees/{id}/time {time_in, time_out, source}   in and out: a date and a time each (a night:
 *                                                 2026-11-28T23:00 to 2026-11-29T06:00, 7 hours)
 *   POST /api/payroll/time/{id}/remove
 *   GET  /api/payroll/runs?employer=&year=        the payrolls   POST /api/payroll/runs {employer_id, year, month,
 *                                                 type} a new one: the employees with a contract in the month (M)
 *   GET  /api/payroll/runs/{id}                   one: its employees, their inputs, their payslips
 *   POST /api/payroll/runs/{id}/inputs {employee_id, name, value}   what the month gives it (HOURS, AMOUNT, RATIO)
 *   POST /api/payroll/runs/{id}/calculate         (again, while not paid)
 *   POST /api/payroll/runs/{id}/pay               the net into the accounts (M)
 *   GET  /api/payroll/check                       the rows of PY_CHECK (none: all is right)
 *   GET  /api/payroll/calc?year=&amount=&from=gross|net&periods=14&children=0&age=&rate=&model=1
 *                                                 a salary of a month: its gross, ΕΦΚΑ, tax, net (from the gross
 *                                                 or from the net; rate: the % of the ΕΦΚΑ of another branch)
 * </pre>
 */
final class Payroll {
    private static final String TIME_COLS = "select id, time_in, time_out, source, round((time_out - time_in) * 24, 2) hours, "
            + "py_core.time_hours(employee_id, time_in, time_out, 'N') night_hours, "
            + "py_core.time_hours(employee_id, time_in, time_out, 'S') sunday_hours from py_time";

    private Payroll() {
    }

    static Object route(Connection c, Auth.User u, boolean get, String[] p, Map<String, String> q,
                        Map<String, Object> in) throws SQLException {
        String what = p.length > 1 ? p[1] : "";
        switch (what) {
            case "models" -> {
                return models(c, u, get, p, q, in);
            }
            case "items" -> {
                if (get && p.length == 2) {
                    return Db.rows(c, "select code, descr, kind from py_item order by code");
                }
                if (!get && p.length == 2) {
                    need(u);
                    Db.exec(c, "begin py_core.new_item(?, ?, ?); end;", Http.decimal(in, "code", null),
                            Http.text(in, "descr", true), Http.text(in, "kind", true));
                    return Db.rows(c, "select code, descr, kind from py_item order by code");
                }
            }
            case "types" -> {
                String m = q.getOrDefault("model", "").trim();
                Object model = m.isEmpty() ? null : Http.id(m);
                if (get && p.length == 2) {
                    return types(c, model);
                }
                if (!get && p.length == 2) {
                    need(u);
                    Db.exec(c, "begin py_core.new_type(?, ?, ?, ?); end;", Http.decimal(in, "code", null),
                            Http.text(in, "descr", true), Http.decimal(in, "model", null),
                            Http.decimal(in, "net_item", new BigDecimal(900)));
                    return types(c, Http.decimal(in, "model", null));
                }
                if (!get && p.length == 6 && "items".equals(p[3]) && "try".equals(p[5])) {
                    need(u);
                    return tryFormula(c, Http.id(p[2]), Http.id(p[4]), in);
                }
                if (!get && p.length == 5 && "items".equals(p[3])) {
                    need(u);
                    Db.exec(c, "begin py_core.set_formula(?, ?, ?, ?); end;", Http.id(p[2]), Http.id(p[4]),
                            Http.text(in, "formula", false), Http.dateValue(in, "valid_from"));
                    return types(c, model);
                }
            }
            case "calc" -> {
                if (get && p.length == 2) {
                    return calc(c, q);
                }
            }
            case "contracts" -> {
                if (!get && p.length == 4 && "vars".equals(p[3])) {
                    need(u);
                    Db.exec(c, "begin py_core.set_contract_var(?, ?, ?); end;", Http.id(p[2]),
                            Http.text(in, "name", true), Http.decimal(in, "value", null));
                    return Db.rows(c, "select name, value from py_contract_var where contract_id = ? order by name",
                            Http.id(p[2]));
                }
            }
            case "params" -> {
                if (get && p.length == 2) {
                    int year = Http.number(q, "year", LocalDate.now().getYear(), 2000, 9999);
                    return Db.rows(c, "select name, max(year) keep (dense_rank last order by year) year, "
                            + "max(value) keep (dense_rank last order by year) value, "
                            + "max(descr) keep (dense_rank last order by year) descr, "
                            + "max(source) keep (dense_rank last order by year) source "
                            + "from py_param where year <= ? group by name order by name", year);
                }
                if (!get && p.length == 2) {
                    need(u);
                    Db.exec(c, "merge into py_param t using (select upper(?) name, ? year from dual) s "
                            + "on (t.name = s.name and t.year = s.year) "
                            + "when matched then update set t.value = ?, t.descr = nvl(?, t.descr), t.source = nvl(?, t.source) "
                            + "when not matched then insert (name, year, value, descr, source) values (s.name, s.year, ?, ?, ?)",
                            Http.text(in, "name", true), Http.decimal(in, "year", null),
                            Http.decimal(in, "value", null), Http.text(in, "descr", false), Http.text(in, "source", false),
                            Http.decimal(in, "value", null), Http.text(in, "descr", false), Http.text(in, "source", false));
                    return Map.of("ok", true);
                }
            }
            case "employers" -> {
                if (get && p.length == 2) {
                    return Db.rows(c, "select r.id, r.name, r.afm, r.account_id, a.iban, a.balance, r.model_code, "
                            + "(select count(*) from py_employee e where e.employer_id = r.id) employees "
                            + "from py_employer r join bk_account a on a.id = r.account_id order by r.id");
                }
                if (!get && p.length == 2) {
                    need(u);
                    long acc = account(c, Http.text(in, "account", true));
                    long id = Db.fn(c, "py_core.new_employer(?, ?, ?, ?)", Http.text(in, "name", true),
                            Http.text(in, "afm", false), acc, Http.decimal(in, "model", BigDecimal.ONE));
                    return Db.row(c, "select id, name, afm, account_id, model_code from py_employer where id = ?", id);
                }
            }
            case "employees" -> {
                return employees(c, u, get, p, q, in);
            }
            case "time" -> {
                if (!get && p.length == 4 && "remove".equals(p[3])) {
                    Db.exec(c, "begin py_core.remove_time(?); end;", Http.id(p[2]));
                    return Map.of("ok", true);
                }
            }
            case "runs" -> {
                return runs(c, u, get, p, q, in);
            }
            case "check" -> {
                if (get && p.length == 2) {
                    return Db.rows(c, "select what, ref, detail from py_check order by what, ref");
                }
            }
            default -> {
                // below
            }
        }
        throw new Http.Fail(404, "not_found", "Δεν υπάρχει: /api/" + String.join("/", p));
    }

    private static void need(Auth.User u) {
        if (!u.is("MANAGER")) {
            throw new Http.Fail(403, "forbidden", "Χρειάζεται ρόλος MANAGER");
        }
    }

    /** an account by its IBAN or its number */
    private static long account(Connection c, String s) throws SQLException {
        String v = s.replace(" ", "").toUpperCase();
        Map<String, Object> r = v.startsWith("GR")
                ? Db.row(c, "select id from bk_account where iban = ?", v)
                : Db.row(c, "select id from bk_account where id = ?", Http.id(v));
        if (r == null) {
            throw new Http.Fail(404, "not_found", "Δεν υπάρχει λογαριασμός " + s);
        }
        return ((BigDecimal) r.get("id")).longValue();
    }

    /** a date and a time: 2026-11-28T23:00 (or with a space, or seconds) */
    static Timestamp dateTime(Map<String, Object> body, String name) {
        String s = Http.text(body, name, true).trim().replace(' ', 'T');
        try {
            return Timestamp.valueOf(LocalDateTime.parse(s));
        } catch (DateTimeParseException e) {
            throw new Http.Fail(400, "bad_datetime", name + ": ημερομηνία και ώρα, π.χ. 2026-11-28T23:00");
        }
    }

    private static Object models(Connection c, Auth.User u, boolean get, String[] p, Map<String, String> q,
                                 Map<String, Object> in) throws SQLException {
        String cols = "select m.code, m.descr, (select count(*) from py_type t where t.model_code = m.code) types, "
                + "(select count(*) from py_employer r where r.model_code = m.code) employers from py_model m";
        if (get && p.length == 2) {
            return Db.rows(c, cols + " order by m.code");
        }
        if (!get && p.length == 2) {
            need(u);
            Db.exec(c, "begin py_core.new_model(?, ?); end;", Http.decimal(in, "code", null),
                    Http.text(in, "descr", true));
            return Db.rows(c, cols + " order by m.code");
        }
        if (!get && p.length == 3 && "import".equals(p[2])) {
            need(u);
            return importModel(c, in);
        }
        if (p.length != 4) {
            throw new Http.Fail(404, "not_found", "Δεν υπάρχει αυτή η κλήση");
        }
        long m = Http.id(p[2]);
        if (get && "export".equals(p[3])) {
            return exportModel(c, m);
        }
        if (!get && "copy".equals(p[3])) {
            need(u);
            Db.exec(c, "begin py_core.copy_model(?, ?, ?, ?); end;", m, Http.decimal(in, "code", null),
                    Http.text(in, "descr", true), Http.decimal(in, "type_offset", null));
            return Db.rows(c, cols + " order by m.code");
        }
        if ("params".equals(p[3])) {
            if (!get) {
                need(u);
                Db.exec(c, "begin py_core.set_model_param(?, ?, ?, ?, ?, ?); end;", m, Http.text(in, "name", true),
                        Http.decimal(in, "year", null), Http.decimal(in, "value", null), Http.text(in, "descr", false),
                        Http.text(in, "source", false));
            }
            int year = Http.number(q, "year", 9999, 2000, 9999);
            return Db.rows(c, "select name, max(year) keep (dense_rank last order by year) year, "
                    + "max(value) keep (dense_rank last order by year) value, "
                    + "max(descr) keep (dense_rank last order by year) descr, "
                    + "max(source) keep (dense_rank last order by year) source "
                    + "from py_model_param where model_code = ? and year <= ? group by name order by name", m, year);
        }
        if ("lookups".equals(p[3])) {
            if (!get) {
                need(u);
                Db.exec(c, "begin py_core.set_lookup(?, ?, ?, ?, ?, ?, ?); end;", m, Http.text(in, "name", true),
                        Http.decimal(in, "year", null), Http.decimal(in, "key1", null),
                        Http.decimal(in, "key2", BigDecimal.ZERO), Http.decimal(in, "value", null),
                        Http.text(in, "descr", false));
            }
            String n = q.getOrDefault("name", "").trim();
            String y = q.getOrDefault("year", "").trim();
            Object vn = n.isEmpty() ? null : n.toUpperCase();
            Object vy = y.isEmpty() ? null : Http.id(y);
            return Db.rows(c, "select name, year, key1, key2, value, descr from py_lookup where model_code = ? "
                    + "and (? is null or name = ?) and (? is null or year = ?) order by name, year, key1, key2",
                    m, vn, vn, vy, vy);
        }
        if ("scales".equals(p[3])) {
            if (!get) {
                need(u);
                Db.exec(c, "begin py_core.set_scale(?, ?, ?, ?, ?, ?, ?); end;", m, Http.text(in, "name", true),
                        Http.decimal(in, "year", null), Http.decimal(in, "key", BigDecimal.ZERO),
                        Http.decimal(in, "band_from", null), Http.decimal(in, "rate", null),
                        Http.text(in, "descr", false));
            }
            String n = q.getOrDefault("name", "").trim();
            String y = q.getOrDefault("year", "").trim();
            Object vn = n.isEmpty() ? null : n.toUpperCase();
            Object vy = y.isEmpty() ? null : Http.id(y);
            return Db.rows(c, "select name, year, key1 key, band_from, rate, descr from py_scale where model_code = ? "
                    + "and (? is null or name = ?) and (? is null or year = ?) order by name, year, key1, band_from",
                    m, vn, vn, vy, vy);
        }
        throw new Http.Fail(404, "not_found", "Δεν υπάρχει αυτή η κλήση");
    }

    /** the format of an export (its version: import refuses another) */
    static final String FORMAT = "bank-payroll-model/1";

    /**
     * A model whole: its items (those its formulas read or pay), the parameters it reads (its own, and those of all
     * its formulas read: P('X')), its tables, scales, types and all their formulas (each day of them).
     */
    static Map<String, Object> exportModel(Connection c, long m) throws SQLException {
        Map<String, Object> model = Db.row(c, "select code, descr from py_model where code = ?", m);
        if (model == null) {
            throw new Http.Fail(404, "not_found", "Δεν υπάρχει μοντέλο " + m);
        }
        Map<String, Object> r = new LinkedHashMap<>();
        r.put("format", FORMAT);
        r.put("model", model);
        r.put("items", Db.rows(c, "select code, descr, kind from py_item i where exists (select 1 from py_type_item ti "
                + "join py_type t on t.code = ti.type_code where t.model_code = ? and ti.item_code = i.code) "
                + "or exists (select 1 from py_type t where t.model_code = ? and t.net_item = i.code) order by code",
                m, m));
        // (its own, then those of all it reads that it has not)
        r.put("params", Db.rows(c, "select name, year, value, descr, source from py_model_param where model_code = ? "
                + "union all select p.name, p.year, p.value, p.descr, p.source from py_param p "
                + "where not exists (select 1 from py_model_param x where x.model_code = ? and x.name = p.name) "
                + "and exists (select 1 from py_type_item ti join py_type t on t.code = ti.type_code "
                + "where t.model_code = ? and instr(upper(ti.formula), 'P(''' || p.name || ''')') > 0) "
                + "order by 1, 2", m, m, m));
        r.put("lookups", Db.rows(c, "select name, year, key1, key2, value, descr from py_lookup where model_code = ? "
                + "order by name, year, key1, key2", m));
        r.put("scales", Db.rows(c, "select name, year, key1 key, band_from, rate, descr from py_scale "
                + "where model_code = ? order by name, year, key1, band_from", m));
        List<Map<String, Object>> types = Db.rows(c, "select code, descr, net_item from py_type where model_code = ? "
                + "order by code", m);
        for (Map<String, Object> t : types) {
            t.put("formulas", Db.rows(c, "select item_code item, valid_from, formula from py_type_item "
                    + "where type_code = ? order by valid_from, item_code", t.get("code")));
        }
        r.put("types", types);
        return r;
    }

    @SuppressWarnings("unchecked")
    private static List<Map<String, Object>> list(Map<String, Object> in, String name) {
        Object v = in.get(name);
        if (v == null) {
            return List.of();
        }
        if (!(v instanceof List<?> l) || l.stream().anyMatch(x -> !(x instanceof Map))) {
            throw new Http.Fail(400, "bad_json", name + ": a list of objects");
        }
        return (List<Map<String, Object>>) l;
    }

    /** a model from its export: a new one (as_code, as_descr; its types + type_offset), all or nothing */
    @SuppressWarnings("unchecked")
    static Map<String, Object> importModel(Connection c, Map<String, Object> in) throws SQLException {
        if (!FORMAT.equals(in.get("format"))) {
            throw new Http.Fail(400, "bad_format", "format: " + FORMAT + " (μια εξαγωγή μοντέλου)");
        }
        Map<String, Object> model = in.get("model") instanceof Map<?, ?> mm ? (Map<String, Object>) mm : Map.of();
        BigDecimal code = Http.decimal(in, "as_code", Http.decimal(model, "code", null));
        String descr = Http.text(in, "as_descr", false);
        BigDecimal offset = Http.decimal(in, "type_offset", BigDecimal.ZERO);
        Db.exec(c, "begin py_core.new_model(?, ?); end;", code,
                descr != null ? descr : Http.text(model, "descr", true));
        for (Map<String, Object> i : list(in, "items")) {
            Map<String, Object> old = Db.row(c, "select kind from py_item where code = ?", Http.decimal(i, "code", null));
            if (old == null) {
                Db.exec(c, "begin py_core.new_item(?, ?, ?); end;", Http.decimal(i, "code", null),
                        Http.text(i, "descr", true), Http.text(i, "kind", true));
            } else if (!String.valueOf(old.get("kind")).equals(Http.text(i, "kind", true))) {
                throw new Http.Fail(409, "item_kind", "Το στοιχείο " + i.get("code") + " υπάρχει εδώ με άλλο είδος ("
                        + old.get("kind") + ")");
            }
        }
        for (Map<String, Object> x : list(in, "params")) {
            Db.exec(c, "begin py_core.set_model_param(?, ?, ?, ?, ?, ?); end;", code, Http.text(x, "name", true),
                    Http.decimal(x, "year", null), Http.decimal(x, "value", null), Http.text(x, "descr", false),
                    Http.text(x, "source", false));
        }
        for (Map<String, Object> x : list(in, "lookups")) {
            Db.exec(c, "begin py_core.set_lookup(?, ?, ?, ?, ?, ?, ?); end;", code, Http.text(x, "name", true),
                    Http.decimal(x, "year", null), Http.decimal(x, "key1", null),
                    Http.decimal(x, "key2", BigDecimal.ZERO), Http.decimal(x, "value", null),
                    Http.text(x, "descr", false));
        }
        for (Map<String, Object> x : list(in, "scales")) {
            Db.exec(c, "begin py_core.set_scale(?, ?, ?, ?, ?, ?, ?); end;", code, Http.text(x, "name", true),
                    Http.decimal(x, "year", null), Http.decimal(x, "key", BigDecimal.ZERO),
                    Http.decimal(x, "band_from", null), Http.decimal(x, "rate", null), Http.text(x, "descr", false));
        }
        List<BigDecimal> made = new java.util.ArrayList<>();
        for (Map<String, Object> t : list(in, "types")) {
            BigDecimal tc = Http.decimal(t, "code", null).add(offset);
            Db.exec(c, "begin py_core.new_type(?, ?, ?, ?); end;", tc, Http.text(t, "descr", true), code,
                    Http.decimal(t, "net_item", new BigDecimal(900)));
            for (Map<String, Object> f : list(t, "formulas")) {
                Db.exec(c, "begin py_core.add_formula(?, ?, ?, ?); end;", tc, Http.decimal(f, "item", null),
                        Http.text(f, "formula", false), Http.dateValue(f, "valid_from"));
            }
            made.add(tc);
        }
        // (each type checked after all of its formulas are in)
        for (BigDecimal tc : made) {
            Db.exec(c, "begin py_core.check_type(?); end;", tc);
        }
        return exportModel(c, code.longValueExact());
    }

    /**
     * A formula tried: put, a run of the month of the type for the employee alone (its inputs), calculated, its
     * payslip read -- and all of it rolled back (a savepoint): nothing kept, whatever happens.
     */
    @SuppressWarnings("unchecked")
    static Map<String, Object> tryFormula(Connection c, long type, long item, Map<String, Object> in)
            throws SQLException {
        Long emp = Http.longValue(in, "employee_id");
        if (emp == null) {
            throw new Http.Fail(400, "missing", "employee_id");
        }
        LocalDate now = LocalDate.now();
        int year = Http.decimal(in, "year", BigDecimal.valueOf(now.getYear())).intValue();
        int month = Http.decimal(in, "month", BigDecimal.valueOf(now.getMonthValue())).intValue();
        Map<String, Object> e = Db.row(c, "select employer_id from py_employee where id = ?", emp);
        if (e == null) {
            throw new Http.Fail(404, "not_found", "Δεν υπάρχει εργαζόμενος " + emp);
        }
        java.sql.Savepoint sp = c.setSavepoint();
        try {
            String formula = Http.text(in, "formula", false);
            if (formula != null) {
                Db.exec(c, "begin py_core.set_formula(?, ?, ?, ?); end;", type, item, formula,
                        Http.dateValue(in, "valid_from"));
            }
            long run = Db.fn(c, "py_core.new_run(?, ?, ?, ?)", e.get("employer_id"), year, month, type);
            Db.exec(c, "begin delete from py_run_emp where run_id = ? and employee_id <> ?; end;", run, emp);
            if (Db.row(c, "select 1 from py_run_emp where run_id = ?", run) == null) {
                throw new Http.Fail(400, "not_in_run", "Ο εργαζόμενος " + emp + " δεν έχει σύμβαση τον μήνα "
                        + month + "/" + year + " στο μοντέλο του τύπου " + type);
            }
            if (in.get("inputs") instanceof Map<?, ?> inputs) {
                for (Map.Entry<String, Object> i : ((Map<String, Object>) inputs).entrySet()) {
                    Db.exec(c, "begin py_core.set_input(?, ?, ?, ?); end;", run, emp, i.getKey(),
                            new BigDecimal(String.valueOf(i.getValue())));
                }
            }
            Db.exec(c, "begin py_core.calculate(?); end;", run);
            Map<String, Object> r = new LinkedHashMap<>();
            r.put("type", type);
            r.put("item", item);
            r.put("formula", formula);
            r.put("year", year);
            r.put("month", month);
            r.put("employee_id", emp);
            r.put("payslip", Db.rows(c, "select item_code, item_descr, kind, amount, formula from py_payslip_v "
                    + "where run_id = ? order by seq, item_code", run));
            return r;
        } finally {
            c.rollback(sp);
        }
    }

    private static List<Map<String, Object>> types(Connection c, Object model) throws SQLException {
        List<Map<String, Object>> types = Db.rows(c, "select code, descr, net_item, model_code from py_type "
                + "where (? is null or model_code = ?) order by code", model, model);
        for (Map<String, Object> t : types) {
            t.put("items", Db.rows(c, "select ti.item_code code, i.descr, i.kind, ti.valid_from, ti.formula, ti.seq "
                    + "from py_type_item ti join py_item i on i.code = ti.item_code where ti.type_code = ? "
                    + "order by ti.valid_from, ti.seq, ti.item_code", t.get("code")));
        }
        return types;
    }

    private static Object employees(Connection c, Auth.User u, boolean get, String[] p, Map<String, String> q,
                                    Map<String, Object> in) throws SQLException {
        String cols = "select e.id, e.employer_id, e.name, e.afm, e.amka, e.children, e.account_id, a.iban, "
                + "e.model_code, "
                + "(select max(c.salary) keep (dense_rank last order by c.valid_from) from py_contract c "
                + "where c.employee_id = e.id) salary from py_employee e join bk_account a on a.id = e.account_id";
        if (get && p.length == 2) {
            String er = q.getOrDefault("employer", "").trim();
            return Db.rows(c, cols + " where (? is null or e.employer_id = ?) order by e.id",
                    er.isEmpty() ? null : Http.id(er), er.isEmpty() ? null : Http.id(er));
        }
        if (!get && p.length == 2) {
            need(u);
            long acc = account(c, Http.text(in, "account", true));
            long id = Db.fn(c, "py_core.new_employee(?, ?, ?, ?, ?, ?, ?)", Http.decimal(in, "employer_id", null),
                    Http.text(in, "name", true), Http.text(in, "afm", false), Http.text(in, "amka", false),
                    Http.decimal(in, "children", BigDecimal.ZERO), acc, Http.decimal(in, "model", null));
            return employee(c, cols, id);
        }
        if (p.length < 3) {
            throw new Http.Fail(404, "not_found", "Δεν υπάρχει αυτή η κλήση");
        }
        long id = Http.id(p[2]);
        if (get && p.length == 3) {
            return employee(c, cols, id);
        }
        if (!get && p.length == 3) {
            need(u);
            Db.exec(c, "begin py_core.update_employee(?, ?, ?, ?, ?); end;", id, Http.text(in, "name", true),
                    Http.text(in, "afm", false), Http.text(in, "amka", false),
                    Http.decimal(in, "children", BigDecimal.ZERO));
            return employee(c, cols, id);
        }
        if (!get && p.length == 4 && "contracts".equals(p[3])) {
            need(u);
            LocalDate from = Http.dateValue(in, "valid_from");
            Db.exec(c, "begin py_core.set_contract(?, ?, ?, ?); end;", id, from == null ? null : from,
                    Http.decimal(in, "salary", null), Http.decimal(in, "weekly_hours", new BigDecimal(40)));
            return employee(c, cols, id);
        }
        if (p.length == 4 && "time".equals(p[3])) {
            if (!get) {
                String source = Http.text(in, "source", false);
                boolean was = source != null && Db.row(c, "select count(*) n from py_time where source = ?", source.trim())
                        .get("n") instanceof Number n && n.intValue() > 0;
                long t = Db.fn(c, "py_core.add_time(?, ?, ?, ?)", id, dateTime(in, "time_in"), dateTime(in, "time_out"),
                        source);
                Map<String, Object> r = new LinkedHashMap<>(Db.row(c, TIME_COLS + " where id = ?", t));
                if (was) {
                    r.put("existing", true);                     // (another system asks again: the one it is)
                }
                return r;
            }
            LocalDate to = Http.date(q, "to", LocalDate.now().plusDays(1));
            LocalDate from = Http.date(q, "from", to.minusMonths(1));
            Map<String, Object> r = new LinkedHashMap<>();
            r.put("rows", Db.rows(c, TIME_COLS + " where employee_id = ? and time_in < ? and time_out > ? "
                    + "order by time_in", id, to, from));
            r.put("sums", Db.row(c, "select py_core.time_hours(?, ?, ?, 'W') hours, py_core.time_hours(?, ?, ?, 'N') "
                    + "night_hours, py_core.time_hours(?, ?, ?, 'S') sunday_hours from dual",
                    id, from, to, id, from, to, id, from, to));
            return r;
        }
        throw new Http.Fail(404, "not_found", "Δεν υπάρχει αυτή η κλήση");
    }

    private static Map<String, Object> employee(Connection c, String cols, long id) throws SQLException {
        Map<String, Object> r = Db.row(c, cols + " where e.id = ?", id);
        if (r == null) {
            throw new Http.Fail(404, "not_found", "Δεν υπάρχει εργαζόμενος " + id);
        }
        List<Map<String, Object>> cs = Db.rows(c, "select id, valid_from, valid_to, salary, weekly_hours "
                + "from py_contract where employee_id = ? order by valid_from", id);
        for (Map<String, Object> k : cs) {
            k.put("vars", Db.rows(c, "select name, value from py_contract_var where contract_id = ? order by name",
                    k.get("id")));
        }
        r.put("contracts", cs);
        return r;
    }

    private static Object runs(Connection c, Auth.User u, boolean get, String[] p, Map<String, String> q,
                               Map<String, Object> in) throws SQLException {
        String cols = "select r.id, r.employer_id, er.name employer, er.afm employer_afm, r.year, r.month, r.type_code, t.descr type, t.net_item, "
                + "r.status, r.created_at, (select count(*) from py_run_emp x where x.run_id = r.id) employees, "
                + "(select sum(res.amount) from py_result res where res.run_id = r.id and res.item_code = t.net_item) net "
                + "from py_run r join py_type t on t.code = r.type_code join py_employer er on er.id = r.employer_id";
        if (get && p.length == 2) {
            String er = q.getOrDefault("employer", "").trim();
            String y = q.getOrDefault("year", "").trim();
            Object ve = er.isEmpty() ? null : Http.id(er);
            Object vy = y.isEmpty() ? null : Http.id(y);
            return Db.rows(c, cols + " where (? is null or r.employer_id = ?) and (? is null or r.year = ?) "
                    + "order by r.year desc, r.month desc, r.id desc fetch first 500 rows only", ve, ve, vy, vy);
        }
        if (!get && p.length == 2) {
            need(u);
            long id = Db.fn(c, "py_core.new_run(?, ?, ?, ?)", Http.decimal(in, "employer_id", null),
                    Http.decimal(in, "year", null), Http.decimal(in, "month", null), Http.decimal(in, "type", null));
            return run(c, cols, id);
        }
        if (p.length < 3) {
            throw new Http.Fail(404, "not_found", "Δεν υπάρχει αυτή η κλήση");
        }
        long id = Http.id(p[2]);
        if (get && p.length == 3) {
            return run(c, cols, id);
        }
        if (!get && p.length == 4) {
            switch (p[3]) {
                case "inputs" -> Db.exec(c, "begin py_core.set_input(?, ?, ?, ?); end;", id,
                        Http.decimal(in, "employee_id", null), Http.text(in, "name", true),
                        Http.decimal(in, "value", null));
                case "calculate" -> Db.exec(c, "begin py_core.calculate(?); end;", id);
                case "pay" -> {
                    need(u);
                    Db.exec(c, "begin py_core.pay(?); end;", id);
                }
                default -> throw new Http.Fail(404, "not_found", "Δεν υπάρχει αυτή η κλήση");
            }
            return run(c, cols, id);
        }
        throw new Http.Fail(404, "not_found", "Δεν υπάρχει αυτή η κλήση");
    }

    // the calculator: a gross (or the gross of a net), its ΕΦΚΑ of the employee and its tax by the scale of the year
    private static Map<String, Object> calc(Connection c, Map<String, String> q) throws SQLException {
        int year = Http.number(q, "year", LocalDate.now().getYear(), 2000, 9999);
        int periods = Http.number(q, "periods", 14, 12, 14);
        int children = Http.number(q, "children", 0, 0, 20);
        int model = Http.number(q, "model", 1, 1, 9999);
        String a = q.getOrDefault("age", "").trim();
        Integer age = a.isEmpty() ? null : Http.number(q, "age", 40, 15, 99);
        BigDecimal amount;
        try {
            amount = new BigDecimal(q.getOrDefault("amount", "").trim().replace(',', '.'));
        } catch (NumberFormatException e) {
            throw new Http.Fail(400, "bad_request", "Το ποσό: ένας αριθμός");
        }
        if (amount.signum() <= 0 || amount.compareTo(new BigDecimal(1000000)) > 0) {
            throw new Http.Fail(400, "bad_request", "Το ποσό: από 0 έως 1.000.000");
        }
        boolean fromNet = "net".equals(q.getOrDefault("from", "gross"));
        String rs = q.getOrDefault("rate", "").trim().replace(',', '.');
        BigDecimal rate = null;
        if (!rs.isEmpty()) {
            try {
                rate = new BigDecimal(rs);
            } catch (NumberFormatException e) {
                throw new Http.Fail(400, "bad_request", "Το ποσοστό: ένας αριθμός");
            }
            if (rate.signum() < 0 || rate.compareTo(new BigDecimal(100)) > 0) {
                throw new Http.Fail(400, "bad_request", "Το ποσοστό: από 0 έως 100");
            }
        }
        Map<String, Object> r = Db.row(c, "select g gross, efka, tax, 0 solidarity, g - efka - tax net from ("
                + "select g, py_core.calc_efka(?, g, ?, ?) efka, py_core.calc_tax(?, g, ?, ?, ?, ?, ?) tax from ("
                + "select case when ? = 1 then py_core.calc_gross(?, ?, ?, ?, ?, ?, ?) else ? end g from dual))",
                year, model, rate, year, periods, children, age, model, rate,
                fromNet ? 1 : 0, year, amount, periods, children, age, model, rate, amount);
        r.put("year", year);
        r.put("periods", periods);
        r.put("children", children);
        r.put("age", age);
        r.put("rate", rate);
        return r;
    }

    private static Map<String, Object> run(Connection c, String cols, long id) throws SQLException {
        Map<String, Object> r = Db.row(c, cols + " where r.id = ?", id);
        if (r == null) {
            throw new Http.Fail(404, "not_found", "Δεν υπάρχει μισθοδοσία " + id);
        }
        List<Map<String, Object>> emps = Db.rows(c, "select re.employee_id, e.name, e.afm, e.amka, re.contract_id, "
                + "k.salary, k.weekly_hours, re.entry_id "
                + "from py_run_emp re join py_employee e on e.id = re.employee_id "
                + "left join py_contract k on k.id = re.contract_id where re.run_id = ? "
                + "order by re.employee_id", id);
        for (Map<String, Object> e : emps) {
            e.put("inputs", Db.rows(c, "select name, value from py_run_input where run_id = ? and employee_id = ? "
                    + "order by name", id, e.get("employee_id")));
            e.put("payslip", Db.rows(c, "select item_code, item_descr, kind, amount, formula from py_payslip_v "
                    + "where run_id = ? and employee_id = ? order by seq, item_code", id, e.get("employee_id")));
        }
        r.put("employees", emps);
        return r;
    }
}
