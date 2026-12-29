module uim.developer.codegen.postgres;
import uim.developer.modeling.entity;
import uim.developer.codegen.schema : renderSchema, identityColumns;
import uim.developer.scaffolding.plan : PlannedFile;
import uim.foundation.strings.lower : lower;
import std.array : replace, join;
import std.conv : to;
import std.exception : enforce;
import std.algorithm : canFind;

/// Generates entity-specific SQL; connection and codecs remain shared.
PlannedFile renderPostgresRepository(string project, EntityModel model, string key = "id", string[] uniqueFields = null) {
    return renderPostgresRepository(project, model, [key], uniqueFields);
}

PlannedFile renderPostgresRepository(string project, EntityModel model, string[] keys, string[] uniqueFields = null) {
    renderSchema(project, model, "postgres", keys, uniqueFields);
    auto keyColumns = identityColumns(keys);
    bool composite = keys.length > 1;
    foreach (field; model.fields)
        enforce(field.type != DataType.dateTime, "Unsupported PostgreSQL codec: " ~ field.name);
    auto ns = "project_" ~ project.replace("-", "_");
    auto leaf = lower(model.name);
    string[] cols, marks, sets, createArgs, updateArgs;
    string readFields;
    foreach (i, field; model.fields) {
        auto quoted = "\"" ~ field.name ~ "\"";
        cols ~= quoted;
        marks ~= "$" ~ (i + 1).to!string;
        readFields ~= "    item." ~ field.name ~ " = readValue!(typeof(item." ~ field.name ~ "))(result, row, " ~ i.to!string ~ ");\n";
        createArgs ~= "encodeValue(item." ~ field.name ~ ")";
        if (!keys.canFind(field.name)) {
            sets ~= quoted ~ " = $" ~ (updateArgs.length + 1).to!string;
            updateArgs ~= "encodeValue(item." ~ field.name ~ ")";
        }
    }
    if (!sets.length) sets ~= keyColumns[0] ~ " = " ~ keyColumns[0];
    string[] keyArgs, predicates, updatePredicates;
    foreach (i, key; keys) {
        keyArgs ~= "encodeValue(" ~ (composite ? "parts." ~ key : "key") ~ ")";
        predicates ~= keyColumns[i] ~ " = $" ~ (i + 1).to!string;
        updateArgs ~= "encodeValue(item." ~ key ~ ")";
        updatePredicates ~= keyColumns[i] ~ " = $" ~ updateArgs.length.to!string;
    }
    auto keyGuard = composite ? "        if (!key.isAssigned) return false;\n        auto parts = key.value;\n" : "";
    auto predicate = " WHERE " ~ predicates.join(" AND ");
    auto table = "\"entity_" ~ leaf ~ "\"";
    auto selectSQL = "SELECT " ~ cols.join(", ") ~ " FROM " ~ table;
    auto insertSQL = "INSERT INTO " ~ table ~ " (" ~ cols.join(", ") ~ ") VALUES (" ~ marks.join(", ") ~ ") ON CONFLICT(" ~ keyColumns.join(", ") ~ ") DO NOTHING";
    auto updateSQL = "UPDATE " ~ table ~ " SET " ~ sets.join(", ") ~ " WHERE " ~ updatePredicates.join(" AND ");
    auto code = (q"END
module @NS@.infrastructure.persistence.postgres_@LEAF@;
import @NS@.domain.entities.entity_@LEAF@ : @ENTITY@;
import @NS@.domain.repositories.repository_@LEAF@ : @ENTITY@Repository, @ENTITY@Key;
import @NS@.infrastructure.persistence.postgrescore;
import @NS@.infrastructure.persistence.postgrescodec;
import std.string : fromStringz;
import std.exception : enforce;

private @ENTITY@ mapRow(PGresult* result, int row) {
    @ENTITY@ item;
@READ@    return item;
}

/// Apply the reviewed schema before use; libpq environment selects the database.
final class Postgres@ENTITY@Repository : @ENTITY@Repository {
    @ENTITY@[] list() {
        auto c = new Connection;
        scope(exit) c.close();
        auto result = c.query(@SELECT@);
        scope(exit) PQclear(result);
        @ENTITY@[] items;
        foreach (row; 0 .. PQntuples(result))
            items ~= mapRow(result, row);
        return items;
    }

    bool find(@ENTITY@Key key, out @ENTITY@ item) {
@KEYGUARD@        auto c = new Connection;
        scope(exit) c.close();
        auto result = c.query(@FIND@, [@KEYARGS@]);
        scope(exit) PQclear(result);
        if (!PQntuples(result)) return false;
        enforce(PQntuples(result) == 1, "Nonunique repository identity");
        item = mapRow(result, 0);
        return true;
    }

    bool create(@ENTITY@ item) {
        return change(@INSERT@, [@CREATEARGS@]);
    }

    bool update(@ENTITY@ item) {
        return change(@UPDATE@, [@UPDATEARGS@]);
    }

    bool remove(@ENTITY@Key key) {
@KEYGUARD@        return change(@DELETE@, [@KEYARGS@]);
    }

    private bool change(string sql, string[] args) {
        auto c = new Connection;
        scope(exit) c.close();
        auto result = c.query(sql, args);
        scope(exit) PQclear(result);
        auto count = PQcmdTuples(result).fromStringz;
        enforce(count == "0" || count == "1", "Unexpected repository row count");
        return count == "1";
    }
}
END").replace("@NS@", ns).replace("@LEAF@", leaf).replace("@ENTITY@", model.name)
    .replace("@READ@", readFields).replace("@CREATEARGS@", createArgs.join(", "))
    .replace("@UPDATEARGS@", updateArgs.join(", "))
    .replace("@KEYGUARD@", keyGuard).replace("@KEYARGS@", keyArgs.join(", "))
    .replace("@SELECT@", literal(selectSQL ~ " ORDER BY " ~ keyColumns.join(", ")))
    .replace("@FIND@", literal(selectSQL ~ predicate))
    .replace("@INSERT@", literal(insertSQL)).replace("@UPDATE@", literal(updateSQL))
    .replace("@DELETE@", literal("DELETE FROM " ~ table ~ predicate));
    return PlannedFile("source/" ~ ns ~ "/infrastructure/persistence/postgres_" ~ leaf ~ ".d", code);
}

private string literal(string sql) {
    return "\"" ~ sql.replace("\\", "\\\\").replace("\"", "\\\"") ~ "\"";
}

unittest {
    import std.algorithm : canFind;
    import std.exception : assertThrown;
    auto file = renderPostgresRepository("sample", EntityModel("Warehouse", [FieldModel("code", DataType.string_)]), "code");
    assert(file.content.canFind("class PostgresWarehouseRepository"));
    assert(file.content.canFind(" = $1"));
    assert(file.content.canFind("encodeValue(item.code)"));
    assertThrown(renderPostgresRepository("sample", EntityModel("Event", [FieldModel("id", DataType.uuid), FieldModel("time", DataType.dateTime)])));
}

unittest {
    import std.algorithm : canFind;
    auto model = EntityModel("Stock", [FieldModel("plant", DataType.string_), FieldModel("quantity", DataType.long_), FieldModel("lot", DataType.uuid)]);
    auto file = renderPostgresRepository("sample", model, ["plant", "lot"]);
    assert(file.content.canFind("encodeValue(parts.plant), encodeValue(parts.lot)"));
    assert(file.content.canFind("encodeValue(item.quantity), encodeValue(item.plant), encodeValue(item.lot)"));
    assert(file.content.canFind(`WHERE \"plant\" = $1 AND \"lot\" = $2`));
    assert(file.content.canFind(`WHERE \"plant\" = $2 AND \"lot\" = $3`));
    assert(file.content.canFind("if (!key.isAssigned) return false;"));
}
