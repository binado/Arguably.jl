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
    @option loud::Bool = false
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
status `2`. On `--help` it prints long usage and returns `0`. `-h` prints the
same sections with each description kept on one line.

```console
$ julia --project=. greet.jl --help
Greet someone by name.

Usage: greet [OPTIONS] <name>

Arguments:
  <name>
          Name of the person to greet.

Options:
  --times <Int64>
          Number of greetings.

  --loud / --no-loud
          Print the greeting in uppercase.

  -h, --help
          Print help (see a summary with '-h')
```

## Declare a command from a function

For a small CLI, replace the struct and handler above with a single function.
The same `@main` entry point works unchanged.

```julia
"Greet someone by name."
@command function greet(name::String; times::Int = 1, loud::Bool = false)
    message = "Hello, $name!"
    for _ in 1:times
        println(loud ? uppercase(message) : message)
    end
    return nothing
end
```

You can still call `greet("Ada"; loud = true)` directly. The macro also defines
the type `Greet` and a method `greet(cmd::Greet)` that forwards its fields to
the function. A name like `greet_user` generates `GreetUser`. Reserve that name
for the generated type.

Use a plain `function ... end` definition with named, explicitly typed
parameters. Positional parameters may have defaults or use `Union{Nothing, T}`,
and optional positionals must follow required ones. Keywords become options, and exact
`Bool` keywords become Boolean switches, matching `@option name::Bool`. CLI
defaults follow the struct rules, so a Boolean switch without a default is
`false`. Without an explicit default, vector options and a final vector
positional start empty, and a `Union{Nothing, T}` parameter defaults to
`nothing`. Other parameters without defaults are required. Defaults are evaluated
when parsing an omitted argument and must be independent of the other parameters.

Use the struct form when you want help text for individual arguments or
short aliases. The function form does not support varargs or `where` clauses.
