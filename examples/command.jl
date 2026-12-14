using Arguably

"Run the simulation and write it to an output file"
@command struct Cli
    "Path to the input files"
    @positional input_files::Vector{String}
    "Path to the output file"
    @option output_file::String short = 'o'
    "Number of cores to use"
    @option num_cores::Int = 1 short = 'n'
    "Whether to print verbose output"
    @option verbose::Bool = false short = 'v'
end

function simulate(cmd::Cli)
    println("Simulating...")
    if cmd.verbose
        println("Input files: $(cmd.input_files)")
        println("Output file: $(cmd.output_file)")
        println("Number of cores: $(cmd.num_cores)")
    end
    return println("Done.")
end

function (@main)(args)
    return Arguably.main(simulate, Cli, args)
end
