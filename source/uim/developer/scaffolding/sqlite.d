module uim.developer.scaffolding.sqlite;
import uim.developer.scaffolding.plan : ProjectPlan, PlannedFile;
import std.array : replace;

package void extendSQLite(ref ProjectPlan plan, string ns) {
    auto root = "source/" ~ ns ~ "/";
    foreach (ref file; plan.files) {
        if (file.path == "dub.sdl") file.content ~= "libs \"sqlite3\"\n";
        if (file.path == root ~ "presentation/web/pages.d" ||
            file.path == root ~ "presentation/http/routes.d") {
            file.content = file.content.replace(".infrastructure.persistence.memory : MemoryItems",
                ".infrastructure.persistence.sqlite : SQLiteItems").replace("new MemoryItems", "new SQLiteItems");
        }
        if (file.path == "source/app.d") {
            file.content = file.content.replace("void main() {", "import " ~ ns ~ ".infrastructure.persistence.sqlite : initializeDatabase;\n\nvoid main() {\n    initializeDatabase();");
        }
        if (file.path == "Containerfile") {
            file.content = file.content.replace("libssl-dev zlib1g-dev", "libssl-dev zlib1g-dev libsqlite3-dev")
                .replace("libssl3 zlib1g", "libssl3 zlib1g libsqlite3-0")
                .replace("USER 65532:65532", "RUN mkdir /data && chown 65532:65532 /data\nENV UIM_DB_PATH=/data/items.sqlite3\nVOLUME [\"/data\"]\nUSER 65532:65532");
        }
        if (file.path == ".github/workflows/ci.yml")
            file.content = file.content.replace("      - run: dub build", "      - run: sudo apt-get update && sudo apt-get install -y libsqlite3-dev\n      - run: dub build");
        if (file.path == ".gitignore") file.content ~= "*.sqlite3\n*.sqlite3-*\n";
        if (file.path == "README.md") file.content ~= "\nSQLite variant overrides the memory adapter. Install libsqlite3-dev (Debian/Ubuntu) or sqlite-devel (RHEL). UIM_DB_PATH defaults to items.sqlite3 in the working directory. Use a protected writable directory and back up the database. Container volume /data. Single-user demo; no authentication. Database failures propagate as server errors. SQLite calls are synchronous. The database is not encrypted by this template.\n";
    }
    plan.files ~= PlannedFile(root ~ "infrastructure/persistence/sqlite.d", (q"END
module @MODULE@.infrastructure.persistence.sqlite;
import @MODULE@.domain.entities.item : Item;
import @MODULE@.domain.repositories.items : ItemRepository;
import std.string : toStringz, fromStringz;
import std.process : environment;
import std.exception : enforce;
import std.conv : to;

// Minimal private SQLite C ABI binding. No external DUB package required.
private extern(C) {
    struct sqlite3;
    struct sqlite3_stmt;
    int sqlite3_open_v2(const(char)*, sqlite3**, int, const(char)*);
    int sqlite3_close(sqlite3*);
    int sqlite3_busy_timeout(sqlite3*, int);
    const(char)* sqlite3_errmsg(sqlite3*);
    int sqlite3_prepare_v2(sqlite3*, const(char)*, int, sqlite3_stmt**, const(char)**);
    int sqlite3_finalize(sqlite3_stmt*);
    alias SQLiteDestructor = void function(void*);
    int sqlite3_bind_text(sqlite3_stmt*, int, const(char)*, int, SQLiteDestructor);
    int sqlite3_step(sqlite3_stmt*);
    const(ubyte)* sqlite3_column_text(sqlite3_stmt*, int);
    int sqlite3_column_bytes(sqlite3_stmt*, int);
    int sqlite3_changes(sqlite3*);
}
private enum OK = 0, ROW = 100, DONE = 101;
private enum OPEN_READWRITE = 2, OPEN_CREATE = 4, OPEN_FULLMUTEX = 0x10000;

private class Connection {
    sqlite3* db;
    this(string path) {
        auto rc = sqlite3_open_v2(path.toStringz, &db, OPEN_READWRITE | OPEN_CREATE | OPEN_FULLMUTEX, null);
        if (rc != OK) {
            if (db !is null) sqlite3_close(db);
            db = null;
            throw new Exception("Cannot open SQLite database");
        }
        if (sqlite3_busy_timeout(db, 5000) != OK) {
            sqlite3_close(db); db = null;
            throw new Exception("Cannot configure SQLite timeout");
        }
    }
    void close() {
        if (db !is null) { sqlite3_close(db); db = null; }
    }
    void check(int rc) {
        if (rc != OK) throw new Exception("SQLite: " ~ sqlite3_errmsg(db).fromStringz.idup);
    }
    sqlite3_stmt* prepare(string sql) {
        sqlite3_stmt* stmt;
        check(sqlite3_prepare_v2(db, sql.toStringz, -1, &stmt, null));
        return stmt;
    }
    void exec(string sql) {
        auto stmt = prepare(sql);
        scope(exit) sqlite3_finalize(stmt);
        auto rc = sqlite3_step(stmt);
        if (rc != DONE) check(rc);
    }
    void bind(sqlite3_stmt* stmt, int index, string value) {
        // SQLITE_TRANSIENT instructs SQLite to copy the buffer immediately.
        auto transient = cast(SQLiteDestructor) cast(void*) -1;
        enforce(value.length <= int.max, "SQLite input too long");
        check(sqlite3_bind_text(stmt, index, value.toStringz, cast(int)value.length, transient));
    }
}

private string column(sqlite3_stmt* stmt, int index) {
    auto ptr = sqlite3_column_text(stmt, index);
    auto len = sqlite3_column_bytes(stmt, index);
    return ptr is null ? "" : (cast(const(char)*)ptr)[0 .. len].idup;
}

private string databasePath() {
    auto path = environment.get("UIM_DB_PATH", "items.sqlite3");
    enforce(path.length && path != ":memory:", "SQLite requires a persistent file path");
    return path;
}

/// Idempotent schema creation. No demo rows are reinserted on restart.
void initializeDatabase(string path = null) {
    auto c = new Connection(path is null ? databasePath() : path);
    scope(exit) c.close();
    c.exec("CREATE TABLE IF NOT EXISTS items (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL)");
}

final class SQLiteItems : ItemRepository {
    private string path;
    this(string path = null) { this.path = path is null ? databasePath() : path; }

    Item[] list() {
        auto c = new Connection(path);
        scope(exit) c.close();
        auto stmt = c.prepare("SELECT id, name FROM items ORDER BY id");
        scope(exit) sqlite3_finalize(stmt);
        Item[] items;
        while (true) {
            auto rc = sqlite3_step(stmt);
            if (rc == DONE) break;
            if (rc != ROW) c.check(rc);
            items ~= Item(column(stmt,0), column(stmt,1));
        }
        return items;
    }
    bool find(string id, out Item item) {
        auto c = new Connection(path);
        scope(exit) c.close();
        auto stmt = c.prepare("SELECT id, name FROM items WHERE id = ?");
        scope(exit) sqlite3_finalize(stmt);
        c.bind(stmt,1,id);
        auto rc = sqlite3_step(stmt);
        if (rc == DONE) return false;
        if (rc != ROW) c.check(rc);
        item = Item(column(stmt,0), column(stmt,1));
        return true;
    }
    bool create(Item item) {
        return change("INSERT INTO items(id,name) VALUES (?,?) ON CONFLICT(id) DO NOTHING", item.id, item.name);
    }
    bool update(Item item) {
        return change("UPDATE items SET name = ? WHERE id = ?", item.name, item.id);
    }
    bool remove(string id) {
        return change("DELETE FROM items WHERE id = ?", id);
    }
    private bool change(string sql, string first, string second = null) {
        auto c = new Connection(path);
        scope(exit) c.close();
        auto stmt = c.prepare(sql);
        scope(exit) sqlite3_finalize(stmt);
        c.bind(stmt,1,first);
        if (second !is null) c.bind(stmt,2,second);
        auto rc = sqlite3_step(stmt);
        if (rc != DONE) c.check(rc);
        return sqlite3_changes(c.db) != 0;
    }
}

unittest {
    import std.file : tempDir, mkdir, rmdirRecurse;
    import std.path : buildPath;
    import std.uuid : randomUUID;
    auto dir = buildPath(tempDir(), "uim-sqlite-" ~ randomUUID().toString());
    mkdir(dir);
    scope(exit) rmdirRecurse(dir);
    auto path = buildPath(dir, "test.sqlite3");
    initializeDatabase(path);
    auto repo = new SQLiteItems(path);
    assert(repo.list().length == 0);
    assert(repo.create(Item("a", "O'Brien")));
    assert(!repo.create(Item("a", "Duplicate")));
    auto other = new SQLiteItems(path);
    Item item;
    assert(other.find("a", item) && item.name == "O'Brien");
    assert(other.update(Item("a", "Updated")));
    assert(repo.find("a", item) && item.name == "Updated");
    assert(!repo.remove("missing"));
    assert(repo.remove("a"));
    initializeDatabase(path);
    assert(other.list().length == 0);
}
END").replace("@MODULE@", ns));
}
