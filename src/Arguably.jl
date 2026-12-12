module Arguably

export @command, @subcommands, @positional, @option, @flag
public CLIError, ColorTheme, HelpRequested, choices, completion, completion_hint, help, main, parse, parse_value

include("schema.jl")
include("macros.jl")
include("help.jl")
include("parser.jl")
include("launcher.jl")
include("completion.jl")

end
