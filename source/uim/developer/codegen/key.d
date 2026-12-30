module uim.developer.codegen.key;

import uim.developer.cli.registry : CommandResult;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import std.array : replace;
import std.exception : enforce;

/// One shared, transport-only key codec per opted-in HTTP project.
PlannedFile renderHttpKey(string project, bool composite = true) {
    enforce(validProjectName(project), "Invalid project name");
    auto ns = "project_" ~ project.replace("-", "_");
    auto code = (q"END
module @NS@.presentation.http.httpkey;

import std.conv : to;
import std.uuid : UUID;
import uim.foundation.core.datatypes.identifiers.helper : isValidId, maxIdLength;
import uim.foundation.core.datatypes.uuids.convert : tryParseUUID;

/// Accept an already decoded router parameter, not a raw URI or query string.
/// Never URL-decode, trim, normalize or generate a missing key.
/// Leave result unchanged on any rejected input.
/// The caller still owns authentication, tenant scope and key authorization.
bool tryParseHttpKey(T)(string segment, ref T result)
    if (is(T == string) || is(T == int) || is(T == uint) ||
        is(T == long) || is(T == ulong) || is(T == UUID)) {
    if (!segment.length || segment.length > maxIdLength) return false;
    static if (is(T == string)) {
        // Foundation resource-ID grammar, not arbitrary business text.
        if (!isValidId(segment)) return false;
        result = segment;
        return true;
    } else {
        try {
            T parsed;
            static if (is(T == UUID)) {
                if (segment.length != 36 || !tryParseUUID(segment, parsed) ||
                    parsed.toString() != segment) return false;
            } else {
                // Phobos conversion rejects range overflow; round-trip rejects
                // alternate spellings (+, leading zeros, -0, whitespace).
                parsed = segment.to!T;
                if (parsed.to!string != segment) return false;
            }
            result = parsed;
            return true;
        } catch (Exception) {
            return false;
        }
    }
}

unittest {
    import std.meta : AliasSeq;
    string text = "unchanged";
    assert(tryParseHttpKey("000123", text) && text == "000123");
    assert(tryParseHttpKey("Ab.C_d-9", text) && text == "Ab.C_d-9");
    enum maxText = "abcdefgh" ~ "abcdefgh" ~ "abcdefgh" ~ "abcdefgh" ~
        "abcdefgh" ~ "abcdefgh" ~ "abcdefgh" ~ "abcdefgh";
    static assert(maxText.length == maxIdLength);
    assert(tryParseHttpKey(maxText, text) && text == maxText);
    foreach (invalid; ["", ".", "..", "-a", "_a", ".a", "a/b", "a\\b", "a%2fb",
        "%41", "a b", "a?b", "a#b", "a:b", "a\0b", "a\nb", "ä", "\xff",
        maxText ~ "x"]) {
        assert(!tryParseHttpKey(invalid, text) && text == maxText);
    }

    static foreach (T; AliasSeq!(int, uint, long, ulong)) {{
        T key = 7;
        assert(tryParseHttpKey(T.min.to!string, key) && key == T.min);
        assert(tryParseHttpKey(T.max.to!string, key) && key == T.max);
        assert(tryParseHttpKey("0", key) && key == 0);
        key = 7;
        foreach (invalid; ["", "+1", "-0", "01", " 1", "1 ", "1.0", "1e2",
            "1/2", "1%32", "1\0", "\xff", "99999999999999999999999999999999999"]) {
            assert(!tryParseHttpKey(invalid, key) && key == 7);
        }
        static if (is(T == uint) || is(T == ulong)) {
            assert(!tryParseHttpKey("-1", key) && key == 7);
        } else {
            assert(tryParseHttpKey("-1", key) && key == -1);
        }
    }}
    int i = 8;
    uint u = 8;
    long l = 8;
    ulong ul = 8;
    assert(!tryParseHttpKey("2147483648", i) && i == 8);
    assert(!tryParseHttpKey("-2147483649", i) && i == 8);
    assert(!tryParseHttpKey("4294967296", u) && u == 8);
    assert(!tryParseHttpKey("9223372036854775808", l) && l == 8);
    assert(!tryParseHttpKey("-9223372036854775809", l) && l == 8);
    assert(!tryParseHttpKey("18446744073709551616", ul) && ul == 8);

    enum canonical = "abcdef12-3456-7890-abcd-ef1234567890";
    UUID id;
    assert(tryParseHttpKey(canonical, id) && id.toString() == canonical);
    foreach (invalid; ["ABCDEF12-3456-7890-ABCD-EF1234567890",
        "abcdef1234567890abcdef1234567890", " " ~ canonical, canonical ~ " ",
        "gbcdef12-3456-7890-abcd-ef1234567890", ""]) {
        assert(!tryParseHttpKey(invalid, id) && id.toString() == canonical);
    }
    // Nil is a valid wire representation; business policy decides if assigned.
    assert(tryParseHttpKey("00000000-0000-0000-0000-000000000000", id) && id == UUID.init);

    bool unsupported;
    static assert(!__traits(compiles, tryParseHttpKey("true", unsupported)));
}
END").replace("@NS@", ns);
    // Retain the exact previous scalar runtime for compatibility preflight.
    if (composite) code ~= q"COMPOSITE

// Composite wire contract v1: v1~component1~component2[~...]
// Only URL-unreserved scalar representations are accepted. Tilde is not
// accepted by any scalar codec. The decoded segment is parsed exactly once.
import std.string : split;
import std.traits : Fields;
import std.meta : allSatisfy;
import uim.foundation.core.datatypes.identifiers.typed : TypedIdentifier;
import uim.foundation.core.datatypes.identifiers.helper : isCompositeKey;

enum maxCompositeHttpKeyFields = 8;
enum maxCompositeHttpKeyLength = 3 + maxCompositeHttpKeyFields * maxIdLength
    + maxCompositeHttpKeyFields - 1;

private enum isHttpKeyPart(T) = is(T == string) || is(T == int) ||
    is(T == uint) || is(T == long) || is(T == ulong) || is(T == UUID);

private template isHttpCompositeKey(T) {
    static if (is(T == struct) && __traits(hasMember, T, "Representation") &&
        __traits(hasMember, T, "tag")) {
        alias R = T.Representation;
        static if (is(T == TypedIdentifier!(T.tag, R)) && isCompositeKey!R)
            enum isHttpCompositeKey = Fields!R.length >= 2 &&
                Fields!R.length <= maxCompositeHttpKeyFields && allSatisfy!(isHttpKeyPart, Fields!R);
        else enum isHttpCompositeKey = false;
    } else enum isHttpCompositeKey = false;
}

/// Decode ordered components using the unchanged scalar validation rules.
/// Never modify the destination unless all parts pass; enforce bounds before
/// splitting. No implicit coercion, normalization or second URL decoding.
bool tryParseHttpKey(T)(string segment, ref T result) if (isHttpCompositeKey!T) {
    alias R = T.Representation;
    if (segment.length < 3 || segment.length > maxCompositeHttpKeyLength ||
        segment[0 .. 3] != "v1~") return false;
    auto tokens = segment[3 .. $].split("~");
    if (tokens.length != Fields!R.length) return false;
    R parts;
    static foreach (i; 0 .. Fields!R.length)
        if (!tryParseHttpKey(tokens[i], parts.tupleof[i])) return false;
    result = T.fromValue(parts);
    return true;
}

/// Format only assigned, representable composite identifiers. An arbitrary
/// business text value might not satisfy the existing resource-ID grammar.
/// On rejection leave the caller's output unchanged.
bool tryFormatHttpKey(T)(T key, ref string result) if (isHttpCompositeKey!T) {
    if (!key.isAssigned) return false;
    auto parts = key.value;
    string encoded = "v1";
    static foreach (i; 0 .. Fields!(T.Representation).length) {{
        auto part = parts.tupleof[i];
        static if (is(typeof(part) == UUID)) auto token = part.toString();
        else auto token = part.to!string;
        typeof(part) verified;
        if (!tryParseHttpKey(token, verified) || verified != part) return false;
        encoded ~= "~" ~ token;
    }}
    result = encoded;
    return true;
}

unittest {
    struct Identity {
        enum isIdentifierKey = true;
        string plant;
        long number;
        UUID lot;
    }
    alias Key = TypedIdentifier!("test.Stock", Identity);
    alias OtherKey = TypedIdentifier!("test.Other", Identity);
    enum lotText = "abcdef12-3456-7890-abcd-ef1234567890";
    auto lot = UUID(lotText);
    auto original = Key.fromValue(Identity("0001", long.min, lot));
    string encoded = "unchanged";
    assert(tryFormatHttpKey(original, encoded));
    assert(encoded == "v1~0001~-9223372036854775808~" ~ lotText);
    Key parsed;
    assert(tryParseHttpKey(encoded, parsed) && parsed == original);
    OtherKey other;
    assert(tryParseHttpKey(encoded, other) && other.value == original.value);
    static assert(!is(Key == OtherKey));
    foreach (invalid; ["", "v2~0001~0~" ~ lotText, "0001~0~" ~ lotText,
        "v1~~0~" ~ lotText, "v1~0001~0", encoded ~ "~extra",
        "v1~0001~01~" ~ lotText, "v1~0001~+1~" ~ lotText,
        "v1~0001~-0~" ~ lotText, "v1~0001~9223372036854775808~" ~ lotText,
        "v1~0001~0~ABCDEF12-3456-7890-ABCD-EF1234567890",
        "v1~a/b~0~" ~ lotText, "v1~a%2fb~0~" ~ lotText,
        "v1~a b~0~" ~ lotText, "v1~a\0b~0~" ~ lotText, "v1~a\xff~0~" ~ lotText]) {
        assert(!tryParseHttpKey(invalid, parsed) && parsed == original);
    }
    auto retained = encoded;
    assert(!tryFormatHttpKey(Key.init, encoded) && encoded == retained);
    foreach (invalid; ["", "a~b", "a/b", "ä", "a%20b", "."]) {
        auto key = Key.fromValue(Identity(invalid, 0, lot));
        assert(!tryFormatHttpKey(key, encoded) && encoded == retained);
    }
    // Zero and nil follow the same scalar contract; assignment belongs
    // to the structured typed key, not individual component defaults.
    auto zero = Key.fromValue(Identity("0", 0, UUID.init));
    assert(tryFormatHttpKey(zero, encoded) && tryParseHttpKey(encoded, parsed) && parsed == zero);

    struct Bounds {
        enum isIdentifierKey = true;
        string a,b,c,d,e,f,g,h;
    }
    alias BoundKey = TypedIdentifier!("test.Bounds", Bounds);
    enum text64 = "abcdefgh" ~ "abcdefgh" ~ "abcdefgh" ~ "abcdefgh" ~
        "abcdefgh" ~ "abcdefgh" ~ "abcdefgh" ~ "abcdefgh";
    auto maximum = BoundKey.fromValue(Bounds(text64,text64,text64,text64,text64,text64,text64,text64));
    BoundKey bounded;
    assert(tryFormatHttpKey(maximum, encoded) && encoded.length == maxCompositeHttpKeyLength);
    assert(tryParseHttpKey(encoded, bounded) && bounded == maximum);
    assert(!tryParseHttpKey(encoded ~ "x", bounded) && bounded == maximum);
    assert(!tryParseHttpKey("v1~" ~ text64 ~ "x~" ~ text64 ~ "~a~b~c~d~e~f", bounded) && bounded == maximum);

    struct Numeric {
        enum isIdentifierKey = true;
        int a;
        uint b;
        long c;
        ulong d;
    }
    alias NumericKey = TypedIdentifier!("test.Numeric", Numeric);
    auto extreme = NumericKey.fromValue(Numeric(int.min, uint.max, long.max, ulong.max));
    NumericKey numbers;
    assert(tryFormatHttpKey(extreme, encoded) && tryParseHttpKey(encoded, numbers) && numbers == extreme);
    assert(!tryParseHttpKey("v1~0~-1~0~0", numbers) && numbers == extreme);
    struct Unsupported { enum isIdentifierKey = true; short a; long b; }
    alias UnsupportedKey = TypedIdentifier!("test.Unsupported", Unsupported);
    UnsupportedKey unsupported;
    static assert(!__traits(compiles, tryParseHttpKey("v1~1~2", unsupported)));
    static assert(!__traits(compiles, tryFormatHttpKey(unsupported, encoded)));
}

COMPOSITE";
    return PlannedFile("source/" ~ ns ~ "/presentation/http/httpkey.d", code);
}

/// Upgrade an existing opted-in project without rewriting any files.
CommandResult generateHttpKey(string[] args) {
    enum usage = "Usage: uim generate key --project <slug> [--dry-run]\n";
    import uim.developer.codegen.writer : pathEntryExists, writeEntity;
    import uim.developer.codegen.request : requireJsonRequestProject;
    string project;
    bool dryRun;
    for (size_t i = 0; i < args.length; ++i) {
        if (args[i] == "--dry-run" && !dryRun) dryRun = true;
        else if (args[i] == "--project" && !project.length && i + 1 < args.length)
            project = args[++i];
        else return CommandResult(2, "", usage);
    }
    if (!validProjectName(project)) return CommandResult(2, "", usage);
    auto file = renderHttpKey(project);
    if (dryRun)
        return CommandResult(0, "Requires the pinned Foundation JSON dependency (includes Foundation core)\n"
            ~ file.path ~ "\n\n" ~ file.content, "");
    try {
        requireJsonRequestProject();
        enforce(!pathEntryExists(file.path), "HTTP key module already exists: " ~ file.path);
        writeEntity(file);
        return CommandResult(0, "Created " ~ file.path ~ "\n", "");
    } catch (Exception e) {
        return CommandResult(1, "", e.msg ~ "\n");
    }
}

unittest {
    import std.algorithm : canFind;
    auto file = renderHttpKey("sample-app");
    assert(file.path == "source/project_sample_app/presentation/http/httpkey.d");
    assert(file.content.canFind("isValidId(segment)") && file.content.canFind("tryParseUUID"));
    assert(file.content.canFind("tryFormatHttpKey") && file.content.canFind("v1~"));
    assert(!renderHttpKey("sample-app", false).content.canFind("tryFormatHttpKey"));
    assert(generateHttpKey(["--project", "sample-app", "--dry-run"]).exitCode == 0);
    assert(generateHttpKey(["--project", "../escape"]).exitCode == 2);
    assert(generateHttpKey(["--project", "sample", "--dry-run", "--dry-run"]).exitCode == 2);
}
