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
    T === Nothing && return ""
    owner = parentmodule(T)
    binding = Base.Docs.Binding(owner, nameof(T))
    metadata = get(Base.Docs.meta(owner), binding, nothing)
    isnothing(metadata) && return ""
    isempty(metadata.order) && return ""
    return strip(join(metadata.docs[first(metadata.order)].text))
end

_summary(schema::GroupSchema) = _summary(schema.type)

function _summary(schema::CommandSchema)
    isempty(schema.description) || return strip(schema.description)
    return _summary(schema.type)
end

_default_program(schema::CommandSchema) = schema.type === Nothing ? "command" : _kebab_case(nameof(schema.type))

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
    Arguably.help(T; program=Arguably._kebab_case(nameof(T)), long=true, partial=false)
    Arguably.help(schema::Arguably.CommandSchema; program=..., long=true, partial=false)
    Arguably.help(io::IO, T; program=Arguably._kebab_case(nameof(T)), color=:auto, theme=Arguably.ColorTheme(), long=true, partial=false)
    Arguably.help(io::IO, schema::Arguably.CommandSchema; program=..., color=:auto, theme=Arguably.ColorTheme(), long=true, partial=false)

Render help for a `@command` or `@subcommands` type, or a standalone
[`Arguably.CommandSchema`](@ref). The first forms return a plain `String`.
The `io` forms write to `io` and return `nothing`. For a standalone
`CommandSchema`, `program` defaults to `Arguably._kebab_case(nameof(schema.type))`,
or `"command"` when `schema.type === Nothing`.

`long=true` matches `--help` and follows clap's long-help layout: a summary,
stacked usage lines, then `Commands:`, `Arguments:`, and `Options:` sections.
An empty section is omitted. Option and positional descriptions sit on the
next line, indented ten spaces, with a blank line between items. `long=false`
matches `-h`: the same sections, with each description on the item's own line.

Usage alternatives are stacked and aligned under the program name. A group
lists an options form and a `<COMMAND>` form. Optional positionals use
`[name]`; required positionals use `<name>`, including with `partial=true`.
`[OPTIONS]` appears when the command has an optional option other than help.
When `partial=true`, options without defaults are folded into `[OPTIONS]`
instead of being listed as required in `Usage:`. The keyword has no effect on
groups.

Choice names from [`Arguably.choices`](@ref) are shown as
`[possible values: ...]`. Names that are empty or contain whitespace are
quoted. Arguably does not store per-value descriptions, so help does not print
clap's `Possible values:` list.

