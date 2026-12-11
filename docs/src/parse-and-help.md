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

Parsing returns the command without printing or running it. It throws
[`Arguably.CLIError`](@ref) on invalid arguments and
[`Arguably.HelpRequested`](@ref) for `--help`. You can catch those exceptions
to choose how to report them. A help request carries the generated text in
`err.text`.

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

## Read environment and project defaults

Give options and flags an explicit environment name with `env="NAME"`. Pass
configuration values as `defaults` to `Arguably.parse` or `Arguably.main`.
The order is **command line → environment → configuration → struct default**.
An explicit negative flag such as `--no-verbose` still wins over any fallback.

```@example parse
@command struct Render
    @option threads::Int = 1 env="EXAMPLE_RENDER_THREADS"
    @flag verbose::Bool = false env="EXAMPLE_RENDER_VERBOSE"
end

# An application can load this dictionary from a TOML section.
defaults = Dict("threads" => 4, "verbose" => true)

withenv("EXAMPLE_RENDER_THREADS" => "8", "EXAMPLE_RENDER_VERBOSE" => nothing) do
    cmd = Arguably.parse(Render, ["--no-verbose"]; defaults)
    println((cmd.threads, cmd.verbose)) # (8, false)
end
```

Configuration keys use Julia field names (e.g. `output_file`), not flag spellings
(e.g. `--output-file`). Values can be already typed or strings that
`Arguably.parse_value` understands. An empty environment variable is an explicit
value: it works for a string field and can fail for other types. Positional
arguments must still come from the command line.

For subcommands, key the outer dictionary by command type so separate commands
can use the same field names without sharing defaults. This groups the two
commands defined above:

```@example parse
@subcommands ShapeTool Render Rectangle

group_defaults = Dict(Render => defaults, Rectangle => (height = 2,))
cmd = Arguably.parse(ShapeTool, ["rectangle", "3"]; defaults = group_defaults)
println("Area: ", cmd.width * cmd.height)
```

Arguably does not load configuration files. Pass the appropriate command
section after your application has loaded it.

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
