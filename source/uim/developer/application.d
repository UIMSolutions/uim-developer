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
