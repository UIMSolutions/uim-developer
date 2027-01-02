module uim.developer.codegen.openapi;

import uim.developer.codegen.read : ReadAdapterSpec, parseReadAdapterArguments, publicReadFields;
import uim.developer.codegen.readendpoint : isReadRoute, requireExistingReadEndpoint;
import uim.developer.codegen.problem : ReadProblemSpec, readProblemSpecs;
import uim.developer.modeling.entity : EntityModel, FieldModel, DataType, validIdentifier;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import uim.developer.cli.registry : CommandResult;
import uim.foundation.json.codec : serializeDocument, parseDocument;
import uim.foundation.json.schemageneration : generateSchema;
import uim.foundation.core.datatypes.identifiers.helper : maxIdLength;
import uim.foundation.strings.lower : lower;
import std.json : JSONValue, JSONType;
import std.algorithm : startsWith, endsWith, sort;
import std.string : split, strip;
import std.exception : enforce;
import std.conv : to;

private enum signedDecimal = "(?:0|-?[1-9][0-9]*)";
private enum unsignedDecimal = "(?:0|[1-9][0-9]*)";
private enum uuidText = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";

private JSONValue textSchema(string pattern, size_t maxLength, string description) {
    auto schema = generateSchema!string();
    // Require the entire decoded text, including no trailing line terminator.
    schema["pattern"] = JSONValue("^" ~ pattern ~ "$(?![\\s\\S])");
    schema["minLength"] = JSONValue(1);
    schema["maxLength"] = JSONValue(maxLength);
    schema["description"] = JSONValue(description);
    return schema;
}

/// The JSON projection uses the generated encodeField wire representation,
/// not the D domain type's default reflection mapping.
private JSONValue publicFieldSchema(DataType type) {
    final switch (type) {
        case DataType.string_: return generateSchema!string();
        case DataType.bool_: return generateSchema!bool();
        case DataType.int_: return generateSchema!int();
        case DataType.uint_: return generateSchema!uint();
        case DataType.long_:
            return textSchema(signedDecimal, 20, "Canonical signed decimal string; exact range -9223372036854775808 to 9223372036854775807.");
        case DataType.ulong_:
            return textSchema(unsignedDecimal, 20, "Canonical unsigned decimal string; exact range 0 to 18446744073709551615.");
        case DataType.float_: return generateSchema!float();
        case DataType.double_: return generateSchema!double();
        case DataType.uuid: return textSchema(uuidText, 36, "Lowercase hyphenated UUID.");
        case DataType.date:
            auto schema = generateSchema!string();
            schema["description"] = JSONValue("D Date.toISOExtString() representation; no timestamp or time zone.");
            return schema;
        case DataType.dateTime: throw new Exception("SysTime JSON contract not yet supported");
    }
}

/// All route parameters are transported as decoded strings, even for
/// numeric keys. Bounds in descriptions are enforced by the actual codec.
private struct KeyPart {
    string pattern;
    size_t maxLength;
    string description;
}
private KeyPart keyPart(DataType type) {
    switch (type) {
        case DataType.string_: return KeyPart("[A-Za-z0-9][A-Za-z0-9._-]{0," ~ (maxIdLength-1).to!string ~ "}", maxIdLength, "resource-ID string (case and leading zeros preserved)");
        case DataType.int_: return KeyPart(signedDecimal, 11, "int (-2147483648 to 2147483647)");
        case DataType.uint_: return KeyPart(unsignedDecimal, 10, "uint (0 to 4294967295)");
        case DataType.long_: return KeyPart(signedDecimal, 20, "long (-9223372036854775808 to 9223372036854775807)");
        case DataType.ulong_: return KeyPart(unsignedDecimal, 20, "ulong (0 to 18446744073709551615)");
        case DataType.uuid: return KeyPart(uuidText, 36, "lowercase hyphenated UUID");
        default: throw new Exception("Unsupported identity field type");
    }
}
private JSONValue pathKeySchemaFromTypes(DataType[] types) {
    string pattern = types.length == 1 ? "" : "v1~";
    size_t bound = pattern.length;
    string description = types.length == 1 ? "Decoded path key: " : "Decoded v1 composite path key in model identity order: ";
    // Do not publish unexposed model field names in the document.
    foreach (i, type; types) {
        auto part = keyPart(type);
        if (i) {
            pattern ~= "~";
            ++bound;
            description ~= "; ";
        }
        pattern ~= part.pattern;
        bound += part.maxLength;
        description ~= part.description;
    }
    description ~= ". Runtime codec enforces canonical spelling and exact numeric ranges.";
    return textSchema(pattern, bound, description);
}
private JSONValue pathKeySchema(EntityModel model, string[] keys) {
    DataType[] types;
    foreach (key; keys)
        foreach (field; model.fields)
            if (field.name == key) {
                types ~= field.type;
                break;
            }
    return pathKeySchemaFromTypes(types);
}
private JSONValue objectSchema(JSONValue[string] fields, JSONValue[] required) {
    return JSONValue(["type": JSONValue("object"), "properties": JSONValue(fields),
        "required": JSONValue(required), "additionalProperties": JSONValue(false)]);
}
private JSONValue constantSchema(JSONValue value) {
    return JSONValue(["const": value]);
}
private JSONValue response(string description, string mediaType, JSONValue schema) {
    JSONValue[string] headers;
    headers["Cache-Control"] = JSONValue(["description": JSONValue("No response caching."),
        "required": JSONValue(true), "schema": constantSchema(JSONValue("no-store"))]);
    headers["X-Content-Type-Options"] = JSONValue(["description": JSONValue("No MIME sniffing."),
        "required": JSONValue(true), "schema": constantSchema(JSONValue("nosniff"))]);
    return JSONValue(["description": JSONValue(description), "headers": JSONValue(headers),
        "content": JSONValue([mediaType: JSONValue(["schema": schema])])]);
}

