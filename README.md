# Arguably.jl

[![CI](https://github.com/binado/Arguably.jl/actions/workflows/CI.yml/badge.svg)](https://github.com/binado/Arguably.jl/actions/workflows/CI.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![code style: runic](https://img.shields.io/badge/code_style-%E1%9A%B1%E1%9A%A2%E1%9A%BE%E1%9B%81%E1%9A%B2-black)](https://github.com/fredrikekre/Runic.jl)

A small, dependency-free package for deriving Julia command-line parsers
from typed structs and functions, inspired by Rust's `clap`.

## Usage

Define your command and its arguments using `@command`, `@positional`, and `@option` macros.
Docstrings become help text.
Use `Arguably.main(fn, Cmd, args)` to parse and run your command:

```julia
using Arguably

"Run the simulation and write it to an output file"
@command struct Cli
    "Path to the input files"
    @positional input_files::Vector{String}
    "Path to the output file"
    @option output_file::String short='o'
    "Number of cores to use"
    @option num_cores::Int = 1 short='n'
    "Whether to print verbose output"
    @option verbose::Bool = false short='v'
end

function simulate(cmd::Cli)
    println("Simulating...")
    if cmd.verbose
        println("Input files: $(cmd.input_files)")
        println("Output file: $(cmd.output_file)")
        println("Number of cores: $(cmd.num_cores)")
    end
    println("Done.")
end

function (@main)(args)
    Arguably.main(simulate, Cli, args)
end
```

See more examples in the [`examples/`](examples/) directory.
For more in-depth tutorials, check out the [docs.](https://binado.github.io/Arguably.jl)

## Features

- `-h/--help` flag for automatic help text generation
- Shell completion
- Registering subcommands with the `@subcommands` macro
- Reusable option groups with `@flatten`
- Programmatic schemas built from `CommandSchema` and option specs
- Partial parsing for layering command-line values over other configuration

## License

MIT. See [LICENSE](LICENSE).
