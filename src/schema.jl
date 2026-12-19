"""
    Arguably.Unset

Singleton type of [`Arguably.unset`](@ref), used as a sentinel for omitted default
values in [`Arguably.OptionSpec`](@ref) and [`Arguably.PositionalSpec`](@ref), and for
omitted arguments in an [`Arguably.Partial`](@ref).
"""
struct Unset end

"""
    Arguably.unset

Sentinel value indicating that no explicit default was supplied to
[`Arguably.OptionSpec`](@ref) or [`Arguably.PositionalSpec`](@ref), allowing
`default=nothing` to be distinguished from an omitted default. It also marks an
argument omitted from an [`Arguably.Partial`](@ref).
"""
const unset = Unset()

abstract type ArgumentSpec end

function _check_completion_hint(hint)
    isnothing(hint) || hint in (:none, :file, :directory) ||
        throw(ArgumentError("invalid completion hint $(repr(hint)); expected :file, :directory, or :none"))
    return hint
end

function _check_delimiter(delimiter, type::Type)
    isnothing(delimiter) && return nothing
    delimiter isa Char ||
        throw(ArgumentError("delimiter must be a single Char such as delimiter=',', got $(repr(delimiter))"))
    type <: AbstractVector ||
        throw(ArgumentError("delimiter is only supported on vector options, got $type"))
    return delimiter
end

function _check_short(short)
    isnothing(short) && return nothing
    short isa Char && isascii(short) && isletter(short) ||
        throw(ArgumentError("short alias must be an ASCII letter such as short='o', got $(repr(short))"))
    return short
end

function _check_long(long, field::Symbol)
    spelling = if isnothing(long)
        _kebab_field(field)
    else
        long isa AbstractString ||
            throw(ArgumentError("long option name must be a string such as long=\"name\", got $(repr(long))"))
        String(long)
    end
    occursin(_NAME_PATTERN, spelling) ||
        throw(ArgumentError("invalid option name: $(repr(spelling))"))
    return "--" * spelling
end

function _check_value_name(value_name)
    isnothing(value_name) && return nothing
    value_name isa AbstractString && !isempty(strip(value_name)) && !occursin(r"[\r\n]", value_name) ||
        throw(ArgumentError("value_name must be a non-empty single-line string, got $(repr(value_name))"))
    return String(value_name)
end

function _resolve_spec_default(::Type{T}, default, required::Bool) where {T}
    default === unset && return _resolve_default(T, required)
    required && throw(ArgumentError("required cannot be combined with a default value"))
    default isa Function && return default
    # Copy vectors so that each parse gets its own instance.
    return default isa AbstractVector ? () -> copy(default) : () -> default
end

struct PositionalSpec{D <: Union{Nothing, Function}, P, V} <: ArgumentSpec
    field::Symbol
    type::Type
    description::String
    default::D
    parser::P
    validate::V
    value_name::Union{Nothing, String}
    hint::Union{Nothing, Symbol}
    allow_negative::Bool
end

"""
    Arguably.PositionalSpec(field::Symbol, type::Type; kwargs...)

Describe a positional CLI argument for [`Arguably.CommandSchema`](@ref).

Keyword arguments mirror [`@positional`](@ref):
- `description::AbstractString = ""`: help text shown in usage output.
- `default = Arguably.unset`: default value or zero-argument default factory; when `unset`,
  `Union{Nothing, T}` defaults to `nothing`, `AbstractVector{T}` defaults to an empty
  vector, and other types are required. Vector defaults are copied on each parse. Other
  mutable defaults need a zero-argument factory. Any `Function` is called as a factory,
  so wrap a function-valued default as `() -> f`.
- `required::Bool = false`: require at least one element for `AbstractVector{T}` fields.
- `parser = nothing`: custom `text -> value` parser overriding [`Arguably.parse_value`](@ref).
- `validate = nothing`: predicate `value -> Bool` checked after conversion.
- `value_name = nothing`: placeholder string shown in help output.
- `hint = nothing`: shell completion hint (`:file`, `:directory`, or `:none`).
- `allow_negative::Bool = false`: accept negative numbers without `--`.
"""
function PositionalSpec(
        field::Symbol,
        type::Type;
        description::AbstractString = "",
        default = unset,
        required::Bool = false,
        parser::P = nothing,
        validate::V = nothing,
        value_name = nothing,
        hint = nothing,
        allow_negative::Bool = false,
    ) where {P, V}
    resolved_default = _resolve_spec_default(type, default, required)
    return PositionalSpec{typeof(resolved_default), P, V}(
        field,
        type,
        String(description),
        resolved_default,
        parser,
        validate,
        _check_value_name(value_name),
        _check_completion_hint(hint),
        allow_negative,
    )
