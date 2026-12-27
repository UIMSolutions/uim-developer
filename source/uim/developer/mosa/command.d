module uim.developer.mosa.command;
import uim.developer.cli.registry : CommandResult;
import std.json : JSONValue, JSONType, parseJSON;
import std.file : readText;
import std.algorithm : canFind;
import std.conv : to;
import std.regex : matchFirst, regex;

private JSONValue field(JSONValue obj, string key) {
    if (obj.type != JSONType.object) return JSONValue.init;
    auto p = key in obj.object;
    return p is null ? JSONValue.init : *p;
}

private bool nonEmpty(JSONValue value) {
    return value.type == JSONType.string && value.str.length != 0;
}

private bool checkObject(JSONValue value, string path, string[] keys, ref string[] errors) {
    if (value.type != JSONType.object) {
        errors ~= path ~ ": expected object";
        return false;
    }
    foreach (key; keys)
        if ((key in value.object) is null)
            errors ~= path ~ "." ~ key ~ ": missing property";
    foreach (key, ignored; value.object)
        if (!keys.canFind(key))
            errors ~= path ~ "." ~ key ~ ": unknown property";
    return true;
}

private void checkText(JSONValue value, string path, ref string[] errors) {
    if (!nonEmpty(value)) errors ~= path ~ ": expected non-empty string";
}

private void checkPattern(JSONValue value, string path, string pattern, ref string[] errors) {
    if (!nonEmpty(value) || matchFirst(value.str, regex(pattern)).empty)
        errors ~= path ~ ": invalid format";
}

private void checkEnum(JSONValue value, string path, string[] allowed, ref string[] errors) {
    if (value.type != JSONType.string || !allowed.canFind(value.str))
        errors ~= path ~ ": unsupported value";
}

private bool checkArray(JSONValue value, string path, ref string[] errors) {
    if (value.type == JSONType.array) return true;
    errors ~= path ~ ": expected array";
    return false;
}

private void checkChoices(JSONValue value, string path, string[] allowed,
                          bool requireItem, ref string[] errors) {
    if (!checkArray(value, path, errors)) return;
    if (requireItem && value.array.length == 0)
        errors ~= path ~ ": expected at least one item";
    string[] seen;
    foreach (i, item; value.array) {
        auto at = path ~ "[" ~ i.to!string ~ "]";
        checkEnum(item, at, allowed, errors);
        if (item.type == JSONType.string) {
            if (seen.canFind(item.str)) errors ~= at ~ ": duplicate item";
            seen ~= item.str;
        }
    }
}

private enum namePattern = r"^[a-z][a-z0-9]*(?:-[a-z0-9]+)*$";
private enum versionPattern = r"^[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.+-]+)?$";

