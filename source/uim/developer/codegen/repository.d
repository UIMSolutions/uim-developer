module uim.developer.codegen.repository;
import uim.developer.modeling.entity : validIdentifier, validateIdentityNames;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import std.array : replace;
import uim.foundation.strings.lower : lower;
import std.exception : enforce;

/// Derive the key type from the existing entity at D compile time.
/// No parsing of arbitrary D source and no duplicated type declaration.
PlannedFile renderRepository(string project, string entity, string key = "id") {
    enforce(validProjectName(project), "Invalid project name");
    enforce(validIdentifier(entity) && entity[0] >= 'A' && entity[0] <= 'Z',
        "Invalid entity name");
    enforce(validIdentifier(key), "Invalid key field");
    auto ns = "project_" ~ project.replace("-", "_");
    auto leaf = lower(entity);
    auto code = "module " ~ ns ~ ".domain.repositories.repository_" ~ leaf ~ ";\n\n"
        ~ "import " ~ ns ~ ".domain.entities.entity_" ~ leaf ~ " : " ~ entity ~ ";\n\n"
        ~ "alias " ~ entity ~ "Key = typeof(" ~ entity ~ ".init." ~ key ~ ");\n"
        ~ "static assert(is(" ~ entity ~ "Key == string) || is(" ~ entity ~ "Key == int) || "
        ~ "is(" ~ entity ~ "Key == uint) || is(" ~ entity ~ "Key == long) || "
        ~ "is(" ~ entity ~ "Key == ulong) || is(" ~ entity ~ "Key == UUID), "
        ~ "\"Unsupported repository key type\");\n\n"
        ~ renderContract(entity);
    code = code.replace("alias " ~ entity ~ "Key", "import std.uuid : UUID;\n\nalias " ~ entity ~ "Key");
    return PlannedFile("source/" ~ ns ~ "/domain/repositories/repository_" ~ leaf ~ ".d", code);
}

private string renderContract(string entity) {
    return "interface " ~ entity ~ "Repository {\n"
        ~ "    " ~ entity ~ "[] list();\n"
        ~ "    bool find(" ~ entity ~ "Key key, out " ~ entity ~ " item);\n"
        ~ "    bool create(" ~ entity ~ " item);\n"
        ~ "    bool update(" ~ entity ~ " item);\n"
        ~ "    bool remove(" ~ entity ~ "Key key);\n"
        ~ "}\n";
}

/// Opt-in Foundation dependency for composite domain keys (no HTTP or SQL).
enum compositeKeyDependency = "dependency \"uim-foundation:core\" version=\"0.3.0\"";

package void requireCompositeKeyProject() {
    import uim.developer.codegen.writer : pathEntryExists;
    import std.file : isSymlink, isFile, readText;
    import std.string : splitLines, strip;
    enforce(pathEntryExists("dub.sdl") && !isSymlink("dub.sdl") && isFile("dub.sdl"), "Expected generated project");
    foreach (line; readText("dub.sdl").splitLines)
        if (line.strip == compositeKeyDependency ||
            line.strip == "dependency \"uim-foundation:json\" version=\"0.3.0\"") return;
    enforce(false, "Add this exact dependency to dub.sdl first: " ~ compositeKeyDependency);
}

/// Composite identity is a typed value, not a joined string or a surrogate key.
PlannedFile renderRepository(string project, string entity, string[] keys) {
    validateIdentityNames(keys);
    if (keys.length == 1) return renderRepository(project, entity, keys[0]);
    enforce(validProjectName(project), "Invalid project name");
    enforce(validIdentifier(entity) && entity[0] >= 'A' && entity[0] <= 'Z', "Invalid entity name");
    auto ns = "project_" ~ project.replace("-", "_");
    auto leaf = lower(entity);
    auto identity = entity ~ "Identity";
    string code = "module " ~ ns ~ ".domain.repositories.repository_" ~ leaf ~ ";\n\n"
        ~ "import " ~ ns ~ ".domain.entities.entity_" ~ leaf ~ " : " ~ entity ~ ";\n"
        ~ "import std.uuid : UUID;\n"
        ~ "import std.traits : FieldNameTuple, Fields;\n"
        ~ "import uim.foundation.core.datatypes.identifiers.typed : TypedIdentifier;\n"
        ~ "import uim.foundation.core.datatypes.identifiers.helper : isCompositeKey;\n\n"
        ~ "struct " ~ identity ~ " {\n"
        ~ "    enum isIdentifierKey = true;\n";
    foreach (key; keys) {
        enforce(key != identity, "Identity field conflicts with generated type");
        code ~= "    typeof(" ~ entity ~ ".init." ~ key ~ ") " ~ key ~ ";\n";
    }
    code ~= "}\n"
        ~ "static assert(isCompositeKey!" ~ identity ~ ", \"Unsupported composite key\");\n"
        ~ "static foreach (T; Fields!" ~ identity ~ ")\n"
        ~ "    static assert(is(T == string) || is(T == int) || is(T == uint) || is(T == long) || is(T == ulong) || is(T == UUID), \"Unsupported repository key type\");\n\n";
    import std.array : join;
    import std.algorithm : map;
    code ~= "private bool identityOrderMatches() {\n"
        ~ "    enum expected = [" ~ keys.map!(key => "\"" ~ key ~ "\"").join(", ") ~ "];\n"
        ~ "    size_t next;\n"
        ~ "    static foreach (name; FieldNameTuple!" ~ entity ~ ")\n"
        ~ "        if (next < expected.length && name == expected[next]) ++next;\n"
        ~ "    return next == expected.length;\n"
        ~ "}\n"
        ~ "static assert(identityOrderMatches(), \"Identity fields must follow entity field order\");\n\n"
        ~ "alias " ~ entity ~ "Key = TypedIdentifier!(\"" ~ ns ~ "." ~ entity ~ "\", " ~ identity ~ ");\n"
        ~ entity ~ "Key keyOf" ~ entity ~ "(" ~ entity ~ " item) {\n"
        ~ "    return " ~ entity ~ "Key.fromValue(" ~ identity ~ "("
        ~ keys.map!(key => "item." ~ key).join(", ") ~ "));\n}\n\n"
        ~ renderContract(entity);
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

unittest {
    import std.algorithm : canFind;
    import std.exception : assertThrown;
    auto keys = ["plant", "number"];
    auto file = renderRepository("sample", "Stock", keys);
    assert(file.content.canFind("TypedIdentifier!(\"project_sample.Stock\", StockIdentity)"));
    assert(file.content.canFind("StockIdentity(item.plant, item.number)"));
    assert(file.content.canFind("interface StockRepository"));
    assert(renderRepository("sample", "Stock", ["id"]).content == renderRepository("sample", "Stock").content);
    assertThrown(renderRepository("sample", "Stock", ["plant", "plant"]));
}
