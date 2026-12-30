module uim.developer.codegen.readendpoint;

import uim.developer.cli.registry : CommandResult;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import uim.developer.codegen.read : ReadAdapterSpec, parseReadAdapterArguments,
    requireReadPrerequisites, renderReadAdapter;
import uim.developer.modeling.entity : validIdentifier;
import uim.foundation.strings.lower : lower;
import std.array : replace;
import std.exception : enforce;

// The generator and generated runtime share exactly the same route grammar.
import uim.foundation.core.datatypes.identifiers.helper : isValidId;
import std.string : split;
private enum readPathValidator = "/// Static path segments and exactly one terminal :id placeholder.\n/// No wildcards, extra variables, percent escapes, dot segments or empty parts.\nprivate bool validReadPath(string path) {\n    if (!path.length || path.length > 512) return false;\n    auto parts = path.split(\"/\");\n    if (parts.length < 3 || parts[0] != \"\" || parts[$-1] != \":id\") return false;\n    foreach (segment; parts[1 .. $-1])\n        if (!isValidId(segment)) return false;\n    return true;\n}";
mixin(readPathValidator);
package bool isReadRoute(string path) { return validReadPath(path); }

/// Shared once per project; all generated bindings use this composition.
PlannedFile renderReadEndpointCore(string project) {
    enforce(validProjectName(project), "Invalid project name");
    auto ns = "project_" ~ project.replace("-", "_");
    auto code = (q"END
module @NS@.presentation.http.httpreadendpoint;

import @NS@.presentation.http.httpkey : tryParseHttpKey;
import @NS@.presentation.http.httpproblem : HttpProblemKind, writeHttpProblem;
import uim.foundation.core.datatypes.identifiers.helper : isValidId;
import std.exception : enforce;
import std.string : split;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;

/// Must be built per request from trusted caller identity and tenant scope.
/// Never store or reuse a caller-specific context globally.
struct ReadEndpointContext(Service, Key) {
    Service service;
    bool delegate(Key) authorize;
}

/// Returns false for a denied request; true requires both context members.
/// Caller implements authentication, tenant isolation and entitlement checks.
/// Do not retrieve the target record, write a response or mutate request params.
alias ReadEndpointResolver(Service, Key) =
    bool delegate(HTTPServerRequest, out ReadEndpointContext!(Service, Key));

@PATH_VALIDATOR@

/// Explicitly register GET only (URLRouter may provide HEAD fallback).
/// Caller owns route conflict detection and the trusted resolver.
/// No route is activated merely by generating or importing a module.
void registerReadEndpoint(Service, Key, alias writeRead)(URLRouter router, string path,
    ReadEndpointResolver!(Service, Key) resolve) {
    enforce(router !is null && resolve !is null, "Router and request context resolver required");
    enforce(validReadPath(path), "Expected static path with terminal :id");
    router.get(path, (HTTPServerRequest req, HTTPServerResponse res) {
        ReadEndpointContext!(Service, Key) context;
        // Capture the router-supplied value before calling application policy.
        auto segment = req.params.get("id", "");
        bool allowed, resolved;
        try {
            allowed = resolve(req, context);
            resolved = true;
        } catch (Exception) {
            // No internal diagnostic or untrusted input is reflected.
        }
        // Write outside the catch; never attempt a second response on failure.
        if (!resolved) {
            writeHttpProblem(res, HttpProblemKind.internalError);
            return;
        }
        if (!allowed) {
            writeHttpProblem(res, HttpProblemKind.forbidden);
            return;
        }
        if (context.service is null || context.authorize is null) {
            writeHttpProblem(res, HttpProblemKind.internalError);
            return;
        }
        Key key;
        if (!tryParseHttpKey(segment, key)) {
            writeHttpProblem(res, HttpProblemKind.invalidFields);
            return;
        }
        // The existing read adapter checks object permission before lookup
        // and serializes only the explicitly selected fields.
        writeRead(res, context.service, key, context.authorize);
    });
}

unittest {
    assert(validReadPath("/api/materials/:id"));
    assert(validReadPath("/v1.0/Stock_2/:id"));
    foreach (path; ["", "/:id", "api/materials/:id", "/api//:id", "/api/:id/",
        "/api/:other", "/api/:tenant/:id", "/api/*/:id", "/api/../:id",
        "/api/%61/:id", "/api/stock/:id?x=1", "/api\\stock/:id", "/api/.hidden/:id"]) {
        assert(!validReadPath(path));
    }
}
END").replace("@NS@", ns).replace("@PATH_VALIDATOR@", readPathValidator);
    return PlannedFile("source/" ~ ns ~ "/presentation/http/httpreadendpoint.d", code);
}

/// Thin binding; no duplicated key parsing, policy, projection or error mapping.
PlannedFile renderReadEndpoint(string project, string entity) {
    enforce(validProjectName(project), "Invalid project name");
    enforce(validIdentifier(entity) && entity[0] >= 'A' && entity[0] <= 'Z',
        "Invalid entity name");
    auto ns = "project_" ~ project.replace("-", "_");
    auto leaf = lower(entity);
    auto code = (q"END
module @NS@.presentation.http.readendpoint_@LEAF@;

import @NS@.domain.repositories.repository_@LEAF@ : @ENTITY@Key;
import @NS@.application.usecases.manage_@LEAF@ : @ENTITY@UseCases;
import @NS@.presentation.http.read_@LEAF@ : write@ENTITY@Read;
import @NS@.presentation.http.httpreadendpoint : ReadEndpointContext, ReadEndpointResolver,
    registerReadEndpoint;
import vibe.http.router : URLRouter;

alias @ENTITY@ReadContext = ReadEndpointContext!(@ENTITY@UseCases, @ENTITY@Key);
alias @ENTITY@ReadResolver = ReadEndpointResolver!(@ENTITY@UseCases, @ENTITY@Key);

/// Application composition root must choose a route and trusted per-request resolver.
void register@ENTITY@ReadEndpoint(URLRouter router, string path, @ENTITY@ReadResolver resolve) {
    registerReadEndpoint!(@ENTITY@UseCases, @ENTITY@Key, write@ENTITY@Read)(router, path, resolve);
}
END").replace("@NS@", ns).replace("@LEAF@", leaf).replace("@ENTITY@", entity);
    return PlannedFile("source/" ~ ns ~ "/presentation/http/readendpoint_" ~ leaf ~ ".d", code);
}

/// Shared preflight for endpoint generation and its documentation.
package void requireReadEndpointInputs(ReadAdapterSpec spec, PlannedFile read) {
    import uim.developer.codegen.writer : pathEntryExists;
    import uim.developer.codegen.key : renderHttpKey;
    import std.file : isSymlink, isFile, readText;
    requireReadPrerequisites(spec);
    enforce(pathEntryExists(read.path) && !isSymlink(read.path) && isFile(read.path)
        && readText(read.path) == read.content, "Missing or noncanonical prerequisite: " ~ read.path);
    auto keyRuntime = renderHttpKey(spec.project);
    enforce(pathEntryExists(keyRuntime.path) && !isSymlink(keyRuntime.path) && isFile(keyRuntime.path),
        "Missing or noncanonical prerequisite: " ~ keyRuntime.path);
    auto keySource = readText(keyRuntime.path);
    // Existing scalar-only projects remain compatible without rewriting
    // their shared module. Composite routes need an explicit reviewed upgrade.
    enforce(keySource == keyRuntime.content ||
        (spec.keys.length == 1 && keySource == renderHttpKey(spec.project, false).content),
        "Missing or noncanonical HTTP key runtime; composite keys require v1: " ~ keyRuntime.path);
}

package void requireExistingReadEndpoint(ReadAdapterSpec spec) {
    import uim.developer.codegen.writer : pathEntryExists;
    import std.file : isSymlink, isFile, readText;
    requireReadEndpointInputs(spec, renderReadAdapter(spec.project, spec.model, spec.keys, spec.exposed));
    foreach (file; [renderReadEndpointCore(spec.project), renderReadEndpoint(spec.project, spec.model.name)])
        enforce(pathEntryExists(file.path) && !isSymlink(file.path) && isFile(file.path)
            && readText(file.path) == file.content, "Missing or noncanonical prerequisite: " ~ file.path);
}

CommandResult generateReadEndpoint(string[] args) {
    enum usage = "Usage: uim generate read-endpoint <Name> --project <slug> --field name:type ... --expose field ... [--key field | --keys field,field,...] [--dry-run]\n";
    import uim.developer.codegen.writer : pathEntryExists, writeEntity;
    import std.file : isSymlink, isFile, readText;
    if (!args.length) return CommandResult(2, "", usage);
    ReadAdapterSpec spec;
    PlannedFile file, core, read;
    try {
        spec = parseReadAdapterArguments(args);
        // Validate and reconstruct the exact existing read adapter, including
        // explicit public field selection. No default exposure is inferred.
        read = renderReadAdapter(spec.project, spec.model, spec.keys, spec.exposed);
        file = renderReadEndpoint(spec.project, spec.model.name);
        core = renderReadEndpointCore(spec.project);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    if (spec.dryRun)
        return CommandResult(0, "Requires matching canonical read adapter, projection and HTTP key runtime\n"
            ~ (spec.keys.length > 1 ? "Composite keys require the v1 composite-capable httpkey.d runtime\n" : "")
            ~ core.path ~ " (create or reuse)\n\n" ~ core.content ~ "\n"
            ~ file.path ~ " (create)\n\n" ~ file.content, "");
    try {
        enforce(!pathEntryExists(file.path), "Read endpoint already exists: " ~ file.path);
        bool reuseCore = pathEntryExists(core.path);
        requireReadEndpointInputs(spec, read);
        if (reuseCore)
            enforce(!isSymlink(core.path) && isFile(core.path) && readText(core.path) == core.content,
                "Endpoint runtime differs from canonical version");
        // Preflight all destination and prerequisite paths before either write.
        if (!reuseCore) writeEntity(core);
        writeEntity(file);
        return CommandResult(0, (reuseCore ? "Reused " : "Created ") ~ core.path ~ "\nCreated " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}

unittest {
    import std.algorithm : canFind;
    import std.exception : assertThrown;
    auto file = renderReadEndpoint("material-management", "Material");
    assert(file.path == "source/project_material_management/presentation/http/readendpoint_material.d");
    assert(file.content.canFind("registerReadEndpoint!(MaterialUseCases, MaterialKey, writeMaterialRead)"));
    assert(!file.content.canFind("router.get("));
    assertThrown(renderReadEndpoint("../escape", "Material"));
    assertThrown(renderReadEndpoint("sample", "bad"));
    auto runtime = renderReadEndpointCore("sample");
    assert(runtime.content.canFind("tryParseHttpKey(segment, key)") && runtime.content.canFind("resolve(req, context)"));
    assert(runtime.content.canFind("router.get(path") && !runtime.content.canFind("router.post("));
    assert(generateReadEndpoint(["Material", "--project", "sample", "--field", "id:UUID",
        "--expose", "id", "--dry-run"]).exitCode == 0);
    assert(generateReadEndpoint(["Material", "--project", "sample", "--field", "id:UUID",
        "--dry-run"]).exitCode == 2);
}

unittest {
    assert(generateReadEndpoint(["Stock", "--project", "sample", "--field", "plant:string",
        "--field", "number:long", "--keys", "number,plant", "--expose", "plant", "--dry-run"]).exitCode == 2);
    assert(generateReadEndpoint(["Stock", "--project", "sample", "--field", "plant:string",
        "--field", "number:long", "--keys", "plant,number", "--expose", "plant", "--dry-run"]).exitCode == 0);
}