/// Targeted structural checks against the Neko component contract v0.1.
/// Schema owner: neko-platform, revision 83b01e618b9df34d4ba3cb1505403a0ccb92f151,
/// docs/architecture/mosa/schemas/component.schema.json.
/// Not a general JSON Schema engine or a MOSA compliance assessment.
string[] inspectManifest(JSONValue root) {
    string[] errors;
    if (!checkObject(root, "$", ["apiVersion", "kind", "metadata", "spec"], errors))
        return errors;
    checkEnum(field(root, "apiVersion"), "$.apiVersion", ["architecture.neko/v1alpha1"], errors);
    checkEnum(field(root, "kind"), "$.kind", ["Component"], errors);
    auto metadata = field(root, "metadata");
    if (checkObject(metadata, "$.metadata", ["name", "version", "owner"], errors)) {
        checkPattern(field(metadata, "name"), "$.metadata.name", namePattern, errors);
        checkPattern(field(metadata, "version"), "$.metadata.version", versionPattern, errors);
        checkText(field(metadata, "owner"), "$.metadata.owner", errors);
    }
    auto spec = field(root, "spec");
    if (!checkObject(spec, "$.spec", ["responsibility", "type", "deploymentModes",
                                      "targetProfiles", "interfaces", "dependencies"], errors))
        return errors;
    checkText(field(spec, "responsibility"), "$.spec.responsibility", errors);
    checkEnum(field(spec, "type"), "$.spec.type",
              ["business-application", "platform-service", "library", "tool"], errors);
    checkChoices(field(spec, "deploymentModes"), "$.spec.deploymentModes",
                 ["standalone", "federated", "integrated"], false, errors);
    checkChoices(field(spec, "targetProfiles"), "$.spec.targetProfiles",
                 ["core", "integrated", "autonomous", "sovereign"], true, errors);
    auto interfaces = field(spec, "interfaces");
    if (checkArray(interfaces, "$.spec.interfaces", errors)) {
        foreach (i, item; interfaces.array) {
            auto path = "$.spec.interfaces[" ~ i.to!string ~ "]";
            if (!checkObject(item, path, ["name", "direction", "protocol", "contractVersion", "contract"], errors))
                continue;
            checkPattern(field(item, "name"), path ~ ".name", namePattern, errors);
            checkEnum(field(item, "direction"), path ~ ".direction", ["provided", "required"], errors);
            foreach (key; ["protocol", "contractVersion", "contract"])
                checkText(field(item, key), path ~ "." ~ key, errors);
        }
    }
    auto dependencies = field(spec, "dependencies");
    if (checkArray(dependencies, "$.spec.dependencies", errors)) {
        foreach (i, item; dependencies.array) {
            auto path = "$.spec.dependencies[" ~ i.to!string ~ "]";
            if (!checkObject(item, path, ["name", "kind", "required", "versionConstraint"], errors))
                continue;
            checkPattern(field(item, "name"), path ~ ".name", namePattern, errors);
            checkEnum(field(item, "kind"), path ~ ".kind",
                      ["library", "runtime-service", "infrastructure"], errors);
            auto required = field(item, "required");
            if (required.type != JSONType.true_ && required.type != JSONType.false_)
                errors ~= path ~ ".required: expected boolean";
            checkText(field(item, "versionConstraint"), path ~ ".versionConstraint", errors);
        }
    }
    return errors;
}

CommandResult mosaCommand(string[] args) {
    if (args.length != 2 || args[0] != "inspect")
        return CommandResult(2, "", "Usage: uim mosa inspect <manifest.json>\n");
    try {
        auto errors = inspectManifest(parseJSON(readText(args[1])));
        if (errors.length == 0)
            return CommandResult(0, "Structural manifest inspection passed. Full schema and evidence validation not performed.\n", "");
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
    foreach (fieldName, replacement; [
        "targetProfiles": "[\"unknown\"]",
        "deploymentModes": "[\"standalone\",\"standalone\"]",
        "interfaces": "[{}]",
        "dependencies": "[{\"name\":\"example-library\",\"kind\":\"library\",\"required\":\"true\",\"versionConstraint\":\"1.0\"}]",
        "type": "\"invalid\""
    ]) {
        auto invalid = parseJSON(valid.toString());
        invalid["spec"][fieldName] = parseJSON(replacement);
        assert(inspectManifest(invalid).length > 0, fieldName);
    }
    auto invalid = parseJSON(valid.toString());
    invalid["metadata"]["name"] = JSONValue("INVALID");
    assert(inspectManifest(invalid).length > 0);
    invalid = parseJSON(valid.toString());
    invalid["metadata"]["extra"] = JSONValue("unexpected");
    assert(inspectManifest(invalid).length > 0);
    auto detailed = parseJSON(valid.toString());
    detailed["spec"]["interfaces"] = parseJSON(
        q"JSON
[{"name":"catalog-api","direction":"provided","protocol":"REST","contractVersion":"1","contract":"contracts/catalog.json"}]
JSON");
    detailed["spec"]["dependencies"] = parseJSON(
        q"JSON
[{"name":"foundation","kind":"library","required":true,"versionConstraint":"1.0"}]
JSON");
    assert(inspectManifest(detailed).length == 0);
    assert(mosaCommand([]).exitCode == 2);
}
