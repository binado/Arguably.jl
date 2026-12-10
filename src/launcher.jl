function _summary(T)
    owner = parentmodule(T)
    binding = Base.Docs.Binding(owner, nameof(T))
    metadata = get(Base.Docs.meta(owner), binding, nothing)
    isnothing(metadata) && return ""
    isempty(metadata.order) && return ""
    return strip(join(metadata.docs[first(metadata.order)].text))
end

"""
    cli_help(T; program=Chave._kebab_case(nameof(T)))

Return text suitable for --help for a `@command` or `@subcommands` type.
"""
function cli_help(::Type{T}; program = _kebab_case(nameof(T))) where {T}
    group = subcommands(T)
    isnothing(group) || return _group_help(T, group, program)
    return _command_help(T, program)
end

function _group_help(::Type{T}, group, program) where {T}
    io = IOBuffer()
    println(io, "Usage: ", program, " <command> [arguments]")
    summary = _summary(T)
    isempty(summary) || println(io, "\n", summary)
    println(io, "\nCommands:")
    for (name, command) in group
        cmd_summary = _summary(command)
        println(io, "  ", name, isempty(cmd_summary) ? "" : "  " * first(split(cmd_summary, '\n')))
    end
    println(io, "\nOptions:")
    println(io, "  -h, --help  Show this help.")
    return String(take!(io))
end

function _command_help(::Type{T}, program) where {T}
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

function _check_handler(handler, ::Type{T}) where {T}
    group = subcommands(T)
    if isnothing(group)
        command_spec(T)
        hasmethod(handler, Tuple{T}) ||
            throw(ArgumentError("handler $handler has no method matching $T"))
        return nothing
    end
    missing_types = DataType[]
    for (_, command) in group
        hasmethod(handler, Tuple{command}) || push!(missing_types, command)
    end
    if !isempty(missing_types)
        names = join(missing_types, ", ")
        throw(ArgumentError("handler $handler is missing methods for: $names"))
    end
    return nothing
end

"""
    cli_main(handler, command, argv=ARGS; program=Chave._kebab_case(nameof(command)), out=stdout, err=stderr)

Parse and run a `@command` type or a `@subcommands` group type.
Verify that `handler` covers every registered command type before parsing.
Return 0 on success/help and 2 for a parsing error. Handler errors propagate.
"""
function cli_main(handler, ::Type{T}, argv = ARGS; program = _kebab_case(nameof(T)), out = stdout, err = stderr) where {T}
    _check_handler(handler, T)
    parsed = try
        parse_cli(T, argv; program)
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
