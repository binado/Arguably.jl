function _summary(T)
    owner = parentmodule(T)
    binding = Base.Docs.Binding(owner, nameof(T))
    metadata = get(Base.Docs.meta(owner), binding, nothing)
    isnothing(metadata) && return ""
    isempty(metadata.order) && return ""
    return strip(join(metadata.docs[first(metadata.order)].text))
end

"""
    Arguably.help(T; program=Arguably._kebab_case(nameof(T)))

Return text suitable for `--help` for a `@command` or `@subcommands` type.
"""
function help(::Type{T}; program = _kebab_case(nameof(T))) where {T}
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
        hint = hasmethod(handler, Tuple{T}) ?
            ". Commands are not subtypes of $T; define one method per command" : ""
        throw(ArgumentError("handler $handler is missing methods for: $names$hint"))
    end
    return nothing
end

"""
    Arguably.main(handler, command, argv=ARGS; program=Arguably._kebab_case(nameof(command)), out=stdout, err=stderr)

Parse and run a `@command` type or a `@subcommands` group type.
Verify that `handler` covers every registered command type before parsing.
The result is an exit status. Help returns `0`. A parsing error is reported on `err`
and returns `2`. After a successful parse, an integer returned by `handler` is passed
through (use `0` to `255`); any other value, including a `Bool`, gives `0`. End a
handler with `return nothing` if its last expression yields an unrelated integer, as
`write` does. Handler errors propagate.
"""
function main(handler, ::Type{T}, argv = ARGS; program = _kebab_case(nameof(T)), out = stdout, err = stderr) where {T}
    _check_handler(handler, T)
    parsed = try
        parse(T, argv; program)
    catch exc
        if exc isa HelpRequested
            print(out, exc.text)
            return 0
        elseif exc isa CLIError
            name = something(exc.program, program)
            println(err, name, ": ", exc.message)
            println(err, "Try '", name, " --help' for more information.")
            return 2
        end
        rethrow()
    end
    result = handler(parsed)
    return result isa Integer && !(result isa Bool) ? Int(result) : 0
end
