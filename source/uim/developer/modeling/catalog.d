module uim.developer.modeling.catalog;
import uim.developer.modeling.entity : EntityModel, FieldModel, parseDataType;
import uim.developer.modeling.emf : toEmfMetadata;
import uim.foundation.emf.registry : ModelRegistry;
import uim.foundation.emf.exporting : serializeModelCatalog;
import uim.foundation.json : parseDocument, jsonEqual;
import std.exception : enforce;
import std.string : strip;

struct ImportedModel {
    EntityModel model;
    string[] keys;

    /// Scalar-only accessor; never silently return the first component.
    @property string key() const {
        enforce(keys.length == 1, "Expected a single identity field");
        return keys[0];
    }
}

/// Accept only the lossless, canonical single-entity Developer catalog subset.
/// Re-export comparison rejects unknown metadata, constraints and relationships.
/// Canonical bytes also reject duplicate JSON keys, which a DOM may collapse.
ImportedModel importModelCatalog(string document) {
    enforce(document.length <= 1_048_576, "Model catalog exceeds 1 MiB");
    auto root = parseDocument(document);
    enforce(root["format"].str == "uim.emf.model-catalog" &&
        root["schemaVersion"].str == "0.1", "Unsupported catalog format");
    auto entities = root["entities"].array;
    enforce(entities.length == 1, "Expected exactly one entity");
    auto entity = entities[0];
    auto keys = entity["identityFields"].array;
    enforce(keys.length >= 1 && keys.length <= 8, "Expected 1 to 8 identity fields");
    ImportedModel result;
    result.model.name = entity["name"].str;
    foreach (key; keys) result.keys ~= key.str;
    auto fields = entity["fields"].array;
    enforce(fields.length > 0 && fields.length <= 256, "Invalid field count");
    foreach (field; fields)
        result.model.fields ~= FieldModel(field["name"].str, parseDataType(field["typeName"].str));
    auto registry = new ModelRegistry();
    enforce(registry.register(toEmfMetadata(result.model, result.keys)), "Duplicate entity");
    auto canonical = serializeModelCatalog(registry);
    enforce(jsonEqual(root, parseDocument(canonical)), "Unsupported or inconsistent model metadata");
    enforce(document.strip == canonical, "Expected canonical Developer catalog encoding");
    return result;
}

unittest {
    import uim.developer.codegen.metadata : renderMetadata;
    import uim.developer.modeling.entity : DataType;
    import std.exception : assertThrown;
    import std.array : replace;
    auto model = EntityModel("Material", [FieldModel("code", DataType.uuid), FieldModel("quantity", DataType.ulong_)]);
    auto text = renderMetadata("sample", model, "code").content;
    auto imported = importModelCatalog(text);
    assert(imported.key == "code");
    assert(imported.model == model);
    assert(renderMetadata("sample", imported.model, imported.key).content == text);
    assertThrown(importModelCatalog(text.replace("\"schemaVersion\":\"0.1\"", "\"schemaVersion\":\"0.2\"")));
    assertThrown(importModelCatalog(text.replace("\"typeName\":\"ulong\"", "\"typeName\":\"Decimal\"")));
    assertThrown(importModelCatalog(text.replace("\"required\":true", "\"required\":false")));
    assertThrown(importModelCatalog(text.replace("\"constraints\":{}", "\"constraints\":{\"minimum\":0}")));
    assertThrown(importModelCatalog(text.replace("\"schemaVersion\":", "\"schemaVersion\":\"0.1\",\"schemaVersion\":")));
}

unittest {
    import uim.developer.codegen.metadata : renderMetadata;
    import uim.developer.modeling.entity : DataType;
    import std.exception : assertThrown;
    import std.array : replace;
    auto model = EntityModel("Stock", [FieldModel("plant", DataType.string_), FieldModel("number", DataType.long_), FieldModel("lot", DataType.uuid)]);
    auto text = renderMetadata("sample", model, ["plant", "number", "lot"]).content;
    auto imported = importModelCatalog(text);
    assert(imported.model == model && imported.keys == ["plant", "number", "lot"]);
    assertThrown(imported.key);
    assert(renderMetadata("sample", imported.model, imported.keys).content == text);
    assertThrown(importModelCatalog(text.replace(`"identityFields":["plant","number","lot"]`, `"identityFields":["number","plant","lot"]`)));
    assertThrown(importModelCatalog(text.replace(`"identityFields":["plant","number","lot"]`, `"identityFields":["plant","plant","lot"]`)));
}
