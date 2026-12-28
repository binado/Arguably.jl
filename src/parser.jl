struct _HelpTarget{S <: CLISchema}
    schema::S
    program::String
    long::Bool
    partial::Bool
end

"""
    Arguably.Partial{T, NT<:NamedTuple}

Typed result returned by [`Arguably.parse`](@ref) with `partial=true`.

Each declared field of type `F` in the schema has type `Union{Unset, F}`, using
[`Arguably.unset`](@ref) for omitted arguments so nullable fields (`Union{Nothing, F}`)
can distinguish omission from an explicit `nothing`. A flattened field is always a nested
`Partial`, never `unset`.

Dot access and `propertynames(p)` expose all declared fields (including unset ones), while
`pairs(p)` iterates only `field => value` pairs for explicitly supplied assignments. It
omits nested partials with nothing supplied and yields non-empty ones whole, so merging
partials must recurse into nested `Partial` values.
"""
struct Partial{T, NT <: NamedTuple}
    values::NT
end

Base.getproperty(p::Partial, name::Symbol) = getproperty(getfield(p, :values), name)
Base.propertynames(p::Partial, private::Bool = false) = keys(getfield(p, :values))
_is_assigned_partial_value(v) = v !== unset
_is_assigned_partial_value(v::Partial) = any(_is_assigned_partial_value, getfield(v, :values))

Base.pairs(p::Partial) = (k => v for (k, v) in pairs(getfield(p, :values)) if _is_assigned_partial_value(v))
Base.:(==)(a::Partial{T}, b::Partial{T}) where {T} = getfield(a, :values) == getfield(b, :values)
Base.isequal(a::Partial{T}, b::Partial{T}) where {T} = isequal(getfield(a, :values), getfield(b, :values))
Base.hash(p::Partial{T}, h::UInt) where {T} = hash(getfield(p, :values), hash(T, h))

function Base.show(io::IO, p::Partial{T}) where {T}
    print(io, "Partial{", T, "}(")
    first_item = true
    for (k, v) in pairs(p)
        first_item || print(io, ", ")
        first_item = false
        print(io, k, "=")
        show(io, v)
    end
    print(io, ")")
    return nothing
end

_spec_type(::FlagSpec) = Bool
_spec_type(spec::ArgumentSpec) = spec.type

_partial_slot_type(::FlagSpec) = Union{Unset, Bool}
_partial_slot_type(spec::ArgumentSpec) = Union{Unset, spec.type}
_partial_slot_type(spec::FlattenSpec) = _partial_type(spec.schema)

function _partial_type(schema::CommandSchema{T}) where {T}
    specs = schema.specs
    names = map(spec -> spec.field, specs)
    types = Tuple{map(_partial_slot_type, specs)...}
    return Partial{T, NamedTuple{names, types}}
end

function _partial_result(schema::CommandSchema{T}, values::Vector{Any}) where {T}
    specs = schema.specs
    NT = fieldtype(_partial_type(schema), :values)
    assigned = ntuple(length(specs)) do idx
        spec = specs[idx]
        if spec isa FlattenSpec
            _partial_result(spec.schema, values[idx]::Vector{Any})
        else
            isassigned(values, idx) ? convert(_spec_type(spec), values[idx]) : unset
        end
    end
    return Partial{T, NT}(NT(assigned))
end

function _convert_argument(T::Type, text::AbstractString, label, parser = nothing)
    try
        return isnothing(parser) ? parse_value(T, text) : parser(text)
    catch err
        # A `MethodError` is not caught: it signals a missing converter or a bug in
        # a `parse_value` or `parser` method, which should not be reported as bad user input.
        err isa Union{ArgumentError, DomainError, InexactError, OverflowError} || rethrow()
        accepted = _field_choices(T, parser)
        expected = isempty(accepted) ? string(_value_type(T)) : "one of: $(_format_choices(accepted))"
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
    Arguably.parse(T, argv=ARGS; program=Arguably._kebab_case(nameof(T)), partial=false)
    Arguably.parse(schema::CommandSchema, argv=ARGS; program=..., partial=false)

