module uim.developer.cli.registry;
import std.exception : enforce;

struct CommandResult {
    int exitCode;
    string output;
    string error;
}

alias CommandHandler = CommandResult function(string[] args);

struct Command {
    string name;
    string description;
    CommandHandler handler;
}

struct CommandRegistry {
    private Command[] commands;

    void register(Command command) {
        enforce(command.name.length != 0 && command.handler !is null,
            "Invalid command");
        enforce(find(command.name) is null, "Duplicate command: " ~ command.name);
        commands ~= command;
    }

    const(Command)* find(string name) const {
        foreach (ref const command; commands)
            if (command.name == name) return &command;
        return null;
    }

    const(Command)[] entries() const { return commands.dup; }

    CommandResult dispatch(string[] args) const {
        if (args.length == 0) return CommandResult(2, "", "Missing command\n");
        auto command = find(args[0]);
        if (command is null)
            return CommandResult(2, "", "Unknown command: " ~ args[0] ~ "\n");
        return command.handler(args[1 .. $]);
    }
}

private CommandResult testHandler(string[] args) {
    return CommandResult(0, "ok\n", "");
}
unittest {
    import std.exception : assertThrown;
    CommandRegistry registry;
    registry.register(Command("test", "Test", &testHandler));
    assert(registry.dispatch(["test"]).output == "ok\n");
    assert(registry.dispatch(["missing"]).exitCode == 2);
    assert(registry.dispatch([]).exitCode == 2);
    assertThrown(registry.register(Command("test", "Duplicate", &testHandler)));
    assertThrown(registry.register(Command("", "Invalid", &testHandler)));
}
