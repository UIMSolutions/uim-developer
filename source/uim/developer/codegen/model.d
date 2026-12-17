module uim.developer.codegen.model;

import uim.developer.modeling.catalog : importModelCatalog;
import std.exception : enforce;
import std.algorithm : canFind;

enum modelUsage = "Usage: uim generate <entity|repository|usecase|schema|persistence> --model <file> --project <slug> [--database backend] [--unique field ...] [--dry-run]\n";

/// Expand an imported catalog into existing generator arguments, without
/// introducing a second renderer or allowing fields and keys to be overridden.
string[] expandModelArguments(string[] args) {
    enforce(args.length >= 3 && args[1] == "--model", "Expected model file");
    auto kind = args[0];
    enforce(["entity", "repository", "usecase", "schema", "persistence"].canFind(kind),
        "Unsupported model-driven generator");
    // Parse option boundaries rather than scanning option values as flags.
    string[] options;
    string database;
    for (size_t i = 3; i < args.length; ++i) {
        auto option = args[i];
        if (option == "--dry-run") {
            options ~= option;
            continue;
        }
        enforce(option == "--project" ||
            (option == "--database" && (kind == "schema" || kind == "persistence")) ||
            (option == "--unique" && (kind == "schema" || kind == "persistence")), "Unsupported option in model mode: " ~ option);
        enforce(i + 1 < args.length && !args[i+1].startsWithOption(), "Missing option value");
        if (option == "--database") {
            enforce(!database.length, "Duplicate database option");
            database = args[i+1];
        }
        options ~= [option, args[++i]];
    }
    import std.file : isFile, isSymlink, exists;
    import std.stdio : File;
    auto path = args[2];
    enforce(exists(path) && isFile(path) && !isSymlink(path), "Expected regular non-symlink model file");
    // Bound the actual read, including files that grow after opening.
    auto file = File(path, "rb");
    enum limit = 1_048_576;
    auto bytes = new ubyte[limit + 1];
    auto data = file.rawRead(bytes);
    enforce(data.length <= limit, "Model catalog exceeds 1 MiB");
    auto imported = importModelCatalog(cast(string)data.idup);
    string[] result = [kind, imported.model.name];
    result ~= options;
    if (kind == "entity" || kind == "schema" || (kind == "persistence" && (database == "sqlite" || database == "postgres"))) {
        import uim.developer.modeling.emf : toEmfMetadata;
        foreach (field; toEmfMetadata(imported.model, imported.key).fields)
            result ~= ["--field", field.name ~ ":" ~ field.typeName];
    }
    if (kind == "repository" || kind == "schema" || kind == "persistence")
        result ~= ["--key", imported.key];
    return result;
}

private bool startsWithOption(string value) {
    import std.algorithm : startsWith;
    return value.startsWith("--");
}

unittest {
    import uim.developer.codegen.metadata : renderMetadata;
    import uim.developer.modeling.entity : EntityModel, FieldModel, DataType;
    import std.file : tempDir, write, remove;
    import std.path : buildPath;
    import std.uuid : randomUUID;
    import std.conv : to;
    import std.exception : assertThrown;
    auto path = buildPath(tempDir(), "uim-model-" ~ randomUUID().to!string ~ ".json");
    scope(exit) remove(path);
    auto model = EntityModel("Material", [FieldModel("code", DataType.uuid), FieldModel("quantity", DataType.long_)]);
    write(path, renderMetadata("sample", model, "code").content);
    assert(expandModelArguments(["entity","--model",path,"--project","sample","--dry-run"]) ==
        ["entity","Material","--project","sample","--dry-run","--field","code:UUID","--field","quantity:long"]);
    assert(expandModelArguments(["repository","--model",path,"--project","sample"]) ==
        ["repository","Material","--project","sample","--key","code"]);
    assert(expandModelArguments(["schema","--model",path,"--project","sample","--database","postgres"]) ==
        ["schema","Material","--project","sample","--database","postgres","--field","code:UUID","--field","quantity:long","--key","code"]);
    assert(expandModelArguments(["persistence","--model",path,"--project","sample","--database","sqlite","--unique","quantity"]) ==
        ["persistence","Material","--project","sample","--database","sqlite","--unique","quantity","--field","code:UUID","--field","quantity:long","--key","code"]);
    assert(expandModelArguments(["persistence","--model",path,"--project","sample","--database","memory"]) ==
        ["persistence","Material","--project","sample","--database","memory","--key","code"]);
    assertThrown(expandModelArguments(["persistence","--model",path,"--database","sqlite","--database","memory"]));
    assertThrown(expandModelArguments(["entity","--model",path,"--field","id:UUID"]));
    assertThrown(expandModelArguments(["repository","--model",path,"--key","id"]));
    assertThrown(expandModelArguments(["entity","--model",path,"--project","--dry-run"]));
}
