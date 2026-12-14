# Run from the repository root with BenchmarkTools on LOAD_PATH:
# julia --project=. benchmark/option_lookup.jl
using Arguably
using Arguably: PositionalSpec, OptionSpec, FlagSpec
using BenchmarkTools
using Random

@command struct Sync
    @positional path::String
    @option retries::Int = 3 short = 'r'
    @option push::Bool = false short = 'p'
end

@command struct RemoteSync
    @positional path::String
    @option retries::Int = 3 short = 'r'
    @option push::Bool = false short = 'p'
    @option remote::String = "origin"
    @option branch::String = "main" short = 'b'
    @option timeout::Int = 30 short = 't'
    @option jobs::Int = 4 short = 'j'
    @option depth::Int = 1
    @option log_file::String = ""
    @option verbose::Bool = false short = 'v'
    @option force::Bool = false short = 'f'
    @option dry_run::Bool = false short = 'n'
    @option prune::Bool = false
    @option tags::Bool = true
    @option submodules::Bool = false
end

# Mirror the setup in _parse_schema(::CommandSchema, ...) so the experiment
# needs no changes to the runtime. Keep this in sync with src/parser.jl.
function build_indices(specs)
    positional = findall(spec -> spec isa PositionalSpec, specs)
    options = Dict{String, Tuple{Int, Bool}}()
    shorts = Dict('h' => ("--help", false))
    for (idx, spec) in pairs(specs)
        spec isa PositionalSpec && continue
        options[spec.long] = (idx, true)
        isnothing(spec.short) || (shorts[spec.short] = (spec.long, spec isa OptionSpec))
        spec isa FlagSpec && (options[spec.negated] = (idx, false))
    end
    return (; positional, options, shorts)
end

# Resolve the same arguments for both schemas. Only time the table accesses.
function lookup(indices, short, flag)
    name, takes_value = indices.shorts[short]
    return (indices.positional[1], takes_value, indices.options[name], indices.options[flag])
end

function benchmark_lookups()
    rng = Xoshiro(37)
    argv = [".", "-r", string(rand(rng, 1:10)), "--no-push"]
    short = last(argv[2])
    flag = argv[4]
    results = []
    for command in (Sync, RemoteSync)
        specs = Arguably.command_spec(command)
        indices = build_indices(specs)
        @assert lookup(indices, short, flag) == (1, true, (2, true), (3, false))
        @assert Arguably.parse(command, argv).retries == parse(Int, argv[3])

        println(command, " build and query")
        rebuild = @benchmark lookup(build_indices($specs), $short, $flag) evals = 10
        println(command, " query existing indices")
        reuse = @benchmark lookup($indices, $short, $flag) evals = 100
        println(command, " current parse (reference)")
        reference = @benchmark Arguably.parse($command, $argv)
        push!(results, (length(specs), "build + query", rebuild))
        push!(results, (length(specs), "reuse", reuse))
        push!(results, (length(specs), "current parse", reference))
    end
    return results
end

if abspath(PROGRAM_FILE) == @__FILE__
    for (fields, method, trial) in benchmark_lookups()
        println(fields, " fields, ", method)
        display(trial)
    end
end
