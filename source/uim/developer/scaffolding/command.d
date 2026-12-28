module uim.developer.scaffolding.command;
import uim.developer.cli.registry : CommandResult;
import uim.developer.scaffolding.plan : planProject;
import uim.developer.scaffolding.writer : writeProject;

CommandResult newProject(string[] args) {
    enum usage = "Usage: uim new <library|application|service|webapp|neko-app> <name> [--dry-run] [--database memory|sqlite|postgres (webapp/neko-app only)] [--json-requests (HTTP projects only)]\n";
    if (args.length < 2)
        return CommandResult(2, "", usage);
    import uim.developer.scaffolding.plan : validProjectName;
    if (!validProjectName(args[1]) || (args[0] != "library" && args[0] != "application" && args[0] != "service" && args[0] != "webapp" && args[0] != "neko-app"))
        return CommandResult(2, "", usage ~ "Invalid project kind or name\n");
    bool dryRun, databaseSeen, jsonRequests;
    string database = args[0] == "neko-app" ? "sqlite" : "memory";
    for (size_t i = 2; i < args.length; ++i) {
        if (args[i] == "--dry-run" && !dryRun) dryRun = true;
        else if (args[i] == "--json-requests" && !jsonRequests && (args[0] == "service" || args[0] == "webapp" || args[0] == "neko-app"))
            jsonRequests = true;
        else if (args[i] == "--database" && !databaseSeen && i + 1 < args.length && (args[0] == "webapp" || args[0] == "neko-app")) {
            databaseSeen = true;
            database = args[++i];
            if (database != "memory" && database != "sqlite" && database != "postgres") return CommandResult(2, "", usage);
        } else return CommandResult(2, "", usage);
    }
    auto plan = planProject(args[0], args[1], database);
    if (jsonRequests) {
        import uim.developer.codegen.request : extendJsonRequests;
        import uim.developer.codegen.problem : renderHttpProblem;
        import uim.developer.codegen.key : renderHttpKey;
        extendJsonRequests(plan);
        plan.files ~= renderHttpProblem(plan.name);
        plan.files ~= renderHttpKey(plan.name);
    }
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
    assert(newProject(["neko-app", "sample", "--dry-run"]).output.canFind("contracts/integration.json"));
    assert(newProject(["neko-app", "sample", "--database", "invalid"]).exitCode == 2);
    assert(newProject(["service", "sample", "--json-requests", "--dry-run"]).output.canFind("jsonrequest.d"));
    assert(newProject(["webapp", "sample", "--json-requests", "--dry-run"]).output.canFind("jsonrequest.d"));
    assert(newProject(["neko-app", "sample", "--json-requests", "--dry-run"]).output.canFind("jsonrequest.d"));
    assert(newProject(["service", "sample", "--json-requests", "--dry-run"]).output.canFind("httpproblem.d"));
    assert(!newProject(["service", "sample", "--dry-run"]).output.canFind("httpproblem.d"));
    foreach (kind; ["service", "webapp", "neko-app"]) {
        assert(newProject([kind, "sample", "--json-requests", "--dry-run"]).output.canFind("httpkey.d"));
        assert(!newProject([kind, "sample", "--dry-run"]).output.canFind("httpkey.d"));
    }
    assert(newProject(["library", "sample", "--json-requests"]).exitCode == 2);
    assert(newProject(["service", "sample", "--json-requests", "--json-requests"]).exitCode == 2);
}