Return a typed command without printing, exiting, or running it.
Accepts a `@command` struct type, a `@subcommands` group type, or a [`Arguably.CommandSchema`](@ref).
When `partial=true`, return an [`Arguably.Partial`](@ref) containing only explicitly supplied
arguments without evaluating defaults, checking required fields, or constructing `T`.
Supplied values are still converted and validated. `partial=true` is not supported for
`@subcommands` groups and throws an `ArgumentError`.
Throw a [`Arguably.CLIError`](@ref) on invalid input or [`Arguably.HelpRequested`](@ref) for `--help`.
"""
function parse(::Type{T}, argv = ARGS; program = _kebab_case(nameof(T)), partial::Bool = false) where {T}
    return _parse_public(schema(T), argv, program, partial)
end

function parse(schema::CommandSchema, argv = ARGS; program = _default_program(schema), partial::Bool = false)
    return _parse_public(schema, argv, program, partial)
end

function _parse_public(schema::CLISchema, argv, program, partial::Bool)
    result = _parse(schema, argv, program, partial)
    result isa _HelpTarget &&
        throw(HelpRequested(_render_help(result.schema, result.program, result.long; partial = result.partial)))
    return result
end

function _parse(schema::CLISchema, argv, program, partial::Bool = false)
    try
        return _parse_schema(schema, argv, program, partial)
    catch err
        err isa CLIError && isnothing(err.program) || rethrow()
        throw(CLIError(err.message, string(program)))
    end
end

function _parse_schema(group::GroupSchema, argv, program, partial::Bool = false)
    partial && throw(ArgumentError("partial parsing is not supported for @subcommands group schemas"))
    args = collect(argv)
    if isempty(args)
        return _HelpTarget(group, string(program), true, false)
    elseif first(args) in ("-h", "--help")
        return _HelpTarget(group, string(program), first(args) != "-h", false)
    end
    name = first(args)
    for (subname, command) in group.commands
        if subname == name
            return _parse(schema(command), @view(args[2:end]), "$program $subname", false)
        end
    end
    throw(CLIError("unknown command $(repr(name))"))
end

# Reject a second occurrence of an option slot. `name` is the spelling just read;
# a switch set one way and then the other is a conflict rather than a repeat.
function _throw_repeated(spec::FlagSpec, previous, resolved, name)
    previous != resolved &&
        throw(CLIError("option $(spec.long) and $(spec.negated) conflict"))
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
        if !isempty(rest) && startswith(rest, '=') && !takes_value
            throw(CLIError("flag $name does not take a value"))
        end
        if takes_value && !isempty(rest)
            # One leading `=` separates the value, as in `-o=x`; `-o==x` gives `=x`.
            value = startswith(rest, '=') ? SubString(rest, nextind(rest, 1)) : rest
            push!(tokens, "$name=$value")
            break
        end
        push!(tokens, name)
    end
    return tokens
end

const _NEGATIVE_NUMBER = r"^-(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?\z"

function _token_kind(arg::AbstractString, shorts::AbstractDict)
    (!startswith(arg, '-') || arg == "-") && return :value
    arg == "--" && return :stop
    arg in ("-h", "--help") && return :help
    startswith(arg, "--") && return :long
    haskey(shorts, arg[2]) && return :short
    occursin(_NEGATIVE_NUMBER, arg) && return :number
    return :unknown_short
end

# Read the value after a value-taking option from `args[i]`, which must exist as a
# plain value, `-`, or (with `allow_negative`) a negative number.
function _option_value(args, i, spec, name, shorts, options)
    i <= length(args) || throw(CLIError("missing value for $name"))
    arg = args[i]
    kind = _token_kind(arg, shorts)
    kind === :value && return arg
    if kind === :number
        spec.allow_negative && return arg
        throw(CLIError("unexpected argument $arg for $name; use $name=$arg"))
    elseif kind === :unknown_short
        throw(CLIError("unknown option $arg; use $name=$arg to pass it as a value"))
    elseif kind === :long && !haskey(options, first(split(arg, '='; limit = 2)))
        throw(CLIError("unknown option $(first(split(arg, '='; limit = 2)))"))
    end
    throw(CLIError("missing value for $name"))
end

function _allocate_values(schema::CommandSchema)
    values = Vector{Any}(undef, length(schema.specs))
    for (idx, spec) in pairs(schema.specs)
        spec isa FlattenSpec && (values[idx] = _allocate_values(spec.schema))
    end
    return values
end

function _register_options!(options, shorts, values::Vector{Any}, schema::CommandSchema)
    for (idx, spec) in pairs(schema.specs)
        spec isa PositionalSpec && continue
        if spec isa FlattenSpec
            _register_options!(options, shorts, values[idx]::Vector{Any}, spec.schema)
        else
            options[spec.long] = (spec, values, idx, true)
            for alias in spec.aliases
                options[alias] = (spec, values, idx, true)
            end
            isnothing(spec.short) || (shorts[spec.short] = (spec.long, spec isa OptionSpec))
            spec isa FlagSpec && (options[spec.negated] = (spec, values, idx, false))
        end
    end
    return nothing
end

function _walk_tokens!(values, schema::CommandSchema, argv, program, partial::Bool)
    specs = schema.specs
    positional = findall(spec -> spec isa PositionalSpec, specs)
    options = Dict{String, Tuple{Union{OptionSpec, FlagSpec}, Vector{Any}, Int, Bool}}()
    shorts = Dict('h' => ("--help", false))
    _register_options!(options, shorts, values, schema)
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
            return _HelpTarget(schema, string(program), arg != "-h", partial)
        elseif kind === :short
            splice!(args, i, _expand_short(arg, shorts))
            continue
        elseif kind === :long
            pieces = split(arg, '='; limit = 2)
            name = first(pieces)
            entry = get(options, name, nothing)
            isnothing(entry) && throw(CLIError("unknown option $name"))
            spec, target_values, idx, flag_value = entry
            if spec isa FlagSpec
                length(pieces) == 2 && throw(CLIError("flag $name does not take a value"))
                isassigned(target_values, idx) && _throw_repeated(spec, target_values[idx], flag_value, name)
                target_values[idx] = flag_value
            else
                repeated = _is_repeated(spec)
                !repeated && isassigned(target_values, idx) && _throw_repeated(spec, name)
                value = if length(pieces) == 2
                    last(pieces)
                else
                    i += 1
                    _option_value(args, i, spec, name, shorts, options)
                end
                if repeated
                    _push_argument!(target_values, idx, spec, value, name)
                else
                    target_values[idx] = _convert_field_value(spec, spec.type, value, name)
                end
            end
        elseif kind === :unknown_short
            throw(CLIError("unknown option $arg; use -- before a positional starting with -"))
        else
            next_positional <= length(positional) || throw(CLIError("unexpected argument $(repr(arg))"))
            idx = positional[next_positional]
            spec = specs[idx]
            kind === :number && !spec.allow_negative &&
                throw(CLIError("unexpected argument $arg; use -- before a positional starting with -"))
            if _is_repeated(spec)
                _push_argument!(values, idx, spec, arg, _label(spec))
            else
                values[idx] = _convert_field_value(spec, spec.type, arg, _label(spec))
                next_positional += 1
            end
        end
        i += 1
    end
    return nothing
end

# A schema without a type cannot be constructed. `field` names the flattened field
# when the schema is embedded in a parent, whose full parse then needs `partial`.
function _check_constructible(schema::CommandSchema, field::Union{Nothing, Symbol} = nothing)
    if schema.type === Nothing
        isnothing(field) &&
            throw(ArgumentError("cannot construct a command for a CommandSchema with type Nothing; pass partial=true"))
        throw(ArgumentError("cannot construct flattened field $field: its schema has type Nothing; mark that flatten `partial`"))
    end
    for spec in schema.specs
        spec isa FlattenSpec && !spec.partial && _check_constructible(spec.schema, spec.field)
    end
    return nothing
end

# Check required arguments in spec order, without evaluating defaults or constructors.
# A partial flattened child has no required check.
function _check_required(schema::CommandSchema, values::Vector{Any})
    for (idx, spec) in pairs(schema.specs)
        if spec isa FlattenSpec
            spec.partial || _check_required(spec.schema, values[idx]::Vector{Any})
        elseif !isassigned(values, idx) && _is_required(spec)
            throw(CLIError("missing required argument $(_label(spec))"))
        end
    end
    return nothing
end

# Values follow field order when the specs are a permutation of the type's fields, and
# spec order otherwise.
function _construct(schema::CommandSchema{T}, values::Vector{Any}) where {T}
    names = map(spec -> spec.field, schema.specs)
    fields = T isa DataType && isstructtype(T) ? fieldnames(T) : ()
    args = if length(fields) == length(names) && names != fields && issetequal(names, fields)
        Tuple(values[findfirst(==(field), names)] for field in fields)
    else
        Tuple(values)
    end
    applicable(T, args...) ||
        throw(ArgumentError("no constructor of $T accepts the schema fields $(join(names, ", ")): the view has no matching constructor; use partial=true to parse it without constructing $T"))
    return T(args...)
end

function _finalize_full!(schema::CommandSchema, values::Vector{Any})
    for (idx, spec) in pairs(schema.specs)
        if spec isa FlattenSpec
            child = if spec.partial
                _partial_result(spec.schema, values[idx]::Vector{Any})
            else
                _finalize_full!(spec.schema, values[idx]::Vector{Any})
            end
            values[idx] = isnothing(spec.build) ? child : spec.build(child)
        elseif !isassigned(values, idx)
            values[idx] = spec.default()
        end
    end
    return _construct(schema, values)
end

function _parse_schema(schema::CommandSchema, argv, program, partial::Bool = false)
    partial || _check_constructible(schema)
    values = _allocate_values(schema)
    help_target = _walk_tokens!(values, schema, argv, program, partial)
    help_target isa _HelpTarget && return help_target
    partial && return _partial_result(schema, values)
    _check_required(schema, values)
    return _finalize_full!(schema, values)
end
