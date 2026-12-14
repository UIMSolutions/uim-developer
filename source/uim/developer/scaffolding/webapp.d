module uim.developer.scaffolding.webapp;
import uim.developer.scaffolding.plan : ProjectPlan, PlannedFile;
import uim.developer.scaffolding.service : servicePlan;
import std.array : replace;
import std.exception : enforce;

/// Extend service template with an offline read-only dashboard and detail view.
package ProjectPlan webappPlan(string name) {
    auto plan = servicePlan(name);
    auto ns = "project_" ~ name.replace("-", "_");
    auto root = "source/" ~ ns ~ "/";
    void add(string path, string content) {
        plan.files ~= PlannedFile(path, content.replace("@MODULE@", ns).replace("@PROJECT@", name));
    }
    foreach (ref file; plan.files) {
        if (file.path == "dub.sdl")
            file.content ~= "stringImportPaths \"assets\"\n";
        if (file.path == root ~ "presentation/http/routes.d") {
            file.content = file.content.replace("URLRouter createRouter() {",
                "import " ~ ns ~ ".presentation.web.pages : registerPages;\n\nURLRouter createRouter() {");
            file.content = file.content.replace("    return router;", "    registerPages(router);\n    return router;");
        }
        if (file.path == "README.md")
            file.content ~= "\nWeb UI: GET / and /items/demo. Tabler 1.7.3 is embedded locally at build time; no external CDN. Read-only example, no CRUD or authentication. See assets/LICENSE.tabler.\n";
    }
    add("assets/tabler.min.css", import("tabler.min.css"));
    add("assets/tabler.min.js", import("tabler.min.js"));
    add("assets/LICENSE.tabler", import("LICENSE.tabler"));
    add("assets/NOTICE.tabler", "Tabler 1.7.3, MIT. Unmodified assets copied from UIMSolutions/neko-platform commit 2eda53e279281bff25fda08566b650fa1eedc037, backend/assets/vendor/. Upstream: https://github.com/tabler/tabler.\n");
    add(root ~ "presentation/web/pages.d", q"END
module @MODULE@.presentation.web.pages;
import vibe.d;
import std.array : replace;
import std.conv : to;
import @MODULE@.application.usecases.listitems : listItems;
import @MODULE@.infrastructure.persistence.memory : MemoryItems;

private string escapeHtml(string text) {
    return text.replace("&", "&amp;").replace("<", "&lt;")
        .replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&#39;");
}

private string layout(string title, string body) {
    return "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\">"
        ~ "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
        ~ "<title>" ~ escapeHtml(title) ~ " | @PROJECT@</title>"
        ~ "<link rel=\"stylesheet\" href=\"/assets/tabler.min.css\"></head>"
        ~ "<body><div class=\"page\"><header class=\"navbar navbar-expand-md d-print-none\">"
        ~ "<div class=\"container-xl\"><a class=\"navbar-brand\" href=\"/\">@PROJECT@</a>"
        ~ "<nav class=\"navbar-nav\"><a class=\"nav-link\" href=\"/\">Dashboard</a>"
        ~ "<a class=\"nav-link\" href=\"/api/v1/items\">API</a></nav></div></header>"
        ~ "<main class=\"page-wrapper\"><div class=\"page-body\"><div class=\"container-xl\">"
        ~ body ~ "</div></div></main></div>"
        ~ "<script src=\"/assets/tabler.min.js\"></script></body></html>";
}

private void dashboard(HTTPServerRequest req, HTTPServerResponse res) {
    auto items = listItems(new MemoryItems);
    string body = "<h1 class=\"page-title mb-3\">Dashboard</h1>"
        ~ "<div class=\"row row-cards mb-3\"><div class=\"col-sm-6\"><div class=\"card\">"
        ~ "<div class=\"card-body\"><div class=\"subheader\">Items</div><div class=\"h1\">"
        ~ items.length.to!string ~ "</div></div></div></div>"
        ~ "<div class=\"col-sm-6\"><div class=\"card\"><div class=\"card-body\">"
        ~ "<div class=\"subheader\">Service</div><div class=\"h1\">Ready</div>"
        ~ "</div></div></div></div><div class=\"card\"><div class=\"card-header\">"
        ~ "<h2 class=\"card-title\">Items</h2></div><div class=\"table-responsive\">"
        ~ "<table class=\"table card-table table-vcenter\"><thead><tr><th>ID</th><th>Name</th>"
        ~ "<th>Details</th></tr></thead><tbody>";
    foreach (item; items) {
        body ~= "<tr><td>" ~ escapeHtml(item.id) ~ "</td><td>" ~ escapeHtml(item.name)
            ~ "</td><td>" ~ (item.id == "demo" ? "<a href=\"/items/demo\">Open</a>" : "")
            ~ "</td></tr>";
    }
    body ~= "</tbody></table></div></div>";
    res.writeBody(layout("Dashboard", body), "text/html; charset=utf-8");
}

private void detail(HTTPServerRequest req, HTTPServerResponse res) {
    foreach (item; listItems(new MemoryItems)) {
        if (item.id != "demo") continue;
        res.writeBody(layout("Item details", "<a href=\"/\">Back to dashboard</a>"
            ~ "<div class=\"card mt-3\"><div class=\"card-body\"><h1>Item details</h1>"
            ~ "<dl><dt>ID</dt><dd>" ~ escapeHtml(item.id) ~ "</dd><dt>Name</dt><dd>"
            ~ escapeHtml(item.name) ~ "</dd></dl></div></div>"), "text/html; charset=utf-8");
        return;
    }
    res.statusCode = 404;
    res.writeBody("Item not found", "text/plain");
}

private void css(HTTPServerRequest req, HTTPServerResponse res) {
    res.writeBody(import("tabler.min.css"), "text/css; charset=utf-8");
}

private void js(HTTPServerRequest req, HTTPServerResponse res) {
    res.writeBody(import("tabler.min.js"), "application/javascript; charset=utf-8");
}

void registerPages(URLRouter router) {
    router.get("/", &dashboard);
    router.get("/items/demo", &detail);
    router.get("/assets/tabler.min.css", &css);
    router.get("/assets/tabler.min.js", &js);
}

unittest {
    assert(escapeHtml("<a>&\"'") == "&lt;a&gt;&amp;&quot;&#39;");
    assert(layout("Test", "Body").length > 100);
}
END");
    import uim.developer.scaffolding.crud : extendCrud;
    extendCrud(plan, ns);
    return plan;
}
