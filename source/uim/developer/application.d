module uim.developer.application;
import uim.developer.cli.registry : CommandResult;
import uim.developer.cli.commands : defaultRegistry;

CommandResult execute(string[] args) {
    auto registry = defaultRegistry();
    if (args.length == 0 || args[0] == "help" || args[0] == "--help" || args[0] == "-h") {
        if (args.length > 1)
            return CommandResult(2, "", "Usage: uim help\n");
        string help = "UIM Developer Tools\nUsage: uim <command>\n\n";
        help ~= "  help       Show available commands\n";
        foreach (command; registry.entries)
            help ~= "  " ~ command.name ~ "    " ~ command.description ~ "\n";
        return CommandResult(0, help, "");
    }
    if (args[0] == "--version" || args[0] == "-V") {
        args = args.dup;
        args[0] = "version";
    }
    return registry.dispatch(args);
}

unittest {
    import std.algorithm : canFind;
    assert(execute([]).output.canFind("Usage: uim"));
    assert(execute(["--help"]).exitCode == 0);
    assert(execute(["--version"]).output == "UIM Developer 0.2.0\n");
    assert(execute(["version", "extra"]).exitCode == 2);
    assert(execute(["doctor", "extra"]).exitCode == 2);
    assert(execute(["unknown"]).exitCode == 2);
}

unittest {
    import std.algorithm : canFind;
    import uim.developer.modeling.catalog : importModelCatalog;
    import uim.developer.codegen.entity : renderEntity;
    string[] args = ["model", "preview", "Vehicle", "--project", "fleet",
        "--field", "id:long", "--field", "plate:string"];
    auto both = execute(args);
    assert(both.exitCode == 0 && both.output == execute(args ~ ["--format", "both"]).output);
    auto code = execute(args ~ ["--format", "d"]);
    auto catalog = execute(args ~ ["--format", "json"]);
    assert(code.exitCode == 0 && catalog.exitCode == 0);
    auto imported = importModelCatalog(catalog.output);
    assert(imported.keys == ["id"] && imported.model.fields.length == 2);
    assert(code.output == renderEntity("fleet", imported.model).content);
    assert(code.output.canFind("long id;\n    string plate;"));
    assert(both.output.canFind(code.output) && both.output.canFind(catalog.output));
    auto composite = execute(args ~ ["--keys", "id,plate", "--format", "json"]);
    assert(composite.exitCode == 0);
    assert(importModelCatalog(composite.output).keys == ["id", "plate"]);
    foreach (extra; [["--field", "id:int"], ["--field", "version:int"],
                    ["--field", "bad-name:string"], ["--field", "x:void"],
                    ["--key", "missing"], ["--format", "sql"], ["--format"],
                    ["--format", "d", "--format", "json"], ["--write"]]) {
        auto result = execute(args ~ extra);
        assert(result.exitCode == 2 && result.output.length == 0);
    }
    assert(execute(["model"]).exitCode == 2);
    assert(execute(["model", "preview"]).exitCode == 2);
    assert(execute(["generate", "metadata"] ~ args[2 .. $] ~ ["--format", "d"]).exitCode == 2);
}
