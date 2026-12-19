# Parse arguments and generate help

Use [`Arguably.parse`](@ref) when you want to decide what happens after parsing,
and [`Arguably.help`](@ref) when you want the help text as a string. Paste this
example into a Julia 1.11 or later REPL started with `julia --project=.` from the
Arguably checkout, or from a project that has Arguably installed.

```@example parse
using Arguably

"Describe a rectangle."
@command struct Rectangle
    "Width of the rectangle."
    @positional width::Int

    "Height of the rectangle."
    @option height::Int = 1
end

cmd = Arguably.parse(Rectangle, ["3", "--height", "4"])
println("Area: ", cmd.width * cmd.height)
```

The values in `cmd` are already integers. Omit `--height` to use its default,
or pass `--height=4` as a single token. In a script, pass `ARGS` in place of the
explicit vector to read the real command line.

```@example parse
print(Arguably.help(Rectangle))
```

The usage line lists each required option by its long name and value type.
For example, removing the default from `height` changes the usage line to
`Usage: rectangle --height <Int64> <width>` on a 64-bit system. The
`[OPTIONS]` placeholder covers flags and options with defaults. It disappears
when the command has neither. `--help` prints the long layout, with each
argument and option described on the following line. `-h` keeps the
description on the same line.

Parsing returns the command without printing or running it. It throws
[`Arguably.CLIError`](@ref) on invalid arguments and
[`Arguably.HelpRequested`](@ref) for `--help`. You can catch those exceptions
to choose how to report them. A help request carries the generated text in
`err.text`.

## Collect zero or more positional values

Use a vector for the last positional argument. Each value is converted with
`Arguably.parse_value` for the element type. Without an explicit default, a
vector positional defaults to an empty vector (`eltype(V)[]`), and help shows
`<destination> [sources]...` in the usage line and `[sources]...` under
`Arguments:`. Options and
flags can appear between values. After `--`, every remaining token is a
positional value.

Add `required` after the field declaration to require at least one value:

```@example parse
@command struct CopyFiles
    @positional destination::String
    @positional sources::Vector{String} required
    @option verbose::Bool
end

cmd = Arguably.parse(CopyFiles, ["out", "a", "--verbose", "b", "--", "-c"])
cmd.sources
```

With `required`, help shows `<destination> <sources>...` and omitting all
sources raises `Arguably.CLIError`. (If upgrading from earlier versions where
vector positionals were required by default, add `required` to keep one-or-more
semantics.) Shell completions offer the same choices or path hints for each
source.

## Give each option once

Arguably rejects an option or flag given more than once instead of letting the
last occurrence win, so a command line cannot silently override itself. A
repeated option such as `--height 2 --height 3` fails with
`option --height was given twice`. For a Boolean switch declared as
`@option push::Bool` (including `Bool` type aliases), it defaults to `false`
unless specified, `--push` never consumes the next argument, and a switch never
takes a value: `--push=true`, `--push=0` and `-p=1` fail with
`flag --push does not take a value`. Space-separated Boolean values such as
`--push false` are not accepted either; use `--push` or `--no-push`.
`--push --no-push` and `--no-push --push` fail with
`option --push and --no-push conflict`, and repeating a spelling (such as
`--push --push`) reports `was given twice`. `--height=2` counts the
same as `--height 2`. A wrapper script that sets a default for a flag therefore
cannot be overridden by passing the opposite spelling.

The exception is an option declared as a `Vector`, which collects every
occurrence; see [Repeat an option](@ref).

## Add short aliases, custom long names, and long aliases

Add `short` or `short='x'` after an option or flag declaration to accept a
one-letter alias. Bare `short` uses the first letter of the Julia field name,
while `short='x'` chooses a specific letter. Add `long="name"` to override the
default kebab-case `--field-name` spelling (and `--no-name` for flags) while
keeping the Julia field name unchanged. Add `aliases=("alias",)` or
`aliases=("a", "b")` to accept additional long `--alias` spellings without
changing the Julia field name or help output. Continue in the same REPL:

```@example parse
"Fetch a resource."
@command struct Fetch
    "Resource to fetch."
    @positional source::String

    "Write output to a file."
    @option output::String = "-" short

    "Print progress."
    @option verbose::Bool short = 'v'

    "Suppress warnings."
    @option quiet::Bool short = 'q'
end

cmd = Arguably.parse(Fetch, ["-vqo", "out.txt", "data.csv"])
println((cmd.output, cmd.verbose, cmd.quiet))
print(Arguably.help(Fetch))
```

An option accepts its value as the next argument, `-o out.txt`, or attached,
`-oout.txt`. One `=` right after the letter is dropped, so `-o=out.txt` gives
`out.txt`, while `-o==x` gives `=x` and `-o=` gives an empty value. Short flags can be bundled, so `-vq` means `-v -q`, and the last
letter of a bundle may take a value, as in `-vo out.txt` or `-voout.txt`. A flag
has no short form that clears it; use `--no-verbose` for that.

