// Unmodified 0.3.6a template output for Legacy(code:string, quantity:long).
// Regression fixture from main 90498546b70ac368f886c2245568f10613fe8500; not production code.
module project_model_sample.presentation.http.json_legacy;

import project_model_sample.domain.entities.entity_legacy : Legacy;
import std.json : JSONValue, JSONType;
import std.conv : to;
import std.exception : enforce;
import std.math : isFinite;
import std.utf : validate;
import std.uuid : UUID;
import std.datetime : Date;

JSONValue encodeLegacy(Legacy item) {
    JSONValue[string] fields;
    JSONValue result = JSONValue(fields);
    result["code"] = encodeField(item.code);
    result["quantity"] = encodeField(item.quantity);
    return result;
}

Legacy decodeLegacy(JSONValue input) {
    enforce(input.type == JSONType.object, "Expected JSON object");
    enforce(input.object.length == 2, "Unexpected or missing fields");
    Legacy item;
    enforce(("code" in input.object) !is null, "Missing field: code");
    item.code = decodeField!(typeof(item.code))(input["code"]);
    enforce(("quantity" in input.object) !is null, "Missing field: quantity");
    item.quantity = decodeField!(typeof(item.quantity))(input["quantity"]);
    return item;
}

private JSONValue encodeField(T)(T input) {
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

private T decodeField(T)(JSONValue input) {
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
