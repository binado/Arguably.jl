# Getting started

Arguably requires Julia 1.11 or later. From the root of a checkout, run the
bundled example:

```sh
julia --project=. examples/sync.jl --help
julia --project=. examples/sync.jl sync --help
julia --project=. examples/sync.jl sync . --retries=2 --push
```

To use Arguably in another Julia project, activate that project and run
`using Pkg; Pkg.develop(path="/path/to/Arguably.jl")`.

## Declare and parse a command

```@example sync
using Arguably

"Sync a local checkout."
@command struct Sync
    "Checkout directory."
    @positional path::String

    "Maximum number of retries."
    @option retries::Int = 3

    "Enable pushing."
    @flag push::Bool = false
end

command = Arguably.parse(Sync, [".", "--retries=2", "--push"])
(command.path, command.retries, command.push)
```

Required positionals follow field order. Options accept `--name value` and
`--name=value`, and an option without a default is required. Field underscores
become hyphens in option names. Use `--no-push` to disable the flag and
`--` to stop option recognition.

## Run it as a script

Add this entry point below the declaration in your script:

```julia
handle(cmd::Sync) = println("Syncing ", cmd.path)

function (@main)(args)
    return Arguably.main(handle, Sync, args)
end
```

Then run `julia --project=. sync.jl . --push` from the checkout. The launcher
prints help and returns status `0` for `--help`, or reports invalid arguments
and returns status `2`. To dispatch several command structs from one launcher,
declare a group with [`@subcommands`](@ref) and pass the group type to
[`Arguably.main`](@ref).
