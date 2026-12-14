module uim.developer.scaffolding.writer;
import uim.developer.scaffolding.plan : ProjectPlan, validProjectName;
import std.file : mkdir, mkdirRecurse, write, exists, isSymlink;
import std.path : buildPath, dirName;
import std.exception : enforce;
import std.string : split;
import std.algorithm : canFind;

/// Write only to a newly created project directory under an existing parent.
/// Never merge into an existing project. Failed writes may leave a partial directory.
void writeProject(ProjectPlan plan, string parent = ".") {
    enforce(validProjectName(plan.name), "Invalid project name");
    string[] seen;
    foreach (file; plan.files) {
        enforce(file.path.length > 0 && !file.path.canFind('\\') && !file.path.canFind(':') && !file.path.canFind('\0'), "Invalid relative path");
        foreach (part; file.path.split("/"))
            enforce(part.length && part != "." && part != "..", "Invalid path segment");
        enforce(!seen.canFind(file.path), "Duplicate planned file");
        seen ~= file.path;
    }
    auto root = buildPath(parent, plan.name);
    // mkdir is the exclusive creation operation; existing paths are rejected.
    mkdir(root);
    foreach (file; plan.files) {
        auto destination = buildPath(root, file.path);
        mkdirRecurse(dirName(destination));
        write(destination, file.content);
    }
}