end

struct OptionSpec{D <: Union{Nothing, Function}, P, V} <: ArgumentSpec
    field::Symbol
    type::Type
    long::String
    aliases::Tuple{Vararg{String}}
    short::Union{Nothing, Char}
    description::String
    default::D
    parser::P
    validate::V
    value_name::Union{Nothing, String}
    hidden::Bool
    hint::Union{Nothing, Symbol}
    delimiter::Union{Nothing, Char}
    allow_negative::Bool
end

struct FlagSpec{D <: Function} <: ArgumentSpec
    field::Symbol
    long::String
    negated::String
    aliases::Tuple{Vararg{String}}
    short::Union{Nothing, Char}
    description::String
    default::D
    hidden::Bool
end

_kebab_field(field::Symbol) = replace(string(field), '_' => '-')
_negated_long(long::AbstractString) = "--no-" * chopprefix(long, "--")

function _normalize_aliases(aliases)
    aliases isa Union{Tuple, AbstractVector} ||
        throw(ArgumentError("aliases must be a tuple or vector of strings, got $(repr(aliases))"))
    normalized = String[]
    for raw in aliases
        raw isa AbstractString ||
            throw(ArgumentError("alias must be a string, got $(repr(raw))"))
        name = String(raw)
        occursin(_NAME_PATTERN, name) ||
            throw(ArgumentError("invalid option alias: $(repr(name))"))
        option = "--" * name
        option in normalized &&
            throw(ArgumentError("duplicate or reserved option $option"))
        push!(normalized, option)
    end
    return Tuple(normalized)
end

"""
    Arguably.OptionSpec(field::Symbol, type::Type; kwargs...)

Describe a named `--option` CLI argument for [`Arguably.CommandSchema`](@ref).
Fields of exact type `Bool` are converted to Boolean switches (`--name` / `--no-name`)
when added to a `CommandSchema`.

Keyword arguments mirror [`@option`](@ref):
- `description::AbstractString = ""`: help text shown in usage output.
- `default = Arguably.unset`: default value or zero-argument default factory; when `unset`,
  `Union{Nothing, T}` defaults to `nothing`, `AbstractVector{T}` defaults to an empty
  vector, and other types are required. Vector defaults are copied on each parse. Other
  mutable defaults need a zero-argument factory. Any `Function` is called as a factory,
  so wrap a function-valued default as `() -> f`. Exact `Bool` fields default to `false`.
- `required::Bool = false`: require at least one occurrence for `AbstractVector{T}` fields.
- `short = nothing`: single ASCII letter short alias (such as `'v'`); `'h'` is reserved
  for help.
- `long = nothing`: bare long option name without `--` (defaults to kebab-case of `field`).
- `aliases = ()`: tuple or vector of bare long alias names without `--`.
- `parser = nothing`: custom `text -> value` parser overriding [`Arguably.parse_value`](@ref).
- `validate = nothing`: predicate `value -> Bool` checked after conversion.
- `value_name = nothing`: placeholder string shown in help output.
- `hidden::Bool = false`: omit from help and shell completion.
- `hint = nothing`: shell completion hint (`:file`, `:directory`, or `:none`).
- `delimiter = nothing`: single `Char` used to split each supplied value on vector options.
- `allow_negative::Bool = false`: accept negative numbers without `--`.
"""
function OptionSpec(
        field::Symbol,
        type::Type;
        description::AbstractString = "",
        default = unset,
        required::Bool = false,
        short = nothing,
        long = nothing,
        aliases = (),
        parser::P = nothing,
        validate::V = nothing,
        value_name = nothing,
        hidden::Bool = false,
        hint = nothing,
        delimiter = nothing,
        allow_negative::Bool = false,
    ) where {P, V}
    resolved_default = _resolve_spec_default(type, default, required)
    checked_short = _check_short(short)
    checked_long = _check_long(long, field)
    return OptionSpec{typeof(resolved_default), P, V}(
        field,
        type,
        checked_long,
        _normalize_aliases(aliases),
        checked_short,
        String(description),
        resolved_default,
        parser,
        validate,
        _check_value_name(value_name),
        hidden,
        _check_completion_hint(hint),
        _check_delimiter(delimiter, type),
        allow_negative,
    )
