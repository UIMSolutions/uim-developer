module uim.developer.scaffolding.neko;
import uim.developer.scaffolding.plan : ProjectPlan, PlannedFile;
import std.json : JSONValue, parseJSON;
import std.array : replace;

package void extendNeko(ref ProjectPlan plan, string ns) {
    auto root = "source/" ~ ns ~ "/";
    foreach (ref file; plan.files) {
        if (file.path == "manifest/application.json") {
            auto doc = parseJSON(file.content);
            doc["type"] = JSONValue("business-application");
            doc["profile"] = JSONValue("neko-standalone-0.1");
            doc["integration"] = JSONValue(["mode": "standalone",
                "platformRequired": "false", "contractVersion": "0.1"]);
            doc["integration"]["platformRequired"] = JSONValue(false);
            file.content = doc.toPrettyString() ~ "\n";
        }
        if (file.path == "README.md")
            file.content ~= "\n## Neko application profile\n\nStandalone Neko business application starter. No platform connection, registration, message broker or authentication is required or implemented. The integration contract describes the local HTTP surface only; it is not final AIS compliance. Replace the sample Item domain with your business model. See contracts/integration.json and docs/neko-integration.md.\n";
    }
    JSONValue contract = JSONValue(["schemaVersion":"0.1",
        "applicationId":plan.name, "transport":"http",
        "apiVersion":"v1", "mode":"standalone"]);
    contract["platformRequired"] = JSONValue(false);
    contract["endpoints"] = JSONValue([
        "manifest":"/manifest", "health":"/health", "readiness":"/ready",
        "metrics":"/metrics", "items":"/api/v1/items", "web":"/"]);
    plan.files ~= PlannedFile("contracts/integration.json", contract.toPrettyString() ~ "\n");
    plan.files ~= PlannedFile("docs/neko-integration.md", q"END
# Neko integration profile 0.1

This starter is a standalone application, not a platform client.
The embedded application manifest describes its public interfaces.
The integration contract is a local design artifact, not a registration request.
No outbound calls, event delivery, synchronization, authenticated instance identity
or final AIS conformance are implemented. Keep configuration and credentials outside
public metadata. Restrict HTTP access; the sample CRUD UI has no authentication.
A future federated profile must define trust, transport, offline semantics and
version compatibility before enabling platform connections.
END");
    plan.files ~= PlannedFile(root ~ "application/integration/envelope.d", (q"END
module @MODULE@.application.integration.envelope;
import std.uuid : randomUUID;
import std.exception : enforce;

/// Transport-neutral prototype metadata; no publisher or delivery guarantees.
struct EventMetadata {
    string eventId;
    string applicationId;
    string eventType;
    uint schemaVersion = 1;
    string correlationId;
}

EventMetadata newEventMetadata(string applicationId, string eventType, string correlationId) {
    enforce(applicationId.length && eventType.length && correlationId.length,
        "Event metadata requires application, type and correlation");
    return EventMetadata(randomUUID().toString(), applicationId, eventType, 1, correlationId);
}

unittest {
    import std.exception : assertThrown;
    auto first = newEventMetadata("example", "item.created", "request-1");
    auto second = newEventMetadata("example", "item.created", "request-1");
    assert(first.eventId != second.eventId);
    assert(first.schemaVersion == 1 && first.correlationId == "request-1");
    assertThrown(newEventMetadata("", "item.created", "request-1"));
}
END").replace("@MODULE@", ns));
}
