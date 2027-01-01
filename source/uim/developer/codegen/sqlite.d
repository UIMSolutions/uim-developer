module uim.developer.codegen.sqlite;
import uim.developer.modeling.entity;
import uim.developer.codegen.schema : renderSchema, identityColumns;
import uim.developer.scaffolding.plan : PlannedFile;
import uim.foundation.strings.lower : lower;
import std.array : replace, join;
import std.conv : to;
import std.exception : enforce;
import std.algorithm : canFind, map;

/// Generates only entity-specific SQL and mapping. Schema application is explicit.
PlannedFile renderSQLiteRepository(string project, EntityModel model, string key = "id", string[] uniqueFields = null) {
    return renderSQLiteRepository(project, model, [key], uniqueFields);
}

PlannedFile renderSQLiteRepository(string project, EntityModel model, string[] keys, string[] uniqueFields = null) {
    renderSchema(project, model, "sqlite", keys, uniqueFields);
    auto keyColumns = identityColumns(keys);
    bool composite = keys.length > 1;
    foreach (field; model.fields)
        enforce(field.type != DataType.dateTime && field.type != DataType.ulong_, "Unsupported SQLite codec: " ~ field.name);
    auto ns = "project_" ~ project.replace("-", "_");
    auto leaf = lower(model.name);
    string[] columns, placeholders, assignments;
    string readFields, createBindings, updateBindings, summaries;
    auto table = "\"entity_" ~ leaf ~ "\"";
    int updateIndex = 1;
    foreach (i, field; model.fields) {
        auto quoted = "\"" ~ field.name ~ "\"";
        columns ~= quoted;
        if ([DataType.int_, DataType.uint_, DataType.long_, DataType.float_, DataType.double_].canFind(field.type)) {
            auto sql = "SELECT MIN(" ~ quoted ~ "), MAX(" ~ quoted ~ "), AVG(" ~ quoted ~ ") FROM " ~ table;
            summaries ~= (q"SUMMARY
    /// Empty tables have no extrema or average.
    bool summarize_@FIELD@(out typeof(@ENTITY@.init.@FIELD@) low, out typeof(@ENTITY@.init.@FIELD@) high, out double mean) {
        auto c = new Connection(path, false);
        scope(exit) c.close();
        auto stmt = c.prepare(@SQL@);
        scope(exit) sqlite3_finalize(stmt);
        enforce(sqlite3_step(stmt) == ROW, "SQLite aggregate failed");
        // Generated columns are NOT NULL. Only an empty set yields NULL.
        if (sqlite3_column_type(stmt, 0) == 5) return false; // SQLITE_NULL
        low = readValue!(typeof(low))(stmt, 0);
        high = readValue!(typeof(high))(stmt, 1);
        mean = readValue!double(stmt, 2);
        return true;
    }

SUMMARY").replace("@FIELD@", field.name).replace("@SQL@", literal(sql));
        }
        placeholders ~= "?";
        readFields ~= "    item." ~ field.name ~ " = readValue!(typeof(item." ~ field.name ~ "))(stmt, " ~ i.to!string ~ ");\n";
        createBindings ~= "        bindValue(c, stmt, " ~ (i + 1).to!string ~ ", item." ~ field.name ~ ");\n";
        if (!keys.canFind(field.name)) {
            assignments ~= quoted ~ " = ?";
            updateBindings ~= "        bindValue(c, stmt, " ~ updateIndex.to!string ~ ", item." ~ field.name ~ ");\n";
            ++updateIndex;
        }
    }
    // A key-only entity still has a meaningful existence-preserving update.
    if (!assignments.length) assignments ~= keyColumns[0] ~ " = " ~ keyColumns[0];
    string keyBindings;
    foreach (i, key; keys) {
        updateBindings ~= "        bindValue(c, stmt, " ~ updateIndex.to!string ~ ", item." ~ key ~ ");\n";
        ++updateIndex;
        keyBindings ~= "        bindValue(c, stmt, " ~ (i + 1).to!string ~ ", " ~ (composite ? "parts." ~ key : "key") ~ ");\n";
    }
    auto keyGuard = composite ? "        if (!key.isAssigned) return false;\n        auto parts = key.value;\n" : "";
    auto predicate = " WHERE " ~ keyColumns.map!(column => column ~ " = ?").join(" AND ");
    auto selectSQL = "SELECT " ~ columns.join(", ") ~ " FROM " ~ table;
    auto insertSQL = "INSERT INTO " ~ table ~ " (" ~ columns.join(", ") ~ ") VALUES (" ~ placeholders.join(", ") ~ ") ON CONFLICT(" ~ keyColumns.join(", ") ~ ") DO NOTHING";
    auto updateSQL = "UPDATE " ~ table ~ " SET " ~ assignments.join(", ") ~ predicate;
    auto deleteSQL = "DELETE FROM " ~ table ~ predicate;
    auto code = (q"END
module @NS@.infrastructure.persistence.sqlite_@LEAF@;

import @NS@.domain.entities.entity_@LEAF@ : @ENTITY@;
import @NS@.domain.repositories.repository_@LEAF@ : @ENTITY@Repository, @ENTITY@Key;
import @NS@.infrastructure.persistence.sqlitecore;
import @NS@.infrastructure.persistence.sqlitecodec;
import std.exception : enforce;

private @ENTITY@ mapRow(sqlite3_stmt* stmt) {
    @ENTITY@ item;
@READ@    return item;
}

/// Apply the reviewed schema before use. Opens only an existing database.
final class SQLite@ENTITY@Repository : @ENTITY@Repository {
    private string path;
    this(string path) {
        enforce(path.length > 0, "Database path required");
        this.path = path;
    }

    long count() {
        auto c = new Connection(path, false);
        scope(exit) c.close();
        auto stmt = c.prepare(@COUNT@);
        scope(exit) sqlite3_finalize(stmt);
        enforce(sqlite3_step(stmt) == ROW, "SQLite count failed");
        return readValue!long(stmt, 0);
    }

    bool has(@ENTITY@Key key) {
@KEYGUARD@        auto c = new Connection(path, false);
        scope(exit) c.close();
        auto stmt = c.prepare(@HAS@);
        scope(exit) sqlite3_finalize(stmt);
@KEYBIND@        enforce(sqlite3_step(stmt) == ROW, "SQLite existence check failed");
        return readValue!bool(stmt, 0);
    }

@SUMMARIES@    @ENTITY@[] list() {
        auto c = new Connection(path, false);
        scope(exit) c.close();
        auto stmt = c.prepare(@SELECT@);
        scope(exit) sqlite3_finalize(stmt);
        @ENTITY@[] items;
        while (true) {
            auto rc = sqlite3_step(stmt);
            if (rc == DONE) return items;
            enforce(rc == ROW, "SQLite read failed");
            items ~= mapRow(stmt);
        }
    }

    bool find(@ENTITY@Key key, out @ENTITY@ item) {
@KEYGUARD@        auto c = new Connection(path, false);
        scope(exit) c.close();
        auto stmt = c.prepare(@FIND@);
        scope(exit) sqlite3_finalize(stmt);
@KEYBIND@        auto rc = sqlite3_step(stmt);
        if (rc == DONE) return false;
        enforce(rc == ROW, "SQLite read failed");
        item = mapRow(stmt);
        return true;
    }

    bool create(@ENTITY@ item) {
        auto c = new Connection(path, false);
        scope(exit) c.close();
        auto stmt = c.prepare(@INSERT@);
        scope(exit) sqlite3_finalize(stmt);
@CREATE@        enforce(sqlite3_step(stmt) == DONE, "SQLite insert failed");
        return sqlite3_changes(c.db) != 0;
    }

    bool update(@ENTITY@ item) {
        auto c = new Connection(path, false);
        scope(exit) c.close();
        auto stmt = c.prepare(@UPDATE@);
        scope(exit) sqlite3_finalize(stmt);
@UPDATEBIND@        enforce(sqlite3_step(stmt) == DONE, "SQLite update failed");
        return sqlite3_changes(c.db) != 0;
    }

    bool remove(@ENTITY@Key key) {
@KEYGUARD@        auto c = new Connection(path, false);
        scope(exit) c.close();
        auto stmt = c.prepare(@DELETE@);
        scope(exit) sqlite3_finalize(stmt);
@KEYBIND@        enforce(sqlite3_step(stmt) == DONE, "SQLite delete failed");
        return sqlite3_changes(c.db) != 0;
    }
}
END").replace("@SUMMARIES@", summaries).replace("@NS@", ns).replace("@LEAF@", leaf).replace("@ENTITY@", model.name)
    .replace("@READ@", readFields).replace("@CREATE@", createBindings).replace("@UPDATEBIND@", updateBindings)
    .replace("@KEYGUARD@", keyGuard).replace("@KEYBIND@", keyBindings)
    .replace("@COUNT@", literal("SELECT COUNT(*) FROM " ~ table))
    .replace("@HAS@", literal("SELECT EXISTS(SELECT 1 FROM " ~ table ~ predicate ~ ")"))
    .replace("@SELECT@", literal(selectSQL ~ " ORDER BY " ~ keyColumns.join(", ")))
    .replace("@FIND@", literal(selectSQL ~ predicate)).replace("@INSERT@", literal(insertSQL))
    .replace("@UPDATE@", literal(updateSQL)).replace("@DELETE@", literal(deleteSQL));
    return PlannedFile("source/" ~ ns ~ "/infrastructure/persistence/sqlite_" ~ leaf ~ ".d", code);
}

private string literal(string sql) {
    return "\"" ~ sql.replace("\\", "\\\\").replace("\"", "\\\"") ~ "\"";
}

unittest {
    import std.algorithm : canFind;
    import std.exception : assertThrown;
    auto model = EntityModel("Warehouse", [FieldModel("code", DataType.string_)]);
    auto file = renderSQLiteRepository("sample", model, "code");
    assert(file.content.canFind("class SQLiteWarehouseRepository"));
    assert(file.content.canFind("item.code"));
    assert(file.content.canFind("SELECT COUNT(*) FROM"));
    assert(file.content.canFind("SELECT EXISTS(SELECT 1 FROM"));
    assert(!file.content.canFind("summarize_code"));
    assert(file.content.canFind("ON CONFLICT"));
    assertThrown(renderSQLiteRepository("sample", EntityModel("Bad", [FieldModel("id", DataType.uuid), FieldModel("time", DataType.dateTime)])));
}

unittest {
    import std.algorithm : canFind;
    auto model = EntityModel("Stock", [FieldModel("plant", DataType.string_), FieldModel("quantity", DataType.long_), FieldModel("lot", DataType.uuid)]);
    auto file = renderSQLiteRepository("sample", model, ["plant", "lot"]);
    assert(file.content.canFind("bool summarize_quantity("));
    assert(!file.content.canFind("summarize_lot"));
    assert(file.content.canFind("bindValue(c, stmt, 1, parts.plant);"));
    assert(file.content.canFind("bindValue(c, stmt, 2, parts.lot);"));
    assert(file.content.canFind("bindValue(c, stmt, 1, item.quantity);"));
    assert(file.content.canFind("bindValue(c, stmt, 2, item.plant);"));
    assert(file.content.canFind("bindValue(c, stmt, 3, item.lot);"));
    assert(file.content.canFind(`WHERE \"plant\" = ? AND \"lot\" = ?`));
    assert(file.content.canFind("if (!key.isAssigned) return false;"));
}
