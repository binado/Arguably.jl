"""
    Arguably.ColorTheme(; highlight=:cyan, error=:light_red)

Colors for help placeholders and usage diagnostic prefixes. Use color names
accepted by [`Base.printstyled`](https://docs.julialang.org/en/v1/base/io-network/#Base.printstyled).
Pass a theme to [`Arguably.main`](@ref) or [`Arguably.help`](@ref) to customize
the palette. The `color` keyword controls whether styling is emitted.
"""
Base.@kwdef struct ColorTheme
    highlight::Symbol = :cyan
    error::Symbol = :light_red
end

function _summary(T)
    owner = parentmodule(T)
    binding = Base.Docs.Binding(owner, nameof(T))
    metadata = get(Base.Docs.meta(owner), binding, nothing)
    isnothing(metadata) && return ""
    isempty(metadata.order) && return ""
    return strip(join(metadata.docs[first(metadata.order)].text))
end

function _check_color(color)
    color isa Symbol && color in (:auto, :always, :never) && return nothing
    throw(ArgumentError("color must be :auto, :always, or :never"))
end

function _color_enabled(io, color)
    color === :always && return true
    color === :never && return false
    isempty(get(ENV, "NO_COLOR", "")) || return false
    isempty(get(ENV, "FORCE_COLOR", "")) || return true
    stream = io isa IOContext ? io.io : io
    return get(io, :color, stream isa Base.TTY && get(ENV, "TERM", "") != "dumb") === true
end

"""
    Arguably.help(T; program=Arguably._kebab_case(nameof(T)))
    Arguably.help(io::IO, T; program=Arguably._kebab_case(nameof(T)), color=:auto, theme=Arguably.ColorTheme())

Render help for a `@command` or `@subcommands` type. The first form returns a
plain `String`. The second writes to `io` and returns `nothing`.

Use `color=:always` to force styling and `color=:never` for plain output.
With `:auto`, a nonempty `NO_COLOR` disables styling, then a nonempty
`FORCE_COLOR` enables it. Otherwise the stream's `:color` property takes
precedence. Without that property, styling is enabled on a terminal unless
`TERM=dumb`. Use `theme` to customize placeholder colors.
"""
function help(::Type{T}; program = _kebab_case(nameof(T))) where {T}
    return sprint(_write_help, T, program, ColorTheme())
end

function help(io::IO, ::Type{T}; program = _kebab_case(nameof(T)), color = :auto, theme::ColorTheme = ColorTheme()) where {T}
    _check_color(color)
    _write_help(IOContext(io, :color => _color_enabled(io, color)), T, program, theme)
    return nothing
end

function _write_help(io, T, program, theme)
    group = subcommands(T)
    isnothing(group) || return _group_help(io, T, group, program, theme)
    return _command_help(io, T, program, theme)
end

function _group_help(io, T, group, program, theme)
    printstyled(io, "Usage:"; bold = true)
    print(io, " ", program, " ")
    printstyled(io, "<command>"; color = theme.highlight)
    println(io, " [arguments]")
    summary = _summary(T)
    isempty(summary) || println(io, "\n", summary)
    _help_section(io, "Commands:")
    for (name, command) in group
        cmd_summary = _summary(command)
        print(io, "  ")
        printstyled(io, name; bold = true)
        println(io, isempty(cmd_summary) ? "" : "  " * first(split(cmd_summary, '\n')))
    end
    _help_section(io, "Options:")
    return _help_option(io)
end

function _help_section(io, heading)
    println(io)
    printstyled(io, heading; bold = true)
    return println(io)
end

function _help_option(io)
    print(io, "  ")
    printstyled(io, "-h, --help"; bold = true)
    return println(io, "  Show this help.")
end

function _help_choices(io, T)
    accepted = choices(T)
    isempty(accepted) || print(io, " [possible values: ", _format_choices(accepted), "]")
    return nothing
end

function _command_help(io, T, program, theme)
    specs = command_spec(T)
    positionals = [spec for spec in specs if spec.kind === :positional]
    options = [spec for spec in specs if spec.kind !== :positional]
    printstyled(io, "Usage:"; bold = true)
    print(io, " ", program)
    isempty(options) || print(io, " [options]")
    for spec in positionals
        print(io, " ")
        printstyled(io, "<", spec.field, ">"; color = theme.highlight)
    end
    println(io)
    summary = _summary(T)
    isempty(summary) || println(io, "\n", summary)
    if !isempty(positionals)
        _help_section(io, "Arguments:")
        for spec in positionals
            print(io, "  ")
            printstyled(io, spec.field; color = theme.highlight)
            print(io, "  ", spec.description)
            _help_choices(io, fieldtype(T, spec.field))
            println(io)
        end
    end
    _help_section(io, "Options:")
    for spec in options
        spelling = _option_name(spec.field)
        print(io, "  ")
        if !isnothing(spec.short)
            printstyled(io, "-", spec.short; bold = true)
            print(io, ", ")
        end
        printstyled(io, spelling; bold = true)
        if spec.kind === :flag
            print(io, " / ")
            printstyled(io, "--no-", spelling[3:end]; bold = true)
        elseif spec.kind === :option
            field_type = fieldtype(T, spec.field)
            repeated = _is_repeated(spec, field_type)
            print(io, " ")
            printstyled(
                io, "<", repeated ? eltype(field_type) : _value_type(field_type), ">", repeated ? "..." : "";
                color = theme.highlight
            )
        end
        print(io, "  ", spec.description)
        spec.kind === :option && _help_choices(io, fieldtype(T, spec.field))
        isnothing(spec.default) && print(io, " (required)")
        println(io)
    end
    return _help_option(io)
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
    _check_handler(handler, T)
    parsed = try
        _parse(T, argv, program)
    catch exc
        if exc isa _HelpTarget
            help(out, exc.command; program = exc.program, color, theme)
            return 0
        elseif exc isa HelpRequested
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
    result = handler(parsed)
    return result isa Integer && !(result isa Bool) ? Int(result) : 0
end
