module uim.developer.scaffolding.plan;
import std.exception : enforce;
import std.algorithm : canFind;
import std.array : replace;

struct PlannedFile {
    string path;
    string content;
}
struct ProjectPlan {
    string name;
    PlannedFile[] files;
}

bool validProjectName(string name) pure nothrow @nogc {
    if (name.length == 0 || name.length > 64 || name[0] < 'a' || name[0] > 'z') return false;
    foreach (c; name)
        if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-')) return false;
    return name[$-1] != '-';
}

ProjectPlan planProject(string kind, string name, string database = "memory") {
    enforce(database == "memory" || ((kind == "webapp" || kind == "neko-app") && (database == "sqlite" || database == "postgres")), "Unsupported database for project kind");
    enforce(validProjectName(name), "Project name must be lowercase ASCII, start with a letter, and contain only letters, digits or hyphens");
    if (kind == "neko-app") {
        auto plan = planProject("webapp", name, database);
        import uim.developer.scaffolding.neko : extendNeko;
        extendNeko(plan, "project_" ~ name.replace("-", "_"));
        return plan;
    }
    if (kind == "webapp") {
        import uim.developer.scaffolding.webapp : webappPlan;
        auto plan = webappPlan(name);
        if (database == "sqlite" || database == "postgres") {
            import uim.developer.scaffolding.sqlite : extendSQLite;
            extendSQLite(plan, "project_" ~ name.replace("-", "_"));
        }
        if (database == "postgres") {
            import uim.developer.scaffolding.postgres : extendPostgres;
            extendPostgres(plan, "project_" ~ name.replace("-", "_"));
        }
        import uim.developer.scaffolding.operations : extendOperations;
        extendOperations(plan, "project_" ~ name.replace("-", "_"), database);
        import uim.developer.scaffolding.observability : extendObservability;
        extendObservability(plan, "project_" ~ name.replace("-", "_"));
        import uim.developer.scaffolding.manifest : extendManifest;
        extendManifest(plan, "project_" ~ name.replace("-", "_"), kind, database);
        return plan;
    }
    if (kind == "service") {
        import uim.developer.scaffolding.service : servicePlan;
        auto plan = servicePlan(name);
        import uim.developer.scaffolding.operations : extendOperations;
        extendOperations(plan, "project_" ~ name.replace("-", "_"), "memory");
        import uim.developer.scaffolding.observability : extendObservability;
        extendObservability(plan, "project_" ~ name.replace("-", "_"));
        import uim.developer.scaffolding.manifest : extendManifest;
        extendManifest(plan, "project_" ~ name.replace("-", "_"), kind, database);
        return plan;
    }
    enforce(kind == "library" || kind == "application", "Unsupported project kind: " ~ kind);
    auto moduleName = name.replace("-", "_");
    auto target = kind == "library" ? "library" : "executable";
    ProjectPlan plan;
    plan.name = name;
    plan.files ~= PlannedFile("dub.sdl",
        "name \"" ~ name ~ "\"\ndescription \"Generated D project\"\ntargetType \"" ~ target ~ "\"\ntargetPath \"build\"\nsourcePaths \"source\"\nimportPaths \"source\"\n");
    plan.files ~= PlannedFile(".gitignore", ".dub/\nbuild/\n*-test-*\n*.o\n*.a\n");
    plan.files ~= PlannedFile("README.md", "# " ~ name ~ "\n\nBuild with `dub build`; test with `dub test`.\n");
    if (kind == "library")
        plan.files ~= PlannedFile("source/" ~ moduleName ~ "/package.d",
            "module " ~ moduleName ~ ";\n\nstring greeting() { return \"Hello from " ~ name ~ "\"; }\n\nunittest { assert(greeting() == \"Hello from " ~ name ~ "\"); }\n");
    else
        plan.files ~= PlannedFile("source/app.d",
            "module app;\nimport std.stdio : writeln;\n\nstring greeting() { return \"Hello from " ~ name ~ "\"; }\n\nvoid main() { writeln(greeting()); }\n\nunittest { assert(greeting() == \"Hello from " ~ name ~ "\"); }\n");
    // Prevent D reserved words from becoming module names. A fixed prefix also
    // separates generated modules from standard library namespaces.
    if (kind == "library") {
        plan.files[$-1].path = "source/project_" ~ moduleName ~ "/package.d";
        plan.files[$-1].content = "module project_" ~ moduleName ~ ";" ~ plan.files[$-1].content["module ".length + moduleName.length + 1 .. $];
    }
    return plan;
}

unittest {
    import std.exception : assertThrown;
    assert(validProjectName("my-app"));
    foreach (bad; ["", "../escape", "a/b", "A", "-a", "a-", "a\\b", "a b"])
        assert(!validProjectName(bad));
    auto plan = planProject("library", "my-lib");
    assert(plan.files.length == 4);
    assert(plan.files[$-1].path == "source/project_my_lib/package.d");
    assert(plan.files[$-1].content.canFind("module project_my_lib;"));
    assert(planProject("application", "my-app").files[$-1].path == "source/app.d");
    assert(planProject("service", "test").files.length >= 10);
    assert(planProject("webapp", "test").files.length > planProject("service", "test").files.length);
    assertThrown(planProject("unknown", "test"));
}
