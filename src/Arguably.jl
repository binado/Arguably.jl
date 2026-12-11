module Arguably

export @command, @subcommands
public CLIError, ColorTheme, HelpRequested, choices, help, main, parse, parse_value

include("schema.jl")
include("parser.jl")
include("launcher.jl")

end
