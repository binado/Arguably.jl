function _summary(T)
    doc = Base.Docs.doc(T)
    doc === nothing && return ""
    # Julia supplies a generic fallback for an undocumented type.
    isempty(Base.Docs.meta(parentmodule(T))) && return ""
    binding = Base.Docs.Binding(parentmodule(T), nameof(T))
    haskey(Base.Docs.meta(parentmodule(T)), binding) || return ""
    return strip(sprint(show, MIME"text/plain"(), doc))
end

"""
    cli_help(T; program=lowercase(string(nameof(T))))

Return text suitable for --help.
"""
function cli_help(::Type{T}; program = lowercase(string(nameof(T)))) where {T}
    io = IOBuffer()
    specs = command_spec(T)
    positionals = [spec for spec in specs if spec.kind === :positional]
    options = [spec for spec in specs if spec.kind !== :positional]
    print(io, "Usage: ", program)
    isempty(options) || print(io, " [options]")
    for spec in positionals
        print(io, " <", spec.field, ">")
    end
    println(io)
    summary = _summary(T)
    isempty(summary) || println(io, "\n", summary)
    if !isempty(positionals)
        println(io, "\nArguments:")
        for spec in positionals
            println(io, "  ", spec.field, "  ", spec.description)
        end
    end
    println(io, "\nOptions:")
    for spec in options
        spelling = _option_name(spec.field)
        print(io, "  ", spelling)
        spec.kind === :flag && print(io, " / --no-", spelling[3:end])
        spec.kind === :option && print(io, " <", fieldtype(T, spec.field), ">")
        print(io, "  ", spec.description)
        isnothing(spec.default) && print(io, " (required)")
        println(io)
    end
    println(io, "  -h, --help  Show this help.")
    return String(take!(io))
end

"""
    cli_main(handler, command_or_commands, argv=ARGS; program, out=stdout, err=stderr)

Parse and run a single command type or a named tuple of subcommand types.
Return 0 on success/help and 2 for a parsing error. Handler errors propagate.
"""
function cli_main(handler, command, argv = ARGS; program, out = stdout, err = stderr)
    parsed = try
        _parse_entry(command, argv, program)
    catch exc
        if exc isa HelpRequested
            print(out, exc.text)
            return 0
        elseif exc isa CLIError
            println(err, program, ": ", exc.message)
            return 2
        end
        rethrow()
    end
    handler(parsed)
    return 0
end

_parse_entry(command::Type, argv, program) = parse_cli(command, argv; program)

function _parse_entry(commands::NamedTuple, argv, program)
    if isempty(argv) || first(argv) in ("-h", "--help")
        io = IOBuffer()
        println(io, "Usage: ", program, " <command> [arguments]\n\nCommands:")
        for (name, command) in pairs(commands)
            summary = _summary(command)
            println(io, "  ", name, isempty(summary) ? "" : "  " * first(split(summary, '\n')))
        end
        throw(HelpRequested(String(take!(io))))
    end
    name = Symbol(first(argv))
    haskey(commands, name) || throw(CLIError("unknown command $(repr(first(argv)))"))
    return parse_cli(commands[name], Iterators.drop(argv, 1); program = "$program $name")
end
