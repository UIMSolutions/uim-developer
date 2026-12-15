module uim.developer.codegen.repository;
import uim.developer.modeling.entity : validIdentifier;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import std.array : replace;
import std.ascii : toLower;
import std.exception : enforce;

/// Derive the key type from the existing entity at D compile time.
/// No parsing of arbitrary D source and no duplicated type declaration.
PlannedFile renderRepository(string project, string entity, string key = "id") {
    enforce(validProjectName(project), "Invalid project name");
    enforce(validIdentifier(entity) && entity[0] >= 'A' && entity[0] <= 'Z',
        "Invalid entity name");
    enforce(validIdentifier(key), "Invalid key field");
    auto ns = "project_" ~ project.replace("-", "_");
    string leaf;
    foreach (c; entity) leaf ~= toLower(c);
    auto code = "module " ~ ns ~ ".domain.repositories.repository_" ~ leaf ~ ";\n\n"
        ~ "import " ~ ns ~ ".domain.entities.entity_" ~ leaf ~ " : " ~ entity ~ ";\n\n"
        ~ "alias " ~ entity ~ "Key = typeof(" ~ entity ~ ".init." ~ key ~ ");\n"
        ~ "static assert(is(" ~ entity ~ "Key == string) || is(" ~ entity ~ "Key == int) || "
        ~ "is(" ~ entity ~ "Key == uint) || is(" ~ entity ~ "Key == long) || "
        ~ "is(" ~ entity ~ "Key == ulong) || is(" ~ entity ~ "Key == UUID), "
        ~ "\"Unsupported repository key type\");\n\n"
        ~ "interface " ~ entity ~ "Repository {\n"
        ~ "    " ~ entity ~ "[] list();\n"
        ~ "    bool find(" ~ entity ~ "Key key, out " ~ entity ~ " item);\n"
        ~ "    bool create(" ~ entity ~ " item);\n"
        ~ "    bool update(" ~ entity ~ " item);\n"
        ~ "    bool remove(" ~ entity ~ "Key key);\n"
        ~ "}\n";
    code = code.replace("alias " ~ entity ~ "Key", "import std.uuid : UUID;\n\nalias " ~ entity ~ "Key");
    return PlannedFile("source/" ~ ns ~ "/domain/repositories/repository_" ~ leaf ~ ".d", code);
}

unittest {
    import std.algorithm : canFind;
    import std.exception : assertThrown;
    auto file = renderRepository("sample", "Material", "materialNumber");
    assert(file.path == "source/project_sample/domain/repositories/repository_material.d");
    assert(file.content.canFind("typeof(Material.init.materialNumber)"));
    assert(file.content.canFind("interface MaterialRepository"));
    assertThrown(renderRepository("sample", "Material", "version"));
}
