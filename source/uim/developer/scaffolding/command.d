module uim.developer.scaffolding.command;
import uim.developer.cli.registry : CommandResult;
import uim.developer.scaffolding.plan : planProject;
import uim.developer.scaffolding.writer : writeProject;

CommandResult newProject(string[] args) {
    enum usage = "Usage: uim new <library|application|service|webapp> <name> [--dry-run] [--database memory|sqlite|postgres (webapp only)]\n";
    if (args.length < 2)
        return CommandResult(2, "", usage);
    import uim.developer.scaffolding.plan : validProjectName;
    if (!validProjectName(args[1]) || (args[0] != "library" && args[0] != "application" && args[0] != "service" && args[0] != "webapp"))
        return CommandResult(2, "", usage ~ "Invalid project kind or name\n");
    bool dryRun, databaseSeen;
    string database = "memory";
    for (size_t i = 2; i < args.length; ++i) {
        if (args[i] == "--dry-run" && !dryRun) dryRun = true;
        else if (args[i] == "--database" && !databaseSeen && i + 1 < args.length && args[0] == "webapp") {
            databaseSeen = true;
            database = args[++i];
            if (database != "memory" && database != "sqlite" && database != "postgres") return CommandResult(2, "", usage);
        } else return CommandResult(2, "", usage);
    }
    auto plan = planProject(args[0], args[1], database);
    string report = "";
    foreach (file; plan.files) report ~= plan.name ~ "/" ~ file.path ~ "\n";
    if (dryRun)
        return CommandResult(0, "Dry run; no files written\n" ~ report, "");
    try {
        writeProject(plan);
        return CommandResult(0, "Created project\n" ~ report, "");
    } catch (Exception e) {
        return CommandResult(1, "", "Project creation failed: " ~ e.msg ~ "\n");
    }
}
unittest {
    import std.algorithm : canFind;
    auto result = newProject(["library", "sample", "--dry-run"]);
    assert(result.exitCode == 0 && result.output.canFind("sample/dub.sdl"));
    assert(newProject(["library", "../bad"]).exitCode == 2);
    assert(newProject(["library", "sample", "--force"]).exitCode == 2);
}
