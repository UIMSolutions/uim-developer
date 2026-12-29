module uim.developer.modeling.emf;
import uim.developer.modeling.entity : EntityModel, FieldModel, DataType, validateIdentityFields, parseDataType;
import uim.foundation.emf.metadata : EntityMetadata, EntityField, FieldKind;
import uim.foundation.emf.exporting : exportEntity;
import std.algorithm : canFind;

/// Preserve the exact generator type vocabulary, not compiler-dependent reflection names.
private EntityField describeField(FieldModel field, bool identity) {
    EntityField result;
    result.name = result.externalName = field.name;
    result.identity = identity;
    result.required = true; // Matches current SQL generator NOT NULL contract.
    final switch (field.type) {
        case DataType.string_: result.typeName = "string"; result.kind = FieldKind.text; break;
        case DataType.bool_: result.typeName = "bool"; result.kind = FieldKind.boolean; break;
        case DataType.int_: result.typeName = "int"; result.kind = FieldKind.integer; break;
        case DataType.long_: result.typeName = "long"; result.kind = FieldKind.integer; break;
        case DataType.uint_: result.typeName = "uint"; result.kind = FieldKind.integer; break;
        case DataType.ulong_: result.typeName = "ulong"; result.kind = FieldKind.integer; break;
        case DataType.float_: result.typeName = "float"; result.kind = FieldKind.floating; break;
        case DataType.double_: result.typeName = "double"; result.kind = FieldKind.floating; break;
        case DataType.uuid: result.typeName = "UUID"; result.kind = FieldKind.identifier; break;
        case DataType.date: result.typeName = "Date"; result.kind = FieldKind.aggregate; break;
        case DataType.dateTime: result.typeName = "SysTime"; result.kind = FieldKind.aggregate; break;
    }
    return result;
}

/// Explicit identity; never infer or truncate a composite key.
/// UUID is an untagged generator identifier, not Foundation Identifier!Tag.
EntityMetadata toEmfMetadata(EntityModel model, string key = "id") {
    return toEmfMetadata(model, [key]);
}

EntityMetadata toEmfMetadata(EntityModel model, string[] keys) {
    validateIdentityFields(model, keys);
    EntityMetadata result;
    result.name = result.typeName = model.name;
    foreach (field; model.fields)
        result.fields ~= describeField(field, keys.canFind(field.name));
    // Public Foundation export validates descriptor invariants.
    exportEntity(result);
    return result;
}

unittest {
    import std.exception : assertThrown;
    import std.traits : EnumMembers;
    EntityModel model = EntityModel("Material", [FieldModel("id", DataType.uuid)]);
    static foreach (i, kind; EnumMembers!DataType) {{
        import std.conv : to;
        model.fields ~= FieldModel("field" ~ i.to!string, kind);
    }}
    auto metadata = toEmfMetadata(model);
    assert(metadata.identityFields() == ["id"]);
    assert(metadata.fields.length == model.fields.length);
    foreach (i, field; metadata.fields) {
        assert(parseDataType(field.typeName) == model.fields[i].type);
        assert(field.name == model.fields[i].name);
        assert(field.required);
    }
    assert(metadata.fields[0].kind == FieldKind.identifier);
    assert(metadata.fields[0].identifierTag == "");
    assertThrown(toEmfMetadata(model, "missing"));
    assertThrown(toEmfMetadata(EntityModel("Bad", [FieldModel("id", DataType.bool_)])));
    assert(toEmfMetadata(EntityModel("Warehouse", [FieldModel("code", DataType.string_)]), "code").identityFields() == ["code"]);
}
