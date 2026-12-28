module uim.developer.codegen.request;

import uim.developer.cli.registry : CommandResult;
import uim.developer.scaffolding.plan : PlannedFile, ProjectPlan, validProjectName;
import std.array : replace;
import std.exception : enforce;

/// The generated dependency is opt-in and pinned to the reviewed stable release.
enum jsonRequestDependency = "dependency \"uim-foundation:json\" version=\"0.3.0\"";

PlannedFile renderJsonRequest(string project) {
    enforce(validProjectName(project), "Invalid project name");
    auto ns = "project_" ~ project.replace("-", "_");
    auto code = (q"END
module @NS@.presentation.http.jsonrequest;

import std.json : JSONValue, JSONType;
import std.exception : enforce;
import vibe.http.server : HTTPServerRequest;
import vibe.core.stream : InputStream;
import uim.foundation.json.codec : tryParseDocument;

enum size_t defaultJsonBytes = 1_048_576;
enum size_t defaultJsonDepth = 64;

/// Transport-level result only. No exception messages or request data cross this boundary.
enum JsonRequestStatus {
    ok,
    unsupportedMediaType,
    tooLarge,
    invalidFraming,
    bodyReadFailed,
    invalidJson,
    invalidFields
}

private string trimOWS(string value) {
    while (value.length && (value[0] == ' ' || value[0] == '\t')) value = value[1 .. $];
    while (value.length && (value[$-1] == ' ' || value[$-1] == '\t')) value = value[0 .. $-1];
    return value;
}

private bool asciiEquals(string value, string lowercase) {
    import std.ascii : toLower;
    if (value.length != lowercase.length) return false;
    foreach (i, c; lowercase)
        if (toLower(value[i]) != c) return false;
    return true;
}

/// Deliberately narrow contract: application/json, optional UTF-8 charset, no compression.
private bool supportsJson(string mediaType, string encoding) {
    import std.array : split;
    if (encoding.length && !asciiEquals(trimOWS(encoding), "identity")) return false;
    auto parts = mediaType.split(";");
    if (!parts.length || parts.length > 2 || !asciiEquals(trimOWS(parts[0]), "application/json"))
        return false;
    if (parts.length == 1) return true;
    auto parameter = parts[1].split("=");
    if (parameter.length != 2 || !asciiEquals(trimOWS(parameter[0]), "charset")) return false;
    auto charset = trimOWS(parameter[1]);
    return asciiEquals(charset, "utf-8") || asciiEquals(charset, "\"utf-8\"");
}

/// Content-Length is only an early rejection hint. The stream is always bounded independently.
private JsonRequestStatus checkLength(string value, size_t limit) {
    value = trimOWS(value);
    if (!value.length) return JsonRequestStatus.invalidFraming;
    size_t number;
    bool tooLarge;
    foreach (char c; value) {
        if (c < '0' || c > '9') return JsonRequestStatus.invalidFraming;
        if (tooLarge) continue;
        auto digit = cast(size_t)(c - '0');
        if (number > limit / 10 || (number == limit / 10 && digit > limit % 10))
            tooLarge = true;
        else number = number * 10 + digit;
    }
    return tooLarge ? JsonRequestStatus.tooLarge : JsonRequestStatus.ok;
}

/// Retains at most limit body bytes; handles streaming bodies without declared length.
private JsonRequestStatus readBody(InputStream stream, size_t limit, ref string text) {
    import std.algorithm : min;
    if (stream is null) return JsonRequestStatus.invalidJson;
    ubyte[4096] buffer;
    ubyte[] bytes;
    try {
        while (!stream.empty) {
            ulong known = stream.leastSize;
            if (known == 0) return JsonRequestStatus.bodyReadFailed;
            if (known > limit - bytes.length) return JsonRequestStatus.tooLarge;
            auto chunk = cast(size_t)min(known, cast(ulong)buffer.length);
            stream.read(buffer[0 .. chunk]);
            bytes ~= buffer[0 .. chunk];
        }
    } catch (Exception) {
        return JsonRequestStatus.bodyReadFailed;
    }
    text = cast(string)bytes.idup;
    return JsonRequestStatus.ok;
}

/// Use once, before req.json, req.form or another body consumer.
/// Limits can be reduced, not disabled. Invalid configuration is a caller error.
/// Output is unchanged on every rejected request.
JsonRequestStatus readJsonRequest(HTTPServerRequest req, ref JSONValue output,
    size_t maxBytes = defaultJsonBytes, size_t maxDepth = defaultJsonDepth) {
    enforce(req !is null && maxBytes > 0 && maxBytes <= defaultJsonBytes
        && maxDepth > 0 && maxDepth <= defaultJsonDepth, "Invalid JSON request configuration");
    // Header syntax/framing is first validated by the HTTP server.
    if (!supportsJson(req.headers.get("Content-Type", ""), req.headers.get("Content-Encoding", "")))
        return JsonRequestStatus.unsupportedMediaType;
    if (auto declared = "Content-Length" in req.headers) {
        auto check = checkLength(*declared, maxBytes);
        if (check != JsonRequestStatus.ok) return check;
    }
    string text;
    auto read = readBody(req.bodyReader, maxBytes, text);
    if (read != JsonRequestStatus.ok) return read;
    JSONValue parsed;
    if (!tryParseDocument(text, parsed, maxBytes, maxDepth) || parsed.type != JSONType.object)
        return JsonRequestStatus.invalidJson;
    output = parsed;
    return JsonRequestStatus.ok;
}

/// Pass only a generated or equivalently strict, side-effect-free transport codec.
/// Domain validation, authorization and HTTP error mapping remain separate.
JsonRequestStatus decodeJsonRequest(alias decode, T)(HTTPServerRequest req, ref T output,
    size_t maxBytes = defaultJsonBytes, size_t maxDepth = defaultJsonDepth) {
    JSONValue parsed;
    auto status = readJsonRequest(req, parsed, maxBytes, maxDepth);
    if (status != JsonRequestStatus.ok) return status;
    try {
        T decoded = decode(parsed);
        output = decoded;
        return JsonRequestStatus.ok;
    } catch (Exception) {
        return JsonRequestStatus.invalidFields;
    }
}

unittest {
    import vibe.http.server : createTestHTTPServerRequest;
    import vibe.http.common : HTTPMethod;
    import vibe.inet.url : URL;
    import vibe.stream.memory : createMemoryStream;
    import std.exception : assertThrown;
    auto request(string text, string type = "application/json") {
        auto req = createTestHTTPServerRequest(URL("http://localhost/"), HTTPMethod.POST,
            createMemoryStream(cast(ubyte[])text.dup));
        req.headers["Content-Type"] = type;
        return req;
    }
    auto output = JSONValue("unchanged");
    assert(readJsonRequest(request("{}"), output, 2) == JsonRequestStatus.ok);
    assert(output.type == JSONType.object);
    output = JSONValue("unchanged");
    assert(readJsonRequest(request("{} "), output, 2) == JsonRequestStatus.tooLarge);
    assert(readJsonRequest(request("[]"), output) == JsonRequestStatus.invalidJson);
    assert(readJsonRequest(request("{"), output) == JsonRequestStatus.invalidJson);
    assert(readJsonRequest(request("{\"x\":{\"y\":1}}"), output, 100, 1) == JsonRequestStatus.invalidJson);
    assert(readJsonRequest(request("{\"x\":\"\xff\"}"), output) == JsonRequestStatus.invalidJson);
    assert(readJsonRequest(request("{}", "text/plain"), output) == JsonRequestStatus.unsupportedMediaType);
    assert(readJsonRequest(request("{}", "application/json; charset=utf-16"), output) == JsonRequestStatus.unsupportedMediaType);
    auto encoded = request("{}");
    encoded.headers["Content-Encoding"] = "gzip";
    assert(readJsonRequest(encoded, output) == JsonRequestStatus.unsupportedMediaType);
    auto huge = request("{}");
    huge.headers["Content-Length"] = "999999999999999999999999999999";
    assert(readJsonRequest(huge, output) == JsonRequestStatus.tooLarge);
    assert(output.str == "unchanged");
    assertThrown(readJsonRequest(request("{}"), output, 0));
    assert(readJsonRequest(request("{}", "Application/JSON ; charset = \"UTF-8\""), output) == JsonRequestStatus.ok);
}
END").replace("@NS@", ns);
    return PlannedFile("source/" ~ ns ~ "/presentation/http/jsonrequest.d", code);
}

/// Apply only to newly planned HTTP projects. Never alter an existing manifest.
void extendJsonRequests(ref ProjectPlan plan) {
    bool found;
    foreach (ref file; plan.files) {
        if (file.path != "dub.sdl") continue;
        file.content ~= "\n" ~ jsonRequestDependency ~ "\n";
        found = true;
        break;
    }
    enforce(found, "Missing planned DUB manifest");
    plan.files ~= renderJsonRequest(plan.name);
}

/// Shared preflight for opt-in request presentation modules.
package void requireJsonRequestProject() {
    import uim.developer.codegen.writer : pathEntryExists;
    import std.file : isSymlink, isFile, readText;
    import std.string : splitLines, strip;
    enforce(pathEntryExists("dub.sdl") && !isSymlink("dub.sdl") && isFile("dub.sdl"),
        "Expected generated project");
    bool hasDependency;
    foreach (line; readText("dub.sdl").splitLines)
        if (line.strip == jsonRequestDependency) hasDependency = true;
    enforce(hasDependency, "Add this exact dependency to dub.sdl first: " ~ jsonRequestDependency);
}

/// Add the module to an existing project after the user explicitly adds its dependency.
CommandResult generateRequestValidation(string[] args) {
    enum usage = "Usage: uim generate request --project <slug> [--dry-run]\n";
    import uim.developer.codegen.writer : pathEntryExists, writeEntity;
    string project;
    bool dryRun;
    for (size_t i; i < args.length; ++i) {
        if (args[i] == "--dry-run" && !dryRun) dryRun = true;
        else if (args[i] == "--project" && !project.length && i + 1 < args.length)
            project = args[++i];
        else return CommandResult(2, "", usage);
    }
    if (!validProjectName(project)) return CommandResult(2, "", usage);
    auto file = renderJsonRequest(project);
    if (dryRun)
        return CommandResult(0, "Required in dub.sdl: " ~ jsonRequestDependency ~ "\n" ~ file.path ~ "\n\n" ~ file.content, "");
    try {
        requireJsonRequestProject();
        enforce(!pathEntryExists(file.path), "JSON request module already exists: " ~ file.path);
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}

unittest {
    import std.algorithm : canFind;
    auto file = renderJsonRequest("sample-app");
    assert(file.path == "source/project_sample_app/presentation/http/jsonrequest.d");
    assert(file.content.canFind("uim.foundation.json.codec : tryParseDocument"));
    assert(generateRequestValidation(["--project", "sample-app", "--dry-run"]).exitCode == 0);
    assert(generateRequestValidation(["--project", "../escape"]).exitCode == 2);
    assert(generateRequestValidation(["--project", "sample", "--dry-run", "--dry-run"]).exitCode == 2);
}
