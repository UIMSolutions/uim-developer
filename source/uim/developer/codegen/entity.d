module uim.developer.codegen.entity;
import uim.developer.modeling.entity;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import std.array : replace;
import std.ascii : toLower;
import std.exception : enforce;

private string dType(DataType type) {
    final switch (type) {
        case DataType.string_: return "string";
        case DataType.bool_: return "bool";
        case DataType.int_: return "int";
        case DataType.long_: return "long";
        case DataType.uint_: return "uint";
        case DataType.ulong_: return "ulong";
        case DataType.float_: return "float";
        case DataType.double_: return "double";
        case DataType.uuid: return "UUID";
        case DataType.date: return "Date";
        case DataType.dateTime: return "SysTime";
    }
}

PlannedFile renderEntity(string project, EntityModel model) {
    enforce(validProjectName(project), "Invalid project name");
    validate(model);
    auto ns = "project_" ~ project.replace("-", "_");
    string leaf = "entity_";
    foreach (c; model.name) leaf ~= toLower(c);
    string code = "module " ~ ns ~ ".domain.entities." ~ leaf ~ ";\n\n";
    bool uuid, date, time;
    foreach (field; model.fields) {
        uuid |= field.type == DataType.uuid;
        date |= field.type == DataType.date;
        time |= field.type == DataType.dateTime;
    }
    if (uuid) code ~= "import std.uuid : UUID;\n";
    if (date) code ~= "import std.datetime : Date;\n";
    if (time) code ~= "import std.datetime : SysTime;\n";
    code ~= "\nstruct " ~ model.name ~ " {\n";
    foreach (field; model.fields)
        code ~= "    " ~ dType(field.type) ~ " " ~ field.name ~ ";\n";
    code ~= "}\n";
    return PlannedFile("source/" ~ ns ~ "/domain/entities/" ~ leaf ~ ".d", code);
}

unittest {
    import std.algorithm : canFind;
    auto model = EntityModel("Material", [FieldModel("id", DataType.uuid), FieldModel("version_", DataType.long_)]);
    auto file = renderEntity("neko-material", model);
    assert(file.path == "source/project_neko_material/domain/entities/entity_material.d");
    assert(file.content.canFind("import std.uuid : UUID;"));
    assert(file.content.canFind("long version_;"));
    assert(file.content == renderEntity("neko-material", model).content);
}
