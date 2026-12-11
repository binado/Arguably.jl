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
