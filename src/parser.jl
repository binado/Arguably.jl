struct _HelpTarget{S <: CLISchema}
    schema::S
    program::String
    long::Bool
end

function _convert_argument(T, text, label, parser = nothing)
    try
        return isnothing(parser) ? parse_value(T, text) : parser(text)
    catch err
        # A `MethodError` is not caught: it signals a missing converter or a bug in
        # a `parse_value` or `parser` method, which should not be reported as bad user input.
        err isa Union{ArgumentError, DomainError, InexactError, OverflowError} || rethrow()
        accepted = _field_choices(T, parser)
        expected = isempty(accepted) ? string(_value_type(T)) : "one of: " * _format_choices(accepted)
        throw(CLIError("invalid value $(repr(text)) for $label (expected $expected)"))
    end
end

function _convert_field_value(spec, T, text, label)
    value = _convert_argument(T, text, label, spec.parser)
    if !isnothing(spec.validate)
        ok = spec.validate(value)::Bool
        ok || throw(CLIError("invalid value $(repr(text)) for $label"))
    end
    return value
end

function _push_argument!(values, idx, spec, text, label)
    element_type = eltype(spec.type)
    isassigned(values, idx) || (values[idx] = element_type[])
    if spec isa OptionSpec && !isnothing(spec.delimiter)
        for piece in split(text, spec.delimiter; keepempty = true)
            push!(values[idx], _convert_field_value(spec, element_type, piece, label))
        end
    else
        push!(values[idx], _convert_field_value(spec, element_type, text, label))
    end
    return nothing
end

"""
    Arguably.parse(T, argv=ARGS; program=Arguably._kebab_case(nameof(T)))

Return a typed command without printing, exiting, or running it.
Accepts a `@command` struct type or a `@subcommands` group type.
Throw a [`Arguably.CLIError`](@ref) on invalid input or [`Arguably.HelpRequested`](@ref) for `--help`.
"""
function parse(::Type{T}, argv = ARGS; program = _kebab_case(nameof(T))) where {T}
    result = _parse(_schema(T), argv, program)
    result isa _HelpTarget && throw(HelpRequested(_render_help(result.schema, result.program, result.long)))
    return result
end

function _parse(schema::CLISchema, argv, program)
    try
        return _parse_schema(schema, argv, program)
    catch err
        err isa CLIError && isnothing(err.program) || rethrow()
        throw(CLIError(err.message, string(program)))
    end
end

function _parse_schema(schema::GroupSchema, argv, program)
    args = collect(argv)
    if isempty(args)
        return _HelpTarget(schema, string(program), true)
    elseif first(args) in ("-h", "--help")
        return _HelpTarget(schema, string(program), first(args) != "-h")
    end
    name = first(args)
    for (subname, command) in schema.commands
        if subname == name
            return _parse(_schema(command), @view(args[2:end]), "$program $subname")
        end
    end
    throw(CLIError("unknown command $(repr(name))"))
end

# Reject a second occurrence of an option slot. `name` is the spelling just read;
# a flag set one way and then the other is a conflict rather than a repeat.
function _throw_repeated(spec::FlagSpec, previous, previous_name, resolved, name)
    if previous != resolved
        if previous_name == spec.negated || name == spec.negated
            throw(CLIError("option $(spec.long) and $(spec.negated) conflict"))
        end
        throw(CLIError("conflicting values for option $(spec.long)"))
    end
    throw(CLIError("option $name was given twice"))
end

_throw_repeated(::OptionSpec, name) =
    throw(CLIError("option $name was given twice"))

# Rewrite a bundle of short options such as `-vo` or `-voFILE` into long spellings, so
# that both spellings share one code path. A value-taking letter consumes the rest of
# the bundle as its value, if any. `-h` is kept as `-h` and ends the bundle, so help
# stays the compact form rather than `--help`.
function _expand_short(arg, shorts)
    tokens = String[]
    rest = SubString(arg, nextind(arg, 1))
    while !isempty(rest)
        letter = first(rest)
        rest = SubString(rest, nextind(rest, 1))
        name, takes_value = get(shorts, letter, ("", false))
        isempty(name) && throw(CLIError("unknown option -$letter in $arg"))
        if letter == 'h'
            push!(tokens, "-h")
            break
        end
        if takes_value && !isempty(rest)
            push!(tokens, "$name=$rest")
            break
        end
        push!(tokens, name)
    end
    return tokens
