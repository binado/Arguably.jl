"""
    Arguably.CLIError(message, program=nothing)

Exception thrown by [`Arguably.parse`](@ref) when command-line arguments are invalid.
`program` names the command that rejected them, such as `"checkout sync"`.
[`Arguably.parse`](@ref) fills it in when it is `nothing`, so a [`Arguably.parse_value`](@ref)
method only needs to supply `message`.
"""
struct CLIError <: Exception
    message::String
    program::Union{Nothing, String}
end
CLIError(message) = CLIError(message, nothing)
Base.showerror(io::IO, err::CLIError) = print(io, err.message)

"""
    Arguably.HelpRequested(text)

Exception thrown by [`Arguably.parse`](@ref) when `-h` or `--help` is requested
(or when a subcommand group is invoked with no arguments). `text` holds the
rendered help message.
"""
struct HelpRequested <: Exception
    text::String
end
Base.showerror(io::IO, err::HelpRequested) = print(io, err.text)

struct _HelpTarget <: Exception
    command::Type
    program::String
end

_option_name(field::Symbol) = "--" * replace(string(field), '_' => '-')

"""
    Arguably.choices(T)

Return a tuple of accepted CLI spellings for an argument of type `T`. For
a concrete Julia `@enum`, these are the case-sensitive member names in
declaration order. An `AbstractVector{T}` or `Union{Nothing, T}` type lists
the choices of `T`. The default for other types is an empty tuple, meaning
the set is not listed.

You may extend this for your own type alongside
[`Arguably.parse_value`](@ref). Return strings that your converter accepts.
This metadata describes the choices in generated help and diagnostics;
`parse_value` still controls what is accepted.
"""
choices(::Type) = ()
choices(::Type{T}) where {T <: Enum} = isconcretetype(T) ? map(string, instances(T)) : ()
# `Union{Nothing, Any}` is `Any`, so these methods also match `Any` with `T = Any`.
# `Nothing <: T` detects that case, where there is no narrower type to forward to.
choices(::Type{Union{Nothing, T}}) where {T} = Nothing <: T ? () : choices(T)

# An `AbstractVector{T}` option is repeatable and lists the choices of `T`.
choices(::Type{V}) where {V <: AbstractVector} = choices(eltype(V))

_format_choices(accepted) = join(map(repr, accepted), ", ")

# The type a value is parsed as: an optional `Union{Nothing, T}` field takes a `T`.
_value_type(::Type{T}) where {T} = T
_value_type(::Type{Union{Nothing, T}}) where {T} = T

# Whether each occurrence of an option appends one element instead of setting the value.
_is_repeated(spec, ::Type{F}) where {F} = spec.kind === :option && F <: AbstractVector

"""
    Arguably.parse_value(T, text)

Convert one argument to type `T`. Julia enums accept exact member names, not
integer codes. An optional `Union{Nothing, T}` field parses its value as `T`,
so declare it with a `nothing` default. Other types fall back to `Base.parse`;
extend this function for your own types when that is not suitable.

Throw an `ArgumentError` (or a [`Arguably.CLIError`](@ref)) to reject the text;
it is reported as an invalid value. A type with neither a `parse_value` nor a
`Base.parse` method raises a `MethodError`, since that is a mistake in the
command definition rather than in the user's input.
"""
parse_value(::Type{String}, text::AbstractString) = String(text)
parse_value(::Type{Symbol}, text::AbstractString) = Symbol(text)
parse_value(::Type{Union{Nothing, T}}, text::AbstractString) where {T} =
    Nothing <: T ? _parse_with_base(T, text) : parse_value(T, text)

function parse_value(::Type{Char}, text::AbstractString)
    length(text) == 1 || throw(ArgumentError("expected a single character"))
    return only(text)
end

parse_value(::Type{T}, text::AbstractString) where {T} = _parse_with_base(T, text)

function _parse_with_base(::Type{T}, text) where {T}
    hasmethod(Base.parse, Tuple{Type{T}, typeof(text)}) ||
        throw(MethodError(parse_value, (T, text)))
    return Base.parse(T, text)
end

function parse_value(::Type{T}, text::AbstractString) where {T <: Enum}
    if isconcretetype(T)
        for member in instances(T)
            text == string(member) && return member
        end
    end
    throw(ArgumentError("invalid member name $(repr(text)) for $T"))
end

function _convert_argument(T, text, label)
    try
        return parse_value(T, text)
    catch err
        # A `MethodError` is not caught: it signals a missing converter or a bug in
        # a `parse_value` method, which should not be reported as bad user input.
        err isa Union{ArgumentError, DomainError, InexactError, OverflowError} || rethrow()
        accepted = choices(T)
        expected = isempty(accepted) ? string(_value_type(T)) : "one of: " * _format_choices(accepted)
        throw(CLIError("invalid value $(repr(text)) for $label (expected $expected)"))
    end
end

"""
    Arguably.parse(T, argv=ARGS; program=Arguably._kebab_case(nameof(T)))

Return a typed command without printing, exiting, or running it.
Accepts a `@command` struct type or a `@subcommands` group type.
Throw a [`Arguably.CLIError`](@ref) on invalid input or [`Arguably.HelpRequested`](@ref) for `--help`.
"""
function parse(::Type{T}, argv = ARGS; program = _kebab_case(nameof(T))) where {T}
    target = try
        return _parse(T, argv, program)
    catch err
        err isa _HelpTarget || rethrow()
        err
    end
    throw(HelpRequested(help(target.command; program = target.program)))
