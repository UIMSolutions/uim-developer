# Entity model preview

Use the offline CLI to design one entity before creating a project.
The command writes only to standard output. It does not read or modify project files.

```sh
uim model preview Vehicle --project fleet --field id:long --field plate:string
```

The default output shows the planned paths, D source and Foundation EMF
JSON catalog together. Choose `--format d` for compilable D alone or
`--format json` for a catalog suitable for `generate entity --model`.
The two outputs use the same validated field list in declaration order.
For example, the generated struct is

```d
struct Vehicle {
    long id;
    string plate;
}
```

Use one or more `--field name:type` options. Supported types are
`string`, `bool`, `int`, `long`, `uint`, `ulong`, `float`, `double`, `UUID`,
`Date` and `SysTime`. The identity defaults to `id`. Select a different
field with `--key plate` or a composite identity with `--keys id,plate`.
Every identity field must exist, even for D-only output.
Invalid input exits with code 2 and leaves standard output empty.

To create the reviewed files from a generated fleet service root, use
the existing no-overwrite generators explicitly.

```sh
uim generate entity Vehicle --project fleet --field id:long --field plate:string
uim generate metadata Vehicle --project fleet --field id:long --field plate:string
```

This implements the modeling use case of app-modeller in UIM Developer.
It provides no web editor or runtime route.
