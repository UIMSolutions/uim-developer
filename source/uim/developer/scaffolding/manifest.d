module uim.developer.scaffolding.manifest;
import uim.developer.scaffolding.plan : ProjectPlan, PlannedFile;
import std.array : replace;
import std.json : JSONValue;

package void extendManifest(ref ProjectPlan plan, string ns, string kind, string database) {
    auto root = "source/" ~ ns ~ "/";
    string[] capabilities = ["rest", "health", "readiness", "metrics", "structured-logging"];
    string[] backends = ["memory"];
    if (kind == "webapp") capabilities ~= ["web-ui", "crud"];
    if (database != "memory") {
        capabilities ~= ["persistent-storage", "schema-migrations"];
        backends ~= "sqlite";
    }
    if (database == "postgres") backends ~= "postgres";
    JSONValue manifest = JSONValue([
        "schemaVersion": "0.1",
        "id": plan.name,
        "name": plan.name,
        "version": "0.1.0",
        "type": kind == "webapp" ? "web-application" : "service",
        "lifecycle": "standalone"
    ]);
    manifest["capabilities"] = JSONValue(capabilities);
    manifest["supportedDatabaseBackends"] = JSONValue(backends);
    manifest["defaultDatabaseBackend"] = JSONValue(database);
    JSONValue endpoints = JSONValue([
        "health": "/health", "readiness": "/ready", "metrics": "/metrics",
        "manifest": "/manifest", "items": "/api/v1/items"
    ]);
    if (kind == "webapp") endpoints["web"] = JSONValue("/");
    manifest["endpoints"] = endpoints;
    plan.files ~= PlannedFile("manifest/application.json", manifest.toPrettyString() ~ "\n");
    plan.files ~= PlannedFile(root ~ "infrastructure/operations/manifest.d", (q"END
module @MODULE@.infrastructure.operations.manifest;
import vibe.d;
import std.json : parseJSON;

enum applicationManifest = import("application.json");

void manifest(HTTPServerRequest req, HTTPServerResponse res) {
    res.headers["Cache-Control"] = "no-store";
    res.writeBody(applicationManifest, "application/json");
}

unittest {
    auto doc = parseJSON(applicationManifest);
    assert(doc["schemaVersion"].str == "0.1");
    assert(doc["id"].str.length > 0);
    assert(doc["endpoints"]["manifest"].str == "/manifest");
}
END").replace("@MODULE@", ns));
    foreach (ref file; plan.files) {
        if (file.path == "dub.sdl")
            file.content ~= "\nstringImportPaths \"manifest\"\n";
        if (file.path == root ~ "presentation/http/routes.d") {
            file.content = file.content.replace("import vibe.d;",
                "import vibe.d;\nimport " ~ ns ~ ".infrastructure.operations.manifest : manifest;");
            file.content = file.content.replace("    return router;",
                "    router.get(\"/manifest\", observed!(manifest, \"/manifest\")());\n    return router;");
        }
        if (file.path == "README.md")
            file.content ~= "\nApplication manifest: edit manifest/application.json before rebuilding. GET /manifest returns the embedded document; identity is a project slug, not an authenticated instance identity. Backend fields describe supported/default choices, not live configuration. Do not put credentials, hostnames or classified information into the public manifest. No automatic registration, trust assertion or platform dependency.\n";
    }
}