private JSONValue problemSchema(ReadProblemSpec spec) {
    JSONValue[string] problem = [
        "type": constantSchema(JSONValue("about:blank")), "title": constantSchema(JSONValue(spec.title)),
        "status": constantSchema(JSONValue(spec.status)), "code": constantSchema(JSONValue(spec.code))];
    return objectSchema(problem, [JSONValue("type"), JSONValue("title"), JSONValue("status"), JSONValue("code")]);
}

private JSONValue componentRef(string section, string name) {
    return JSONValue(["$ref": JSONValue("#/components/" ~ section ~ "/" ~ name)]);
}

private string problemComponent(int status) { return "Problem" ~ status.to!string; }
private string readComponent(string entity) { return "Read" ~ entity; }

private struct RenderedRead {
    string path;
    JSONValue operation;
    JSONValue projection;
}

/// One wire contract for both single-entity documents and project bundles.
private RenderedRead renderReadOperation(string project, EntityModel model, string[] keys,
    string[] exposed, string route, bool bundled = false) {
    enforce(validProjectName(project), "Invalid project name");
    enforce(isReadRoute(route), "Expected static path with terminal :id");
    auto fields = publicReadFields(model, keys, exposed);
    JSONValue[string] projected;
    JSONValue[] required;
    foreach (field; fields) {
        projected[field.name] = publicFieldSchema(field.type);
        required ~= JSONValue(field.name);
    }
    auto projection = objectSchema(projected, required);
    auto operation = readOperationDocument(model.name, pathKeySchema(model, keys), projection, bundled);
    return RenderedRead(route[0 .. $-3] ~ "{id}", operation, projection);
}

/// Also used by strict verification, so policy and wire semantics cannot drift.
private JSONValue readOperationDocument(string entity, JSONValue keySchema, JSONValue projection, bool bundled) {
    JSONValue[string] responses;
    responses["200"] = response("Authorized single record", "application/json",
        bundled ? componentRef("schemas", readComponent(entity)) : projection);
    foreach (spec; readProblemSpecs)
        responses[spec.status.to!string] = bundled
            ? componentRef("responses", problemComponent(spec.status))
            : response(spec.title, "application/problem+json", problemSchema(spec));
    auto parameter = JSONValue(["name": JSONValue("id"), "in": JSONValue("path"),
        "required": JSONValue(true), "schema": keySchema]);
    auto operation = JSONValue(["operationId": JSONValue("read" ~ entity),
        "description": JSONValue("Requires explicit route registration, trusted per-request identity and tenant scope, and full-key authorization before lookup. Authentication mechanism is application-specific and must be documented before publishing."),
        "x-uim-requires-trusted-resolver": JSONValue(true), "parameters": JSONValue([parameter]),
        "responses": JSONValue(responses)]);
    return operation;
}

private JSONValue readInfo(string project, string entity = "") {
    auto title = project ~ (entity.length ? " " ~ entity : "") ~ " read API";
    return JSONValue(["title": JSONValue(title), "version": JSONValue("0.1.0"),
        "description": JSONValue("Generated design contract, not evidence of " ~ (entity.length ? "a deployed or secured route." : "deployed or secured routes."))]);
}

/// One independent OpenAPI 3.1 document for a planned explicit GET route.
/// No auth scheme or deployment URL can be inferred from generated code.
PlannedFile renderReadOpenApi(string project, EntityModel model, string[] keys, string[] exposed, string route) {
    auto read = renderReadOperation(project, model, keys, exposed, route);
    auto document = JSONValue(["openapi": JSONValue("3.1.0"),
        "info": readInfo(project, model.name),
        "paths": JSONValue([read.path: JSONValue(["get": read.operation])])]);
    return PlannedFile("docs/openapi_" ~ lower(model.name) ~ ".json", serializeDocument(document) ~ "\n");
}