Use `color=:always` to force styling and `color=:never` for plain output.
With `:auto`, a nonempty `NO_COLOR` disables styling, then a nonempty
`FORCE_COLOR` enables it. Otherwise the stream's `:color` property takes
precedence. Without that property, styling is enabled on a terminal unless
`TERM=dumb`. Use `theme` to customize placeholder colors.
"""
function help(T::Type; program = _kebab_case(nameof(T)), long::Bool = true, partial::Bool = false)
    return _render_help(schema(T), program, long; partial)
end

function help(
        schema::CommandSchema;
        program = _default_program(schema),
        long::Bool = true,
        partial::Bool = false,
    )
    return _render_help(schema, program, long; partial)
end

function help(
        io::IO,
        T::Type;
        program = _kebab_case(nameof(T)),
        color = :auto,
        theme::ColorTheme = ColorTheme(),
        long::Bool = true,
        partial::Bool = false,
    )
    _check_color(color)
    return _help(io, schema(T); program, color, theme, long, partial)
end

function help(
        io::IO,
        schema::CommandSchema;
        program = _default_program(schema),
        color = :auto,
        theme::ColorTheme = ColorTheme(),
        long::Bool = true,
        partial::Bool = false,
    )
    _check_color(color)
    return _help(io, schema; program, color, theme, long, partial)
end

_render_help(schema::CLISchema, program, long::Bool; partial::Bool = false) =
    sprint(_write_help, schema, program, ColorTheme(), long, partial)

function _help(io::IO, schema::CLISchema; program, color, theme::ColorTheme, long::Bool, partial::Bool = false)
    _write_help(IOContext(io, :color => _color_enabled(io, color)), schema, program, theme, long, partial)
    return nothing
end

# Clap indents the spec by two spaces and the next-line description by ten.
const _HELP_SPEC_INDENT = "  "
const _HELP_DESC_INDENT = "          "

struct _HelpEntry
    spans::Vector{Tuple{Symbol, String}}
    description::String
    choices
end

function _help_section(io, heading)
    println(io)
    printstyled(io, heading; bold = true)
    println(io)
    return nothing
end

function _write_about(io, schema)
    summary = _summary(schema)
    isempty(summary) && return nothing
    println(io, summary)
    println(io)
    return nothing
end

_help_flag_description(long::Bool) = long ? "Print help (see a summary with '-h')" : "Print help (see more with '--help')"

function _help_option_entry(long::Bool)
    return _HelpEntry([(:bold, "-h, --help")], _help_flag_description(long), ())
end

# Quote the way clap quotes a possible value: only when it is empty or contains whitespace.
function _quote_choice(name)
    text = string(name)
    return isempty(text) || any(isspace, text) ? repr(text) : text
end

function _possible_values_line(choices)
    isempty(choices) && return ""
    return "[possible values: " * join((_quote_choice(name) for name in choices), ", ") * "]"
end

function _compact_description(text)
    return replace(strip(text), r"\s*\n\s*" => " ")
end

function _print_spans(io, spans, theme)
    for (style, text) in spans
        if style === :bold
            printstyled(io, text; bold = true)
        elseif style === :placeholder
            printstyled(io, text; color = theme.highlight)
        elseif style === :plain
            print(io, text)
        else
            throw(ArgumentError("unknown help span style $(repr(style))"))
        end
    end
    return nothing
end

function _span_width(spans)
    width = 0
    for (_, text) in spans
        width += textwidth(text)
    end
    return width
end

function _option_spans(spec; usage::Bool = false)
    spans = Tuple{Symbol, String}[]
    # Usage lines name the long spelling. The option list also shows the short alias.
    if !usage && !isnothing(spec.short)
        push!(spans, (:bold, "-" * string(spec.short)))
        push!(spans, (:plain, ", "))
    end
    push!(spans, (:bold, spec.long))
    if spec isa FlagSpec
        push!(spans, (:plain, " / "))
        push!(spans, (:bold, spec.negated))
    else
        repeated = _is_repeated(spec)
        placeholder = string(something(spec.value_name, repeated ? eltype(spec.type) : _value_type(spec.type)))
        suffix = repeated ? "..." : ""
        push!(spans, (:plain, " "))
        push!(spans, (:placeholder, "<" * placeholder * ">" * suffix))
    end
    return spans
end

function _positional_spans(spec)
    name = string(something(spec.value_name, spec.field))
    open, close = _is_required(spec) ? ("<", ">") : ("[", "]")
    suffix = _is_repeated(spec) ? "..." : ""
    return Tuple{Symbol, String}[(:placeholder, open * name * close * suffix)]
end

_entry_choices(::FlagSpec) = ()
_entry_choices(spec::Union{PositionalSpec, OptionSpec}) = _field_choices(spec)

function _write_long_entry(io, entry, theme)
    print(io, _HELP_SPEC_INDENT)
    _print_spans(io, entry.spans, theme)
    println(io)
    description = strip(entry.description)
    wrote_description = false
    if !isempty(description)
        for line in split(description, '\n')
            println(io, _HELP_DESC_INDENT, line)
        end
        wrote_description = true
    end
    values = _possible_values_line(entry.choices)
    if !isempty(values)
        wrote_description && println(io)
        println(io, _HELP_DESC_INDENT, values)
    end
    return nothing
end

function _write_long_entries(io, entries, theme)
    for (index, entry) in pairs(entries)
        index == 1 || println(io)
        _write_long_entry(io, entry, theme)
    end
    return nothing
end

function _write_short_entries(io, entries, theme)
    longest = maximum(_span_width, (entry.spans for entry in entries); init = 0)
    for entry in entries
        print(io, _HELP_SPEC_INDENT)
        _print_spans(io, entry.spans, theme)
        description = _compact_description(entry.description)
        values = _possible_values_line(entry.choices)
        tail = join(filter(!isempty, (description, values)), " ")
        if !isempty(tail)
            print(io, " "^(longest - _span_width(entry.spans) + 2), tail)
        end
        println(io)
    end
    return nothing
end

function _write_entries(io, entries, theme, long)
    return long ? _write_long_entries(io, entries, theme) : _write_short_entries(io, entries, theme)
end

function _write_commands(io, group)
    names = String[]
    summaries = String[]
    for (name, command) in group.commands
        push!(names, name)
        summary = _summary(schema(command))
        push!(summaries, isempty(summary) ? "" : first(split(summary, '\n')))
    end
    longest = maximum(textwidth, names; init = 0)
    for (name, summary) in zip(names, summaries)
        print(io, _HELP_SPEC_INDENT)
        printstyled(io, name; bold = true)
        if !isempty(summary)
            print(io, " "^(longest - textwidth(name) + 2), summary)
        end
        println(io)
    end
    return nothing
end

# `length("Usage: ")` spaces, so the next program name lines up with the first.
_usage_indent() = " "^length("Usage: ")

function _write_usage_lead(io, program; first::Bool, indent)
    if first
        printstyled(io, "Usage:"; bold = true)
        print(io, " ", program)
    else
        print(io, "\n", indent, program)
    end
    return nothing
end

function _write_command_usage(io, program, positionals, options, theme)
    indent = _usage_indent()
    _write_usage_lead(io, program; first = true, indent)
    if any(entry -> !entry.required, options)
        print(io, " ")
        printstyled(io, "[OPTIONS]"; color = theme.highlight)
    end
    for entry in options
        entry.required || continue
        print(io, " ")
        _print_spans(io, _option_spans(entry.spec; usage = true), theme)
    end
    for spec in positionals
        print(io, " ")
        _print_spans(io, _positional_spans(spec), theme)
    end
    println(io)
    return nothing
end

function _write_group_usage(io, program, theme)
    # A group is invoked with options (`--help`) or with a subcommand. Clap stacks
    # those alternatives, and `[OPTIONS]` names the help flag's section.
    indent = _usage_indent()
    _write_usage_lead(io, program; first = true, indent)
    print(io, " ")
    printstyled(io, "[OPTIONS]"; color = theme.highlight)
    _write_usage_lead(io, program; first = false, indent)
    print(io, " ")
    printstyled(io, "<COMMAND>"; color = theme.highlight)
    println(io)
    return nothing
end

function _collect_visible_options!(options, schema::CommandSchema, partial::Bool)
    for spec in schema.specs
        if spec isa PositionalSpec
            continue
        elseif spec isa FlattenSpec
            _collect_visible_options!(options, spec.schema, partial || spec.partial)
        elseif !spec.hidden
            push!(options, (spec = spec, required = !partial && _is_required(spec)))
        end
    end
    return options
end

function _visible_options(schema::CommandSchema, partial::Bool = false)
    options = NamedTuple{(:spec, :required), Tuple{ArgumentSpec, Bool}}[]
    return _collect_visible_options!(options, schema, partial)
end

function _write_help(io, schema::GroupSchema, program, theme, long::Bool, partial::Bool = false)
    _write_about(io, schema)
    _write_group_usage(io, program, theme)
    _help_section(io, "Commands:")
    _write_commands(io, schema)
    _help_section(io, "Options:")
    return _write_entries(io, [_help_option_entry(long)], theme, long)
end

function _write_help(io, schema::CommandSchema, program, theme, long::Bool, partial::Bool = false)
    positionals = [spec for spec in schema.specs if spec isa PositionalSpec]
    options = _visible_options(schema, partial)
    _write_about(io, schema)
    _write_command_usage(io, program, positionals, options, theme)
    if !isempty(positionals)
        _help_section(io, "Arguments:")
        entries = _HelpEntry[]
        for spec in positionals
            push!(entries, _HelpEntry(_positional_spans(spec), spec.description, _entry_choices(spec)))
        end
        _write_entries(io, entries, theme, long)
    end
    _help_section(io, "Options:")
    entries = _HelpEntry[]
    for entry in options
        spec = entry.spec
        push!(entries, _HelpEntry(_option_spans(spec), spec.description, _entry_choices(spec)))
    end
    push!(entries, _help_option_entry(long))
    return _write_entries(io, entries, theme, long)
end
