module uim.developer.scaffolding.observability;
import uim.developer.scaffolding.plan : ProjectPlan, PlannedFile;
import std.array : replace;

package void extendObservability(ref ProjectPlan plan, string ns) {
    auto root = "source/" ~ ns ~ "/";
    plan.files ~= PlannedFile(root ~ "infrastructure/operations/telemetry.d", (q"END
module @MODULE@.infrastructure.operations.telemetry;
import vibe.d;
import core.atomic : atomicOp, atomicLoad;
import std.uuid : randomUUID;
import std.datetime.stopwatch : StopWatch;
import std.conv : to;
import std.stdio : stderr;
import std.json : JSONValue;

private shared ulong completed;
private shared ulong failed;
private shared ulong durationMs;

bool validCorrelationId(string id) pure nothrow @nogc {
    if (!id.length || id.length > 64) return false;
    foreach (c; id)
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
              (c >= '0' && c <= '9') || c == '-' || c == '_')) return false;
    return true;
}

private void logRequest(string id, string route, int status, ulong elapsed) {
    // No headers, query strings, bodies, identifiers from URLs, or exceptions.
    try {
        JSONValue record = JSONValue(["event": "http_request",
            "correlation_id": id, "route": route]);
        record["status"] = JSONValue(status);
        record["duration_ms"] = JSONValue(elapsed);
        stderr.writeln(record.toString());
    } catch (Exception) {}
}

/// Wrap registered handlers; unmatched requests and framework-level failures
/// before dispatch are outside this baseline's instrumentation.
void function(HTTPServerRequest, HTTPServerResponse) observed(
    alias handler, string route)() {
    return function void(HTTPServerRequest req, HTTPServerResponse res) {
        auto id = req.headers.get("X-Correlation-ID", "");
        if (!validCorrelationId(id)) id = randomUUID().toString();
        res.headers["X-Correlation-ID"] = id;
        StopWatch watch;
        watch.start();
        int status = 500;
        scope(exit) {
            watch.stop();
            auto elapsed = cast(ulong) watch.peek.total!"msecs";
            atomicOp!"+="(completed, 1UL);
            atomicOp!"+="(durationMs, elapsed);
            if (status >= 500) atomicOp!"+="(failed, 1UL);
            logRequest(id, route, status, elapsed);
        }
        handler(req, res);
        status = res.statusCode;
    };
}

void metrics(HTTPServerRequest req, HTTPServerResponse res) {
    res.headers["Cache-Control"] = "no-store";
    string body = "# TYPE uim_http_handlers_completed_total counter\n"
        ~ "uim_http_handlers_completed_total " ~ atomicLoad(completed).to!string ~ "\n"
        ~ "# TYPE uim_http_handler_errors_total counter\n"
        ~ "uim_http_handler_errors_total " ~ atomicLoad(failed).to!string ~ "\n"
        ~ "# TYPE uim_http_handler_duration_milliseconds_total counter\n"
        ~ "uim_http_handler_duration_milliseconds_total " ~ atomicLoad(durationMs).to!string ~ "\n";
    res.writeBody(body, "text/plain; version=0.0.4; charset=utf-8");
}

unittest {
    assert(validCorrelationId("test_123-ABC"));
    assert(!validCorrelationId(""));
    assert(!validCorrelationId("bad\nid"));
    assert(!validCorrelationId("bad/id"));
}
END").replace("@MODULE@", ns));
    foreach (ref file; plan.files) {
        if (file.path == root ~ "presentation/http/routes.d" ||
            file.path == root ~ "presentation/web/pages.d") {
            file.content = file.content.replace("import vibe.d;",
                "import vibe.d;\nimport " ~ ns ~ ".infrastructure.operations.telemetry : observed, metrics;");
            // Explicit allowlist of generated handlers and constant route labels.
            foreach (entry; [
                ["health","/health"], ["ready","/ready"], ["items","/api/v1/items"],
                ["dashboard","/"], ["newItem","/items/new"], ["detail","/items/:id"],
                ["confirmDelete","/items/:id/delete"], ["create","/items/create"],
                ["update","/items/update"], ["remove","/items/delete"],
                ["css","/assets/tabler.min.css"], ["js","/assets/tabler.min.js"]]) {
                file.content = file.content.replace("&" ~ entry[0] ~ ");",
                    "observed!(" ~ entry[0] ~ ", \"" ~ entry[1] ~ "\")());");
            }
            if (file.path == root ~ "presentation/http/routes.d")
                file.content = file.content.replace("    return router;",
                    "    router.get(\"/metrics\", &metrics);\n    return router;");
        }
        if (file.path == "README.md")
            file.content ~= "\nObservability: registered handlers emit JSON events to stderr and return X-Correlation-ID. /metrics exposes aggregate process-local counters (not instrumented itself). No request bodies, raw URLs or credentials logged. Restrict metrics access at deployment; no authentication in demo. Counters reset on restart; framework-level failures outside handlers are not counted.\n";
    }
}
