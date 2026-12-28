# JSON codec generator (0.3.6b)

Generate `presentation/http/json_<entity>.d` from explicit fields or a model catalog. Every new codec imports `encodeField` and `decodeField` from a single project-local `presentation/http/jsoncore.d`. The first invocation creates the runtime; subsequent invocations reuse it only when its bytes match the canonical template. Existing codec files are never overwritten.

The generator checks the project root, existing non-symlink parent directories and all source/destination entries before reading the canonical entity or writing either artifact. Dangling and live symlinks, non-regular files, altered runtime and existing codec targets are rejected. Only a genuinely absent destination may be created, using POSIX exclusive creation. The workflow assumes a trusted local project without concurrent directory replacement or file edits. A failure during creation can leave a newly created runtime (reusable if complete) or a partial new file; inspect before retrying. It does not roll back or remove existing files.

`--dry-run` inside a generated project performs the same preflight and reports `(create)` or `(reuse)` without writing. Outside a project (no `dub.sdl` entry), it renders a conditional `(create or reuse; no project inspected)` preview. The actual command reports the runtime and codec actions separately.

## Wire contract and dependencies

Strict object shape and field types; required fields, no unknown fields, UTF-8 validation, finite numbers, canonical UUID/date. Long and ulong are decimal JSON strings to preserve JavaScript precision; int and uint are numbers. Float/double allow normal floating-point rounding; no decimal semantics. SysTime and Decimal deferred. The codec accepts parsed JSONValue; duplicate JSON member handling, request size, content type, authentication, and HTTP routing are separate boundary concerns. No automatic route registration.

Generated projects retain their existing manifests: the shared runtime uses Phobos and introduces no Foundation or Framework runtime dependency. Foundation 0.3.0 provides bounded document parsing and strict member/string access, plus Decimal/Identifier conversion; those are not a complete replacement for the existing canonical scalar contract. Framework 26.12.4 JSON getters use a different JSON abstraction and may return defaults. Consider Foundation's document parser for HTTP request validation after the separate dependency update, without changing this wire contract.

## Migration from 0.3.6a

Existing standalone codecs have private field helpers and remain compilable alongside the shared runtime. No automatic migration is performed. To migrate a customized project, back up and review the existing codec, compare the canonical new template using a separately generated project, and explicitly reconcile the changes. Do not delete or overwrite a customized codec blindly. CI compiles a historical standalone fixture alongside two new codecs and checks round trips, integer boundaries, invalid fields, reuse, dry-run and path rejection.