An alias must be an ASCII letter other than `h`, which is reserved for help, and
unique within its command. Digits are not allowed, so a short alias never
collides with a negative number. Each subcommand has its own aliases. The
rules in [Give each option once](@ref) apply whichever spelling is used, so
`-v --no-verbose` is a conflict and diagnostics name the long spelling. A
`Vector` option with an alias collects `-t a -t b` and `-ta -tb` alike.

Long aliases declared with `aliases=("...",)` follow the same naming rules and
uniqueness checks as `long="name"`, including collisions with `--help` and
generated `--no-...` flags. For Boolean switches, a long alias accepts `--alias`
without generating `--no-alias`. Help output continues to
show only the canonical spelling, while shell completion recognizes long aliases
when completing option values.

## Values that start with `-`

An argument that starts with `-` is read as an option, as in clap. After a
value-taking option:

| Next argument | Result |
|:--|:--|
| a plain value, or `-` | the value |
| a declared option, `-h`, `--help`, `--` or the end of the arguments | `missing value for --output` |
| an undeclared option such as `-x` | `unknown option -x; use --output=-x to pass it as a value` |
| a negative number such as `-5` | the value if the field has `allow_negative`, else `unexpected argument -5 for --output; use --output=-5` |

Attached forms take their text verbatim, so `--output=-x`, `-o-x` and `-o-5`
always work. A negative number is `-` followed by digits with an optional
fraction and exponent (`-3`, `-.5`, `-1e-3`); a token such as `-1abc` is an
unknown option. Add bare `allow_negative` to an option or positional to accept
negative numbers there, as in `@option offset::Int = 0 allow_negative` or
`@positional delta::Float64 allow_negative`. It cannot be used on Boolean
switches. For any other dash-led positional, put `--` first: everything after
`--` is a value.

## Limit an argument to named choices

Use a Julia enum for a finite list of accepted values. Member names are matched
exactly and appear in help and invalid-value diagnostics. Write defaults as
enum members, not strings. For example, continue in the same REPL:

```@example parse
@enum OutputFormat json csv

"Export a catalog."
@command struct ExportData
    "Output encoding."
    @option format::OutputFormat = json
end

cmd = Arguably.parse(ExportData, ["--format=csv"])
println(cmd.format === csv)
print(Arguably.help(ExportData))
```

