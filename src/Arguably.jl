module Arguably

export @command, @subcommands
public CLIError, ColorTheme, HelpRequested, choices, completion, completion_hint, help, main, parse, parse_value

include("schema.jl")
include("parser.jl")
include("launcher.jl")
include("completion.jl")

end
