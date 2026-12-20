# Arguably.jl

Arguably derives Julia command-line parsers from typed structs. Declare the
arguments as fields and add descriptions to generate CLI help.

- [Run a command](getting-started.md) to build a script with `Arguably.main`.
- [Parse arguments and generate help](parse-and-help.md) to use the lower-level API, build programmatic schemas, parse partially, and compose reusable options with `@flatten`.
- [Group commands into subcommands](subcommands.md) to dispatch from one entry point.
- [API reference](api/reference.md) covers declaration macros, parsing, help, and dispatch.