This also works for positionals. For programmatic access to the names, use
[`Arguably.choices`](@ref). For a standalone CLI, see
[`examples/export-catalog.jl`](https://github.com/binado/Arguably.jl/blob/main/examples/export-catalog.jl).

## Make an argument optional

Declare an option or positional as `Union{Nothing, T}` when the command must
tell an absent argument apart from any value. Without an explicit default, a
`Union{Nothing, T}` field defaults to `nothing`. The value is parsed as `T`, and
help shows `T` as the placeholder for options. Positional arguments can also take
an explicit `= default`, and optional positionals must follow all required
positionals (rendered as `[name]` in the usage line and under `Arguments:`).
Continue in
the same REPL:

```@example parse
@command struct Head
    "Maximum number of lines."
    @option lines::Union{Nothing, Int}
end

println(Arguably.parse(Head, String[]).lines)
println(Arguably.parse(Head, ["--lines", "5"]).lines)
```

## Repeat an option

Declare an option as `Vector{T}` to accept it more than once. Each occurrence
parses one value as `T` and appends it. Without an explicit default, the option
defaults to an empty vector; values given on the command line replace the
default. Add `required` (`@option labels::Vector{String} required`) to require at
least one occurrence, which lists `--labels <String>...` in the usage line.
Help marks the option with `...`, and an enum element type lists its choices
as `[possible values: ...]`. `--help` places that list on the line after the
description. `-h` appends it to the description. Continue in the same REPL:

```@example parse
@command struct Tag
    "Label to attach; repeat to add more."
    @option labels::Vector{String}
end

println(Arguably.parse(Tag, ["--labels", "draft", "--labels=urgent"]).labels)
print(Arguably.help(Tag))
```

Each occurrence takes a single value, so pass `--labels a --labels b` rather
than `--labels a b`.

To also accept delimited values in a single token, add `delimiter=','` (any
`Char`) on an `AbstractVector{T}` option:

```@example parse
@command struct DelimitedTags
    "Comma-separated labels."
    @option tags::Vector{String} delimiter = ','
end

println(Arguably.parse(DelimitedTags, ["--tags=a,b", "--tags", "c"]).tags)
```

Each supplied occurrence is split on that single character with no quoting or
escape syntax, preserving order and empty pieces (`--tags=a,,b` produces
`["a", "", "b"]`, and `--tags=` produces `[""]`). Each piece is converted and
validated individually, so `parser` and `validate` run per element. Repeating
the option still appends. Without `delimiter`, values are not split
(`--labels=a,b` produces `["a,b"]`).

If a value contains spaces or shell metacharacters, quote the token in your
shell (such as `--tags="a, b"`) so the shell passes it as one argument for
Arguably to split; Arguably itself does not interpret quotes or escapes inside
the value. Shell completion of partial delimited segments (such as completing
after a comma in `--tags=a,`) is deferred.

## Accept a custom argument type

Extend [`Arguably.parse_value`](@ref) for a type you own when it needs a custom
conversion. Here a `Percentage` accepts values like `25%` and stores their
fractional value. Continue in the same REPL:

```@example parse
struct Percentage
    fraction::Float64
end

function Arguably.parse_value(::Type{Percentage}, text::AbstractString)
    endswith(text, "%") || throw(Arguably.CLIError("expected a percentage such as 25%"))
    return Percentage(Base.parse(Float64, chop(text; tail = 1)) / 100)
end

@command struct Discount
    "Discount as a percentage."
    @positional amount::Percentage
end

discount = Arguably.parse(Discount, ["25%"])
println("Discount fraction: ", discount.amount.fraction)
```

An `ArgumentError` or `CLIError` thrown by `parse_value` is reported as an
invalid value. A field type with neither a `parse_value` nor a `Base.parse`
method raises a `MethodError` instead, as does a `MethodError` inside your
converter, because both are mistakes in the program rather than in its input.

## Customize parsing and validation per field

Add `parser=f` or `validate=pred` after a `@positional` or `@option` field
declaration when a single field needs its own conversion or range check without
defining a new type. Neither attribute is accepted on `Bool` switches.

```@example parse
@command struct ServerConfig
    "Port to listen on."
    @option port::Int = 8080 short = 'p' validate = in(1:65535)

    "Timeout in milliseconds."
    @option timeout_ms::Int = 1000 parser = s -> parse(Int, chopsuffix(s, "ms")) validate = >(0)
end

cfg = Arguably.parse(ServerConfig, ["--port", "9000", "--timeout-ms=250ms"])
println((cfg.port, cfg.timeout_ms))
```

`parser` replaces [`Arguably.parse_value`](@ref) for that field (or for each
element of a `Vector` field) and follows the same error boundary: `ArgumentError`,
`DomainError`, `InexactError`, `OverflowError`, and `Arguably.CLIError` are
reported as invalid input, while a `MethodError` surfaces as a programming error.
`validate` receives the converted value, must return a `Bool`, and throws a
field-specific `Arguably.CLIError` when it returns `false`. Both hooks run only
when an argument is supplied; defaults, omitted `Union{Nothing, T}` fields,
`Arguably.help`, and `Arguably.completion` never call them.

A custom parser can accept different spellings from the type's converter.
For that field, help, shell completion, and diagnostics omit type-level
choices. A field with only `validate` keeps its type's choices.

## Customize help placeholders and hide options

Add `value_name="NAME"` after a `@positional` or `@option` declaration to
customize the placeholder shown in usage and help text without changing parsing,
error messages, or the struct field name.

Add bare `hidden` after an `@option` declaration to omit it from
usage, help output, and shell completion suggestions. Hidden options and switches
still parse normally when typed explicitly. Hiding a required option does not
make it optional; omitting it still fails with `Arguably.CLIError`.

```@example parse
@command struct Upload
    "File to upload."
    @positional file::String value_name="FILE"

    "Target endpoint."
    @option endpoint::String = "https://example.com" value_name="URL"

    "Internal debug flag."
    @option debug::Bool hidden
end

print(Arguably.help(Upload))
```

## Programmatic schemas

When a package builds CLI definitions from metadata rather than `@command`
syntax, construct [`Arguably.CommandSchema`](@ref) directly from
[`Arguably.PositionalSpec`](@ref), [`Arguably.OptionSpec`](@ref), and
[`Arguably.FlattenSpec`](@ref). Bind the schema in a `const` and extend
[`Arguably.schema`](@ref) when associating it with a type you own, or pass the
`CommandSchema` directly to `parse`, `help`, and `completion`:

```@example schemas
using Arguably

struct LoggingConfig
    level::String
    verbose::Bool
end

const LOGGING_SCHEMA = Arguably.CommandSchema(
    LoggingConfig,
    (
        Arguably.OptionSpec(:level, String; default = () -> "info"),
        Arguably.OptionSpec(:verbose, Bool; short = 'v'),
    );
    description = "Configure logging.",
)

Arguably.schema(::Type{LoggingConfig}) = LOGGING_SCHEMA

Arguably.parse(LoggingConfig, ["-v"])
```

A full parse builds the type in one of two ways. When the specs name exactly the
struct's fields, in any order, values are matched to fields by name. Otherwise
the values are passed to the type's constructor positionally, in spec order. A
view with no matching constructor throws an `ArgumentError`; parse it with
`partial = true` instead. Spec order controls the order of help output.

Vector defaults given as plain values are copied on each parse. Other mutable
defaults need a zero-argument factory such as `() -> Dict()`. Missing required
arguments are reported before any default, child constructor, or `build` runs.

A schema without a type can only be parsed with `partial = true` or embedded
with a partial `@flatten`.

## Partial parsing

Pass `partial = true` to [`Arguably.parse`](@ref) to return a
[`Arguably.Partial`](@ref) without evaluating defaults, checking omitted
required fields, or constructing the target type. Omitted fields hold
[`Arguably.unset`](@ref). Supplied arguments, including `--no-...` flags, hold
their converted values. Values are still converted and validated, so an invalid
value is an error even in a partial parse. An explicit `nothing` can only come
from a custom `parser`; the text `nothing` on the command line is just a string.

```@example schemas
p = Arguably.parse(LoggingConfig, ["--no-verbose"]; partial = true)
println((p.level === Arguably.unset, p.verbose))
println(collect(pairs(p)))
```

`propertynames(p)` lists all declared fields, whereas `pairs(p)` yields only the
fields supplied on this command line. That lets a caller overlay them onto
lower-priority configuration values:

```@example schemas
merge((level = "warn", verbose = true), pairs(p))
```

A flattened field is always a nested `Partial`, never `unset`. `pairs` omits
empty nested partials and yields non-empty ones whole, so a merge must recurse
into them.

`--help` during a partial parse already renders the partial form, with options
that have no default folded into `[OPTIONS]`. Pass `partial = true` to
[`Arguably.help`](@ref) to get the same text directly. Required positionals stay
`<name>`. `partial = true` is not supported for `@subcommands` groups.

## Compose reusable options

Use [`@flatten`](@ref) (or [`Arguably.FlattenSpec`](@ref) programmatically) to
expose a child option schema at the same CLI level as a parent command. The
child's options carry their own descriptions, so a description string above an
`@flatten` field is an error. Add `schema = expr` to take the child schema from
an expression, `partial` to keep the child as an [`Arguably.Partial`](@ref) in a
full parse of the parent, and `build = fn` to transform the parsed child value.

`@flatten field::Type partial` without `build` is rejected at declaration unless
the field type can hold a `Partial`, as `Arguably.Partial` itself can. With
`partial = true` on the parent, every child is a `Partial` and `build` is not
called. Conversely, `partial` without `build` needs a field typed
`Arguably.Partial`.

```@example schemas
const NET_VIEW = Arguably.CommandSchema(
    (
        Arguably.OptionSpec(:port, Int),
        Arguably.OptionSpec(:tls, Bool),
    );
    description = "Network overrides.",
)

@command struct Serve
    @positional input::String
    @flatten logging::LoggingConfig
    @flatten net::Arguably.Partial schema = NET_VIEW partial
end

cmd = Arguably.parse(Serve, ["config.toml", "-v", "--port", "9000"])
println((cmd.input, cmd.logging, cmd.net.port, cmd.net.tls === Arguably.unset))
```

## Terminal styling

Use `Arguably.main(run, Sync; color=:auto)` to style help on stdout and usage
errors on stderr according to each stream. Use `:always` to force styling,
including in a pipe, or `:never` to disable it.

In auto mode, a nonempty `NO_COLOR` disables styling. Otherwise, a nonempty
`FORCE_COLOR` enables it. Next, Arguably honors the destination's `:color`
property, such as an explicit `IOContext` setting. Without that property,
Arguably styles terminal output unless `TERM=dumb`. Pipes and files receive
plain output by default.

For direct writes, use `Arguably.help(io, Sync; color=:auto)`.
`Arguably.help(Sync)` always returns a plain string. Your handler controls its
own output, and your command can define its own `--color` option.

Pass an [`Arguably.ColorTheme`](@ref) to customize placeholders and usage
diagnostic prefixes while keeping the same `color` policy.

```julia
theme = Arguably.ColorTheme(highlight = :magenta, error = :yellow)
Arguably.main(run, Sync; theme)
Arguably.help(stdout, Sync; theme)
```

## Migration guide

When upgrading from Arguably `0.3.0`:

1. **Replace `@flag` with `@option ...::Bool`:**

   ```julia
   # Before
   @flag verbose::Bool

   # After
   @option verbose::Bool
   ```

2. **Turn a switch off with `--no-...`:**

   ```sh
   # Before, with a value-taking @option verbose::Bool
   my-cli --verbose false

   # After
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
