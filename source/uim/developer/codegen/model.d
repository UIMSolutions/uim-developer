module uim.developer.codegen.model;

import uim.developer.modeling.catalog : ImportedModel, importModelCatalog;
import std.exception : enforce;
import std.algorithm : canFind;

ImportedModel readModelFile(string path) {
    import std.file : isFile, isSymlink, exists;
    import std.stdio : File;
    enforce(exists(path) && isFile(path) && !isSymlink(path), "Expected regular non-symlink model file");
    // Bound the actual read, including files that grow after opening.
    auto file = File(path, "rb");
    enum limit = 1_048_576;
    auto bytes = new ubyte[limit + 1];
    auto data = file.rawRead(bytes);
    enforce(data.length <= limit, "Model catalog exceeds 1 MiB");
    return importModelCatalog(cast(string)data.idup);
}

enum modelUsage = "Usage: uim generate <entity|repository|usecase|schema|persistence|json|read|read-endpoint|openapi> --model <file> --project <slug> [--database backend] [--unique field ...] [--expose field ...] [--route /api/entity/:id] [--dry-run]\n";

/// Expand an imported catalog into existing generator arguments, without
/// introducing a second renderer or allowing fields and keys to be overridden.
string[] expandModelArguments(string[] args) {
    enforce(args.length >= 3 && args[1] == "--model", "Expected model file");
    auto kind = args[0];
    enforce(["entity", "repository", "usecase", "schema", "persistence", "json", "read", "read-endpoint", "openapi"].canFind(kind),
        "Unsupported model-driven generator");
    // Parse option boundaries rather than scanning option values as flags.
    string[] options;
    string database, project;
    bool dryRun;
    for (size_t i = 3; i < args.length; ++i) {
        auto option = args[i];
        if (option == "--dry-run") {
            dryRun = true;
            options ~= option;
            continue;
        }
        enforce(option == "--project" ||
            (option == "--database" && (kind == "schema" || kind == "persistence")) ||
            (option == "--unique" && (kind == "schema" || kind == "persistence")) ||
            (option == "--expose" && (kind == "read" || kind == "read-endpoint" || kind == "openapi")) ||
            (option == "--route" && kind == "openapi"), "Unsupported option in model mode: " ~ option);
        enforce(i + 1 < args.length && !args[i+1].startsWithOption(), "Missing option value");
        if (option == "--project") {
            enforce(!project.length, "Duplicate project option");
            project = args[i+1];
        }
        if (option == "--database") {
            enforce(!database.length, "Duplicate database option");
            database = args[i+1];
        }
        options ~= [option, args[++i]];
    }
    import std.file : isFile, isSymlink, exists;
    auto imported = readModelFile(args[2]);
    bool composite = imported.keys.length > 1;
    // Validate the same generated source before any dependent model-mode write.
    // JSON, read, read-endpoint and openapi perform their own path preflight before reading the canonical entity.
    // Other dry runs remain independent of the current project filesystem.
    if (!dryRun && kind != "entity" && kind != "json" && kind != "read" && kind != "read-endpoint" && kind != "openapi") {
        import uim.developer.codegen.entity : renderEntity;
        import uim.developer.codegen.repository : renderRepository;
        import std.file : readText;
        import uim.developer.codegen.writer : pathEntryExists;
        auto entity = renderEntity(project, imported.model);
        enforce(pathEntryExists(entity.path) && isFile(entity.path) && !isSymlink(entity.path)
            && readText(entity.path) == entity.content, "Entity differs from canonical model");
        if (kind == "usecase" || kind == "persistence") {
            auto port = renderRepository(project, imported.model.name, imported.keys);
            enforce(pathEntryExists(port.path) && isFile(port.path) && !isSymlink(port.path)
                && readText(port.path) == port.content, "Repository differs from canonical model and identity");
        }
    }
    string[] result = [kind, imported.model.name];
    result ~= options;
    if (kind == "openapi" || kind == "read-endpoint" || kind == "read" || kind == "json" || kind == "entity" || kind == "schema" || (kind == "persistence" && (database == "sqlite" || database == "postgres"))) {
        import uim.developer.modeling.emf : toEmfMetadata;
        foreach (field; toEmfMetadata(imported.model, imported.keys).fields)
            result ~= ["--field", field.name ~ ":" ~ field.typeName];
    }
    if (kind == "openapi" || kind == "read-endpoint" || kind == "read" || kind == "repository" || kind == "schema" || kind == "persistence") {
        import std.array : join;
        result ~= composite ? ["--keys", imported.keys.join(",")] : ["--key", imported.key];
    }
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
    assert(expandModelArguments(["repository","--model",path,"--project","sample","--dry-run"]) ==
        ["repository","Material","--project","sample","--dry-run","--key","code"]);
    assert(expandModelArguments(["schema","--model",path,"--project","sample","--database","postgres","--dry-run"]) ==
        ["schema","Material","--project","sample","--database","postgres","--dry-run","--field","code:UUID","--field","quantity:long","--key","code"]);
    assert(expandModelArguments(["persistence","--model",path,"--project","sample","--database","sqlite","--unique","quantity","--dry-run"]) ==
        ["persistence","Material","--project","sample","--database","sqlite","--unique","quantity","--dry-run","--field","code:UUID","--field","quantity:long","--key","code"]);
    assert(expandModelArguments(["persistence","--model",path,"--project","sample","--database","memory","--dry-run"]) ==
        ["persistence","Material","--project","sample","--database","memory","--dry-run","--key","code"]);
    assert(expandModelArguments(["read","--model",path,"--project","sample","--expose","quantity","--dry-run"]) ==
        ["read","Material","--project","sample","--expose","quantity","--dry-run","--field","code:UUID","--field","quantity:long","--key","code"]);
    assert(expandModelArguments(["read-endpoint","--model",path,"--project","sample","--expose","quantity","--dry-run"]) ==
        ["read-endpoint","Material","--project","sample","--expose","quantity","--dry-run","--field","code:UUID","--field","quantity:long","--key","code"]);
    assertThrown(expandModelArguments(["read-endpoint","--model",path,"--field","id:UUID"]));
    assertThrown(expandModelArguments(["read-endpoint","--model",path,"--key","quantity"]));
    assert(expandModelArguments(["openapi","--model",path,"--project","sample","--route","/api/material/:id","--expose","quantity","--dry-run"]) ==
        ["openapi","Material","--project","sample","--route","/api/material/:id","--expose","quantity","--dry-run","--field","code:UUID","--field","quantity:long","--key","code"]);
    assertThrown(expandModelArguments(["openapi","--model",path,"--key","quantity"]));
    assertThrown(expandModelArguments(["read-endpoint","--model",path,"--route","/api/material/:id"]));
    assertThrown(expandModelArguments(["read","--model",path,"--key","quantity"]));
    assertThrown(expandModelArguments(["json","--model",path,"--expose","quantity"]));
    assertThrown(expandModelArguments(["persistence","--model",path,"--database","sqlite","--database","memory"]));
    assertThrown(expandModelArguments(["entity","--model",path,"--field","id:UUID"]));
    assertThrown(expandModelArguments(["repository","--model",path,"--key","id"]));
    assertThrown(expandModelArguments(["entity","--model",path,"--project","--dry-run"]));
}
