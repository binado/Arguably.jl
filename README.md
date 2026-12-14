# Arguably.jl

[![CI](https://github.com/binado/Arguably.jl/actions/workflows/CI.yml/badge.svg)](https://github.com/binado/Arguably.jl/actions/workflows/CI.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![code style: runic](https://img.shields.io/badge/code_style-%E1%9A%B1%E1%9A%A2%E1%9A%BE%E1%9B%81%E1%9A%B2-black)](https://github.com/fredrikekre/Runic.jl)

A small, dependency-free prototype for deriving Julia command-line parsers
from typed structs and functions. Docstrings become help text without reading
the original file at runtime.

## Try it

Julia 1.11 or later:

```bash
julia --project=. examples/sync.jl --help
julia --project=. examples/sync.jl sync --help
julia --project=. examples/sync.jl sync . --retries=2 --push
```

From another local project, use Pkg.develop(path="/path/to/Arguably.jl").
The package is not registered.

## Usage

```julia
using Arguably

"Sync a local checkout with its remote."
@command struct Sync
    "Path to the local checkout."
    @positional path::String

    "Maximum number of retries."
    @option retries::Int = 3

    "Enable push mode."
    @option push::Bool = false
end

"Show the checkout path."
@command struct Status
    "Path to inspect."
    @positional path::String
end

"Manage local checkouts."
@subcommands Checkout Sync Status

cmd = Arguably.parse(Checkout, ["sync", ".", "--push"])
@assert cmd isa Sync && cmd.push

handle(cmd::Sync) = println("sync ", cmd.path)
handle(cmd::Status) = println("status ", cmd.path)

function (@main)(args)
    return Arguably.main(handle, Checkout, args)
end
```

The string above a `@command` struct or `@subcommands` group is its summary;
strings above marked fields are their descriptions. Ordinary comments are not
part of the API.

- Use `@positional` for positional arguments in declaration order. Positionals are
  required unless a default is given, the type is `Union{Nothing, T}` (defaults
  to `nothing`), or the type is `AbstractVector{T}` (defaults to empty; add
  bare `required` for one-or-more).
- Use `@option` for `--long-name value` or `--long-name=value`. An option with no
  default is required unless it is `Bool`, `Union{Nothing, T}`, or
  `AbstractVector{T}` (add `required` on vectors to require at least one value,
  and `delimiter=','` to split delimited values). Field underscores become hyphens.
- `@option name::Bool` (including `Bool` type aliases) defines a Boolean switch
  defaulting to `false` unless specified: pass `--name` to enable, `--no-name`
  to disable, or `--name=true`/`--name=false`/`--name=1`/`--name=0`. Space-separated
  Boolean values (such as `--name false`) are not accepted on switches; use
  `--name=false` or `--no-name`. `Union{Nothing, Bool}`, `Vector{Bool}`, and
  positional `Bool` arguments still take explicit values.
- Use `--` to stop option recognition. Add `short` or `short='x'` after `@option`
  for a one-letter alias (`-h` is reserved for help), `long="custom"` to override
  the canonical long spelling, and `aliases=("a", "b")` for extra long aliases.
- Customize fields with trailing `parser=f`, `validate=pred`, `value_name="NAME"`,
  `hint=:file` / `:directory` / `:none`, and `hidden` (on `@option`).
- Use `@subcommands Group Cmd1 Cmd2 ...` to group independent `@command` structs
  behind one nominal type in help order. Subcommand names default to kebab-case
  from each type name; pass `"alias" => Cmd` to override one. The group only
  identifies the set: commands do not subtype it, and parsing returns the command
  itself. Nested subcommand groups are unsupported.
- Use `Arguably.parse(Type, argv)` and `Arguably.help(Type)` for fine-grained control
  over either a single `@command` or a `@subcommands` group. Parsing itself
  never prints, exits, or runs handlers; it throws `Arguably.CLIError` or
  `Arguably.HelpRequested`.
- Use `Arguably.main(handle, Type, args)` (or `Arguably.main(Type, args) do cmd ... end`)
  inside `function (@main)(args)` for script entry points (Julia 1.11+) or
  `julia -m PackageName` (Julia 1.12+). `Arguably.main` checks with `hasmethod` that `handle`
  covers every registered command before parsing. It returns `0` for help and `2`
  for parse errors, naming the command that failed. An integer returned by
  `handle` becomes the exit status; other values, including `Bool`, give `0`. End
  with `return nothing` after calls such as `write` that yield a count. Avoid naming your handler `run` to keep
  `Base.run` unshadowed.
- Extend `Arguably.parse_value` for domain-specific types. The default
  conversion uses `Base.parse` plus specializations for `String` and `Symbol`.

### Function commands

You can also put `@command` on a typed function. Its docstring supplies the
help summary. Positional parameters are required unless they have a default,
are nullable, or are a final vector. Keywords become options, and `Bool`
keywords become Boolean switches.

```julia
using Arguably

"Greet someone by name."
@command function greet(name::String; loud::Bool = false)
    println(loud ? uppercase(name) : name)
end

Arguably.main(greet, Greet, ["Ada", "--loud"])
```

The macro generates the command type `Greet` and keeps `greet("Ada")` callable.
See the [getting started guide](docs/src/getting-started.md#declare-a-command-from-a-function)
for defaults and supported signatures.

### Migration guide

When upgrading from Arguably `0.3.0`:

1. **Replace `@flag` with `@option ...::Bool`:**

   ```julia
   # Before
   @flag verbose::Bool

   # After
   @option verbose::Bool
   ```

2. **Pass explicit switch values with `=` or `--no-...`:**

   ```sh
   # Before, with a value-taking @option verbose::Bool
   my-cli --verbose false

   # After
   my-cli --verbose=false
   my-cli --no-verbose
   ```

   With the new switch syntax, `--verbose false` enables verbose mode. If a
   positional argument is available, it can silently receive the word `false`.

3. **Nullable `Union{Nothing, T}` fields default to `nothing`:**

   ```julia
   # Before: required an argument unless `= nothing` was written
   # After: optional by default, defaulting to `nothing`
   @positional destination::Union{Nothing, String}
   ```

   If a required positional follows a nullable one, the declaration now
   fails. Use `T` to keep the first argument required, or move the nullable
   argument after the required ones.

4. **Add `required` to one-or-more positional vectors:**

   ```julia
   # Before
   @positional sources::Vector{String}

   # After (zero-or-more is now the default)
   @positional sources::Vector{String} required
   ```

## Development

The workflow follows GravitationalWaves.jl: Pkg.test(), a justfile, Runic,
and separate test/format jobs. This standalone package does not need the
monorepo's change-detection machinery.

```bash
just test
julia --project=@runic -e 'using Pkg; Pkg.add("Runic")'
just fmt
just check-format
```

Without just: `julia --project=. -e 'using Pkg; Pkg.test()'`.

## Documentation

Build the documentation from the repository root with Julia 1.11 or later:

```sh
julia --project=docs -e 'using Pkg; Pkg.instantiate()'
julia --project=docs docs/make.jl
```

Serve `docs/build/1` with a local static web server to browse the generated pages.

The Documentation workflow builds the site on pull requests. Publishing runs
on pushes to `main` and `v*` version tags, and can be started manually on
`main`. DocumenterVitepress updates the versioned `gh-pages` tree with the
built-in `GITHUB_TOKEN`. GitHub Pages then publishes that complete tree from
the same workflow run.

Set **Settings → Pages → Build and deployment → Source** to **GitHub Actions**.
If the `github-pages` environment restricts deployments, allow `main` and
the release tag pattern `v*` under its deployment branch and tag rules.
The site retains `/dev/`, `/stable/`, and DocumenterVitepress's version aliases
under `https://binado.github.io/Arguably.jl/`.

## License

MIT. See [LICENSE](LICENSE).
