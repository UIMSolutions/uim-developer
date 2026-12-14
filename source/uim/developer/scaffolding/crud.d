module uim.developer.scaffolding.crud;
import uim.developer.scaffolding.plan : ProjectPlan, PlannedFile;
import std.array : replace;

package void extendCrud(ref ProjectPlan plan, string ns) {
    auto root = "source/" ~ ns ~ "/";
    void put(string path, string content) {
        content = content.replace("@MODULE@", ns);
        foreach (ref file; plan.files) {
            if (file.path == path) { file.content = content; return; }
        }
        plan.files ~= PlannedFile(path, content);
    }
    put(root ~ "domain/repositories/items.d", q"END
module @MODULE@.domain.repositories.items;
import @MODULE@.domain.entities.item : Item;
interface ItemRepository {
    Item[] list();
    bool find(string id, out Item item);
    bool create(Item item);
    bool update(Item item);
    bool remove(string id);
}
END");
    put(root ~ "application/usecases/manageitems.d", q"END
module @MODULE@.application.usecases.manageitems;
import @MODULE@.domain.entities.item : Item;
import @MODULE@.domain.repositories.items : ItemRepository;
import std.string : strip;
import std.utf : validate;

bool validId(string id) {
    if (!id.length || id.length > 64) return false;
    foreach (c; id)
        if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-')) return false;
    return true;
}
bool validName(string name) {
    if (!name.length || name.length > 200) return false;
    try { validate(name); } catch (Exception) { return false; }
    if (!name.strip.length) return false;
    foreach (c; name) if (c < 32 || c == 127) return false;
    return true;
}
enum ChangeResult { success, invalid, conflict, missing }
ChangeResult createItem(ItemRepository repo, Item item) {
    if (!validId(item.id) || !validName(item.name)) return ChangeResult.invalid;
    return repo.create(item) ? ChangeResult.success : ChangeResult.conflict;
}
ChangeResult updateItem(ItemRepository repo, Item item) {
    if (!validId(item.id) || !validName(item.name)) return ChangeResult.invalid;
    return repo.update(item) ? ChangeResult.success : ChangeResult.missing;
}
ChangeResult deleteItem(ItemRepository repo, string id) {
    if (!validId(id)) return ChangeResult.invalid;
    return repo.remove(id) ? ChangeResult.success : ChangeResult.missing;
}
unittest {
    assert(validId("item-1") && !validId("../bad"));
    assert(validName("Test") && !validName("  ") && !validName("a\nb"));
}
END");
    put(root ~ "infrastructure/persistence/memory.d", q"END
module @MODULE@.infrastructure.persistence.memory;
import @MODULE@.domain.entities.item : Item;
import @MODULE@.domain.repositories.items : ItemRepository;
import core.sync.mutex : Mutex;
import std.algorithm : sort;

// Process-wide state protected by a single mutex. Adapter instances are request-local.
// The cast of the shared state is confined to the locked operations below.
private shared Mutex gate;
private shared Item[string] store;
shared static this() {
    gate = cast(shared) new Mutex;
    synchronized (gate) {
        (cast(Item[string]) store)["demo"] = Item("demo", "Example item");
    }
}
final class MemoryItems : ItemRepository {
    Item[] list() {
        synchronized (gate) {
            auto result = (cast(Item[string]) store).values;
            result.sort!((a,b) => a.id < b.id);
            return result;
        }
    }
    bool find(string id, out Item item) {
        synchronized (gate) {
            auto ptr = id in (cast(Item[string]) store);
            if (ptr is null) return false;
            item = *ptr;
            return true;
        }
    }
    bool create(Item item) {
        synchronized (gate) {
            if (item.id in (cast(Item[string]) store)) return false;
            (cast(Item[string]) store)[item.id] = item;
            return true;
        }
    }
    bool update(Item item) {
        synchronized (gate) {
            auto ptr = item.id in (cast(Item[string]) store);
            if (ptr is null) return false;
            *ptr = item;
            return true;
        }
    }
    bool remove(string id) {
        synchronized (gate) {
            return (cast(Item[string]) store).remove(id);
        }
    }
}
unittest {
    import @MODULE@.application.usecases.manageitems;
    auto repo = new MemoryItems;
    assert(createItem(repo, Item("unit-test", "Test")) == ChangeResult.success);
    assert(createItem(repo, Item("unit-test", "Test")) == ChangeResult.conflict);
    assert(updateItem(repo, Item("unit-test", "Changed")) == ChangeResult.success);
    Item item;
    assert(repo.find("unit-test", item) && item.name == "Changed");
    assert(deleteItem(repo, "unit-test") == ChangeResult.success);
    assert(!repo.find("unit-test", item));
}
END");
    put(root ~ "presentation/web/pages.d", q"END
module @MODULE@.presentation.web.pages;
import vibe.d;
import std.array : replace;
import std.algorithm : canFind;
import std.string : toLower;
import std.conv : to;
import std.uuid : randomUUID;
import @MODULE@.domain.entities.item : Item;
import @MODULE@.application.usecases.manageitems;
import @MODULE@.infrastructure.persistence.memory : MemoryItems;

// Random per-process token. Local single-user demo only; not authentication.
// Cross-origin sites cannot read it under normal browser same-origin rules.
private immutable string csrfToken;
shared static this() { csrfToken = randomUUID().toString() ~ randomUUID().toString(); }

private string escapeHtml(string text) {
    return text.replace("&", "&amp;").replace("<", "&lt;")
        .replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&#39;");
}
private string layout(string title, string body) {
    return "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\">"
        ~ "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
        ~ "<title>" ~ escapeHtml(title) ~ "</title><link rel=\"stylesheet\" href=\"/assets/tabler.min.css\"></head>"
        ~ "<body><div class=\"page\"><header class=\"navbar\"><div class=\"container-xl\">"
        ~ "<a class=\"navbar-brand\" href=\"/\">UIM Webapp</a><a href=\"/api/v1/items\">API</a></div></header>"
        ~ "<main class=\"page-wrapper\"><div class=\"page-body\"><div class=\"container-xl\">"
        ~ body ~ "</div></div></main></div><script src=\"/assets/tabler.min.js\"></script></body></html>";
}
private void page(HTTPServerResponse res, string title, string body) {
    res.headers["Cache-Control"] = "no-store";
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["X-Frame-Options"] = "DENY";
    res.headers["Content-Security-Policy"] = "default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; frame-ancestors 'none'; form-action 'self'; base-uri 'none'";
    res.writeBody(layout(title, body), "text/html; charset=utf-8");
}
private string tokenField() {
    return "<input type=\"hidden\" name=\"csrf\" value=\"" ~ csrfToken ~ "\">";
}
private string field(string label, string key, string value, bool readonly = false) {
    return "<label class=\"form-label\">" ~ label ~ "</label><input class=\"form-control mb-3\" name=\""
        ~ key ~ "\" value=\"" ~ escapeHtml(value) ~ "\" required" ~ (readonly ? " readonly" : "") ~ ">";
}
private string form(string action, string body, string label) {
    return "<form method=\"post\" action=\"" ~ action ~ "\">" ~ tokenField() ~ body
        ~ "<button class=\"btn btn-primary\" type=\"submit\">" ~ label ~ "</button></form>";
}
private void dashboard(HTTPServerRequest req, HTTPServerResponse res) {
    auto query = req.query.get("q", "");
    auto items = (new MemoryItems).list();
    string body = "<h1 class=\"page-title mb-3\">Dashboard</h1><p>Items: " ~ items.length.to!string
        ~ "</p><a class=\"btn btn-primary mb-3\" href=\"/items/new\">Create item</a>"
        ~ "<form method=\"get\" action=\"/\"><input class=\"form-control mb-3\" name=\"q\" placeholder=\"Search\" value=\""
        ~ escapeHtml(query) ~ "\"></form><div class=\"card\"><div class=\"table-responsive\">"
        ~ "<table class=\"table card-table\"><thead><tr><th>ID</th><th>Name</th><th>Details</th></tr></thead><tbody>";
    foreach (item; items) {
        if (query.length && !item.id.toLower.canFind(query.toLower) && !item.name.toLower.canFind(query.toLower)) continue;
        body ~= "<tr><td>" ~ escapeHtml(item.id) ~ "</td><td>" ~ escapeHtml(item.name)
            ~ "</td><td><a href=\"/items/" ~ item.id ~ "\">Open</a></td></tr>";
    }
    page(res, "Dashboard", body ~ "</tbody></table></div></div>");
}
private void newItem(HTTPServerRequest req, HTTPServerResponse res) {
    page(res, "Create item", "<h1>Create item</h1>" ~ form("/items/create", field("ID", "id", "")
        ~ field("Name", "name", ""), "Create"));
}
private void detail(HTTPServerRequest req, HTTPServerResponse res) {
    auto id = req.params["id"];
    Item item;
    if (!(new MemoryItems).find(id, item)) {
        res.statusCode = 404; page(res, "Not found", "<p>Item not found</p>"); return;
    }
    page(res, "Item details", "<a href=\"/\">Back to dashboard</a><h1>Item details</h1>"
        ~ form("/items/update", field("ID", "id", item.id, true) ~ field("Name", "name", item.name), "Save")
        ~ "<p class=\"mt-3\"><a class=\"btn btn-outline-danger\" href=\"/items/" ~ item.id ~ "/delete\">Delete item</a></p>");
}
private void confirmDelete(HTTPServerRequest req, HTTPServerResponse res) {
    Item item;
    if (!(new MemoryItems).find(req.params["id"], item)) {
        res.statusCode = 404; page(res, "Not found", "<p>Item not found</p>"); return;
    }
    page(res, "Confirm deletion", "<h1>Confirm deletion</h1><p>Delete " ~ escapeHtml(item.name) ~ "?</p>"
        ~ form("/items/delete", field("ID", "id", item.id, true), "Confirm delete") ~ "<a href=\"/\">Cancel</a>");
}
private bool authorizedForm(HTTPServerRequest req, HTTPServerResponse res) {
    if (req.form.get("csrf", "") == csrfToken) return true;
    res.statusCode = 403;
    page(res, "Forbidden", "<p>Invalid form token</p>");
    return false;
}
private void changed(HTTPServerResponse res, ChangeResult result) {
    final switch (result) {
        case ChangeResult.success:
            res.statusCode = 303; res.headers["Location"] = "/";
            res.writeBody("Saved", "text/plain"); return;
        case ChangeResult.invalid: res.statusCode = 400; break;
        case ChangeResult.conflict: res.statusCode = 409; break;
        case ChangeResult.missing: res.statusCode = 404; break;
    }
    page(res, "Change rejected", "<p>Invalid data, duplicate ID or missing item.</p><a href=\"/\">Back</a>");
}
private void create(HTTPServerRequest req, HTTPServerResponse res) {
    if (!authorizedForm(req,res)) return;
    changed(res, createItem(new MemoryItems, Item(req.form.get("id",""), req.form.get("name",""))));
}
private void update(HTTPServerRequest req, HTTPServerResponse res) {
    if (!authorizedForm(req,res)) return;
    changed(res, updateItem(new MemoryItems, Item(req.form.get("id",""), req.form.get("name",""))));
}
private void remove(HTTPServerRequest req, HTTPServerResponse res) {
    if (!authorizedForm(req,res)) return;
    changed(res, deleteItem(new MemoryItems, req.form.get("id","")));
}
private void css(HTTPServerRequest req, HTTPServerResponse res) {
    res.writeBody(import("tabler.min.css"), "text/css; charset=utf-8");
}
private void js(HTTPServerRequest req, HTTPServerResponse res) {
    res.writeBody(import("tabler.min.js"), "application/javascript; charset=utf-8");
}
void registerPages(URLRouter router) {
    router.get("/", &dashboard);
    router.get("/items/new", &newItem);
    router.get("/items/:id/delete", &confirmDelete);
    router.get("/items/:id", &detail);
    router.post("/items/create", &create);
    router.post("/items/update", &update);
    router.post("/items/delete", &remove);
    router.get("/assets/tabler.min.css", &css);
    router.get("/assets/tabler.min.js", &js);
}
unittest { assert(escapeHtml("<a>&\"'") == "&lt;a&gt;&amp;&quot;&#39;"); }
END");
    foreach (ref file; plan.files) {
        if (file.path == "README.md") {
            file.content = file.content.replace("Read-only example, no CRUD or authentication.", "CRUD demo with volatile process-wide memory; no authentication.")
                ~ "\nLocal single-user development only. POST forms use a process token, not per-user sessions. No durable storage; changes disappear at restart. Do not expose to untrusted networks.\n";
        }
        if (file.path == "docs/architecture.md")
            file.content ~= "\nWebapp extension: CRUD use cases, locked process-wide memory adapter, escaped HTML, POST form token, search. No durable persistence or authentication.\n";
    }
}
