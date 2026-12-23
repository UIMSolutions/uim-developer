module uim.developer.codegen.jsoncodec;
import uim.developer.modeling.entity;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import uim.foundation.strings.lower : lower;
import std.array : replace;
import std.exception : enforce;

/// Generate a transport codec, independent of HTTP and persistence.
PlannedFile renderJsonCodec(string project, EntityModel model) {
    enforce(validProjectName(project), "Invalid project name");
    validate(model);
    auto ns = "project_" ~ project.replace("-", "_");
    auto leaf = lower(model.name);
    string encode, decode;
    foreach (field; model.fields) {
        enforce(field.type != DataType.dateTime, "SysTime JSON contract not yet supported");
        auto quoted = "\"" ~ field.name ~ "\"";
        encode ~= "    result[" ~ quoted ~ "] = encodeField(item." ~ field.name ~ ");\n";
        decode ~= "    enforce((" ~ quoted ~ " in input.object) !is null, \"Missing field: " ~ field.name ~ "\");\n";
        decode ~= "    item." ~ field.name ~ " = decodeField!(typeof(item." ~ field.name ~ "))(input[" ~ quoted ~ "]);\n";
    }
    import std.conv : to;
    auto code = (q"END
module @NS@.presentation.http.json_@LEAF@;

import @NS@.domain.entities.entity_@LEAF@ : @ENTITY@;
import std.json : JSONValue, JSONType;
import std.exception : enforce;
import @NS@.presentation.http.jsoncore : encodeField, decodeField;

JSONValue encode@ENTITY@(@ENTITY@ item) {
    JSONValue[string] fields;
    JSONValue result = JSONValue(fields);
@ENCODE@    return result;
}

@ENTITY@ decode@ENTITY@(JSONValue input) {
    enforce(input.type == JSONType.object, "Expected JSON object");
    enforce(input.object.length == @COUNT@, "Unexpected or missing fields");
    @ENTITY@ item;
@DECODE@    return item;
}


END").replace("@NS@", ns).replace("@LEAF@", leaf).replace("@ENTITY@", model.name)
    .replace("@ENCODE@", encode).replace("@DECODE@", decode).replace("@COUNT@", model.fields.length.to!string);
    return PlannedFile("source/" ~ ns ~ "/presentation/http/json_" ~ leaf ~ ".d", code);
}

unittest {
    import std.algorithm : canFind;
    import std.exception : assertThrown;
    auto model = EntityModel("Material", [FieldModel("id", DataType.uuid), FieldModel("quantity", DataType.long_)]);
    auto file = renderJsonCodec("sample", model);
    assert(file.path == "source/project_sample/presentation/http/json_material.d");
    assert(file.content.canFind("encodeMaterial"));
    assert(file.content.canFind("decodeField!(typeof(item.quantity))"));
    assertThrown(renderJsonCodec("sample", EntityModel("Event", [FieldModel("time", DataType.dateTime)])));
}

/// Shared project-local transport runtime.
PlannedFile renderJsonCore(string project) {
    enforce(validProjectName(project), "Invalid project name");
    auto ns = "project_" ~ project.replace("-", "_");
    auto code = (q"CORE
module @NS@.presentation.http.jsoncore;
import std.json : JSONValue, JSONType;
import std.conv : to;
import std.exception : enforce;
import std.math : isFinite;
import std.utf : validate;
import std.uuid : UUID;
import std.datetime : Date;

JSONValue encodeField(T)(T input) {
    static if (is(T == string)) {
        validate(input);
        return JSONValue(input);
    } else static if (is(T == long) || is(T == ulong)) {
        // Decimal strings preserve all 64 bits for JavaScript clients.
        return JSONValue(input.to!string);
    } else static if (is(T == UUID)) return JSONValue(input.toString());
    else static if (is(T == Date)) return JSONValue(input.toISOExtString());
    else static if (is(T == float) || is(T == double)) {
        enforce(isFinite(input), "Nonfinite number");
        return JSONValue(cast(double)input);
    } else static if (is(T == int) || is(T == uint) || is(T == bool))
        return JSONValue(input);
    else static assert(false, "Unsupported JSON field type");
}

T decodeField(T)(JSONValue input) {
    static if (is(T == string) || is(T == long) || is(T == ulong) || is(T == UUID) || is(T == Date)) {
        enforce(input.type == JSONType.string, "Expected JSON string");
        auto text = input.str;
        validate(text);
        static if (is(T == string)) return text;
        else static if (is(T == UUID)) {
            auto result = UUID(text);
            enforce(result.toString() == text, "Noncanonical UUID");
            return result;
        } else static if (is(T == Date)) {
            auto result = Date.fromISOExtString(text);
            enforce(result.toISOExtString() == text, "Noncanonical date");
            return result;
        } else {
            auto result = text.to!T;
            enforce(result.to!string == text, "Noncanonical integer");
            return result;
        }
    } else static if (is(T == bool)) {
        enforce(input.type == JSONType.true_ || input.type == JSONType.false_, "Expected boolean");
        return input.boolean;
    } else static if (is(T == int) || is(T == uint)) {
        long number;
        if (input.type == JSONType.integer) number = input.integer;
        else if (input.type == JSONType.uinteger) {
            enforce(input.uinteger <= cast(ulong)T.max, "Integer outside range");
            number = cast(long)input.uinteger;
        } else throw new Exception("Expected JSON integer");
        enforce(number >= T.min && number <= T.max, "Integer outside range");
        return cast(T)number;
    } else static if (is(T == float) || is(T == double)) {
        double number;
        if (input.type == JSONType.float_) number = input.floating;
        else if (input.type == JSONType.integer) number = cast(double)input.integer;
        else if (input.type == JSONType.uinteger) number = cast(double)input.uinteger;
        else throw new Exception("Expected JSON number");
        auto result = cast(T)number;
        enforce(isFinite(number) && isFinite(result), "Nonfinite number");
        return result;
    } else static assert(false, "Unsupported JSON field type");
}
CORE").replace("@NS@", ns);
    return PlannedFile("source/" ~ ns ~ "/presentation/http/jsoncore.d", code);
}
