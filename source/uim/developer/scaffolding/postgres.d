module uim.developer.scaffolding.postgres;
import uim.developer.scaffolding.plan : ProjectPlan, PlannedFile;
import std.array : replace;

package void extendPostgres(ref ProjectPlan plan, string ns) {
    auto root = "source/" ~ ns ~ "/";
    foreach (ref file; plan.files) {
        if (file.path == "dub.sdl") file.content ~= "libs \"pq\"\n";
        if (file.path == root ~ "infrastructure/persistence/repositoryfactory.d") {
            file.content = file.content.replace("import std.process : environment;",
                "import " ~ ns ~ ".infrastructure.persistence.postgres : PostgresItems, initializePostgres;\nimport std.process : environment;")
                .replace("environment.get(\"UIM_DATABASE\", \"sqlite\")", "environment.get(\"UIM_DATABASE\", \"postgres\")")
                .replace("selectedBackend == \"sqlite\" || selectedBackend == \"memory\"", "selectedBackend == \"sqlite\" || selectedBackend == \"memory\" || selectedBackend == \"postgres\"")
                .replace("UIM_DATABASE must be sqlite or memory", "UIM_DATABASE must be sqlite, memory or postgres")
                .replace("if (selectedBackend == \"sqlite\") initializeDatabase(selectedPath);", "if (selectedBackend == \"sqlite\") initializeDatabase(selectedPath);\n    if (selectedBackend == \"postgres\") initializePostgres();")
                .replace("return new MemoryItems;", "if (selectedBackend == \"postgres\") return new PostgresItems;\n    return new MemoryItems;");
        }
        if (file.path == "Containerfile")
            file.content = file.content.replace("libsqlite3-dev", "libsqlite3-dev libpq-dev")
                .replace("libsqlite3-0", "libsqlite3-0 libpq5");
        if (file.path == ".github/workflows/ci.yml")
            file.content = file.content.replace("install -y libsqlite3-dev", "install -y libsqlite3-dev libpq-dev");
        if (file.path == "README.md")
            file.content ~= "\nPostgreSQL variant: default UIM_DATABASE=postgres; memory and sqlite also available. Install libpq-dev (Debian) or libpq-devel (RHEL). Provision a dedicated database and role; configure PGHOST, PGPORT, PGDATABASE, PGUSER and PGPASSFILE using libpq conventions. Use PGSSLMODE=verify-full and PGSSLROOTCERT for remote production connections. Never commit credentials. Schema migration requires DDL rights. No application authentication; local development only. Synchronous per-operation connections, no pool. See docs/postgres.md.\n";
    }
    plan.files ~= PlannedFile("docs/postgres.md", "PostgreSQL uses libpq environment configuration, parameterized SQL, and a dedicated schema-version table. Use a dedicated database with a trusted search_path. Back up before migration. No automatic transfer between backends, no application auth, no online migration or pooling.\n");
    plan.files ~= PlannedFile(root ~ "infrastructure/persistence/postgrescore.d", (q"END
module @MODULE@.infrastructure.persistence.postgrescore;
import std.string : toStringz, fromStringz;
import std.exception : enforce;

package extern(C) {
    struct PGconn;
    struct PGresult;
    PGconn* PQconnectdb(const(char)*);
    int PQstatus(const(PGconn)*);
    void PQfinish(PGconn*);
    PGresult* PQexecParams(PGconn*, const(char)*, int, const(uint)*,
        const(char)**, const(int)*, const(int)*, int);
    int PQresultStatus(const(PGresult)*);
    char* PQresultErrorField(const(PGresult)*, int);
    void PQclear(PGresult*);
    int PQntuples(const(PGresult)*);
    char* PQgetvalue(const(PGresult)*, int, int);
    int PQgetisnull(const(PGresult)*, int, int);
    int PQnfields(const(PGresult)*);
    char* PQcmdTuples(PGresult*);
}
package enum connectionOK = 0, commandOK = 1, tuplesOK = 2;

package class Connection {
    PGconn* handle;
    this() {
        // libpq reads PG* variables and password files; no credentials in code.
        handle = PQconnectdb("connect_timeout=5 application_name=uim-webapp client_encoding=UTF8 options='-c DateStyle=ISO,YMD -c extra_float_digits=3'");
        if (handle is null || PQstatus(handle) != connectionOK) {
            close();
            throw new Exception("PostgreSQL connection failed");
        }
    }
    void close() {
        if (handle !is null) { PQfinish(handle); handle = null; }
    }
    PGresult* query(string sql, string[] args = null) {
        import std.algorithm : canFind;
        enforce(handle !is null, "PostgreSQL connection closed");
        enforce(sql.length && !sql.canFind('\0'), "Invalid PostgreSQL statement");
        enforce(args.length <= 65535, "Too many PostgreSQL parameters");
        const(char)*[] values;
        foreach (arg; args) {
            enforce(!arg.canFind('\0'), "NUL in PostgreSQL parameter");
            values ~= arg.toStringz;
        }
        auto result = PQexecParams(handle, sql.toStringz, cast(int)values.length,
            null, values.ptr, null, null, 0);
        if (result is null) throw new Exception("PostgreSQL query failed");
        auto status = PQresultStatus(result);
        if (status != commandOK && status != tuplesOK) {
            auto state = PQresultErrorField(result, 'C');
            auto code = state is null ? "unknown" : state.fromStringz.idup;
            PQclear(result);
            // Do not leak credentials, SQL or row values into errors.
            throw new Exception("PostgreSQL query failed (SQLSTATE " ~ code ~ ")");
        }
        return result;
    }
    void exec(string sql) {
        auto result = query(sql);
        PQclear(result);
    }
}
package string value(PGresult* result, int row, int col) {
    enforce(result !is null && row >= 0 && row < PQntuples(result)
        && col >= 0 && col < PQnfields(result), "Invalid PostgreSQL result index");
    enforce(PQgetisnull(result, row, col) == 0, "Unexpected PostgreSQL NULL");
    return PQgetvalue(result, row, col).fromStringz.idup;
}

unittest {
    import std.exception : assertThrown;
    // The existing PostgreSQL integration job provisions a disposable DB.
    // Avoid connecting during ordinary unit tests without explicit opt-in.
    import std.process : environment;
    if (environment.get("UIM_TEST_POSTGRES_CORE", "") == "1") {
        auto c = new Connection;
        scope(exit) c.close();
        auto result = c.query("SELECT $1::text, NULL::text", ["O'Brien"]);
        scope(exit) PQclear(result);
        assert(PQntuples(result) == 1);
        assert(value(result, 0, 0) == "O'Brien");
        assertThrown(value(result, 0, 1));
        assertThrown(value(result, 1, 0));
        assertThrown(c.query("SELECT $1::text", ["bad\0value"]));
        assertThrown(c.query(""));
        c.close();
        assertThrown(c.query("SELECT 1"));
    }
}
END").replace("@MODULE@", ns));
    plan.files ~= PlannedFile(root ~ "infrastructure/persistence/postgrescodec.d", (q"END
module @MODULE@.infrastructure.persistence.postgrescodec;
import @MODULE@.infrastructure.persistence.postgrescore;
import std.conv : to;
import std.exception : enforce;
import std.format : format;
import std.math : isFinite;
import std.uuid : UUID;
import std.datetime : Date;
import std.utf : validate;
import std.algorithm : canFind;

/// Text protocol parameters; the SQL context must specify the native type.
package string encodeValue(T)(T input) {
    static if (is(T == string)) {
        validate(input);
        enforce(!input.canFind('\0'), "NUL in PostgreSQL text");
        return input;
    } else static if (is(T == bool)) return input ? "true" : "false";
    else static if (is(T == int) || is(T == uint) || is(T == long) || is(T == ulong))
        return input.to!string;
    else static if (is(T == float) || is(T == double)) {
        enforce(isFinite(input), "Nonfinite PostgreSQL real");
        static if (is(T == float)) return format("%.9g", input);
        else return format("%.17g", input);
    } else static if (is(T == UUID)) return input.toString();
    else static if (is(T == Date)) {
        enforce(input.year >= 1 && input.year <= 9999, "Date outside supported AD range");
        return input.toISOExtString();
    } else static assert(false, "Unsupported PostgreSQL codec");
}

package T decodeValue(T)(string text) {
    static if (is(T == string)) return encodeValue(text);
    else static if (is(T == bool)) {
        enforce(text == "t" || text == "f", "Invalid PostgreSQL boolean");
        return text == "t";
    } else static if (is(T == int) || is(T == uint) || is(T == long) || is(T == ulong)) {
        auto result = text.to!T;
        enforce(result.to!string == text, "Noncanonical or out-of-range integer");
        return result;
    } else static if (is(T == float) || is(T == double)) {
        auto result = text.to!T;
        enforce(isFinite(result), "Nonfinite PostgreSQL real");
        return result;
    } else static if (is(T == UUID)) {
        auto result = UUID(text);
        enforce(result.toString() == text, "Noncanonical UUID");
        return result;
    } else static if (is(T == Date)) {
        auto result = Date.fromISOExtString(text);
        enforce(encodeValue(result) == text, "Noncanonical date");
        return result;
    } else static assert(false, "Unsupported PostgreSQL codec");
}

package T readValue(T)(PGresult* result, int row, int col) {
    return decodeValue!T(value(result, row, col));
}

unittest {
    import std.exception : assertThrown;
    import std.process : environment;
    import std.uuid : randomUUID;
    assertThrown(decodeValue!uint("-1"));
    assertThrown(decodeValue!int("2147483648"));
    assertThrown(decodeValue!ulong("18446744073709551616"));
    assertThrown(decodeValue!bool("1"));
    assertThrown(encodeValue(double.nan));
    assertThrown(encodeValue("bad\0text"));
    assertThrown(decodeValue!ulong("1.5"));
    if (environment.get("UIM_TEST_POSTGRES_CORE", "") == "1") {
        auto c = new Connection;
        scope(exit) c.close();
        c.exec("SET DateStyle TO ISO, YMD");
        c.exec("SET extra_float_digits TO 3");
        auto id = randomUUID();
        auto day = Date(2024, 2, 29);
        auto result = c.query("SELECT $1::text, $2::boolean, $3::integer, $4::bigint, $5::bigint, $6::numeric(20,0), $7::real, $8::double precision, $9::uuid, $10::date",
            [encodeValue("O'Brien — ä"), encodeValue(true), encodeValue(int.min),
             encodeValue(uint.max), encodeValue(long.min), encodeValue(ulong.max),
             encodeValue(0.1234567f), encodeValue(0.1), encodeValue(id), encodeValue(day)]);
        scope(exit) PQclear(result);
        assert(readValue!string(result, 0, 0) == "O'Brien — ä");
        assert(readValue!bool(result, 0, 1));
        assert(readValue!int(result, 0, 2) == int.min);
        assert(readValue!uint(result, 0, 3) == uint.max);
        assert(readValue!long(result, 0, 4) == long.min);
        assert(readValue!ulong(result, 0, 5) == ulong.max);
        assert(readValue!float(result, 0, 6) == 0.1234567f);
        assert(readValue!double(result, 0, 7) == 0.1);
        assert(readValue!UUID(result, 0, 8) == id);
        assert(readValue!Date(result, 0, 9) == day);
    }
}
END").replace("@MODULE@", ns));
    plan.files ~= PlannedFile(root ~ "infrastructure/persistence/postgres.d", (q"END
module @MODULE@.infrastructure.persistence.postgres;
import @MODULE@.domain.entities.item : Item;
import @MODULE@.domain.repositories.items : ItemRepository;
import std.string : toStringz, fromStringz;
import std.conv : to;
import std.exception : enforce;

import @MODULE@.infrastructure.persistence.postgrescore;

private void rollback(Connection c) {
    try { c.exec("ROLLBACK"); } catch (Exception) {}
}

/// Serialize startup migrations using a database-local advisory transaction lock.
/// This template expects a dedicated database and trusted search_path.
void initializePostgres() {
    auto c = new Connection;
    scope(exit) c.close();
    c.exec("BEGIN");
    scope(failure) rollback(c);
    c.exec("SELECT pg_advisory_xact_lock(182736451)");
    c.exec("CREATE TABLE IF NOT EXISTS uim_schema_version (singleton INTEGER PRIMARY KEY CHECK (singleton = 1), number INTEGER NOT NULL)");
    c.exec("INSERT INTO uim_schema_version VALUES (1,0) ON CONFLICT DO NOTHING");
    int version_;
    {
        auto result = c.query("SELECT number FROM uim_schema_version WHERE singleton = 1");
        scope(exit) PQclear(result);
        enforce(PQntuples(result) == 1, "Invalid PostgreSQL schema version");
        version_ = value(result,0,0).to!int;
    }
    enforce(version_ >= 0 && version_ <= 2, "Unsupported PostgreSQL schema version");
    if (version_ < 1) {
        c.exec("CREATE TABLE IF NOT EXISTS items (id TEXT PRIMARY KEY, name TEXT NOT NULL)");
        c.exec("UPDATE uim_schema_version SET number = 1 WHERE singleton = 1");
    }
    if (version_ < 2) {
        c.exec("CREATE INDEX IF NOT EXISTS items_name_idx ON items(name)");
        c.exec("UPDATE uim_schema_version SET number = 2 WHERE singleton = 1");
    }
    c.exec("COMMIT");
}
final class PostgresItems : ItemRepository {
    Item[] list() {
        auto c = new Connection;
        scope(exit) c.close();
        auto result = c.query("SELECT id,name FROM items ORDER BY id");
        scope(exit) PQclear(result);
        Item[] items;
        foreach (i; 0 .. PQntuples(result))
            items ~= Item(value(result,i,0), value(result,i,1));
        return items;
    }
    bool find(string id, out Item item) {
        auto c = new Connection;
        scope(exit) c.close();
        auto result = c.query("SELECT id,name FROM items WHERE id = $1", [id]);
        scope(exit) PQclear(result);
        if (PQntuples(result) == 0) return false;
        item = Item(value(result,0,0), value(result,0,1));
        return true;
    }
    bool create(Item item) {
        return change("INSERT INTO items(id,name) VALUES ($1,$2) ON CONFLICT(id) DO NOTHING", [item.id,item.name]);
    }
    bool update(Item item) {
        return change("UPDATE items SET name = $1 WHERE id = $2", [item.name,item.id]);
    }
    bool remove(string id) {
        return change("DELETE FROM items WHERE id = $1", [id]);
    }
    private bool change(string sql, string[] args) {
        auto c = new Connection;
        scope(exit) c.close();
        auto result = c.query(sql,args);
        scope(exit) PQclear(result);
        return PQcmdTuples(result).fromStringz != "0";
    }
}
END").replace("@MODULE@", ns));
}