end

function FlagSpec(spec::OptionSpec)
    isnothing(spec.parser) || throw(ArgumentError("Boolean switches cannot have a custom parser"))
    isnothing(spec.validate) || throw(ArgumentError("Boolean switches cannot have a validation predicate"))
    isnothing(spec.value_name) || throw(ArgumentError("Boolean switches cannot have a value_name"))
    isnothing(spec.hint) || throw(ArgumentError("Boolean switches cannot have a completion hint"))
    spec.allow_negative && throw(ArgumentError("Boolean switches cannot allow negative numbers"))
    default = something(spec.default, () -> false)
    return FlagSpec(
        spec.field,
        spec.long,
        _negated_long(spec.long),
        spec.aliases,
        spec.short,
        spec.description,
        default,
        spec.hidden,
    )
end

_label(spec::PositionalSpec) = string(spec.field)
_label(spec::Union{OptionSpec, FlagSpec}) = spec.long

_is_repeated(::ArgumentSpec) = false
_is_repeated(spec::Union{PositionalSpec, OptionSpec}) = spec.type <: AbstractVector

_is_required(spec::PositionalSpec) = isnothing(spec.default)
_is_required(spec::OptionSpec) = isnothing(spec.default)
_is_required(::FlagSpec) = false

function _collect_option_spellings!(option_names::Set{String}, spec::Union{OptionSpec, FlagSpec})
    spellings = spec isa FlagSpec ? (spec.long, spec.aliases..., spec.negated) : (spec.long, spec.aliases...)
    isnothing(spec.short) || (spellings = (spellings..., "-$(spec.short)"))
    for option in spellings
        option in option_names && throw(ArgumentError("duplicate or reserved option $option"))
        push!(option_names, option)
    end
    return option_names
end

abstract type CLISchema end

"""
    Arguably.CommandSchema(type::Type, specs; description="")
    Arguably.CommandSchema(specs; description="")

Construct a validated command schema from a tuple or vector of
[`Arguably.PositionalSpec`](@ref), [`Arguably.OptionSpec`](@ref), and
[`Arguably.FlattenSpec`](@ref) values.
When `type` is omitted, it defaults to `Nothing`. An empty `description` falls back to
the docstring of `type`.

A full parse constructs `type` by calling it with one value per spec, in spec order. When
the spec fields are a permutation of `fieldnames(type)`, the values are passed in field
order instead, so spec order only controls help order. Otherwise (a subset view, or
differently named specs for a custom constructor) a constructor must accept the values in
spec order, and an `ArgumentError` is thrown if none does. A schema without a type can only
be parsed with `partial=true`, or embedded through a partial
[`Arguably.FlattenSpec`](@ref).

Bind a schema in a `const` and return it from [`Arguably.schema`](@ref) so
repeated lookups do not rebuild or revalidate it on every call.
"""
struct CommandSchema{T, S <: Tuple{Vararg{ArgumentSpec}}} <: CLISchema
    type::Type{T}
    specs::S
    description::String

    function CommandSchema(
            type::Type{T},
            specs::Tuple{Vararg{ArgumentSpec}},
            description::String,
        ) where {T}
        resolved = map(specs) do spec
            return spec isa OptionSpec && spec.type === Bool ? FlagSpec(spec) : spec
        end
        fields = Set{Symbol}()
        repeated = false
        optional = false
        option_names = Set(["--help", "-h"])
        for spec in resolved
            spec.field in fields && throw(ArgumentError("duplicate field: $(spec.field)"))
            push!(fields, spec.field)
            if spec isa PositionalSpec
                repeated && throw(ArgumentError("only the last positional argument may be a vector"))
                if _is_required(spec)
                    optional && throw(ArgumentError("required positional argument $(spec.field) cannot follow an optional positional argument"))
                else
                    optional = true
                end
                repeated = _is_repeated(spec)
            else
                _collect_option_spellings!(option_names, spec)
            end
        end
        return new{T, typeof(resolved)}(type, resolved, description)
    end
