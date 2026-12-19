module uim.developer.mosa.command;
import uim.developer.cli.registry : CommandResult;
import std.json : JSONValue, JSONType, parseJSON;
import std.file : readText;

private JSONValue field(JSONValue obj, string key) {
    if (obj.type != JSONType.object) return JSONValue.init;
    auto p = key in obj.object;
    return p is null ? JSONValue.init : *p;
}

private bool nonEmpty(JSONValue value) {
    return value.type == JSONType.string && value.str.length != 0;
}

/// Preliminary manifest inspection, not full JSON Schema validation.
string[] inspectManifest(JSONValue root) {
    string[] errors;
    auto api = field(root, "apiVersion");
    auto kind = field(root, "kind");
    if (api.type != JSONType.string || api.str != "architecture.neko/v1alpha1")
        errors ~= "Unsupported apiVersion";
    if (kind.type != JSONType.string || kind.str != "Component")
        errors ~= "Expected Component kind";
    auto metadata = field(root, "metadata");
    foreach (key; ["name", "version", "owner"])
        if (!nonEmpty(field(metadata, key))) errors ~= "Missing metadata." ~ key;
    auto spec = field(root, "spec");
    foreach (key; ["responsibility", "type"])
        if (!nonEmpty(field(spec, key))) errors ~= "Missing spec." ~ key;
    foreach (key; ["deploymentModes", "targetProfiles", "interfaces", "dependencies"])
        if (field(spec, key).type != JSONType.array) errors ~= "Expected array spec." ~ key;
    auto profiles = field(spec, "targetProfiles");
    if (profiles.type == JSONType.array && profiles.array.length == 0)
        errors ~= "Expected at least one target profile";
    return errors;
}

CommandResult mosaCommand(string[] args) {
    if (args.length != 2 || args[0] != "inspect")
        return CommandResult(2, "", "Usage: uim mosa inspect <manifest.json>\n");
    try {
        auto errors = inspectManifest(parseJSON(readText(args[1])));
        if (errors.length == 0)
            return CommandResult(0, "Preliminary manifest inspection passed. Full schema and evidence validation not performed.\n", "");
        string report;
        foreach (error; errors) report ~= error ~ "\n";
        return CommandResult(1, "", report);
    } catch (Exception e) {
        return CommandResult(2, "", "Cannot inspect manifest: " ~ e.msg ~ "\n");
    }
}

unittest {
    auto valid = parseJSON(q"JSON
{"apiVersion":"architecture.neko/v1alpha1","kind":"Component","metadata":{"name":"example","version":"0.1.0","owner":"team"},"spec":{"responsibility":"Example","type":"library","deploymentModes":[],"targetProfiles":["core"],"interfaces":[],"dependencies":[]}}
JSON");
    assert(inspectManifest(valid).length == 0);
    assert(inspectManifest(parseJSON("{}")).length > 0);
    assert(inspectManifest(parseJSON("[]")).length > 0);
    assert(mosaCommand([]).exitCode == 2);
}
