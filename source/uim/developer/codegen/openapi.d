module uim.developer.codegen.openapi;

import uim.developer.codegen.read : ReadAdapterSpec, parseReadAdapterArguments, publicReadFields;
import uim.developer.codegen.readendpoint : isReadRoute, requireExistingReadEndpoint;
import uim.developer.codegen.problem : ReadProblemSpec, readProblemSpecs;
import uim.developer.modeling.entity : EntityModel, FieldModel, DataType;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import uim.developer.cli.registry : CommandResult;
import uim.foundation.json.codec : serializeDocument;
import uim.foundation.json.schemageneration : generateSchema;
import uim.foundation.core.datatypes.identifiers.helper : maxIdLength;
import uim.foundation.strings.lower : lower;
import std.json : JSONValue;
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
private JSONValue pathKeySchema(EntityModel model, string[] keys) {
    string pattern = keys.length == 1 ? "" : "v1~";
    size_t bound = pattern.length;
    string description = keys.length == 1 ? "Decoded path key: " : "Decoded v1 composite path key in model identity order: ";
    // Do not publish unexposed model field names in the document.
    foreach (i, key; keys) {
        foreach (field; model.fields) {
            if (field.name != key) continue;
            auto part = keyPart(field.type);
            if (i) {
                pattern ~= "~";
                ++bound;
                description ~= "; ";
            }
            pattern ~= part.pattern;
            bound += part.maxLength;
            description ~= part.description;
            break;
        }
    }
    description ~= ". Runtime codec enforces canonical spelling and exact numeric ranges.";
    return textSchema(pattern, bound, description);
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
    JSONValue[string] responses;
    responses["200"] = response("Authorized single record", "application/json",
        bundled ? componentRef("schemas", readComponent(model.name)) : projection);
    foreach (spec; readProblemSpecs)
        responses[spec.status.to!string] = bundled
            ? componentRef("responses", problemComponent(spec.status))
            : response(spec.title, "application/problem+json", problemSchema(spec));
    auto parameter = JSONValue(["name": JSONValue("id"), "in": JSONValue("path"),
        "required": JSONValue(true), "schema": pathKeySchema(model, keys)]);
    auto operation = JSONValue(["operationId": JSONValue("read" ~ model.name),
        "description": JSONValue("Requires explicit route registration, trusted per-request identity and tenant scope, and full-key authorization before lookup. Authentication mechanism is application-specific and must be documented before publishing."),
        "x-uim-requires-trusted-resolver": JSONValue(true), "parameters": JSONValue([parameter]),
        "responses": JSONValue(responses)]);
    return RenderedRead(route[0 .. $-3] ~ "{id}", operation, projection);
}

/// One independent OpenAPI 3.1 document for a planned explicit GET route.
/// No auth scheme or deployment URL can be inferred from generated code.
PlannedFile renderReadOpenApi(string project, EntityModel model, string[] keys, string[] exposed, string route) {
    auto read = renderReadOperation(project, model, keys, exposed, route);
    auto document = JSONValue(["openapi": JSONValue("3.1.0"),
        "info": JSONValue(["title": JSONValue(project ~ " " ~ model.name ~ " read API"),
            "version": JSONValue("0.1.0"), "description": JSONValue("Generated design contract, not evidence of a deployed or secured route.")]),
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
        "info": JSONValue(["title": JSONValue(project ~ " read API"),
            "version": JSONValue("0.1.0"),
            "description": JSONValue("Generated design contract, not evidence of deployed or secured routes.")]),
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
