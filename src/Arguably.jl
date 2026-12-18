module Arguably

export @command, @subcommands, @positional, @option
public CLIError, ColorTheme, CommandSchema, HelpRequested, OptionSpec, Partial, PositionalSpec, Unset, choices, completion, completion_hint, help, main, parse, parse_value, schema, unset

include("schema.jl")
include("macros.jl")
include("help.jl")
include("parser.jl")
include("launcher.jl")
include("completion.jl")

end