/// Explicit, independently generated model/read contracts only; never merge
/// untrusted OpenAPI documents or dereference remote references.
package PlannedFile renderOpenApiBundle(string project, ReadAdapterSpec[] endpoints) {
    import std.algorithm : sort;
    enforce(validProjectName(project), "Invalid project name");
    enforce(endpoints.length >= 1 && endpoints.length <= 64, "Expected 1 to 64 endpoints");
    // Make the result independent of CLI group order, even if an object
    // serializer preserves insertion order.
    auto ordered = endpoints.dup;
    sort!((a, b) => a.model.name < b.model.name)(ordered);
    bool[string] seenEntities, seenRoutes;
    JSONValue[string] paths, schemas, sharedResponses;
    foreach (spec; ordered) {
        enforce(spec.project == project, "Endpoint belongs to a different project");
        auto read = renderReadOperation(project, spec.model, spec.keys, spec.exposed, spec.route, true);
        // Generated filenames are lowercase. Reject case-only name/route
        // collisions conservatively instead of silently merging contracts.
        auto entityKey = lower(spec.model.name);
        auto routeKey = lower(read.path);
        enforce((entityKey in seenEntities) is null, "Duplicate or case-conflicting entity/operation: " ~ spec.model.name);
        enforce((routeKey in seenRoutes) is null, "Duplicate or case-conflicting route: " ~ spec.route);
        seenEntities[entityKey] = true;
        seenRoutes[routeKey] = true;
        paths[read.path] = JSONValue(["get": read.operation]);
        schemas[readComponent(spec.model.name)] = read.projection;
    }
    foreach (problem; readProblemSpecs) {
        auto name = problemComponent(problem.status);
        schemas[name] = problemSchema(problem);
        sharedResponses[name] = response(problem.title, "application/problem+json", componentRef("schemas", name));
    }
    auto doc = JSONValue(["openapi": JSONValue("3.1.0"),
        "info": readInfo(project),
        "paths": JSONValue(paths),
        "components": JSONValue(["schemas": JSONValue(schemas), "responses": JSONValue(sharedResponses)])]);
    return PlannedFile("docs/openapi.json", serializeDocument(doc) ~ "\n");
}

private struct EndpointInput {
    string modelFile;
    string route;
    string[] exposed;
}

