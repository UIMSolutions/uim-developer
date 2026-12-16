module uim.developer.codegen.schema;
import uim.developer.modeling.entity;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import std.ascii : toLower;
import std.exception : enforce;
import std.algorithm : canFind;

private string lower(string name) {
    string result;
    foreach (c; name) result ~= toLower(c);
    return result;
}

private string sqlType(DataType type, bool pg, string column) {
    final switch (type) {
        case DataType.string_: return "TEXT";
        case DataType.bool_: return pg ? "BOOLEAN" : "INTEGER CHECK (" ~ column ~ " IN (0,1))";
        case DataType.int_: return pg ? "INTEGER" : "INTEGER CHECK (" ~ column ~ " BETWEEN -2147483648 AND 2147483647)";
        case DataType.long_: return pg ? "BIGINT" : "INTEGER";
        case DataType.uint_: return (pg ? "BIGINT" : "INTEGER") ~ " CHECK (" ~ column ~ " BETWEEN 0 AND 4294967295)";
        case DataType.ulong_:
            // SQLite has no unsigned 64-bit integer representation. Reject
            // until a canonical codec and round-trip tests are available.
            enforce(pg, "SQLite ulong requires an explicit codec; not supported");
            return "NUMERIC(20,0) CHECK (" ~ column ~ " BETWEEN 0 AND 18446744073709551615)";
        case DataType.float_: return "REAL";
        case DataType.double_: return pg ? "DOUBLE PRECISION" : "REAL";
        case DataType.uuid: return pg ? "UUID" : "TEXT";
        case DataType.date: return pg ? "DATE" : "TEXT";
        case DataType.dateTime: return pg ? "TIMESTAMPTZ" : "TEXT";
    }
}

/// Initial DDL only. Never executes SQL or edits migration registries.
PlannedFile renderSchema(string project, EntityModel model, string database, string key = "id", string[] uniqueFields = null) {
    enforce(validProjectName(project), "Invalid project name");
    validate(model);
    enforce(database == "sqlite" || database == "postgres", "Expected sqlite or postgres");
    enforce(validIdentifier(key), "Invalid key");
    auto table = "entity_" ~ lower(model.name);
    enforce(table.length <= 63, "SQL table identifier too long");
    bool keyFound;
    string[] names, folded;
    foreach (field; model.fields) {
        enforce(field.name.length <= 63 && !folded.canFind(lower(field.name)), "SQL column collision or excessive length");
        names ~= field.name;
        folded ~= lower(field.name);
        if (field.name == key) {
            keyFound = true;
            enforce([DataType.string_, DataType.int_, DataType.long_, DataType.uint_, DataType.ulong_, DataType.uuid].canFind(field.type), "Unsupported primary key type");
        }
    }
    enforce(keyFound, "Primary key field missing");
    string[] seen;
    foreach (name; uniqueFields) {
        enforce(names.canFind(name) && name != key && !seen.canFind(name), "Invalid or duplicate unique field");
        seen ~= name;
    }
    bool pg = database == "postgres";
    string code = "-- Initial schema; review before applying. No automatic migration.\nCREATE TABLE \"" ~ table ~ "\" (\n";
    foreach (i, field; model.fields) {
        auto column = "\"" ~ field.name ~ "\"";
        code ~= "    " ~ column ~ " " ~ sqlType(field.type, pg, column) ~ " NOT NULL";
        if (field.name == key) code ~= " PRIMARY KEY";
        if (uniqueFields.canFind(field.name)) code ~= " UNIQUE";
        code ~= i + 1 == model.fields.length ? "\n" : ",\n";
    }
    code ~= pg ? ");\n" : ") STRICT;\n";
    return PlannedFile("schema/" ~ database ~ "_" ~ table ~ ".sql", code);
}

unittest {
    import std.exception : assertThrown;
    auto model = EntityModel("Material", [FieldModel("id", DataType.uuid), FieldModel("quantity", DataType.uint_)]);
    auto file = renderSchema("sample", model, "sqlite");
    assert(file.path == "schema/sqlite_entity_material.sql");
    assert(file.content.canFind("\"id\" TEXT NOT NULL PRIMARY KEY"));
    assert(file.content.canFind("STRICT"));
    assert(renderSchema("sample", model, "postgres").content.canFind("\"id\" UUID"));
    assertThrown(renderSchema("sample", model, "sqlite", "missing"));
    assertThrown(renderSchema("sample", EntityModel("Counter", [FieldModel("id", DataType.ulong_)]), "sqlite"));
    assertThrown(renderSchema("sample", EntityModel("Counter", [FieldModel("id", DataType.string_), FieldModel("ID", DataType.string_)]), "sqlite"));
}
