# Run a command with Arguably.main

This example turns a typed Julia struct into a command-line program. Save the
following as `greet.jl`. Run it with Julia 1.11 or later from the Arguably
checkout, or from a project that has Arguably installed.

```julia
using Arguably

"Greet someone by name."
@command struct Greet
    "Name of the person to greet."
    @positional name::String

    "Number of greetings."
    @option times::Int = 1

    "Print the greeting in uppercase."
    @flag loud::Bool = false
end

function greet(cmd::Greet)
    message = "Hello, $(cmd.name)!"
    for _ in 1:cmd.times
        println(cmd.loud ? uppercase(message) : message)
    end
    return nothing
end

function (@main)(args)
    return Arguably.main(greet, Greet, args)
end
```

[`@command`](@ref) uses the fields to define the arguments. Here `name` is
required, `--times` accepts an integer and defaults to `1`, and `--loud`
enables uppercase output. The strings above the struct and fields become help
text.

```console
$ julia --project=. greet.jl Ada --times=2 --loud
HELLO, ADA!
HELLO, ADA!
```

Julia's `@main` passes the command-line arguments to the entry point.
[`Arguably.main`](@ref) parses them into a `Greet` and calls `greet` with it.
On invalid arguments it writes an error to standard error and returns exit
status `2`. On `--help` it prints usage and returns `0`.

```console
$ julia --project=. greet.jl --help
Usage: greet [options] <name>

Greet someone by name.

Arguments:
  name  Name of the person to greet.

Options:
  --times <Int64>  Number of greetings.
  --loud / --no-loud  Print the greeting in uppercase.
  -h, --help  Show this help.
```