end

function CommandSchema(
        type::Type{T},
        specs::Union{Tuple, AbstractVector};
        description::AbstractString = "",
    ) where {T}
    spec_tuple = Tuple(specs)
    all(spec -> spec isa ArgumentSpec, spec_tuple) ||
        throw(ArgumentError("CommandSchema specs must be PositionalSpec, OptionSpec, or FlattenSpec values"))
    return CommandSchema(type, spec_tuple, String(description))
end

function CommandSchema(
        specs::Union{Tuple, AbstractVector};
        description::AbstractString = "",
    )
    return CommandSchema(Nothing, specs; description)
end

struct FlattenSpec{S <: CommandSchema, B} <: ArgumentSpec
    field::Symbol
    schema::S
    partial::Bool
    build::B
end

"""
    Arguably.FlattenSpec(field::Symbol, child::Union{Type, CommandSchema}; partial::Bool = false, build = nothing)

Embed the options of a child [`Arguably.CommandSchema`](@ref) (or a type with an
[`Arguably.schema`](@ref) method) into a parent [`Arguably.CommandSchema`](@ref) under
`field`.

The child schema must contain only options (no [`Arguably.PositionalSpec`](@ref)s or
subcommand groups), though it may itself flatten further option-only schemas. Its option
spellings must not collide with the parent or other flattened schemas.

Keyword arguments mirror [`@flatten`](@ref):
- `partial::Bool = false`: when `true`, always parse the child as an
  [`Arguably.Partial`](@ref) even during a full parse of the parent. With `partial=true`
  on the parent, every child becomes a `Partial` and `build` is not called.
- `build = nothing`: optional callable applied to the parsed child value (or
  `Partial` when `partial=true`) before constructing the parent command.

A flattened child with `partial=true` and no `build` is passed to the parent constructor as
an [`Arguably.Partial`](@ref), so the parent field must be able to hold one.
"""
function FlattenSpec(
        field::Symbol,
        child::Union{Type, CommandSchema};
        partial::Bool = false,
        build::B = nothing,
    ) where {B}
    resolved_schema = child isa CommandSchema ? child : schema(child)
    resolved_schema isa CommandSchema ||
        throw(ArgumentError("flattened child must be a CommandSchema or @command type, got $(typeof(resolved_schema))"))
    _validate_option_only(resolved_schema)
    return FlattenSpec{typeof(resolved_schema), B}(field, resolved_schema, partial, build)
end

function _validate_option_only(s::CommandSchema)
    for spec in s.specs
        spec isa PositionalSpec &&
            throw(ArgumentError("flattened child schema cannot contain positional arguments"))
        spec isa FlattenSpec && _validate_option_only(spec.schema)
    end
    return s
end

function _collect_option_spellings!(option_names::Set{String}, spec::FlattenSpec)
    for child_spec in spec.schema.specs
        _collect_option_spellings!(option_names, child_spec)
    end
    return option_names
end

struct GroupSchema{T, C <: Tuple{Vararg{Pair{String, <:Type}}}} <: CLISchema
    type::Type{T}
    commands::C
end

"""
    Arguably.schema(::Type{T})

Return the [`Arguably.CommandSchema`](@ref) (or subcommand group schema)
associated with `T`.

To attach a programmatic schema to a type you own, bind the
[`Arguably.CommandSchema`](@ref) in a `const` and define a method returning it:

```julia
const _LOGGING_SCHEMA = Arguably.CommandSchema(Logging, (...))
Arguably.schema(::Type{Logging}) = _LOGGING_SCHEMA
```
"""
schema(::Type{T}) where {T} =
    throw(ArgumentError("$T was not declared with @command; define Arguably.schema(::Type{$T}) to attach a CommandSchema"))

