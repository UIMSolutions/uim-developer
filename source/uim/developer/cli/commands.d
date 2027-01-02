module uim.developer.cli.commands;
import uim.developer.cli.registry : Command, CommandResult, CommandRegistry;
import uim.developer.scaffolding.command : newProject;
import uim.developer.codegen.command : generateCode;
import uim.developer.codegen.openapi : openApiCommand;
import uim.developer.codegen.metadata : modelCommand;
import uim.developer.mosa.command : mosaCommand;
import uim.developer.versioning : developerVersion;

CommandResult showVersion(string[] args) {
    if (args.length) return CommandResult(2, "", "Usage: uim version\n");
    return CommandResult(0, "UIM Developer " ~ developerVersion ~ "\n", "");
}

CommandResult doctor(string[] args) {
    import std.process : environment;
    import std.file : exists, isFile;
    import std.path : buildPath;
    import std.string : split;
    if (args.length) return CommandResult(2, "", "Usage: uim doctor\n");
    version (Posix) {
        bool available(string tool) {
            import core.sys.posix.unistd : access, X_OK;
            import std.string : toStringz;
            foreach (dir; environment.get("PATH", "").split(":")) {
                if (!dir.length) continue;
                auto candidate = buildPath(dir, tool);
                if (exists(candidate) && isFile(candidate) &&
                    access(candidate.toStringz, X_OK) == 0) return true;
            }
            return false;
        }
        bool dub = available("dub");
        bool ldc = available("ldc2");
        bool dmd = available("dmd");
        string report = "UIM Developer doctor (PATH inspection only)\n";
        report ~= "DUB: " ~ (dub ? "found" : "missing") ~ "\n";
        report ~= "LDC: " ~ (ldc ? "found" : "missing") ~ "\n";
        report ~= "DMD: " ~ (dmd ? "found" : "missing") ~ "\n";
        report ~= "dfmt (optional): " ~ (available("dfmt") ? "found" : "missing") ~ "\n";
        return CommandResult(dub && (ldc || dmd) ? 0 : 1, report, "");
    } else {
        return CommandResult(1, "", "Doctor currently supports POSIX only\n");
    }
}

CommandRegistry defaultRegistry() {
    CommandRegistry registry;
    registry.register(Command("version", "Show tool version", &showVersion));
    registry.register(Command("doctor", "Inspect local development tools", &doctor));
    registry.register(Command("new", "Generate a local D project", &newProject));
    registry.register(Command("model", "Preview entities or edit catalog fields with model preview and model edit", &modelCommand));
    registry.register(Command("generate", "Generate domain code in an existing project", &generateCode));
    registry.register(Command("openapi", "Verify and compare generated read API contracts", &openApiCommand));
    registry.register(Command("mosa", "Inspect MOSA component manifests", &mosaCommand));
    return registry;
}
