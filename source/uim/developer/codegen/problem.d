module uim.developer.codegen.problem;

import uim.developer.cli.registry : CommandResult;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import std.array : replace;
import std.exception : enforce;

/// Public error contract shared by generated runtime and read API documents.
package struct ReadProblemSpec {
    string kind;
    int status;
    string title;
    string code;
}
package enum readProblemSpecs = [
    ReadProblemSpec("invalidFields", 400, "Bad Request", "request.invalid_fields"),
    ReadProblemSpec("forbidden", 403, "Forbidden", "application.forbidden"),
    ReadProblemSpec("notFound", 404, "Not Found", "application.not_found"),
    ReadProblemSpec("internalError", 500, "Internal Server Error", "internal.error")
];

/// Generates a deliberately small, allowlisted HTTP presentation adapter.
PlannedFile renderHttpProblem(string project) {
    enforce(validProjectName(project), "Invalid project name");
    auto ns = "project_" ~ project.replace("-", "_");
    auto code = (q"END
module @NS@.presentation.http.httpproblem;

import @NS@.presentation.http.jsonrequest : JsonRequestStatus;
import uim.foundation.errors.error : ErrorInfo, ErrorCategory;
import uim.foundation.json.codec : serializeDocument;
import std.json : JSONValue;
import vibe.http.server : HTTPServerResponse;

/// Only fixed public error kinds; default/unknown always becomes an internal error.
/// Never pass arbitrary exception messages, user input, URLs or domain codes here.
enum HttpProblemKind {
    internalError,
    unsupportedMediaType,
    requestTooLarge,
    invalidFraming,
    bodyReadFailed,
    invalidJson,
    invalidFields,
    validation,
    notFound,
    conflict,
    forbidden,
    unavailable
}

private struct ProblemSpec {
    int status;
    string title;
    string code;
}

private ProblemSpec describe(HttpProblemKind kind) {
    final switch (kind) {
        @READ_PROBLEM_internalError@
        case HttpProblemKind.unsupportedMediaType: return ProblemSpec(415, "Unsupported Media Type", "request.unsupported_media_type");
        case HttpProblemKind.requestTooLarge: return ProblemSpec(413, "Content Too Large", "request.too_large");
        case HttpProblemKind.invalidFraming: return ProblemSpec(400, "Bad Request", "request.invalid_framing");
        case HttpProblemKind.bodyReadFailed: return ProblemSpec(400, "Bad Request", "request.body_read_failed");
        case HttpProblemKind.invalidJson: return ProblemSpec(400, "Bad Request", "request.invalid_json");
        @READ_PROBLEM_invalidFields@
        case HttpProblemKind.validation: return ProblemSpec(422, "Unprocessable Content", "application.validation");
        @READ_PROBLEM_notFound@
        case HttpProblemKind.conflict: return ProblemSpec(409, "Conflict", "application.conflict");
        @READ_PROBLEM_forbidden@
        case HttpProblemKind.unavailable: return ProblemSpec(503, "Service Unavailable", "application.unavailable");
    }
}

private HttpProblemKind requestProblem(JsonRequestStatus status) {
    switch (status) {
        case JsonRequestStatus.unsupportedMediaType: return HttpProblemKind.unsupportedMediaType;
        case JsonRequestStatus.tooLarge: return HttpProblemKind.requestTooLarge;
        case JsonRequestStatus.invalidFraming: return HttpProblemKind.invalidFraming;
        case JsonRequestStatus.bodyReadFailed: return HttpProblemKind.bodyReadFailed;
        case JsonRequestStatus.invalidJson: return HttpProblemKind.invalidJson;
        case JsonRequestStatus.invalidFields: return HttpProblemKind.invalidFields;
        default: return HttpProblemKind.internalError;
    }
}

/// Map category ONLY. ErrorInfo.message, code and severity are not public
/// by default. Missing or unknown categories fail closed.
private HttpProblemKind applicationProblem(ErrorInfo error) {
    if (!error.isAssigned()) return HttpProblemKind.internalError;
    switch (error.category) {
        case ErrorCategory.validation: return HttpProblemKind.validation;
        case ErrorCategory.notFound: return HttpProblemKind.notFound;
        case ErrorCategory.conflict: return HttpProblemKind.conflict;
        case ErrorCategory.permission: return HttpProblemKind.forbidden;
        case ErrorCategory.unavailable: return HttpProblemKind.unavailable;
        default: return HttpProblemKind.internalError;
    }
}

private JSONValue problemDocument(ProblemSpec spec) {
    JSONValue body = JSONValue(["type": "about:blank", "title": spec.title, "code": spec.code]);
    body["status"] = JSONValue(spec.status);
    return body;
}

/// Call before committing response headers/body. RFC 9457 style, fixed
/// status title + stable local extension code. No detail or instance URI.
/// This adapter neither authenticates callers nor catches service exceptions.
void writeHttpProblem(HTTPServerResponse res, HttpProblemKind kind) {
    import std.exception : enforce;
    enforce(res !is null, "Response required");
    // Reject invalid cast enum values without asserting or exposing diagnostics.
    if (kind < HttpProblemKind.min || kind > HttpProblemKind.max) kind = HttpProblemKind.internalError;
    auto spec = describe(kind);
    auto body = serializeDocument(problemDocument(spec));
    res.statusCode = spec.status;
    res.headers["Cache-Control"] = "no-store";
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.writeBody(body, "application/problem+json");
}

/// On success, leaves the response untouched and returns false. Otherwise
/// writes one error response and returns true; do not invoke the use case.
bool writeJsonRequestProblem(HTTPServerResponse res, JsonRequestStatus status) {
    if (status == JsonRequestStatus.ok) return false;
    writeHttpProblem(res, requestProblem(status));
    return true;
}

/// Explicitly map an assigned Foundation business failure to a generic public problem.
void writeApplicationProblem(HTTPServerResponse res, ErrorInfo error) {
    writeHttpProblem(res, applicationProblem(error));
}

unittest {
    import uim.foundation.errors.error : ErrorCode, Severity;
    import std.json : JSONType, parseJSON;
    import std.algorithm : canFind;
    foreach (kind; [HttpProblemKind.internalError, HttpProblemKind.unsupportedMediaType,
        HttpProblemKind.requestTooLarge, HttpProblemKind.invalidFraming, HttpProblemKind.bodyReadFailed,
        HttpProblemKind.invalidJson, HttpProblemKind.invalidFields, HttpProblemKind.validation,
        HttpProblemKind.notFound, HttpProblemKind.conflict, HttpProblemKind.forbidden, HttpProblemKind.unavailable]) {
        auto spec = describe(kind);
        auto doc = parseJSON(serializeDocument(problemDocument(spec)));
        assert(doc.type == JSONType.object && doc.object.length == 4);
        assert(doc["type"].str == "about:blank" && doc["title"].str == spec.title);
        assert(doc["status"].integer == spec.status && doc["code"].str == spec.code);
    }
    assert(describe(requestProblem(JsonRequestStatus.unsupportedMediaType)).status == 415);
    assert(describe(requestProblem(JsonRequestStatus.tooLarge)).status == 413);
    assert(describe(requestProblem(JsonRequestStatus.invalidFraming)).status == 400);
    assert(describe(requestProblem(JsonRequestStatus.bodyReadFailed)).status == 400);
    assert(describe(requestProblem(JsonRequestStatus.invalidJson)).code == "request.invalid_json");
    assert(describe(requestProblem(JsonRequestStatus.invalidFields)).code == "request.invalid_fields");
    assert(requestProblem(cast(JsonRequestStatus)999) == HttpProblemKind.internalError);
    assert(applicationProblem(ErrorInfo.init) == HttpProblemKind.internalError);
    foreach (category; [ErrorCategory.unspecified, ErrorCategory.validation, ErrorCategory.notFound,
        ErrorCategory.conflict, ErrorCategory.permission, ErrorCategory.unavailable,
        ErrorCategory.internal, cast(ErrorCategory)999]) {
        auto error = ErrorInfo(ErrorCode("private.customer.secret"), "private payload", category, Severity.critical);
        auto body = problemDocument(describe(applicationProblem(error))).toString();
        assert(!body.canFind("private") && !body.canFind("critical"));
    }
    auto validation = ErrorInfo(ErrorCode("private.validation"), "private", ErrorCategory.validation);
    assert(describe(applicationProblem(validation)).status == 422);
    assert(!writeJsonRequestProblem(null, JsonRequestStatus.ok));
}
END").replace("@NS@", ns);
    import std.conv : to;
    foreach (problem; readProblemSpecs)
        code = code.replace("@READ_PROBLEM_" ~ problem.kind ~ "@",
            "case HttpProblemKind." ~ problem.kind ~ ": return ProblemSpec(" ~ problem.status.to!string
            ~ ", \"" ~ problem.title ~ "\", \"" ~ problem.code ~ "\");");
    return PlannedFile("source/" ~ ns ~ "/presentation/http/httpproblem.d", code);
}

/// Upgrade an existing opted-in project without rewriting any existing files.
CommandResult generateHttpProblem(string[] args) {
    enum usage = "Usage: uim generate problem --project <slug> [--dry-run]\n";
    import uim.developer.codegen.writer : pathEntryExists, writeEntity;
    import uim.developer.codegen.request : renderJsonRequest, requireJsonRequestProject;
    import std.file : isSymlink, isFile, readText;
    string project;
    bool dryRun;
    for (size_t i; i < args.length; ++i) {
        if (args[i] == "--dry-run" && !dryRun) dryRun = true;
        else if (args[i] == "--project" && !project.length && i + 1 < args.length)
            project = args[++i];
        else return CommandResult(2, "", usage);
    }
    if (!validProjectName(project)) return CommandResult(2, "", usage);
    auto file = renderHttpProblem(project);
    if (dryRun)
        return CommandResult(0, "Requires canonical jsonrequest.d and its Foundation dependency\n" ~ file.path ~ "\n\n" ~ file.content, "");
    try {
        requireJsonRequestProject();
        enforce(!pathEntryExists(file.path), "HTTP problem module already exists: " ~ file.path);
        auto request = renderJsonRequest(project);
        enforce(pathEntryExists(request.path) && !isSymlink(request.path) && isFile(request.path)
            && readText(request.path) == request.content, "Generate canonical JSON request module first; review custom runtimes manually");
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}

unittest {
    import std.algorithm : canFind;
    auto file = renderHttpProblem("sample-app");
    assert(file.path == "source/project_sample_app/presentation/http/httpproblem.d");
    assert(file.content.canFind("application/problem+json"));
    assert(generateHttpProblem(["--project", "sample-app", "--dry-run"]).exitCode == 0);
    assert(generateHttpProblem(["--project", "../escape"]).exitCode == 2);
    assert(generateHttpProblem(["--project", "sample", "--dry-run", "--dry-run"]).exitCode == 2);
}
