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
                ".infrastructure.persistence.repositoryfactory : repository").replace("new MemoryItems", "repository()");
        }
        if (file.path == "source/app.d") {
            file.content = file.content.replace("void main() {", "import " ~ ns ~ ".infrastructure.persistence.repositoryfactory : initializePersistence;\n\nvoid main() {\n    initializePersistence();");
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
    plan.files ~= PlannedFile(root ~ "infrastructure/persistence/sqlitecore.d", (q"END
module @MODULE@.infrastructure.persistence.sqlitecore;
import std.string : toStringz, fromStringz;
import std.exception : enforce;
import std.algorithm : canFind;

// Minimal private SQLite C ABI binding. No external DUB package required.
package extern(C) {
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
    int sqlite3_column_int(sqlite3_stmt*, int);
}
package enum OK = 0, ROW = 100, DONE = 101;
private enum OPEN_READWRITE = 2, OPEN_CREATE = 4, OPEN_FULLMUTEX = 0x10000;

package class Connection {
    sqlite3* db;
    this(string path, bool create = true) {
        enforce(path.length && path != ":memory:" && !path.canFind('\0'), "Persistent SQLite path required");
        auto rc = sqlite3_open_v2(path.toStringz, &db, OPEN_READWRITE | (create ? OPEN_CREATE : 0) | OPEN_FULLMUTEX, null);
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
        enforce(db !is null, "SQLite connection closed");
        check(sqlite3_prepare_v2(db, sql.toStringz, -1, &stmt, null));
        enforce(stmt !is null, "SQLite statement required");
        return stmt;
    }
    void exec(string sql) {
        auto stmt = prepare(sql);
        scope(exit) sqlite3_finalize(stmt);
        auto rc = sqlite3_step(stmt);
        enforce(rc == DONE, "SQLite statement did not finish");
    }
    void bind(sqlite3_stmt* stmt, int index, string value) {
        // SQLITE_TRANSIENT instructs SQLite to copy the buffer immediately.
        auto transient = cast(SQLiteDestructor) cast(void*) -1;
        enforce(value.length <= int.max, "SQLite input too long");
        check(sqlite3_bind_text(stmt, index, value.toStringz, cast(int)value.length, transient));
    }
}

package string column(sqlite3_stmt* stmt, int index) {
    auto ptr = sqlite3_column_text(stmt, index);
    auto len = sqlite3_column_bytes(stmt, index);
    return ptr is null ? "" : (cast(const(char)*)ptr)[0 .. len].idup;
}

unittest {
    import std.file : tempDir, mkdir, rmdirRecurse;
    import std.path : buildPath;
    import std.uuid : randomUUID;
    import std.exception : assertThrown;
    auto dir = buildPath(tempDir(), "uim-sqlite-core-" ~ randomUUID().toString());
    mkdir(dir);
    scope(exit) rmdirRecurse(dir);
    auto path = buildPath(dir, "test.sqlite3");
    assertThrown(new Connection(path, false));
    auto c = new Connection(path);
    scope(exit) c.close();
    c.exec("CREATE TABLE sample (value TEXT NOT NULL)");
    {
        auto stmt = c.prepare("INSERT INTO sample VALUES (?)");
        scope(exit) sqlite3_finalize(stmt);
        c.bind(stmt, 1, "O'Brien");
        assert(sqlite3_step(stmt) == DONE);
    }
    {
        auto stmt = c.prepare("SELECT value FROM sample");
        scope(exit) sqlite3_finalize(stmt);
        assert(sqlite3_step(stmt) == ROW);
        assert(column(stmt, 0) == "O'Brien");
        assert(sqlite3_step(stmt) == DONE);
    }
    assertThrown(c.exec("SELECT value FROM sample"));
    assertThrown(c.prepare(""));
}
END").replace("@MODULE@", ns));
    plan.files ~= PlannedFile(root ~ "infrastructure/persistence/sqlite.d", (q"END
module @MODULE@.infrastructure.persistence.sqlite;
import @MODULE@.domain.entities.item : Item;
import @MODULE@.domain.repositories.items : ItemRepository;
import std.string : toStringz, fromStringz;
import std.process : environment;
import std.exception : enforce;
import std.conv : to;

import @MODULE@.infrastructure.persistence.sqlitecore;

package string databasePath() {
    auto path = environment.get("UIM_DB_PATH", "items.sqlite3");
    enforce(path.length && path != ":memory:", "SQLite requires a persistent file path");
    return path;
}

/// Contiguous, forward-only, trusted single-statement schema migrations.
private struct Migration {
    int number;
    string statement;
}
private immutable Migration[] migrations = [
    Migration(1, "CREATE TABLE IF NOT EXISTS items (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL)"),
    Migration(2, "CREATE INDEX IF NOT EXISTS items_name_idx ON items(name)")
];
enum currentSchemaVersion = 2;

private int readVersion(Connection c) {
    auto stmt = c.prepare("PRAGMA user_version");
    scope(exit) sqlite3_finalize(stmt);
    auto rc = sqlite3_step(stmt);
    enforce(rc == ROW, "Cannot read SQLite schema version");
    return sqlite3_column_int(stmt, 0);
}

/// Acquire the write lock before reading the version. All pending changes
/// and their version markers commit together, or roll back together.
private void rollback(Connection c) {
    // Preserve the original migration exception if rollback itself fails.
    try { c.exec("ROLLBACK"); } catch (Exception) {}
}

private void migrate(Connection c, const(Migration)[] steps) {
    foreach (i, step; steps)
        enforce(step.number == i + 1, "Non-contiguous migration registry");
    c.exec("BEGIN IMMEDIATE");
    scope(failure) rollback(c);
    auto version_ = readVersion(c);
    enforce(version_ >= 0 && version_ <= steps.length, "Unsupported database schema version");
    foreach (step; steps) {
        if (step.number <= version_) continue;
        c.exec(step.statement);
        c.exec("PRAGMA user_version = " ~ step.number.to!string);
    }
    c.exec("COMMIT");
}

void initializeDatabase(string path = null) {
    auto c = new Connection(path is null ? databasePath() : path);
    scope(exit) c.close();
    migrate(c, migrations);
}

int schemaVersion(string path = null) {
    auto c = new Connection(path is null ? databasePath() : path);
    scope(exit) c.close();
    return readVersion(c);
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
    assert(schemaVersion(path) == currentSchemaVersion);
    // Upgrade the original unversioned schema without losing existing rows.
    auto legacyPath = buildPath(dir, "legacy.sqlite3");
    auto legacy = new Connection(legacyPath);
    legacy.exec("CREATE TABLE items (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL)");
    legacy.exec("INSERT INTO items VALUES ('legacy','Preserved')");
    legacy.close();
    initializeDatabase(legacyPath);
    assert(schemaVersion(legacyPath) == 2);
    assert((new SQLiteItems(legacyPath)).find("legacy", item) && item.name == "Preserved");
    // A failed migration must leave both schema and version unchanged.
    import std.exception : assertThrown;
    auto bad = new Connection(buildPath(dir, "bad.sqlite3"));
    scope(exit) bad.close();
    assertThrown(migrate(bad, [Migration(1, "CREATE TABLE test (id INTEGER)"),
        Migration(2, "INVALID SQL")]));
    assert(readVersion(bad) == 0);
    bad.exec("CREATE TABLE test (id INTEGER)");
    bad.exec("PRAGMA user_version = 99");
    assertThrown(migrate(bad, migrations));
    assert(readVersion(bad) == 99);
}
END").replace("@MODULE@", ns));
    plan.files ~= PlannedFile(root ~ "infrastructure/persistence/repositoryfactory.d", (q"END
module @MODULE@.infrastructure.persistence.repositoryfactory;
import @MODULE@.domain.repositories.items : ItemRepository;
import @MODULE@.infrastructure.persistence.sqlite : SQLiteItems, initializeDatabase, databasePath;
import @MODULE@.infrastructure.persistence.memory : MemoryItems;
import std.process : environment;
import std.exception : enforce;

private immutable string selectedBackend;
private immutable string selectedPath;

shared static this() {
    selectedBackend = environment.get("UIM_DATABASE", "sqlite");
    enforce(selectedBackend == "sqlite" || selectedBackend == "memory",
        "UIM_DATABASE must be sqlite or memory");
    selectedPath = selectedBackend == "sqlite" ? databasePath() : "";
}

void initializePersistence() {
    if (selectedBackend == "sqlite") initializeDatabase(selectedPath);
}

ItemRepository repository() {
    if (selectedBackend == "sqlite") return new SQLiteItems(selectedPath);
    return new MemoryItems;
}
END").replace("@MODULE@", ns));
}
