// SPDX-License-Identifier: Apache-2.0
// Adapted from uim-infrastructure dlang-compiler and dlang-formatter.
// Copyright 2018-2026 Ozan Nurettin Süel
module uim.developer.toolchain;

import std.ascii : isAlphaNum;
import std.exception : enforce;

@safe:

enum SourceTool { unknown, compiler, formatter }
enum ToolProfile { unknown, debugCompile, releaseCompile, formatSource, checkFormat }

/// No executable paths or user-defined flags cross the application boundary.
struct SourceRequest {
    string sourceCode;
    string fileName;
    ToolProfile profile;
}

struct SourceResult {
    int exitCode = -1;
    string stdoutText;
    string stderrText;
    string formattedCode;

    bool success() const { return exitCode == 0; }
}

/// An adapter must independently isolate jobs, limit resources and restrict
/// filesystem and network access. No process adapter is provided here.
interface SourceGateway {
    SourceResult run(SourceRequest request) @safe;
}

ToolProfile resolveProfile(SourceTool tool, string name) pure {
    if (tool == SourceTool.compiler) {
        if (!name.length || name == "debug") return ToolProfile.debugCompile;
        if (name == "release") return ToolProfile.releaseCompile;
    } else if (tool == SourceTool.formatter) {
        if (!name.length || name == "default") return ToolProfile.formatSource;
        if (name == "check") return ToolProfile.checkFormat;
    }
    throw new Exception("Unsupported source tool or profile");
}

SourceResult processSource(SourceGateway gateway, SourceTool tool, string sourceCode,
                           string fileName = "", string profile = "") {
    enforce(gateway !is null, "Missing source gateway");
    enforce(sourceCode.length, "Source code is required");
    auto name = fileName.length ? fileName : "snippet.d";
    enforce(name.length >= 3 && name.length <= 255 && name[$-2 .. $] == ".d",
            "Expected a D source file name");
    foreach (i, char c; name[0 .. $-2])
        enforce(isAlphaNum(c) || c == '_' || (i > 0 && c == '-'), "Invalid source basename");
    return gateway.run(SourceRequest(sourceCode, name, resolveProfile(tool, profile)));
}

unittest {
    import std.exception : assertThrown;
    class RecordingGateway : SourceGateway {
        size_t calls;
        SourceRequest last;
        override SourceResult run(SourceRequest r) @safe {
            ++calls;
            last = r;
            if (r.profile == ToolProfile.checkFormat)
                return SourceResult(1, "", "Formatting required");
            return SourceResult(0, "", "", r.profile == ToolProfile.formatSource ? r.sourceCode : "");
        }
    }
    auto gateway = new RecordingGateway;
    enum code = "module x;";
    assert(processSource(gateway, SourceTool.compiler, code).success);
    assert(gateway.last == SourceRequest(code, "snippet.d", ToolProfile.debugCompile));
    assert(processSource(gateway, SourceTool.compiler, code, "x.d", "release").success);
    assert(gateway.last.profile == ToolProfile.releaseCompile);
    assert(processSource(gateway, SourceTool.formatter, code).formattedCode == code);
    auto failure = processSource(gateway, SourceTool.formatter, code, "x.d", "check");
    assert(!failure.success && failure.stderrText == "Formatting required");
    assertThrown(processSource(gateway, SourceTool.unknown, code));
    assertThrown(processSource(gateway, SourceTool.formatter, ""));
    assertThrown(processSource(gateway, SourceTool.formatter, code, "", "release"));
    assertThrown(processSource(gateway, SourceTool.compiler, code, "", "check"));
    foreach (name; ["../x.d", "/x.d", "a\\x.d", "-run.d", "x.d\0", "x.txt", ".d"])
        assertThrown(processSource(gateway, SourceTool.compiler, code, name));
    assert(gateway.calls == 4);
}