end

function _token_kind(arg, shorts)
    (!startswith(arg, '-') || arg == "-") && return :value
    arg == "--" && return :stop
    arg in ("-h", "--help") && return :help
    startswith(arg, "--") && return :long
    haskey(shorts, arg[2]) && return :short
    occursin(r"^-(?:\d|\.\d)", arg) && return :value
    # An undeclared short spelling can be a separate value, but not a positional.
    return :unknown_short
end

function _parse_schema(schema::CommandSchema, argv, program)
    specs = schema.specs
    positional = findall(spec -> spec isa PositionalSpec, specs)
    options = Dict{String, Tuple{Int, Bool}}()
    shorts = Dict('h' => ("--help", false))
    for (idx, spec) in pairs(specs)
        spec isa PositionalSpec && continue
        options[spec.long] = (idx, true)
        for alias in spec.aliases
            options[alias] = (idx, true)
        end
        isnothing(spec.short) || (shorts[spec.short] = (spec.long, spec isa OptionSpec))
        spec isa FlagSpec && (options[spec.negated] = (idx, false))
    end
    values = Vector{Any}(undef, length(specs))
    seen_names = Vector{String}(undef, length(specs))
    args = collect(argv)
    next_positional = 1
    stop_options = false
    i = 1
    while i <= length(args)
        arg = args[i]
        kind = stop_options ? :value : _token_kind(arg, shorts)
        if kind === :stop
            stop_options = true
        elseif kind === :help
            return _HelpTarget(schema, string(program), arg != "-h")
        elseif kind === :short
            splice!(args, i, _expand_short(arg, shorts))
            continue
        elseif kind === :long
            pieces = split(arg, '='; limit = 2)
            name = first(pieces)
            idx, flag_value = get(options, name, (0, false))
            idx != 0 || throw(CLIError("unknown option $name"))
            spec = specs[idx]
            if spec isa FlagSpec
                resolved = if length(pieces) == 2
                    flag_value || throw(CLIError("flag $name does not take a value"))
                    _convert_argument(Bool, last(pieces), name)
                else
                    flag_value
                end
                isassigned(values, idx) &&
                    _throw_repeated(spec, values[idx], seen_names[idx], resolved, name)
                values[idx] = resolved
                seen_names[idx] = name
            else
                repeated = _is_repeated(spec)
                !repeated && isassigned(values, idx) && _throw_repeated(spec, name)
                value = if length(pieces) == 2
                    last(pieces)
                else
                    i += 1
                    if i > length(args) || _token_kind(args[i], shorts) ∉ (:value, :unknown_short)
                        throw(CLIError("missing value for $name"))
                    end
                    args[i]
                end
                if repeated
                    _push_argument!(values, idx, spec, value, name)
                else
                    values[idx] = _convert_field_value(spec, spec.type, value, name)
                end
            end
        elseif kind === :unknown_short
            throw(CLIError("unknown option $arg; use -- before a positional starting with -"))
        else
            next_positional <= length(positional) || throw(CLIError("unexpected argument $(repr(arg))"))
            idx = positional[next_positional]
            spec = specs[idx]
            if _is_repeated(spec)
                _push_argument!(values, idx, spec, arg, _label(spec))
            else
                values[idx] = _convert_field_value(spec, spec.type, arg, _label(spec))
                next_positional += 1
            end
        end
        i += 1
    end
    for (idx, spec) in pairs(specs)
        isassigned(values, idx) && continue
        if _is_required(spec)
            throw(CLIError("missing required argument $(_label(spec))"))
        end
        values[idx] = spec.default()
    end
    return schema.type(values...)
end
