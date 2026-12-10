# StructCLI.jl

A small, dependency-free prototype for deriving Julia command-line parsers
from typed structs. Field descriptions become help text without reading the
original file at runtime.

## Try it

Julia 1.10 or later:

    julia --project=. examples/sync.jl --help
    julia --project=. examples/sync.jl sync --help
    julia --project=. examples/sync.jl sync . --retries=2 --push

From another local project, use Pkg.develop(path="/path/to/StructCLI.jl").
The package is not registered.

## Usage

    using StructCLI

    "Sync a local checkout with its remote."
    @command struct Sync
        "Path to the local checkout."
        @positional path::String

        "Maximum number of retries."
        @option retries::Int = 3

        "Enable push mode."
        @flag push::Bool = false
    end

    cmd = parse_cli(Sync, [".", "--push"])
    @assert cmd isa Sync && cmd.push

The string above the struct is the command summary; strings above marked fields
are their descriptions. Ordinary comments are not part of the API.

- Use @positional for required positional arguments in declaration order.
- Use @option for --long-name value or --long-name=value. An option with no
  default is required. Field underscores become hyphens.
- Use @flag for Boolean switches; --no-name explicitly disables one.
- Use -- to stop option recognition. Short aliases other than -h are out of scope.
- Use cli_help(Type; program="tool") to render help, or cli_main(handler, Type;
  program="tool") for a standalone entry point. Pass a named tuple of command
  types instead of a single type for one level of subcommands. The executable
  can call exit on the returned status; parsing itself never exits.
- Extend StructCLI.parse_value for domain-specific types. The default
  conversion uses Base.parse plus specializations for String and Symbol.

The macro, parser and launcher are separate so a function/docstring frontend
can reuse the same parser. That frontend, nested commands, custom short
aliases, repeatable arguments, and completions are not implemented yet.

## Development

The workflow follows GravitationalWaves.jl: Pkg.test(), a justfile, Runic,
and separate test/format jobs. This standalone package does not need the
monorepo's change-detection machinery.

    just test
    julia --project=@runic -e 'using Pkg; Pkg.add("Runic")'
    just fmt
    just check-format

Without just: julia --project=. -e 'using Pkg; Pkg.test()'.
