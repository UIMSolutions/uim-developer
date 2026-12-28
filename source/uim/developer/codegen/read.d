module uim.developer.codegen.read;

import uim.developer.modeling.entity;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import uim.developer.cli.registry : CommandResult;
import uim.foundation.strings.lower : lower;
import std.algorithm : canFind;
import std.array : replace;
import std.exception : enforce;

/// Generate one read-only presentation function. No default field exposure,
/// key parsing, authentication, route registration or collection fetch.
PlannedFile renderReadAdapter(string project, EntityModel model, string key, string[] exposedFields) {
    enforce(validProjectName(project), "Invalid project name");
    validate(model);
    enforce(exposedFields.length > 0 && exposedFields.length <= model.fields.length,
        "Explicitly select one or more public fields with --expose");
    bool keyFound;
    foreach (field; model.fields) {
        if (field.name != key) continue;
        keyFound = [DataType.string_, DataType.int_, DataType.uint_, DataType.long_,
            DataType.ulong_, DataType.uuid].canFind(field.type);
    }
    enforce(keyFound, "Expected a supported repository key field");
    string[] seen;
    string encode;
    foreach (name; exposedFields) {
        enforce(!seen.canFind(name), "Duplicate exposed field: " ~ name);
        seen ~= name;
        bool found;
        foreach (field; model.fields) {
            if (field.name != name) continue;
            enforce(field.type != DataType.dateTime, "SysTime JSON contract not yet supported");
            found = true;
            encode ~= "    result[\"" ~ name ~ "\"] = encodeField(item." ~ name ~ ");\n";
            break;
        }
        enforce(found, "Unknown exposed field: " ~ name);
    }
    auto ns = "project_" ~ project.replace("-", "_");
    auto leaf = lower(model.name);
    auto code = (q"END
module @NS@.presentation.http.read_@LEAF@;

import @NS@.domain.entities.entity_@LEAF@ : @ENTITY@;
import @NS@.domain.repositories.repository_@LEAF@ : @ENTITY@Key;
import @NS@.application.usecases.manage_@LEAF@ : @ENTITY@UseCases;
import @NS@.presentation.http.jsoncore : encodeField;
import @NS@.presentation.http.httpproblem : HttpProblemKind, writeHttpProblem;
import uim.foundation.json.codec : serializeDocument;
import std.json : JSONValue;
import std.exception : enforce;
import vibe.http.server : HTTPServerResponse;

alias @ENTITY@ReadPolicy = bool delegate(@ENTITY@Key);

private JSONValue publicDocument(@ENTITY@ item) {
    JSONValue[string] fields;
    JSONValue result = JSONValue(fields);
@ENCODE@    return result;
}

/// Call with an already parsed key, an authenticated caller's key-level
/// authorization policy, and a repository scoped to that caller/tenant.
/// No default allow policy. The policy must check access BEFORE the lookup.
/// This function is not authentication or a substitute for repository isolation.
/// Call before committing the response; do not retry failed response writes.
void write@ENTITY@Read(HTTPServerResponse res, @ENTITY@UseCases service,
    @ENTITY@Key key, @ENTITY@ReadPolicy authorize) {
    enforce(res !is null, "Response required");
    HttpProblemKind failure = HttpProblemKind.internalError;
    bool ok;
    string body;
    try {
        if (service !is null && authorize !is null) {
            if (!authorize(key)) failure = HttpProblemKind.forbidden;
            else {
                @ENTITY@ item;
                if (!service.find(key, item)) failure = HttpProblemKind.notFound;
                else if (item.@KEY@ == key) {
                    body = serializeDocument(publicDocument(item));
                    // Cap serialized output, not peak allocation. Source field
                    // sizes must also be bounded by application/repository rules.
                    ok = body.length <= 1_048_576;
                }
            }
        }
    } catch (Exception) {
        // Do not reflect policy, repository or serialization diagnostics.
        failure = HttpProblemKind.internalError;
    }
    if (!ok) {
        writeHttpProblem(res, failure);
        return;
    }
    res.statusCode = 200;
    res.headers["Cache-Control"] = "no-store";
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.writeBody(body, "application/json");
}
END").replace("@NS@", ns).replace("@LEAF@", leaf).replace("@ENTITY@", model.name)
    .replace("@KEY@", key).replace("@ENCODE@", encode);
    return PlannedFile("source/" ~ ns ~ "/presentation/http/read_" ~ leaf ~ ".d", code);
}

/// Shared input for the read adapter and its endpoint binding. The same
/// renderer validates the identity and explicit public projection in both.
package struct ReadAdapterSpec {
    EntityModel model;
    string project;
    string key = "id";
    string[] exposed;
    bool dryRun;
}

package ReadAdapterSpec parseReadAdapterArguments(string[] args) {
    import std.string : split;
    enforce(args.length, "Expected entity name");
    ReadAdapterSpec spec;
    spec.model.name = args[0];
    bool keySeen;
    for (size_t i = 1; i < args.length; ++i) {
        if (args[i] == "--dry-run" && !spec.dryRun) spec.dryRun = true;
        else if (args[i] == "--project" && !spec.project.length && i+1 < args.length)
            spec.project = args[++i];
        else if (args[i] == "--key" && !keySeen && i+1 < args.length) {
            keySeen = true;
            spec.key = args[++i];
        } else if (args[i] == "--expose" && i+1 < args.length)
            spec.exposed ~= args[++i];
        else if (args[i] == "--field" && i+1 < args.length) {
            auto parts = args[++i].split(":");
            enforce(parts.length == 2, "Expected field name:type");
            spec.model.fields ~= FieldModel(parts[0], parseDataType(parts[1]));
        } else throw new Exception("Unknown, duplicate or incomplete option");
    }
    return spec;
}

/// Preflight canonical prerequisites, including every parent path component.
package void requireReadPrerequisites(ReadAdapterSpec spec) {
    import uim.developer.codegen.writer : pathEntryExists;
    import uim.developer.codegen.entity : renderEntity;
    import uim.developer.codegen.repository : renderRepository;
    import uim.developer.codegen.usecase : renderUseCase;
    import uim.developer.codegen.jsoncodec : renderJsonCore;
    import uim.developer.codegen.request : renderJsonRequest, requireJsonRequestProject;
    import uim.developer.codegen.problem : renderHttpProblem;
    import std.file : isSymlink, isFile, readText;
    requireJsonRequestProject();
    foreach (dependency; [renderEntity(spec.project, spec.model),
        renderRepository(spec.project, spec.model.name, spec.key),
        renderUseCase(spec.project, spec.model.name), renderJsonCore(spec.project),
        renderJsonRequest(spec.project), renderHttpProblem(spec.project)]) {
        enforce(pathEntryExists(dependency.path) && !isSymlink(dependency.path) && isFile(dependency.path)
            && readText(dependency.path) == dependency.content,
            "Missing or noncanonical prerequisite: " ~ dependency.path);
    }
}

/// Use the same exclusive writer and canonical prerequisites as other
/// generators. Reject custom runtimes, symlinks, and mismatched models.
CommandResult generateReadAdapter(string[] args) {
    enum usage = "Usage: uim generate read <Name> --project <slug> --field name:type ... --expose field ... [--key field] [--dry-run]\n";
    import uim.developer.codegen.writer : pathEntryExists, writeEntity;
    if (!args.length) return CommandResult(2, "", usage);
    ReadAdapterSpec spec;
    PlannedFile file;
    try {
        spec = parseReadAdapterArguments(args);
        file = renderReadAdapter(spec.project, spec.model, spec.key, spec.exposed);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    if (spec.dryRun)
        return CommandResult(0, "Requires matching canonical entity, repository, use case, JSON core and HTTP problem runtime\n"
            ~ file.path ~ "\n\n" ~ file.content, "");
    try {
        enforce(!pathEntryExists(file.path), "Read adapter already exists: " ~ file.path);
        requireReadPrerequisites(spec);
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}

unittest {
    import std.exception : assertThrown;
    auto model = EntityModel("Material", [FieldModel("number", DataType.long_),
        FieldModel("description", DataType.string_), FieldModel("secret", DataType.string_)]);
    auto file = renderReadAdapter("sample", model, "number", ["description"]);
    assert(file.path == "source/project_sample/presentation/http/read_material.d");
    assert(file.content.canFind("MaterialKey key") && file.content.canFind("item.number == key"));
    assert(file.content.canFind("encodeField(item.description)") && !file.content.canFind("item.secret"));
    assert(!file.content.canFind("encodeField(item.number)") && !file.content.canFind("router."));
    assertThrown(renderReadAdapter("sample", model, "number", []));
    assertThrown(renderReadAdapter("sample", model, "missing", ["description"]));
    assertThrown(renderReadAdapter("sample", model, "number", ["missing"]));
    assertThrown(renderReadAdapter("sample", model, "number", ["description", "description"]));
    assertThrown(renderReadAdapter("../bad", model, "number", ["description"]));
    assert(generateReadAdapter(["Material", "--project", "sample", "--field", "id:UUID",
        "--expose", "id", "--dry-run"]).exitCode == 0);
    assert(generateReadAdapter(["Material", "--project", "sample", "--field", "id:UUID",
        "--dry-run"]).exitCode == 2);
}
