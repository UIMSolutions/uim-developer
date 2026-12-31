module uim.developer.codegen.metadata;
import uim.developer.cli.registry : CommandResult;
import uim.developer.modeling.entity : EntityModel, FieldModel, parseDataType, parseCompositeKeyFields;
import uim.developer.modeling.emf : toEmfMetadata;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import uim.developer.codegen.writer : writeEntity;
import uim.developer.codegen.entity : renderEntity;
import uim.foundation.emf.registry : ModelRegistry;
import uim.foundation.emf.exporting : serializeModelCatalog;
import uim.foundation.strings.lower : lower;
import std.exception : enforce;
import std.string : split;

enum metadataUsage = "Usage: uim generate metadata <Name> --project <slug> --field name:type ... [--key field | --keys field,field,...] [--dry-run]\n";

/// Produce a deterministic, versioned Foundation model catalog containing one entity.
PlannedFile renderMetadata(string project, EntityModel model, string key = "id") {
    return renderMetadata(project, model, [key]);
}

PlannedFile renderMetadata(string project, EntityModel model, string[] keys) {
    enforce(validProjectName(project), "Invalid project name");
    auto registry = new ModelRegistry();
    enforce(registry.register(toEmfMetadata(model, keys)), "Duplicate entity");
    return PlannedFile("metadata/entity_" ~ lower(model.name) ~ ".json",
        serializeModelCatalog(registry) ~ "\n");
}

CommandResult generateMetadata(string[] args) {
    return processModel(args, false, metadataUsage);
}

/// A model preview never enters the project writer, even without --dry-run.
CommandResult modelCommand(string[] args) {
    enum usage = "Usage: uim model preview <Name> --project <slug> --field name:type ... [--key field | --keys field,field,...] [--format both|d|json]\n";
    if (args.length && args[0] == "edit") return editModel(args[1 .. $]);
    if (!args.length || args[0] != "preview") return CommandResult(2, "", usage);
    return processModel(args[1 .. $], true, usage);
}

/// Apply one change to an imported entity. Never write the source catalog.
private CommandResult editModel(string[] args) {
    import uim.developer.codegen.model : readModelFile;
    import uim.developer.modeling.catalog : importModelCatalog;
    import std.algorithm : canFind, countUntil;
    enum usage = "Usage: uim model edit --model <file> --add name:type | --remove name\n";
    if (args.length != 4 || args[0] != "--model" ||
        (args[2] != "--add" && args[2] != "--remove")) return CommandResult(2, "", usage);
    try {
        auto source = readModelFile(args[1]);
        auto fields = source.model.fields;
        auto spec = args[3].split(":");
        enforce(spec.length && spec[0].length, "Missing field name");
        auto index = fields.countUntil!(field => field.name == spec[0]);
        if (args[2] == "--add") {
            enforce(spec.length == 2 && index < 0, "Expected a new field name:type");
            fields ~= FieldModel(spec[0], parseDataType(spec[1]));
        } else {
            enforce(spec.length == 1 && index >= 0, "Expected an existing field name");
            enforce(!source.keys.canFind(spec[0]), "Cannot remove an identity field");
            fields = fields[0 .. index] ~ fields[index + 1 .. $];
        }
        source.model.fields = fields;
        auto output = renderMetadata("preview", source.model, source.keys).content;
        // Apply the same import limits and canonicalization as downstream generators.
        enforce(importModelCatalog(output) == source, "Model edit failed round trip");
        return CommandResult(0, output, "");
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
}

private CommandResult processModel(string[] args, bool preview, string usage) {
    if (!args.length) return CommandResult(2, "", usage);
    string format;
    EntityModel model;
    model.name = args[0];
    string project;
    string[] keys = ["id"];
    bool dryRun, keySeen;
    PlannedFile file;
    try {
        for (size_t i = 1; i < args.length; ++i) {
            if (preview && args[i] == "--format" && i + 1 < args.length && !format.length) {
                format = args[++i];
                enforce(format == "both" || format == "d" || format == "json", "Unknown preview format");
            } else if (!preview && args[i] == "--dry-run" && !dryRun) dryRun = true;
            else if (args[i] == "--project" && !project.length && i + 1 < args.length)
                project = args[++i];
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
            } else throw new Exception("Unknown, duplicate or incomplete option");
        }
        file = renderMetadata(project, model, keys);
        if (preview) {
            auto entity = renderEntity(project, model);
            if (format == "d") return CommandResult(0, entity.content, "");
            if (format == "json") return CommandResult(0, file.content, "");
            return CommandResult(0, entity.path ~ "\n\n" ~ entity.content ~ "\n" ~
                file.path ~ "\n\n" ~ file.content, "");
        }
    } catch (Exception e) {
        return CommandResult(2, "", e.msg ~ "\n" ~ usage);
    }
    if (dryRun) return CommandResult(0, file.path ~ "\n\n" ~ file.content, "");
    try {
        import std.file : exists, isFile, isSymlink, isDir, mkdir, readText;
        enforce(exists("dub.sdl") && isFile("dub.sdl") && !isSymlink("dub.sdl"),
            "Run in the root of an existing generated project");
        auto entity = renderEntity(project, model);
        import uim.developer.codegen.writer : pathEntryExists;
        enforce(pathEntryExists(entity.path) && isFile(entity.path) && !isSymlink(entity.path)
            && readText(entity.path) == entity.content,
            "Fields must match an unchanged generated entity; review custom entities manually");
        if (!exists("metadata")) mkdir("metadata");
        enforce(!isSymlink("metadata") && isDir("metadata"), "Expected non-symlink metadata directory");
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}

unittest {
    import std.json : parseJSON;
    import std.algorithm : canFind;
    import uim.developer.modeling.entity : DataType;
    auto model = EntityModel("Material", [FieldModel("id", DataType.uuid), FieldModel("quantity", DataType.ulong_)]);
    auto file = renderMetadata("sample", model);
    assert(file.path == "metadata/entity_material.json");
    assert(file.content == renderMetadata("sample", model).content);
    auto doc = parseJSON(file.content);
    assert(doc["format"].str == "uim.emf.model-catalog");
    assert(doc["schemaVersion"].str == "0.1");
    assert(doc["entities"].array[0]["identityFields"].array[0].str == "id");
    assert(doc["entities"].array[0]["fields"].array[1]["typeName"].str == "ulong");
    auto result = generateMetadata(["Material","--project","sample","--field","id:UUID","--dry-run"]);
    assert(result.exitCode == 0 && result.output.canFind(file.path));
    assert(generateMetadata(["Material","--project","sample","--field","id:bool","--dry-run"]).exitCode == 2);
    assert(generateMetadata(["Material","--project","sample","--field","id:UUID","--key","missing","--dry-run"]).exitCode == 2);
    assert(generateMetadata(["Material","--project","sample","--field","id:UUID","--key","id","--key","id","--dry-run"]).exitCode == 2);
}
