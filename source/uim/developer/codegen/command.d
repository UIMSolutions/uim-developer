module uim.developer.codegen.command;
import uim.developer.cli.registry : CommandResult;
import uim.developer.modeling.entity;
import uim.developer.codegen.entity : renderEntity;
import uim.developer.codegen.repository : renderRepository, compositeKeyDependency, requireCompositeKeyProject;
import uim.developer.codegen.usecase : renderUseCase;
import uim.developer.codegen.schema : renderSchema;
import uim.developer.codegen.persistence : renderMemoryRepository;
import uim.developer.codegen.sqlite : renderSQLiteRepository;
import uim.developer.codegen.postgres : renderPostgresRepository;
import uim.developer.codegen.writer : writeEntity;
import uim.developer.scaffolding.plan : validProjectName;
import std.exception : enforce;
import std.string : split;
import std.file : exists, isFile, isSymlink;

CommandResult generateCode(string[] args) {
    if (args.length && args[0] == "request") {
        import uim.developer.codegen.request : generateRequestValidation;
        return generateRequestValidation(args[1 .. $]);
    }
    if (args.length && args[0] == "problem") {
        import uim.developer.codegen.problem : generateHttpProblem;
        return generateHttpProblem(args[1 .. $]);
    }
    if (args.length && args[0] == "key") {
        import uim.developer.codegen.key : generateHttpKey;
        return generateHttpKey(args[1 .. $]);
    }
    // Model mode is explicit and exclusive: no caller-supplied field/key overrides.
    if (args.length >= 2 && args[1] == "--model") {
        import uim.developer.codegen.model : expandModelArguments, modelUsage;
        try {
            args = expandModelArguments(args);
        } catch (Exception e) {
            return CommandResult(2, "", e.msg ~ "\n" ~ modelUsage);
        }
    }
    import uim.developer.codegen.metadata : generateMetadata, metadataUsage;
    if (args.length && args[0] == "metadata") return generateMetadata(args[1 .. $]);
    enum usage = "Usage: uim generate entity <Name> --project <project-slug> --field <name:type> [--field <name:type> ...] [--dry-run]\n";
    if (args.length && args[0] == "openapi-bundle") {
        import uim.developer.codegen.openapi : generateOpenApiBundle;
        return generateOpenApiBundle(args[1 .. $]);
    }
    if (args.length && args[0] == "openapi") {
        import uim.developer.codegen.openapi : generateOpenApi;
        return generateOpenApi(args[1 .. $]);
    }
    if (args.length && args[0] == "read-endpoint") {
        import uim.developer.codegen.readendpoint : generateReadEndpoint;
        return generateReadEndpoint(args[1 .. $]);
    }
    if (args.length && args[0] == "read") {
        import uim.developer.codegen.read : generateReadAdapter;
        return generateReadAdapter(args[1 .. $]);
    }
    if (args.length >= 2 && args[0] == "json") return generateJson(args[1 .. $]);
    if (args.length >= 2 && args[0] == "persistence") return generatePersistence(args[1 .. $]);
    if (args.length >= 2 && args[0] == "schema") return generateSchema(args[1 .. $]);
    if (args.length >= 2 && args[0] == "usecase") return generateUseCase(args[1 .. $]);
    if (args.length >= 2 && args[0] == "repository") return generateRepository(args[1 .. $]);
    if (args.length < 2 || args[0] != "entity") return CommandResult(2, "", usage ~ metadataUsage ~ "Model mode: uim generate <entity|repository|usecase|schema|persistence|json|read|read-endpoint|openapi> --model <file> --project <slug> [generator options]\\n" ~ "Usage: uim generate repository <Name> --project <slug> [--key <field> | --keys field,field,...] [--dry-run]\nUsage: uim generate usecase <Name> --project <slug> [--dry-run]\nUsage: uim generate key --project <slug> [--dry-run]\nUsage: uim generate read <Name> --project <slug> --field name:type ... --expose field ... [--key field | --keys field,field,...] [--dry-run]\nUsage: uim generate read-endpoint <Name> --project <slug> --field name:type ... --expose field ... [--key field | --keys field,field,...] [--dry-run]\nUsage: uim generate openapi <Name> --project <slug> --field name:type ... --expose field ... --route /api/entity/:id [--key field | --keys field,field,...] [--dry-run]\nUsage: uim generate openapi-bundle --project <slug> --endpoint <model-file> --route /api/entity/:id --expose field ... [--endpoint ...] [--dry-run]\nUsage: uim generate schema <Name> --project <slug> --database sqlite|postgres --field name:type ... [--key field | --keys field,field,...] [--unique field] [--dry-run]\n");
    EntityModel model;
    model.name = args[1];
    string project;
    bool dryRun;
    import uim.developer.scaffolding.plan : PlannedFile;
    PlannedFile file;
    try {
        for (size_t i = 2; i < args.length; ++i) {
            if (args[i] == "--dry-run" && !dryRun) dryRun = true;
            else if (args[i] == "--project" && !project.length && i + 1 < args.length) {
                project = args[++i];
                enforce(validProjectName(project), "Invalid project slug");
            } else if (args[i] == "--field" && i + 1 < args.length) {
                auto parts = args[++i].split(":");
                enforce(parts.length == 2, "Expected field name:type");
                model.fields ~= FieldModel(parts[0], parseDataType(parts[1]));
            } else throw new Exception("Unknown, duplicate or incomplete option");
        }
        file = renderEntity(project, model);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    if (dryRun) return CommandResult(0, file.path ~ "\n\n" ~ file.content, "");
    try {
        enforce(exists("dub.sdl") && isFile("dub.sdl") && !isSymlink("dub.sdl"),
            "Run in the root of an existing generated project");
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}

unittest {
    import std.algorithm : canFind;
    auto result = generateCode(["entity","Material","--project","sample","--field","id:UUID","--dry-run"]);
    assert(result.exitCode == 0 && result.output.canFind("struct Material"));
    assert(generateCode(["entity","Material","--project","sample","--field","version:string","--dry-run"]).exitCode == 2);
    assert(generateCode(["entity","Material","--project","sample","--field","id:string","--field","id:long","--dry-run"]).exitCode == 2);
}

private CommandResult generateRepository(string[] args) {
    enum usage = "Usage: uim generate repository <Name> --project <slug> [--key <field> | --keys field,field,...] [--dry-run]\n";
    string project;
    string[] keys = ["id"];
    bool dryRun, keySeen;
    import uim.developer.scaffolding.plan : PlannedFile;
    PlannedFile file;
    try {
        for (size_t i = 1; i < args.length; ++i) {
            if (args[i] == "--dry-run" && !dryRun) dryRun = true;
            else if (args[i] == "--project" && !project.length && i + 1 < args.length) {
                project = args[++i];
                enforce(validProjectName(project), "Invalid project slug");
            } else if (args[i] == "--key" && !keySeen && i + 1 < args.length) {
                keySeen = true;
                keys = [args[++i]];
            } else if (args[i] == "--keys" && !keySeen && i + 1 < args.length) {
                keySeen = true;
                keys = parseCompositeKeyFields(args[++i]);
            } else throw new Exception("Unknown, duplicate or incomplete option");
        }
        file = renderRepository(project, args[0], keys);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    if (dryRun) return CommandResult(0, (keys.length > 1 ? "Required in dub.sdl: " ~ compositeKeyDependency ~ "\n" : "")
        ~ file.path ~ "\n\n" ~ file.content, "");
    try {
        enforce(exists("dub.sdl") && isFile("dub.sdl") && !isSymlink("dub.sdl"),
            "Run in the root of an existing generated project");
        import std.array : replace;
        import uim.developer.codegen.writer : pathEntryExists;
        if (keys.length > 1) requireCompositeKeyProject();
        auto entityPath = file.path.replace("/repositories/repository_", "/entities/entity_");
        enforce(pathEntryExists(entityPath) && isFile(entityPath) && !isSymlink(entityPath),
            "Generate the entity first: " ~ entityPath);
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}
unittest {
    import std.algorithm : canFind;
    auto result = generateCode(["repository","Material","--project","sample","--dry-run"]);
    assert(result.exitCode == 0 && result.output.canFind("typeof(Material.init.id)"));
    assert(generateCode(["repository","Material","--project","sample","--key","version","--dry-run"]).exitCode == 2);
}

private CommandResult generateUseCase(string[] args) {
    enum usage = "Usage: uim generate usecase <Name> --project <slug> [--dry-run]\n";
    string project;
    bool dryRun;
    import uim.developer.scaffolding.plan : PlannedFile;
    PlannedFile file;
    try {
        for (size_t i = 1; i < args.length; ++i) {
            if (args[i] == "--dry-run" && !dryRun) dryRun = true;
            else if (args[i] == "--project" && !project.length && i + 1 < args.length) {
                project = args[++i];
                enforce(validProjectName(project), "Invalid project slug");
            } else throw new Exception("Unknown, duplicate or incomplete option");
        }
        file = renderUseCase(project, args[0]);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    if (dryRun) return CommandResult(0, file.path ~ "\n\n" ~ file.content, "");
    try {
        enforce(exists("dub.sdl") && isFile("dub.sdl") && !isSymlink("dub.sdl"),
            "Run in the root of an existing generated project");
        import std.array : replace;
        foreach (dependency; [
            file.path.replace("/application/usecases/manage_", "/domain/entities/entity_"),
            file.path.replace("/application/usecases/manage_", "/domain/repositories/repository_")]) {
            enforce(exists(dependency) && isFile(dependency) && !isSymlink(dependency),
                "Generate the entity and repository first: " ~ dependency);
        }
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}
unittest {
    import std.algorithm : canFind;
    auto result = generateCode(["usecase","Material","--project","sample","--dry-run"]);
    assert(result.exitCode == 0 && result.output.canFind("class MaterialUseCases"));
    assert(generateCode(["usecase","Material","--project","sample","--key","id"]).exitCode == 2);
}

private CommandResult generateSchema(string[] args) {
    enum usage = "Usage: uim generate schema <Name> --project <slug> --database sqlite|postgres --field name:type ... [--key field | --keys field,field,...] [--unique field] [--dry-run]\n";
    EntityModel model;
    model.name = args[0];
    string project, database;
    string[] keys = ["id"];
    string[] uniqueFields;
    bool dryRun, keySeen;
    import uim.developer.scaffolding.plan : PlannedFile;
    PlannedFile file;
    try {
        for (size_t i = 1; i < args.length; ++i) {
            if (args[i] == "--dry-run" && !dryRun) dryRun = true;
            else if (args[i] == "--project" && !project.length && i + 1 < args.length) {
                project = args[++i];
                enforce(validProjectName(project), "Invalid project slug");
            } else if (args[i] == "--database" && !database.length && i + 1 < args.length)
                database = args[++i];
            else if (args[i] == "--key" && !keySeen && i + 1 < args.length) {
                keySeen = true;
                keys = [args[++i]];
            } else if (args[i] == "--keys" && !keySeen && i + 1 < args.length) {
                keySeen = true;
                keys = parseCompositeKeyFields(args[++i]);
            } else if (args[i] == "--unique" && i + 1 < args.length)
                uniqueFields ~= args[++i];
            else if (args[i] == "--field" && i + 1 < args.length) {
                auto parts = args[++i].split(":");
                enforce(parts.length == 2, "Expected field name:type");
                model.fields ~= FieldModel(parts[0], parseDataType(parts[1]));
            } else throw new Exception("Unknown, duplicate or incomplete option");
        }
        file = renderSchema(project, model, database, keys, uniqueFields);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    if (dryRun) return CommandResult(0, file.path ~ "\n\n" ~ file.content, "");
    try {
        enforce(exists("dub.sdl") && isFile("dub.sdl") && !isSymlink("dub.sdl"),
            "Run in the root of an existing generated project");
        // Compare with canonical entity rendering to prevent silent model drift.
        import std.file : readText, mkdir, isDir;
        import uim.developer.codegen.writer : pathEntryExists;
        auto entityFile = renderEntity(project, model);
        enforce(pathEntryExists(entityFile.path) && isFile(entityFile.path) && !isSymlink(entityFile.path)
            && readText(entityFile.path) == entityFile.content,
            "Fields must match an unchanged generated entity; review custom entities manually");
        // exists follows symlinks; mkdir fails safely for a dangling symlink.
        // Do not call isSymlink on a missing path (Phobos throws FileException).
        if (!exists("schema")) mkdir("schema");
        enforce(!isSymlink("schema") && isDir("schema"), "Expected non-symlink schema directory");
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}
unittest {
    import std.algorithm : canFind;
    auto result = generateCode(["schema","Material","--project","sample","--database","sqlite","--field","id:UUID","--dry-run"]);
    assert(result.exitCode == 0 && result.output.canFind("CREATE TABLE"));
    assert(generateCode(["schema","Material","--project","sample","--database","sqlite","--field","id:UUID","--key","missing","--dry-run"]).exitCode == 2);
}

private CommandResult generatePersistence(string[] args) {
    enum usage = "Usage: uim generate persistence <Name> --project <slug> --database memory|sqlite|postgres [--key field | --keys field,field,...] [--field name:type ...] [--unique field] [--dry-run]\n";
    string project, database;
    string[] keys = ["id"];
    bool dryRun, keySeen;
    EntityModel model;
    model.name = args[0];
    string[] uniqueFields;
    import uim.developer.scaffolding.plan : PlannedFile;
    PlannedFile file, port;
    try {
        for (size_t i = 1; i < args.length; ++i) {
            if (args[i] == "--dry-run" && !dryRun) dryRun = true;
            else if (args[i] == "--project" && !project.length && i + 1 < args.length) {
                project = args[++i];
                enforce(validProjectName(project), "Invalid project slug");
            } else if (args[i] == "--database" && !database.length && i + 1 < args.length)
                database = args[++i];
            else if (args[i] == "--key" && !keySeen && i + 1 < args.length) {
                keySeen = true;
                keys = [args[++i]];
            } else if (args[i] == "--keys" && !keySeen && i + 1 < args.length) {
                keySeen = true;
                keys = parseCompositeKeyFields(args[++i]);
            } else if (args[i] == "--field" && i + 1 < args.length) {
                auto parts = args[++i].split(":");
                enforce(parts.length == 2, "Expected field name:type");
                model.fields ~= FieldModel(parts[0], parseDataType(parts[1]));
            } else if (args[i] == "--unique" && i + 1 < args.length) uniqueFields ~= args[++i];
            else throw new Exception("Unknown, duplicate or incomplete option");
        }
        if (database == "memory") {
            enforce(!model.fields.length && !uniqueFields.length, "Memory adapter does not take fields or unique constraints");
            file = renderMemoryRepository(project, args[0], keys);
        } else if (database == "sqlite") file = renderSQLiteRepository(project, model, keys, uniqueFields);
        else if (database == "postgres") file = renderPostgresRepository(project, model, keys, uniqueFields);
        else throw new Exception("Expected memory, sqlite or postgres");
        port = renderRepository(project, args[0], keys);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    if (dryRun) return CommandResult(0, file.path ~ "\n\n" ~ file.content, "");
    try {
        import std.file : readText;
        import std.array : replace;
        import uim.developer.codegen.writer : pathEntryExists;
        if (keys.length > 1) requireCompositeKeyProject();
        enforce(exists("dub.sdl") && isFile("dub.sdl") && !isSymlink("dub.sdl"),
            "Run in the root of an existing generated project");
        auto entityPath = port.path.replace("/repositories/repository_", "/entities/entity_");
        enforce(pathEntryExists(entityPath) && isFile(entityPath) && !isSymlink(entityPath), "Generate entity first");
        enforce(pathEntryExists(port.path) && isFile(port.path) && !isSymlink(port.path)
            && readText(port.path) == port.content,
            "Repository must match canonical generated port and key; custom ports require manual adapter");
        if (database != "memory") {
            auto entityFile = renderEntity(project, model);
            auto schemaFile = renderSchema(project, model, database, keys, uniqueFields);
            enforce(readText(entityPath) == entityFile.content, "Entity differs from canonical model");
            enforce(pathEntryExists(schemaFile.path) && isFile(schemaFile.path) && !isSymlink(schemaFile.path)
                && readText(schemaFile.path) == schemaFile.content, "Generate matching database schema first");
            import std.path : dirName, buildPath;
            foreach (name; [database ~ "core.d", database ~ "codec.d"]) {
                auto dependency = buildPath(dirName(file.path), name);
                enforce(pathEntryExists(dependency) && isFile(dependency) && !isSymlink(dependency),
                    "Database runtime missing; use a newly generated database-enabled project");
            }
        }
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}
unittest {
    import std.algorithm : canFind;
    auto result = generateCode(["persistence","Material","--project","sample","--database","memory","--dry-run"]);
    assert(result.exitCode == 0 && result.output.canFind("MemoryMaterialRepository"));
    assert(generateCode(["persistence","Material","--project","sample","--database","sqlite","--dry-run"]).exitCode == 2);
}

private CommandResult generateJson(string[] args) {
    import uim.developer.codegen.jsoncodec : renderJsonCodec, renderJsonCore;
    import uim.developer.scaffolding.plan : PlannedFile;
    import std.file : readText;
    enum usage = "Usage: uim generate json <Name> --project <slug> --field name:type ... [--dry-run]\n";
    EntityModel model;
    model.name = args[0];
    string project;
    bool dryRun;
    PlannedFile file;
    try {
        for (size_t i = 1; i < args.length; ++i) {
            if (args[i] == "--dry-run" && !dryRun) dryRun = true;
            else if (args[i] == "--project" && !project.length && i+1 < args.length) project = args[++i];
            else if (args[i] == "--field" && i+1 < args.length) {
                auto parts = args[++i].split(":");
                enforce(parts.length == 2, "Expected field name:type");
                model.fields ~= FieldModel(parts[0], parseDataType(parts[1]));
            } else throw new Exception("Unknown, duplicate or incomplete option");
        }
        file = renderJsonCodec(project, model);
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    auto core = renderJsonCore(project);
    try {
        import uim.developer.codegen.writer : pathEntryExists;
        // Outside a project, retain a standalone preview without assuming reuse.
        if (dryRun && !pathEntryExists("dub.sdl"))
            return CommandResult(0, core.path ~ " (create or reuse; no project inspected)\n\n" ~ core.content ~ "\n" ~ file.path ~ " (create)\n\n" ~ file.content, "");
        enforce(pathEntryExists("dub.sdl") && !isSymlink("dub.sdl") && isFile("dub.sdl"),
            "Expected generated project");
        auto entity = renderEntity(project, model);
        // Preflight every path before reading source or creating either output.
        enforce(!pathEntryExists(file.path), "Codec already exists: " ~ file.path);
        bool reuseCore = pathEntryExists(core.path);
        enforce(pathEntryExists(entity.path) && !isSymlink(entity.path) && isFile(entity.path)
            && readText(entity.path) == entity.content, "Entity differs from canonical model");
        if (reuseCore)
            enforce(!isSymlink(core.path) && isFile(core.path) && readText(core.path) == core.content,
                "JSON runtime differs from canonical version");
        if (dryRun)
            return CommandResult(0, core.path ~ (reuseCore ? " (reuse)\n\n" : " (create)\n\n")
                ~ core.content ~ "\n" ~ file.path ~ " (create)\n\n" ~ file.content, "");
        if (!reuseCore) writeEntity(core);
        writeEntity(file);
        return CommandResult(0, (reuseCore ? "Reused " : "Created ") ~ core.path ~ "\nCreated " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}
