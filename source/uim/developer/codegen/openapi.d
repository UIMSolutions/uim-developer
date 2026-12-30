module uim.developer.codegen.openapi;

import uim.developer.codegen.read : ReadAdapterSpec, parseReadAdapterArguments, publicReadFields;
import uim.developer.codegen.readendpoint : isReadRoute, requireExistingReadEndpoint;
import uim.developer.codegen.problem : readProblemSpecs;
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

/// One independent OpenAPI 3.1 document for a planned explicit GET route.
/// No auth scheme or deployment URL can be inferred from generated code.
PlannedFile renderReadOpenApi(string project, EntityModel model, string[] keys, string[] exposed, string route) {
    enforce(validProjectName(project), "Invalid project name");
    enforce(isReadRoute(route), "Expected static path with terminal :id");
    auto fields = publicReadFields(model, keys, exposed);
    JSONValue[string] projected;
    JSONValue[] required;
    foreach (field; fields) {
        projected[field.name] = publicFieldSchema(field.type);
        required ~= JSONValue(field.name);
    }
    JSONValue[string] responses;
    responses["200"] = response("Authorized single record", "application/json", objectSchema(projected, required));
    foreach (spec; readProblemSpecs) {
        JSONValue[string] problem = [
            "type": constantSchema(JSONValue("about:blank")), "title": constantSchema(JSONValue(spec.title)),
            "status": constantSchema(JSONValue(spec.status)), "code": constantSchema(JSONValue(spec.code))];
        responses[spec.status.to!string] = response(spec.title, "application/problem+json",
            objectSchema(problem, [JSONValue("type"), JSONValue("title"), JSONValue("status"), JSONValue("code")]));
    }
    auto parameter = JSONValue(["name": JSONValue("id"), "in": JSONValue("path"),
        "required": JSONValue(true), "schema": pathKeySchema(model, keys)]);
    auto operation = JSONValue(["operationId": JSONValue("read" ~ model.name),
        "description": JSONValue("Requires explicit route registration, trusted per-request identity and tenant scope, and full-key authorization before lookup. Authentication mechanism is application-specific and must be documented before publishing."),
        "x-uim-requires-trusted-resolver": JSONValue(true), "parameters": JSONValue([parameter]),
        "responses": JSONValue(responses)]);
    auto path = route[0 .. $-3] ~ "{id}";
    auto document = JSONValue(["openapi": JSONValue("3.1.0"),
        "info": JSONValue(["title": JSONValue(project ~ " " ~ model.name ~ " read API"),
            "version": JSONValue("0.1.0"), "description": JSONValue("Generated design contract, not evidence of a deployed or secured route.")]),
        "paths": JSONValue([path: JSONValue(["get": operation])])]);
    return PlannedFile("docs/openapi_" ~ lower(model.name) ~ ".json", serializeDocument(document) ~ "\n");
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
