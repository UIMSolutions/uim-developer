module uim.developer.scaffolding.operations;
import uim.developer.scaffolding.plan : ProjectPlan, PlannedFile;
import std.array : replace;
import std.exception : enforce;

package void extendOperations(ref ProjectPlan plan, string ns, string database) {
    auto root = "source/" ~ ns ~ "/";
    string probe = "bool persistenceReady() { return true; }\n";
    if (database != "memory") {
        probe = "import " ~ ns ~ ".infrastructure.persistence.repositoryfactory : persistenceReady;\n";
    }
    plan.files ~= PlannedFile(root ~ "infrastructure/operations/health.d",
        "module " ~ ns ~ ".infrastructure.operations.health;\n" ~ probe ~ (q"END
import vibe.d;

void health(HTTPServerRequest req, HTTPServerResponse res) {
    res.headers["Cache-Control"] = "no-store";
    res.writeBody(`{"status":"ok"}`, "application/json");
}

void ready(HTTPServerRequest req, HTTPServerResponse res) {
    bool available;
    try { available = persistenceReady(); } catch (Exception) { available = false; }
    res.headers["Cache-Control"] = "no-store";
    if (!available) {
        res.statusCode = 503;
        res.writeBody(`{"status":"not_ready"}`, "application/json");
    } else {
        res.writeBody(`{"status":"ready"}`, "application/json");
    }
}
END"));
    foreach (ref file; plan.files) {
        if (file.path == root ~ "presentation/http/routes.d") {
            import std.string : indexOf;
            auto start = file.content.indexOf("private void health(");
            auto end = file.content.indexOf("private void items(");
            enforce(start >= 0 && end > start, "Missing generated probe handlers");
            file.content = file.content[0 .. start] ~ "import " ~ ns
                ~ ".infrastructure.operations.health : health, ready;

" ~ file.content[end .. $];
        }
        if (file.path == root ~ "infrastructure/persistence/repositoryfactory.d") {
            file.content = file.content.replace("initializeDatabase, databasePath;", "initializeDatabase, databasePath, sqliteReady;");
            if (database == "postgres")
                file.content = file.content.replace("PostgresItems, initializePostgres;", "PostgresItems, initializePostgres, postgresReady;");
            file.content ~= `
bool persistenceReady() {
    if (selectedBackend == "sqlite") return sqliteReady(selectedPath);
`;
            if (database == "postgres")
                file.content ~= `    if (selectedBackend == "postgres") return postgresReady();
`;
            file.content ~= "    return true;
}
";
        }
        if (file.path == root ~ "infrastructure/persistence/sqlite.d") {
            file.content = file.content.replace("this(string path) {", "this(string path, bool create = true) {")
                .replace("OPEN_READWRITE | OPEN_CREATE | OPEN_FULLMUTEX", "OPEN_READWRITE | (create ? OPEN_CREATE : 0) | OPEN_FULLMUTEX");
            file.content ~= q"END

// Probe never creates a missing database or reads the whole dataset.
bool sqliteReady(string path) {
    auto c = new Connection(path, false);
    scope(exit) c.close();
    if (readVersion(c) != currentSchemaVersion) return false;
    auto stmt = c.prepare("SELECT id,name FROM items LIMIT 0");
    scope(exit) sqlite3_finalize(stmt);
    return sqlite3_step(stmt) == DONE;
}
END";
        }
        if (file.path == root ~ "infrastructure/persistence/postgres.d") {
            file.content ~= q"END

bool postgresReady() {
    auto c = new Connection;
    scope(exit) c.close();
    auto result = c.query("SELECT number FROM uim_schema_version WHERE singleton = 1");
    scope(exit) PQclear(result);
    if (PQntuples(result) != 1 || value(result,0,0) != "2") return false;
    auto check = c.query("SELECT id,name FROM items LIMIT 0");
    scope(exit) PQclear(check);
    return true;
}
END";
        }
        if (file.path == "README.md") {
            file.content = file.content.replace("Readiness is static for this demo.",
                "Readiness checks the selected persistence adapter and schema for database-enabled variants.");
            file.content ~= "
Operational endpoints: /health returns process liveness; /ready returns 200 or 503, without exposing database errors. Memory needs no external dependency. Database probes are synchronous and not a full write-capability check.
";
        }
    }
}
