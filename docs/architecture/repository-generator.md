# Repository generator 0.3.2

Generates domain ports for existing entity_ modules. Key name defaults to id and can be overridden. D typeof(Entity.init.field) derives the key type at compile time; static assertion permits string, int, uint, long, ulong, UUID. Missing fields or unsupported types fail compilation, not CLI validation. The generator does not parse source. No pagination, adapter, database schema or UIM Framework dependency in the original scalar generator. Existing domain directories and entity file required for writing; uses exclusive POSIX writer. Dry run needs no files. CI compiles UUID and custom string key examples and tests overwrite rejection.

## Composite keys (0.3.7a)

The opt-in composite generator uses Foundation 0.3.0 TypedIdentifier for domain ports and the memory adapter. Existing scalar generation remains unchanged. See [Composite identities](composite-identities.md).
