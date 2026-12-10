module StructCLI

export @command, cli_help, cli_main, parse_cli, parse_value

include("schema.jl")
include("parser.jl")
include("launcher.jl")

end
