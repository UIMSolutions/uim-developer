module uim.developer.modeling.entity;
import std.algorithm : canFind;
import std.exception : enforce;

enum DataType {
    string_, bool_, int_, long_, uint_, ulong_, float_, double_,
    uuid, date, dateTime
}
struct FieldModel {
    string name;
    DataType type;
}
struct EntityModel {
    string name;
    FieldModel[] fields;
}

// Deliberately conservative ASCII identifiers. Reserve language keywords,
// predefined types, special identifiers and generated/imported type names.
bool validIdentifier(string name) {
    if (!name.length || name.length > 64) return false;
    bool letter(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
    if (!letter(name[0])) return false;
    foreach (c; name)
        if (!letter(c) && !(c >= '0' && c <= '9') && c != '_') return false;
    enum reserved = "abstract alias align asm assert auto body bool break byte case cast catch cdouble cent cfloat char class const continue creal dchar debug default delegate delete deprecated do double else enum export extern false final finally float for foreach foreach_reverse function goto idouble if ifloat immutable import in inout int interface invariant ireal is lazy long macro mixin module new nothrow null out override package pragma private protected public pure real ref return scope shared short static struct super switch synchronized template this throw true try typedef typeid typeof ubyte ucent uint ulong union unittest ushort version void volatile wchar while with string wstring dstring size_t ptrdiff_t Object Throwable Exception Error UUID Date SysTime init sizeof alignof mangleof stringof tupleof offsetof";
    import std.string : split;
    return !reserved.split.canFind(name);
}

DataType parseDataType(string value) {
    switch (value) {
        case "string": return DataType.string_;
        case "bool": return DataType.bool_;
        case "int": return DataType.int_;
        case "long": return DataType.long_;
        case "uint": return DataType.uint_;
        case "ulong": return DataType.ulong_;
        case "float": return DataType.float_;
        case "double": return DataType.double_;
        case "UUID": return DataType.uuid;
        case "Date": return DataType.date;
        case "SysTime": return DataType.dateTime;
        default: throw new Exception("Unsupported field type: " ~ value);
    }
}

void validate(EntityModel model) {
    enforce(validIdentifier(model.name) && model.name[0] >= 'A' && model.name[0] <= 'Z',
        "Entity name must be an uppercase-leading, non-reserved identifier");
    enforce(model.fields.length > 0 && model.fields.length <= 256, "Expected 1 to 256 fields");
    string[] seen;
    foreach (field; model.fields) {
        enforce(validIdentifier(field.name), "Invalid field name: " ~ field.name);
        enforce(field.name != model.name && !seen.canFind(field.name), "Duplicate or conflicting field: " ~ field.name);
        seen ~= field.name;
    }
}

/// Explicit bounded identity; fields follow declaration order.
void validateIdentityNames(string[] keys) {
    enforce(keys.length >= 1 && keys.length <= 8, "Expected 1 to 8 identity fields");
    string[] seen;
    foreach (key; keys) {
        enforce(validIdentifier(key) && !seen.canFind(key), "Invalid or duplicate identity field: " ~ key);
        if (keys.length > 1)
            enforce(!["isIdentifierKey", "opEquals", "opCmp", "opAssign", "toHash", "toString"].canFind(key),
                "Reserved composite identity field: " ~ key);
        seen ~= key;
    }
}

string[] parseCompositeKeyFields(string value) {
    import std.string : split;
    auto keys = value.split(",");
    enforce(keys.length >= 2, "--keys requires at least two comma-separated fields");
    validateIdentityNames(keys);
    return keys;
}

void validateIdentityFields(EntityModel model, string[] keys) {
    validate(model);
    validateIdentityNames(keys);
    string[] ordered;
    foreach (field; model.fields) {
        if (!keys.canFind(field.name)) continue;
        enforce([DataType.string_, DataType.int_, DataType.uint_, DataType.long_, DataType.ulong_, DataType.uuid].canFind(field.type),
            "Unsupported identity field type: " ~ field.name);
        if (keys.length > 1)
            enforce(field.name != model.name ~ "Identity", "Field conflicts with generated identity type");
        ordered ~= field.name;
    }
    enforce(ordered == keys, "Identity fields must exist and follow entity field order");
}

unittest {
    import std.exception : assertThrown;
    auto model = EntityModel("Stock", [FieldModel("plant", DataType.string_), FieldModel("number", DataType.long_), FieldModel("enabled", DataType.bool_)]);
    validateIdentityFields(model, ["plant", "number"]);
    assert(parseCompositeKeyFields("plant,number") == ["plant", "number"]);
    foreach (invalid; ["plant", "plant,", "plant,plant", "plant,isIdentifierKey", "a,b,c,d,e,f,g,h,i"])
        assertThrown(parseCompositeKeyFields(invalid));
    assertThrown(validateIdentityFields(model, ["number", "plant"]));
    assertThrown(validateIdentityFields(model, ["plant", "missing"]));
    assertThrown(validateIdentityFields(model, ["plant", "enabled"]));
}

unittest {
    import std.exception : assertThrown;
    assert(validIdentifier("version_"));
    assert(!validIdentifier("version"));
    assert(!validIdentifier("../bad"));
    assertThrown(parseDataType("string; import std.stdio"));
    assertThrown(validate(EntityModel("Material", [FieldModel("id", DataType.string_), FieldModel("id", DataType.uuid)])));
}