function command_spec(::Type{T}) where {T}
    s = schema(T)
    s isa CommandSchema ||
        throw(ArgumentError("$T was not declared with @command; define Arguably.schema(::Type{$T}) to return a CommandSchema"))
    return s.specs
end

subcommands(::Type{T}) where {T} = nothing
_is_command(value) = false

# `\z` rather than `$`, which would also match before a trailing newline.
const _NAME_PATTERN = r"^[a-zA-Z0-9][a-zA-Z0-9-]*\z"

function _kebab_case(name::Symbol)
    s = replace(string(name), '_' => '-')
    s = replace(s, r"([A-Z]+)([A-Z][a-z])" => s"\1-\2")
    s = replace(s, r"([a-z0-9])([A-Z])" => s"\1-\2")
    return lowercase(s)
end

# A vector field defaults to an empty vector unless marked `required`, and a
# nullable scalar `Union{Nothing, T}` (excluding `Any` and `Nothing`) defaults
# to `nothing`. This runs in the `OptionSpec` and `PositionalSpec` constructors.
function _implicit_default(T::Type)
    inner = Base.nonnothingtype(T)
    inner === Union{} && return nothing
    inner === T && return nothing
    return () -> nothing
end
_implicit_default(::Type{V}) where {V <: AbstractVector} = () -> eltype(V)[]

function _resolve_default(::Type{T}, required::Bool) where {T}
    if required
        T <: AbstractVector ||
            throw(ArgumentError("required is only supported on vector fields, got $T"))
        return nothing
    end
    return _implicit_default(T)
end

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
rendered help message: the compact form for `-h`, and the long form for
`--help` and for a group invoked with no arguments.
"""
struct HelpRequested <: Exception
    text::String
end
Base.showerror(io::IO, err::HelpRequested) = print(io, err.text)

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
`parse_value` still controls what is accepted. Fields with a custom `parser`
omit type-level choices from help, completion, and diagnostics. Help prints
the names in `[possible values: ...]`. A value's own description is not
available: `choices` returns names only, so help does not render clap's
per-value `Possible values:` list.
"""
function choices(T::Type)
    inner = Base.nonnothingtype(T)
    inner === Union{} && return ()
    inner === T && return ()
    return choices(inner)
end
choices(::Type{T}) where {T <: Enum} = isconcretetype(T) ? map(string, instances(T)) : ()

# An `AbstractVector{T}` argument is repeatable and lists the choices of `T`.
choices(::Type{V}) where {V <: AbstractVector} = choices(eltype(V))

_field_choices(T::Type, parser) = isnothing(parser) ? choices(T) : ()
_field_choices(spec) = _field_choices(spec.type, spec.parser)

_format_choices(accepted) = join(map(repr, accepted), ", ")

# The type a value is parsed as: an optional `Union{Nothing, T}` field takes a `T`.
function _value_type(T::Type)
    inner = Base.nonnothingtype(T)
    return inner === Union{} ? T : inner
end

"""
    Arguably.parse_value(T, text)

Convert one argument to type `T`. Julia enums accept exact member names, not
integer codes. A `Union{Nothing, T}` field parses its value as `T` and defaults
to `nothing` when no default is given. Other types fall back to `Base.parse`;
extend this function for your own types when that is not suitable.

Throw an `ArgumentError` (or a [`Arguably.CLIError`](@ref)) to reject the text;
it is reported as an invalid value. A type with neither a `parse_value` nor a
`Base.parse` method raises a `MethodError`, since that is a mistake in the
command definition rather than in the user's input.
"""
parse_value(::Type{String}, text::AbstractString) = String(text)
parse_value(::Type{Symbol}, text::AbstractString) = Symbol(text)

function parse_value(::Type{Char}, text::AbstractString)
    length(text) == 1 || throw(ArgumentError("expected a single character"))
    return only(text)
end

function parse_value(::Type{T}, text::AbstractString) where {T}
    inner = Base.nonnothingtype(T)
    if inner !== T && inner !== Union{}
        return parse_value(inner, text)
    end
    return _parse_with_base(T, text)
end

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