/// Group-local options are accepted only after an explicit model file.
/// Validate all groups before reading; model inputs reuse the bounded
/// canonical catalog importer, not a second parser or arbitrary JSON merge.
CommandResult generateOpenApiBundle(string[] args) {
    enum usage = "Usage: uim generate openapi-bundle --project <slug> --endpoint <model-file> --route /api/entity/:id --expose field ... [--endpoint <model-file> --route ... --expose ...] [--dry-run]\n";
    import uim.developer.codegen.model : readModelFile;
    import uim.developer.codegen.writer : pathEntryExists, writeEntity;
    import std.algorithm : startsWith;
    string project;
    bool dryRun;
    EndpointInput[] inputs;
    ReadAdapterSpec[] endpoints;
    PlannedFile file;
    try {
        for (size_t i; i < args.length; ++i) {
            auto option = args[i];
            if (option == "--dry-run" && !dryRun) {
                dryRun = true;
                continue;
            }
            enforce(option == "--project" || option == "--endpoint" || option == "--route" || option == "--expose",
                "Unknown or duplicate bundle option");
            enforce(i + 1 < args.length && args[i+1].length && !args[i+1].startsWith("--"), "Missing option value");
            auto value = args[++i];
            if (option == "--project") {
                enforce(!project.length, "Duplicate project option");
                project = value;
            } else if (option == "--endpoint") {
                enforce(inputs.length < 64, "At most 64 endpoints");
                inputs ~= EndpointInput(value);
            } else {
                enforce(inputs.length, "Route and projection require a preceding --endpoint");
                if (option == "--route") {
                    enforce(!inputs[$-1].route.length, "Duplicate route option");
                    inputs[$-1].route = value;
                } else {
                    enforce(inputs[$-1].exposed.length < 256, "At most 256 exposed fields per endpoint");
                    inputs[$-1].exposed ~= value;
                }
            }
        }
        enforce(validProjectName(project), "Invalid project name");
        enforce(inputs.length, "Expected at least one endpoint");
        foreach (input; inputs) {
            enforce(isReadRoute(input.route), "Expected static path with terminal :id");
            enforce(input.exposed.length, "Explicitly select one or more public fields with --expose");
        }
        foreach (input; inputs) {
            auto imported = readModelFile(input.modelFile);
            ReadAdapterSpec spec;
            spec.model = imported.model;
            spec.keys = imported.keys;
            spec.project = project;
            spec.exposed = input.exposed;
            spec.route = input.route;
            endpoints ~= spec;
        }
        file = renderOpenApiBundle(project, endpoints);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    if (dryRun) return CommandResult(0, file.content, "");
    try {
        enforce(!pathEntryExists(file.path), "OpenAPI bundle already exists: " ~ file.path);
        // All canonical prerequisites must pass before publishing the one
        // exclusive output. Do not write or require single-entity API files.
        foreach (spec; endpoints) requireExistingReadEndpoint(spec);
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}

CommandResult generateOpenApi(string[] args) {
    enum usage = "Usage: uim generate openapi <Name> --project <slug> --field name:type ... --expose field ... --route /api/entity/:id [--key field | --keys field,field,...] [--dry-run]\n";
    import uim.developer.codegen.writer : pathEntryExists, writeEntity;
    if (!args.length) return CommandResult(2, "", usage);
    ReadAdapterSpec spec;
    PlannedFile file;
    try {
        spec = parseReadAdapterArguments(args, true);
        file = renderReadOpenApi(spec.project, spec.model, spec.keys, spec.exposed, spec.route);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    // Raw JSON on stdout: suitable for IDE/CI consumption without stripping
    // CLI prose. This is a design preview, not confirmation of prerequisites.
    if (spec.dryRun) return CommandResult(0, file.content, "");
    try {
        enforce(!pathEntryExists(file.path), "OpenAPI document already exists: " ~ file.path);
        requireExistingReadEndpoint(spec);
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}

unittest {
    import std.json : parseJSON;
    import std.exception : assertThrown;
    import std.algorithm : canFind;
    auto model = EntityModel("Stock", [FieldModel("plant", DataType.string_), FieldModel("number", DataType.long_),
        FieldModel("lot", DataType.uuid), FieldModel("secret", DataType.string_), FieldModel("quantity", DataType.ulong_),
        FieldModel("count", DataType.int_), FieldModel("available", DataType.uint_), FieldModel("active", DataType.bool_),
        FieldModel("weight", DataType.float_), FieldModel("price", DataType.double_), FieldModel("day", DataType.date)]);
    auto keys = ["plant","number","lot"];
    auto exposed = ["plant","quantity","count","available","active","weight","price","day"];
    auto file = renderReadOpenApi("inventory", model, keys, exposed, "/api/stock/:id");
    assert(file.path == "docs/openapi_stock.json");
    assert(file.content == renderReadOpenApi("inventory", model, keys, exposed, "/api/stock/:id").content);
    auto doc = parseJSON(file.content);
    assert(doc["openapi"].str == "3.1.0");
    auto op = doc["paths"]["/api/stock/{id}"]["get"];
    assert(op["parameters"].array[0]["schema"]["pattern"].str.canFind("v1~"));
    auto resp = op["responses"];
    assert(resp.object.length == 5);
    auto schema = resp["200"]["content"]["application/json"]["schema"];
    assert(schema["properties"].object.length == exposed.length);
    assert(schema["properties"]["quantity"]["type"].str == "string");
    assert(schema["properties"]["count"]["minimum"].integer == int.min);
    assert(schema["properties"]["available"]["maximum"].integer == uint.max);
    assert(schema["properties"]["active"]["type"].str == "boolean");
    assert(schema["properties"]["weight"]["type"].str == "number");
    assert(schema["properties"]["day"]["type"].str == "string");
    assert(!file.content.canFind("secret"));
    assert(resp["403"]["content"]["application/problem+json"]["schema"]["properties"]["code"]["const"].str == "application.forbidden");
    foreach (bad; ["", "/:id", "/api/stock/{id}", "/api/:tenant/:id", "/api/../:id", "/api/%61/:id", "/api/stock/:id?x=1"])
        assertThrown(renderReadOpenApi("inventory", model, keys, exposed, bad));
    assertThrown(renderReadOpenApi("inventory", model, ["number","plant"], exposed, "/api/stock/:id"));
    assertThrown(renderReadOpenApi("inventory", model, keys, ["missing"], "/api/stock/:id"));
    assertThrown(renderReadOpenApi("inventory", model, keys, ["plant","plant"], "/api/stock/:id"));
    assertThrown(renderReadOpenApi("inventory", EntityModel("Event", [FieldModel("id", DataType.uuid),
        FieldModel("time", DataType.dateTime)]), ["id"], ["time"], "/api/event/:id"));
    foreach (type; [DataType.string_, DataType.int_, DataType.uint_, DataType.long_, DataType.ulong_, DataType.uuid]) {
        auto scalar = renderReadOpenApi("sample", EntityModel("Material", [FieldModel("id", type)]),
            ["id"], ["id"], "/api/material/:id");
        auto scalarDoc = parseJSON(scalar.content);
        auto key = scalarDoc["paths"]["/api/material/{id}"]["get"]["parameters"].array[0]["schema"];
        assert(key["type"].str == "string" && !key["pattern"].str.canFind("v1~"));
    }
}

unittest {
    import std.json : parseJSON;
    import std.exception : assertThrown;
    import std.algorithm : canFind;
    ReadAdapterSpec a, b;
    a.project = b.project = "inventory";
    a.model = EntityModel("Stock", [FieldModel("id", DataType.string_), FieldModel("quantity", DataType.long_),
        FieldModel("secret", DataType.string_)]);
    a.keys = ["id"];
    a.exposed = ["id", "quantity"];
    a.route = "/api/stock/:id";
    b.model = EntityModel("Position", [FieldModel("plant", DataType.string_), FieldModel("number", DataType.uint_),
        FieldModel("lot", DataType.uuid), FieldModel("privateNote", DataType.string_)]);
    b.keys = ["plant","number","lot"];
    b.exposed = ["plant"];
    b.route = "/api/positions/:id";
    auto file = renderOpenApiBundle("inventory", [a,b]);
    assert(file.path == "docs/openapi.json");
    assert(file.content == renderOpenApiBundle("inventory", [b,a]).content);
    assert(!file.content.canFind("secret") && !file.content.canFind("privateNote"));
    auto doc = parseJSON(file.content);
    assert(doc["paths"].object.length == 2);
    assert(doc["components"]["schemas"].object.length == 6);
    assert(doc["components"]["responses"].object.length == 4);
    foreach (spec; [a,b]) {
        auto single = parseJSON(renderReadOpenApi(spec.project, spec.model, spec.keys, spec.exposed, spec.route).content);
        auto path = spec.route[0 .. $-3] ~ "{id}";
        auto one = single["paths"][path]["get"];
        auto combined = doc["paths"][path]["get"];
        assert(one["parameters"] == combined["parameters"]);
        assert(combined["x-uim-requires-trusted-resolver"].boolean);
        assert(combined["responses"]["200"]["content"]["application/json"]["schema"]["$ref"].str ==
            "#/components/schemas/Read" ~ spec.model.name);
        assert(doc["components"]["schemas"]["Read" ~ spec.model.name] ==
            one["responses"]["200"]["content"]["application/json"]["schema"]);
        foreach (status; ["400","403","404","500"]) {
            auto name = "Problem" ~ status;
            assert(combined["responses"][status]["$ref"].str == "#/components/responses/" ~ name);
            auto commonResponse = doc["components"]["responses"][name];
            assert(commonResponse["content"]["application/problem+json"]["schema"]["$ref"].str ==
                "#/components/schemas/" ~ name);
            assert(doc["components"]["schemas"][name] ==
                one["responses"][status]["content"]["application/problem+json"]["schema"]);
            assert(commonResponse["headers"] == one["responses"][status]["headers"]);
        }
    }
    assertThrown(renderOpenApiBundle("inventory", []));
    assertThrown(renderOpenApiBundle("inventory", [a,a]));
    auto invalid = b;
    invalid.route = "/API/STOCK/:id";
    assertThrown(renderOpenApiBundle("inventory", [a,invalid]));
    invalid = b;
    invalid.model.name = "STOCK";
    assertThrown(renderOpenApiBundle("inventory", [a,invalid]));
    invalid = b;
    invalid.project = "other";
    assertThrown(renderOpenApiBundle("inventory", [a,invalid]));
    assert(generateOpenApiBundle(["--project","sample","--route","/api/stock/:id"]).exitCode == 2);
    assert(generateOpenApiBundle(["--project","sample","--endpoint","missing","--route","/api/stock/:id",
        "--expose","id","--dry-run","--dry-run"]).exitCode == 2);
    assert(generateOpenApiBundle(["--project","sample","--endpoint","missing","--route","/api/stock/:id",
        "--expose","id","--key","id"]).exitCode == 2);
    string[] excessive = ["--project","sample"];
    foreach (i; 0 .. 65) excessive ~= ["--endpoint", "missing", "--route", "/api/stock/:id", "--expose", "id"];
    assert(generateOpenApiBundle(excessive).exitCode == 2);
}

// Strict offline verification of the generated single/bundle read profile.
private enum maxContractBytes = 8 * 1024 * 1024;
private enum contractProfile = "uim-read-openapi-0.1";
private enum keyTypes = [DataType.string_, DataType.int_, DataType.uint_,
    DataType.long_, DataType.ulong_, DataType.uuid];
private enum fieldTypes = [DataType.string_, DataType.bool_, DataType.int_,
    DataType.uint_, DataType.long_, DataType.ulong_, DataType.float_,
    DataType.double_, DataType.uuid, DataType.date];

private struct VerifiedOperation {
    string entity;
    string key;
    string projection;
}
private struct VerifiedContract {
    string project;
    VerifiedOperation[string] operations;
}
private struct ContractCheck {
    VerifiedContract contract;
    string errorCode;
}

/// Identify the ordered key types from the generated description and rebuild
/// the entire key schema, including the actual codec's syntax and bounds.
private JSONValue canonicalKey(JSONValue schema) {
    enum scalarPrefix = "Decoded path key: ";
    enum compositePrefix = "Decoded v1 composite path key in model identity order: ";
    enum suffix = ". Runtime codec enforces canonical spelling and exact numeric ranges.";
    auto description = schema["description"].str;
    enforce(description.length <= 2048 && description.endsWith(suffix));
    bool composite = description.startsWith(compositePrefix);
    auto prefix = composite ? compositePrefix : scalarPrefix;
    enforce(description.startsWith(prefix) && description.length >= prefix.length + suffix.length);
    auto parts = description[prefix.length .. $-suffix.length].split("; ");
    enforce(composite ? parts.length >= 2 && parts.length <= 8 : parts.length == 1);
    DataType[] types;
    foreach (part; parts) {
        bool found;
        foreach (kind; keyTypes) {
            if (part != keyPart(kind).description) continue;
            types ~= kind;
            found = true;
            break;
        }
        enforce(found);
    }
    return pathKeySchemaFromTypes(types);
}

/// Accept precisely the supported wire schemas and a closed, explicitly
/// required projection. Required-array order is irrelevant when comparing.
private JSONValue canonicalProjection(JSONValue schema, string entity, out string normalized) {
    auto required = schema["required"].array;
    auto fields = schema["properties"].object;
    enforce(required.length >= 1 && required.length <= 256 && fields.length == required.length);
    JSONValue[string] properties;
    string[] names;
    foreach (item; required) {
        auto name = item.str;
        enforce(validIdentifier(name) && name != entity && (name in properties) is null && (name in fields) !is null);
        bool found;
        auto actual = serializeDocument(fields[name]);
        foreach (kind; fieldTypes) {
            auto expected = publicFieldSchema(kind);
            if (actual != serializeDocument(expected)) continue;
            properties[name] = expected;
            found = true;
            break;
        }
        enforce(found);
        names ~= name;
    }
    sort(names);
    JSONValue[] sortedRequired;
    foreach (name; names) sortedRequired ~= JSONValue(name);
    normalized = serializeDocument(objectSchema(properties, sortedRequired));
    return objectSchema(properties, required);
}

/// Rebuild the entire profile using the generator. No recursive reference
/// resolution, external resources or unknown schema/security features.
private VerifiedContract reconstructContract(JSONValue root, string canonical) {
    auto paths = root["paths"].object;
    bool bundled = ("components" in root.object) !is null;
    enforce(paths.length >= 1 && paths.length <= (bundled ? 64 : 1));
    auto title = root["info"]["title"].str;
    enforce(title.length <= 256);
    auto titleParts = title.split(" ");
    enforce(titleParts.length == (bundled ? 3 : 4) && validProjectName(titleParts[0]));
    VerifiedContract result;
    result.project = titleParts[0];
    string singleEntity;
    bool[string] seenEntities, seenRoutes;
    JSONValue[string] expectedPaths, schemas, commonResponses;

    foreach (path, entry; paths) {
        enforce(path.length >= 4 && path.endsWith("{id}") &&
            isReadRoute(path[0 .. $-4] ~ ":id"));
        auto op = entry["get"];
        auto operationId = op["operationId"].str;
        enforce(operationId.length > 4 && operationId.startsWith("read"));
        auto entity = operationId[4 .. $];
        enforce(validIdentifier(entity) && entity[0] >= 'A' && entity[0] <= 'Z');
        auto entityKey = lower(entity);
        auto routeKey = lower(path);
        enforce((entityKey in seenEntities) is null && (routeKey in seenRoutes) is null);
        seenEntities[entityKey] = seenRoutes[routeKey] = true;
        if (!bundled) singleEntity = entity;
        auto params = op["parameters"].array;
        enforce(params.length == 1);
        auto keySchema = canonicalKey(params[0]["schema"]);
        auto sourceProjection = bundled
            ? root["components"]["schemas"][readComponent(entity)]
            : op["responses"]["200"]["content"]["application/json"]["schema"];
        string projectionFingerprint;
        auto projection = canonicalProjection(sourceProjection, entity, projectionFingerprint);
        if (bundled) schemas[readComponent(entity)] = projection;
        expectedPaths[path] = JSONValue(["get": readOperationDocument(entity, keySchema, projection, bundled)]);
        result.operations[path] = VerifiedOperation(entity, serializeDocument(keySchema), projectionFingerprint);
    }
    auto expected = JSONValue(["openapi": JSONValue("3.1.0"),
        "info": readInfo(result.project, singleEntity), "paths": JSONValue(expectedPaths)]);
    if (bundled) {
        foreach (spec; readProblemSpecs) {
            auto name = problemComponent(spec.status);
            schemas[name] = problemSchema(spec);
            commonResponses[name] = response(spec.title, "application/problem+json", componentRef("schemas", name));
        }
        expected["components"] = JSONValue(["schemas": JSONValue(schemas), "responses": JSONValue(commonResponses)]);
    }
    enforce(serializeDocument(expected) == canonical);
    return result;
}

private ContractCheck inspectDocument(string document) {
    JSONValue root;
    if (document.length > maxContractBytes)
        return ContractCheck(VerifiedContract.init, "input_limit");
    try {
        root = parseDocument(document, maxContractBytes, 32);
    } catch (Exception) {
        return ContractCheck(VerifiedContract.init, "invalid_json");
    }
    try {
        auto canonical = serializeDocument(root);
        // Foundation 0.3.0's DOM does not guarantee duplicate-key rejection.
        // Accept generator bytes only (optional surrounding whitespace).
        if (document.strip != canonical)
            return ContractCheck(VerifiedContract.init, "noncanonical_json");
        return ContractCheck(reconstructContract(root, canonical), "");
    } catch (Exception) {
        return ContractCheck(VerifiedContract.init, "unsupported_profile");
    }
}

private ContractCheck inspectContractFile(string path) {
    import std.file : exists, isFile, isSymlink;
    import std.stdio : File;
    try {
        enforce(exists(path) && isFile(path) && !isSymlink(path));
        auto file = File(path, "rb");
        auto data = file.rawRead(new ubyte[maxContractBytes + 1]);
        if (data.length > maxContractBytes)
            return ContractCheck(VerifiedContract.init, "input_limit");
        return inspectDocument(cast(string)data.idup);
    } catch (Exception) {
        return ContractCheck(VerifiedContract.init, "input_unreadable");
    }
}

private JSONValue inputIssue(string side, string code) {
    // Never echo local paths, raw JSON, parser or OS diagnostics.
    return JSONValue(["input": JSONValue(side), "code": JSONValue(code)]);
}

private JSONValue contractChange(string path, string code, bool incompatible) {
    return JSONValue(["path": JSONValue(path), "code": JSONValue(code),
        "incompatible": JSONValue(incompatible)]);
}

private CommandResult verifyReport(ContractCheck checked) {
    bool valid = !checked.errorCode.length;
    JSONValue[] issues;
    if (!valid) issues ~= inputIssue("document", checked.errorCode);
    auto report = JSONValue(["profile": JSONValue(contractProfile), "valid": JSONValue(valid),
        "operations": JSONValue(checked.contract.operations.length), "issues": JSONValue(issues)]);
    return CommandResult(valid ? 0 : 2, serializeDocument(report) ~ "\n", "");
}

private CommandResult compareReport(ContractCheck baseline, ContractCheck candidate) {
    JSONValue[] issues, changes;
    if (baseline.errorCode.length) issues ~= inputIssue("baseline", baseline.errorCode);
    if (candidate.errorCode.length) issues ~= inputIssue("candidate", candidate.errorCode);
    bool valid = issues.length == 0;
    bool compatible = true;
    if (valid) {
        if (baseline.contract.project != candidate.contract.project) {
            changes ~= contractChange("", "project_changed", true);
            compatible = false;
        }
        auto oldPaths = baseline.contract.operations.keys;
        sort(oldPaths);
        foreach (path; oldPaths) {
            auto oldOp = baseline.contract.operations[path];
            auto newOp = path in candidate.contract.operations;
            if (newOp is null) {
                changes ~= contractChange(path, "route_removed", true);
                compatible = false;
                continue;
            }
            if (oldOp.entity != newOp.entity) {
                changes ~= contractChange(path, "operation_id_changed", true);
                compatible = false;
            }
            if (oldOp.key != newOp.key) {
                changes ~= contractChange(path, "path_key_changed", true);
                compatible = false;
            }
            if (oldOp.projection != newOp.projection) {
                changes ~= contractChange(path, "projection_changed", true);
                compatible = false;
            }
        }
        auto newPaths = candidate.contract.operations.keys;
        sort(newPaths);
        foreach (path; newPaths)
            if ((path in baseline.contract.operations) is null)
                changes ~= contractChange(path, "route_added", false);
    }
    auto report = JSONValue(["profile": JSONValue(contractProfile), "valid": JSONValue(valid),
        "compatible": valid ? JSONValue(compatible) : JSONValue(null),
        "issues": JSONValue(issues), "changes": JSONValue(changes)]);
    return CommandResult(!valid ? 2 : compatible ? 0 : 1, serializeDocument(report) ~ "\n", "");
}

/// Offline, read-only CLI with stable JSON and distinct invalid/breaking exit codes.
CommandResult openApiCommand(string[] args) {
    if (args.length == 2 && args[0] == "verify") return verifyReport(inspectContractFile(args[1]));
    if (args.length == 3 && args[0] == "compare") return compareReport(inspectContractFile(args[1]), inspectContractFile(args[2]));
    return CommandResult(2, "", "Usage: uim openapi verify <file> | uim openapi compare <baseline> <candidate>\n");
}

unittest {
    import std.array : replace;
    ReadAdapterSpec a, b;
    a.project = b.project = "inventory";
    a.model = EntityModel("Stock", [FieldModel("id", DataType.string_), FieldModel("quantity", DataType.long_)]);
    a.keys = ["id"];
    a.exposed = ["id", "quantity"];
    a.route = "/api/stock/:id";
    b.model = EntityModel("Position", [FieldModel("plant", DataType.string_), FieldModel("lot", DataType.uuid)]);
    b.keys = ["plant","lot"];
    b.exposed = ["plant"];
    b.route = "/api/position/:id";
    auto single = renderReadOpenApi(a.project, a.model, a.keys, a.exposed, a.route).content;
    auto bundle = renderOpenApiBundle(a.project, [a,b]).content;
    auto one = inspectDocument(single);
    auto two = inspectDocument(bundle);
    assert(one.errorCode == "" && two.errorCode == "");
    assert(verifyReport(two).exitCode == 0);
    assert(compareReport(one,two).exitCode == 0);
    auto report = parseDocument(compareReport(one,two).output);
    assert(report["compatible"].boolean && report["changes"].array.length == 1);
    assert(report["changes"][0]["code"].str == "route_added");
    assert(compareReport(two,one).exitCode == 1);
    assert(parseDocument(compareReport(two,one).output)["changes"][0]["code"].str == "route_removed");
    auto reordered = renderReadOpenApi(a.project, a.model, a.keys, ["quantity","id"], a.route).content;
    assert(compareReport(one,inspectDocument(reordered)).exitCode == 0);
    auto changed = a;
    changed.model.fields = a.model.fields.dup;
    changed.model.fields[0].type = DataType.uuid;
    auto altered = inspectDocument(renderReadOpenApi(a.project, changed.model, a.keys, a.exposed, a.route).content);
    assert(altered.errorCode == "" && compareReport(one,altered).exitCode == 1);
    auto changes = parseDocument(compareReport(one,altered).output)["changes"].array;
    assert(changes.length == 2 && changes[0]["code"].str == "path_key_changed" &&
        changes[1]["code"].str == "projection_changed");
    JSONValue[string] mutations;
    auto wrongVersion = parseDocument(single);
    wrongVersion["openapi"] = JSONValue("3.0.0");
    mutations["version"] = wrongVersion;
    auto wrongResolver = parseDocument(single);
    wrongResolver["paths"]["/api/stock/{id}"]["get"]["x-uim-requires-trusted-resolver"] = JSONValue(false);
    mutations["resolver"] = wrongResolver;
    foreach (target; ["https://example.invalid/schema", "#/components/schemas/Absent",
        "#/components/responses/Problem400"]) {
        auto wrongRef = parseDocument(bundle);
        wrongRef["paths"]["/api/stock/{id}"]["get"]["responses"]["200"]["content"]["application/json"]["schema"]["$ref"] = JSONValue(target);
        mutations[target] = wrongRef;
    }
    auto wrongStatus = parseDocument(bundle);
    wrongStatus["paths"]["/api/stock/{id}"]["get"]["responses"]["400"]["$ref"] =
        JSONValue("#/components/responses/Problem403");
    mutations["status"] = wrongStatus;
    auto wrongMethod = parseDocument(single);
    auto entry = wrongMethod["paths"]["/api/stock/{id}"];
    wrongMethod["paths"]["/api/stock/{id}"] = JSONValue(["post": entry["get"]]);
    mutations["method"] = wrongMethod;
    auto wrongHeader = parseDocument(single);
    wrongHeader["paths"]["/api/stock/{id}"]["get"]["responses"]["200"]["headers"]["Cache-Control"]["schema"]["const"] = JSONValue("public");
    mutations["header"] = wrongHeader;
    auto wrongParam = parseDocument(single);
    wrongParam["paths"]["/api/stock/{id}"]["get"]["parameters"][0]["required"] = JSONValue(false);
    mutations["parameter"] = wrongParam;
    auto duplicateKey = single.replace("\"openapi\":", "\"openapi\":\"3.1.0\",\"openapi\":");
    assert(duplicateKey != single && inspectDocument(duplicateKey).errorCode.length);
    assert(inspectDocument("{}").errorCode.length);
    foreach (label, mutation; mutations) {
        auto bad = serializeDocument(mutation);
        assert(bad != single.strip && bad != bundle.strip, label);
        auto invalid = inspectDocument(bad);
        assert(invalid.errorCode.length && verifyReport(invalid).exitCode == 2, label);
        auto comparison = compareReport(one,invalid);
        assert(comparison.exitCode == 2 && parseDocument(comparison.output)["compatible"].type == JSONType.null_);
    }
    assert(inspectDocument(" " ~ single ~ "\n").errorCode == "");
    assert(inspectDocument("{" ~ single).errorCode == "invalid_json");
    assert(openApiCommand(["compare", "missing"]).exitCode == 2);
}
