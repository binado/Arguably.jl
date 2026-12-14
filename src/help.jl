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
function help(T::Type; program = _kebab_case(nameof(T)))
    return _render_help(_schema(T), program)
end

function help(io::IO, T::Type; program = _kebab_case(nameof(T)), color = :auto, theme::ColorTheme = ColorTheme())
    _check_color(color)
    return _help(io, _schema(T); program, color, theme)
end

_render_help(schema::CLISchema, program) = sprint(_write_help, schema, program, ColorTheme())

function _help(io::IO, schema::CLISchema; program, color, theme::ColorTheme)
    _write_help(IOContext(io, :color => _color_enabled(io, color)), schema, program, theme)
    return nothing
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

function _help_choices(io, spec)
    accepted = _field_choices(spec)
    isempty(accepted) || print(io, " [possible values: ", _format_choices(accepted), "]")
    return nothing
end

function _write_help(io, schema::GroupSchema, program, theme)
    printstyled(io, "Usage:"; bold = true)
    print(io, " ", program, " ")
    printstyled(io, "<command>"; color = theme.highlight)
    println(io, " [arguments]")
    summary = _summary(schema.type)
    isempty(summary) || println(io, "\n", summary)
    _help_section(io, "Commands:")
    for (name, command) in schema.commands
        cmd_summary = _summary(command)
        print(io, "  ")
        printstyled(io, name; bold = true)
        println(io, isempty(cmd_summary) ? "" : "  " * first(split(cmd_summary, '\n')))
    end
    _help_section(io, "Options:")
    return _help_option(io)
end

function _write_option_header(io, spec::FlagSpec, theme)
    print(io, " / ")
    return printstyled(io, spec.negated; bold = true)
end

function _write_option_header(io, spec::OptionSpec, theme)
    repeated = _is_repeated(spec)
    placeholder = something(spec.value_name, repeated ? eltype(spec.type) : _value_type(spec.type))
    print(io, " ")
    return printstyled(
        io, "<", placeholder, ">", repeated ? "..." : "";
        color = theme.highlight
    )
end

function _write_long_option(io, spec, theme)
    printstyled(io, spec.long; bold = true)
    return _write_option_header(io, spec, theme)
end

_write_option_choices(io, ::FlagSpec) = nothing
_write_option_choices(io, spec::OptionSpec) = _help_choices(io, spec)

_positional_placeholder(spec::PositionalSpec) = something(spec.value_name, spec.field)

function _write_help(io, schema::CommandSchema, program, theme)
    positionals = [spec for spec in schema.specs if spec isa PositionalSpec]
    options = [spec for spec in schema.specs if !(spec isa PositionalSpec) && !spec.hidden]
    printstyled(io, "Usage:"; bold = true)
    print(io, " ", program)
    has_optional = false
    for spec in options
        if _is_required(spec)
            print(io, " ")
            _write_long_option(io, spec, theme)
        else
            has_optional = true
        end
    end
    has_optional && print(io, " [options]")
    for spec in positionals
        print(io, " ")
        open, close = _is_required(spec) ? ("<", ">") : ("[", "]")
        printstyled(
            io, open, _positional_placeholder(spec), close, _is_repeated(spec) ? "..." : "";
            color = theme.highlight
        )
    end
    println(io)
    summary = _summary(schema.type)
    isempty(summary) || println(io, "\n", summary)
    if !isempty(positionals)
        _help_section(io, "Arguments:")
        for spec in positionals
            print(io, "  ")
            printstyled(io, _positional_placeholder(spec); color = theme.highlight)
            print(io, "  ", spec.description)
            _help_choices(io, spec)
            _is_required(spec) || print(io, " (optional)")
            println(io)
        end
    end
    _help_section(io, "Options:")
    for spec in options
        print(io, "  ")
        if !isnothing(spec.short)
            printstyled(io, "-", spec.short; bold = true)
            print(io, ", ")
        end
        _write_long_option(io, spec, theme)
        print(io, "  ", spec.description)
        _write_option_choices(io, spec)
        _is_required(spec) && print(io, " (required)")
        println(io)
    end
    return _help_option(io)
end
