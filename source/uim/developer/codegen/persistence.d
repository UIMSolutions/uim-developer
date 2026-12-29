module uim.developer.codegen.persistence;
import uim.developer.modeling.entity : validIdentifier, validateIdentityNames;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import uim.foundation.strings.lower : lower;
import std.array : replace;
import std.exception : enforce;

PlannedFile renderMemoryRepository(string project, string entity, string key = "id") {
    enforce(validIdentifier(key), "Invalid key field");
    return renderMemory(project, entity, "", "@ENTITY@.init." ~ key, "item." ~ key);
}

PlannedFile renderMemoryRepository(string project, string entity, string[] keys) {
    validateIdentityNames(keys);
    if (keys.length == 1) return renderMemoryRepository(project, entity, keys[0]);
    return renderMemory(project, entity, ", keyOf@ENTITY@", "keyOf@ENTITY@(@ENTITY@.init)", "keyOf@ENTITY@(item)");
}

private PlannedFile renderMemory(string project, string entity, string keyImport, string keyTypeExpression, string keyExpression) {
    enforce(validProjectName(project), "Invalid project name");
    enforce(validIdentifier(entity) && entity[0] >= 'A' && entity[0] <= 'Z', "Invalid entity name");
    auto ns = "project_" ~ project.replace("-", "_");
    auto leaf = lower(entity);
    auto code = (q"END
module @NS@.infrastructure.persistence.memory_@LEAF@;

import @NS@.domain.entities.entity_@LEAF@ : @ENTITY@;
import @NS@.domain.repositories.repository_@LEAF@ : @ENTITY@Repository, @ENTITY@Key@KEY_IMPORT@;

static assert(is(typeof(@KEY_TYPE_EXPR@) == @ENTITY@Key), "Key type differs from repository port");

/// Instance-local adapter. Use only from a single execution context.
/// No shared global state, persistence or ordering guarantee.
final class Memory@ENTITY@Repository : @ENTITY@Repository {
    private @ENTITY@[@ENTITY@Key] records;

    @ENTITY@[] list() { return records.values; }

    bool find(@ENTITY@Key key, out @ENTITY@ item) {
        auto found = key in records;
        if (found is null) return false;
        item = *found;
        return true;
    }

    bool create(@ENTITY@ item) {
        auto key = @KEY_EXPR@;
        if (key in records) return false;
        records[key] = item;
        return true;
    }

    bool update(@ENTITY@ item) {
        auto key = @KEY_EXPR@;
        if (!(key in records)) return false;
        records[key] = item;
        return true;
    }

    bool remove(@ENTITY@Key key) { return records.remove(key); }
}

unittest {
    auto repo = new Memory@ENTITY@Repository;
    auto independent = new Memory@ENTITY@Repository;
    @ENTITY@ item, found;
    auto key = @KEY_EXPR@;
    assert(repo.list().length == 0);
    assert(!repo.find(key, found));
    assert(!repo.update(item));
    assert(!repo.remove(key));
    assert(repo.create(item));
    assert(!repo.create(item));
    assert(repo.find(key, found));
    assert(repo.list().length == 1);
    assert(independent.list().length == 0);
    assert(repo.update(item));
    assert(repo.remove(key));
    assert(!repo.find(key, found));
}
END").replace("@KEY_IMPORT@", keyImport).replace("@KEY_TYPE_EXPR@", keyTypeExpression).replace("@KEY_EXPR@", keyExpression)
        .replace("@NS@", ns).replace("@LEAF@", leaf).replace("@ENTITY@", entity);
    return PlannedFile("source/" ~ ns ~ "/infrastructure/persistence/memory_" ~ leaf ~ ".d", code);
}

unittest {
    import std.algorithm : canFind;
    auto file = renderMemoryRepository("sample", "Warehouse", "code");
    assert(file.path == "source/project_sample/infrastructure/persistence/memory_warehouse.d");
    assert(file.content.canFind("item.code"));
    assert(file.content.canFind("WarehouseRepository"));
}

unittest {
    import std.algorithm : canFind;
    auto file = renderMemoryRepository("sample", "Stock", ["plant", "number"]);
    assert(file.content.canFind("auto key = keyOfStock(item);"));
    assert(file.content.canFind("StockRepository, StockKey, keyOfStock;"));
    assert(renderMemoryRepository("sample", "Stock", ["id"]).content == renderMemoryRepository("sample", "Stock").content);
}
