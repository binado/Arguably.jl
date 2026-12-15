function _check_handler(handler, schema::CommandSchema)
    hasmethod(handler, Tuple{schema.type}) ||
        throw(ArgumentError("handler $handler has no method matching $(schema.type)"))
    return nothing
end

function _check_handler(handler, schema::GroupSchema)
    missing_types = Type[]
    for (_, command) in schema.commands
        hasmethod(handler, Tuple{command}) || push!(missing_types, command)
    end
    if !isempty(missing_types)
        names = join(missing_types, ", ")
        hint = hasmethod(handler, Tuple{schema.type}) ?
            ". Commands are not subtypes of $(schema.type); define one method per command" : ""
        throw(ArgumentError("handler $handler is missing methods for: $names$hint"))
    end
    return nothing
end

"""
    Arguably.main(handler, command, argv=ARGS; program=Arguably._kebab_case(nameof(command)), out=stdout, err=stderr, color=:auto, theme=Arguably.ColorTheme())

Parse and run a `@command` type or a `@subcommands` group type.
Verify that `handler` covers every registered command type before parsing.
The result is an exit status. Help returns `0`. A parsing error is reported on `err`
and returns `2`. After a successful parse, an integer returned by `handler` is passed
through (use `0` to `255`); any other value, including a `Bool`, gives `0`. End a
handler with `return nothing` if its last expression yields an unrelated integer, as
`write` does. Handler errors propagate.

`color` controls help and usage diagnostics using the policy documented by
[`Arguably.help`](@ref). The policy is applied to the destination stream for
each message. Use `theme` to customize placeholder and diagnostic prefix
colors. Handler output is unaffected.
"""
function main(handler, ::Type{T}, argv = ARGS; program = _kebab_case(nameof(T)), out = stdout, err = stderr, color = :auto, theme::ColorTheme = ColorTheme()) where {T}
    _check_color(color)
    schema = _schema(T)
    _check_handler(handler, schema)
    parsed = try
        _parse(schema, argv, program)
    catch exc
        if exc isa HelpRequested
            print(out, exc.text)
            return 0
        elseif exc isa CLIError
            name = something(exc.program, program)
            io = IOContext(err, :color => _color_enabled(err, color))
            printstyled(io, name, ":"; color = theme.error, bold = true)
            println(io, " ", exc.message)
            println(io, "Try '", name, " --help' for more information.")
            return 2
        end
        rethrow()
    end
    if parsed isa _HelpTarget
        _help(out, parsed.schema; program = parsed.program, color, theme, long = parsed.long)
        return 0
    end
    result = handler(parsed)
    return result isa Integer && !(result isa Bool) ? Int(result) : 0
end
