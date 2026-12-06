package bk.api;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.Map;

/**
 * The pages of the bank (resources/web): index.html, app.js, app.css, at http://host:8091/web/ (they speak to
 * /api/ with the token of their login); the ATM: atm.html, atm.js, atm.css at /atm/ (to /api/atm/, a card and
 * its PIN); the payroll: payroll.html, payroll.js at /payroll/ (to /api/payroll/, the login of the bank; its style
 * that of the bank, /web/app.css); the general ledger: ledger.html, ledger.js at /ledger/ (to /api/ledger/, the
 * same). Only these files, only GET; a Content-Security-Policy of this server only.
 */
final class Web {
    private static final Map<String, String> FILES = Map.of(
            "index.html", "text/html; charset=utf-8",
            "app.js", "text/javascript; charset=utf-8",
            "app.css", "text/css; charset=utf-8",
            "atm.html", "text/html; charset=utf-8",
            "atm.js", "text/javascript; charset=utf-8",
            "atm.css", "text/css; charset=utf-8",
            "payroll.html", "text/html; charset=utf-8",
            "payroll.js", "text/javascript; charset=utf-8",
            "ledger.html", "text/html; charset=utf-8",
            "ledger.js", "text/javascript; charset=utf-8");
    private static final String CSP = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; "
            + "connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'";

    private Web() {
    }

    static void register(HttpServer server) {
        server.createContext("/", Web::handle);
    }

    private static void handle(HttpExchange ex) throws IOException {
        try {
            String path = ex.getRequestURI().getPath();
            if (!"GET".equals(ex.getRequestMethod()) && !"HEAD".equals(ex.getRequestMethod())) {
                ex.getResponseHeaders().set("Allow", "GET");
                ex.sendResponseHeaders(405, -1);
                return;
            }
            if ("/".equals(path) || "/web".equals(path)) {
                ex.getResponseHeaders().set("Location", "/web/");
                ex.sendResponseHeaders(302, -1);
                return;
            }
            if ("/atm".equals(path) || "/payroll".equals(path) || "/ledger".equals(path)) {
                ex.getResponseHeaders().set("Location", path + "/");
                ex.sendResponseHeaders(302, -1);
                return;
            }
            // (each page its own folder: /atm/ its atm.*, /payroll/ its payroll.*, /ledger/ its ledger.*, /web/ the rest)
            String folder = path.startsWith("/web/") ? "web" : path.startsWith("/atm/") ? "atm"
                    : path.startsWith("/payroll/") ? "payroll" : path.startsWith("/ledger/") ? "ledger" : null;
            String name = folder == null ? null : path.substring(folder.length() + 2);
            if ("".equals(name)) {
                name = "web".equals(folder) ? "index.html" : folder + ".html";
            }
            if (name != null && !("web".equals(folder)
                    ? !name.startsWith("atm.") && !name.startsWith("payroll.") && !name.startsWith("ledger.")
                    : name.startsWith(folder + "."))) {
                name = null;
            }
            String type = name == null ? null : FILES.get(name);
            InputStream in = type == null ? null : Web.class.getResourceAsStream("/web/" + name);
            if (in == null) {
                byte[] b = "not found".getBytes(java.nio.charset.StandardCharsets.UTF_8);
                ex.getResponseHeaders().set("Content-Type", "text/plain; charset=utf-8");
                ex.sendResponseHeaders(404, b.length);
                try (OutputStream o = ex.getResponseBody()) {
                    o.write(b);
                }
                return;
            }
            byte[] b;
            try (in) {
                b = in.readAllBytes();
            }
            var h = ex.getResponseHeaders();
            h.set("Content-Type", type);
            h.set("Content-Security-Policy", CSP);
            h.set("X-Content-Type-Options", "nosniff");
            h.set("Referrer-Policy", "no-referrer");
            h.set("X-Frame-Options", "DENY");
            h.set("Cache-Control", "no-cache");
            if ("HEAD".equals(ex.getRequestMethod())) {
                ex.sendResponseHeaders(200, -1);
                return;
            }
            ex.sendResponseHeaders(200, b.length);
            try (OutputStream o = ex.getResponseBody()) {
                o.write(b);
            }
        } finally {
            ex.close();
        }
    }
}
