module app;
import std.stdio : stdout, stderr;
import uim.developer.application : execute;

int main(string[] args) {
    auto result = execute(args[1 .. $]);
    if (result.output.length) stdout.write(result.output);
    if (result.error.length) stderr.write(result.error);
    return result.exitCode;
}