end

function _parse(::Type{T}, argv, program) where {T}
    group = subcommands(T)
    try
        isnothing(group) || return _parse_subcommands(T, group, argv, program)
        return _parse_command(T, argv, program)
    catch err
        err isa CLIError && isnothing(err.program) || rethrow()
        throw(CLIError(err.message, string(program)))
    end
end

function _parse_subcommands(::Type{T}, group, argv, program) where {T}
    args = collect(argv)
    if isempty(args) || first(args) in ("-h", "--help")
        throw(_HelpTarget(T, string(program)))
    end
    name = first(args)
    for (subname, command) in group
        if subname == name
            return _parse(command, @view(args[2:end]), "$program $subname")
        end
    end
    throw(CLIError("unknown command $(repr(name))"))
end

# Reject a second occurrence of an option slot. `name` is the spelling just read;
# a flag set one way and then the other is a conflict rather than a repeat.
function _throw_repeated(spec, previous, flag_value, name)
    if spec.kind === :flag && previous != flag_value
        positive = _option_name(spec.field)
        throw(CLIError("option $positive and --no-$(positive[3:end]) conflict"))
    end
    throw(CLIError("option $name was given twice"))
end

# Rewrite a bundle of short options such as `-vo` or `-voFILE` into long spellings, so
# that both spellings share one code path. A value-taking letter consumes the rest of
# the bundle as its value, if any. `-h` ends the bundle, since help is shown then.
function _expand_short(arg, shorts)
    tokens = String[]
    rest = SubString(arg, nextind(arg, 1))
    while !isempty(rest)
        letter = first(rest)
        rest = SubString(rest, nextind(rest, 1))
        name, takes_value = get(shorts, letter, ("", false))
        isempty(name) && throw(CLIError("unknown option -$letter in $arg"))
        if takes_value && !isempty(rest)
            push!(tokens, "$name=$rest")
            break
        end
        push!(tokens, name)
        name == "--help" && break
    end
    return tokens
end

function _parse_command(::Type{T}, argv, program) where {T}
    specs = command_spec(T)
    positional = findall(spec -> spec.kind === :positional, specs)
    options = Dict{String, Tuple{Int, Bool}}()
    shorts = Dict('h' => ("--help", false))
    for (idx, spec) in pairs(specs)
        spec.kind === :positional && continue
        name = _option_name(spec.field)
        options[name] = (idx, true)
        isnothing(spec.short) || (shorts[spec.short] = (name, spec.kind === :option))
        spec.kind === :flag && (options["--no-" * name[3:end]] = (idx, false))
    end
    values = Vector{Any}(undef, length(specs))
    args = collect(argv)
    next_positional = 1
    stop_options = false
    i = 1
    while i <= length(args)
        arg = args[i]
        if !stop_options && arg == "--"
            stop_options = true
        elseif !stop_options && arg in ("-h", "--help")
            throw(_HelpTarget(T, string(program)))
        elseif !stop_options && length(arg) >= 2 && arg[1] == '-' && haskey(shorts, arg[nextind(arg, 1)])
            splice!(args, i, _expand_short(arg, shorts))
            continue
        elseif !stop_options && startswith(arg, "--")
            pieces = split(arg, '='; limit = 2)
            name = first(pieces)
            idx, flag_value = get(options, name, (0, false))
            idx != 0 || throw(CLIError("unknown option $name"))
            field_type = fieldtype(T, idx)
            repeated = _is_repeated(specs[idx], field_type)
            !repeated && isassigned(values, idx) && _throw_repeated(specs[idx], values[idx], flag_value, name)
            if specs[idx].kind === :flag
                length(pieces) == 1 || throw(CLIError("flag $name does not take a value"))
                values[idx] = flag_value
            else
                value = if length(pieces) == 2
                    last(pieces)
                else
                    i += 1
                    if i > length(args) || startswith(args[i], "--") || args[i] == "-h"
                        throw(CLIError("missing value for $name"))
                    end
                    args[i]
                end
                if repeated
                    element_type = eltype(field_type)
                    isassigned(values, idx) || (values[idx] = element_type[])
                    push!(values[idx], _convert_argument(element_type, value, name))
                else
                    values[idx] = _convert_argument(field_type, value, name)
                end
            end
        else
            if !stop_options && startswith(arg, '-') && arg != "-" && !occursin(r"^-(?:\d|\.\d)", arg)
                throw(CLIError("unknown option $arg; use -- before a positional starting with -"))
            end
            next_positional <= length(positional) || throw(CLIError("unexpected argument $(repr(arg))"))
            idx = positional[next_positional]
            values[idx] = _convert_argument(fieldtype(T, idx), arg, string(specs[idx].field))
            next_positional += 1
        end
        i += 1
    end
    for (idx, spec) in pairs(specs)
        isassigned(values, idx) && continue
        if isnothing(spec.default)
            label = spec.kind === :positional ? string(spec.field) : _option_name(spec.field)
            throw(CLIError("missing required argument $label"))
        end
        values[idx] = spec.default()
    end
    return T(values...)
end
