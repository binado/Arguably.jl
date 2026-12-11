struct ArgumentSpec
    field::Symbol
    kind::Symbol
    description::String
    default::Union{Nothing, Function}
    short::Union{Nothing, Char}
end

command_spec(::Type{T}) where {T} = throw(ArgumentError("$T was not declared with @command"))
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

function _subcommand_entry(::Type{T}) where {T}
    command_spec(T)
    subname = _kebab_case(nameof(T))
    occursin(_NAME_PATTERN, subname) || throw(
        ArgumentError(
            "invalid subcommand name $(repr(subname)) derived from $(nameof(T)); " *
                "pass \"name\" => $(nameof(T)) to choose one"
        )
    )
    return subname => T
end

function _subcommand_entry(name::AbstractString, ::Type{T}) where {T}
    command_spec(T)
    subname = String(name)
    occursin(_NAME_PATTERN, subname) ||
        throw(ArgumentError("invalid subcommand name: $(repr(subname))"))
    return subname => T
end

_subcommand_entry(other) =
    throw(ArgumentError("subcommand must be a @command type, got $(repr(other))"))
_subcommand_entry(name, other) =
    throw(ArgumentError("subcommand override must be a String => @command type pair"))

function _build_subcommands(entries::Pair{String, DataType}...)
    seen = Set{String}()
    for (name, _) in entries
        name in seen && throw(ArgumentError("duplicate subcommand: $name"))
        push!(seen, name)
    end
    return entries
end

# Declaring a group over an existing binding would silently replace it, for example
# when the group name is left out of `@subcommands Sync Status`.
# Other names that are only visible through `using`, such as `Base.Text`, are allowed.
# On Julia 1.11, looking up such a name imports it and blocks the declaration, so
# only the module's own definitions are checked there.
function _check_group_name(mod::Module, name::Symbol)
    own = name in names(mod; all = true)
    (own || VERSION >= v"1.12") && isdefined(mod, name) || return nothing
    value = getglobal(mod, name)
    value isa Type && !isnothing(subcommands(value)) && return nothing
    own || _is_command(value) || return nothing
    throw(ArgumentError("$name is already defined; @subcommands needs a new name for the group"))
end

# A repeatable option defaults to an empty vector; other fields have no default.
# The field type is only known once the declaration is evaluated, so this is
# called from the generated `command_spec` method.
_implicit_default(::Type) = nothing
_implicit_default(::Type{V}) where {V <: AbstractVector} = () -> eltype(V)[]

const _FIELD_MARKERS = (positional = Symbol("@positional"), option = Symbol("@option"), flag = Symbol("@flag"))

# `@command` reads the field markers from the unexpanded struct body, so these
# macros only run when a marker is used on its own. They exist so that the markers
# are documented, resolvable by tooling, and fail with a clear message.
_misplaced_marker(marker) =
    throw(ArgumentError("$marker can only mark a field inside an @command struct"))

"""
    @positional name::Type

Mark a required positional argument inside an [`@command`](@ref) struct. Positionals
are read in declaration order and cannot have defaults.
"""
macro positional(args...)
    return _misplaced_marker("@positional")
end

"""
    @option name::Type
    @option name::Type = default
    @option name::Type = default short='n'

Mark a named `--name value` argument inside an [`@command`](@ref) struct. Underscores
in `name` become hyphens. The option is required unless a default is given; the
default expression is evaluated on each parse where the option is absent.
Giving the option more than once is an error; the last value does not win.

The exception is an option whose type is an `AbstractVector{T}`, which may be
repeated: each `--name value` parses `value` as `T` and appends it, replacing the
default. Without an explicit default, it defaults to an empty vector.

A trailing `short='n'` also accepts `-n value` and `-nvalue`. The alias must be an
ASCII letter other than `h`, and unique within the command.
"""
macro option(args...)
    return _misplaced_marker("@option")
end

"""
    @flag name::Bool
    @flag name::Bool = default
    @flag name::Bool = default short='n'

Mark a Boolean switch inside an [`@command`](@ref) struct, set with `--name` and
cleared with `--no-name`. The default is `false` unless specified.

Each flag may be given at most once. Combining `--name` with `--no-name`, in either
order, is reported as a conflict, and repeating either spelling is reported as given
twice. Arguably deliberately does not let the last occurrence win.

A trailing `short='n'` also sets the flag with `-n`; there is no short form that
clears it. Short flags can be bundled, as in `-nq`, and the last letter of a bundle
may be an option that takes a value. The alias must be an ASCII letter other than
`h`, and unique within the command.
"""
macro flag(args...)
    return _misplaced_marker("@flag")
end

# Accept `@option` as well as the qualified `Arguably.@option`.
_marker_name(marker::Symbol) = marker
_marker_name(marker::GlobalRef) = marker.name
_marker_name(marker::Expr) =
    marker.head === :. && length(marker.args) == 2 && marker.args[2] isa QuoteNode ?
    marker.args[2].value : nothing
_marker_name(marker) = nothing

# Read the trailing `short='x'` setting of a field declaration.
function _short_alias(kind, settings)
    short = nothing
    for setting in settings
        setting isa Expr && setting.head === :(=) && length(setting.args) == 2 &&
            setting.args[1] === :short || throw(ArgumentError("unknown field setting: $setting"))
        kind === :positional && throw(ArgumentError("positional arguments cannot have a short alias"))
        isnothing(short) || throw(ArgumentError("short alias given twice"))
        short = setting.args[2]
        short isa Char && isascii(short) && isletter(short) ||
            throw(ArgumentError("short alias must be an ASCII letter such as short='o', got $(repr(short))"))
    end
    return short
end

"""
    @command struct Name ... end

Declare a command whose fields are marked with one of the following:
- [`@positional`](@ref): required positional (in declaration order);
- [`@option`](@ref): named value (required unless a default is supplied);
- [`@flag`](@ref): Boolean switch with a default of false unless specified.

A string immediately above a declaration becomes its CLI help text. Options and
flags accept a trailing `short='x'` setting for a one-letter alias.
"""
macro command(definition)
    definition isa Expr && definition.head === :struct ||
        throw(ArgumentError("@command expects a plain struct definition"))
    _, name, body = definition.args
    name isa Symbol || throw(ArgumentError("@command requires a non-parametric struct"))
    fields = Expr(:block)
    specs = Expr(:tuple)
    names = Set{Symbol}()
    option_names = Set(["--help", "-h"])
    description = ""
    for item in body.args
        if item isa LineNumberNode
            push!(fields.args, item)
            continue
        elseif item isa String
            isempty(description) || throw(ArgumentError("consecutive field descriptions"))
            description = item
            continue
        elseif item isa Expr && item.head === :macrocall &&
                (item.args[1] === Symbol("@doc") || item.args[1] === GlobalRef(Core, Symbol("@doc"))) &&
                length(item.args) == 4 && item.args[3] isa String
            isempty(description) || throw(ArgumentError("consecutive field descriptions"))
            description, item = item.args[3], item.args[4]
        end

        item isa Expr && item.head === :macrocall && length(item.args) >= 3 ||
            throw(ArgumentError("use @positional, @option or @flag for each field"))
        marker, _, declaration, settings... = item.args
        kind = findfirst(==(_marker_name(marker)), _FIELD_MARKERS)
        isnothing(kind) && throw(ArgumentError("unknown field marker: $marker"))
        short = _short_alias(kind, settings)
        has_default = declaration isa Expr && declaration.head === :(=)
        field = has_default ? declaration.args[1] : declaration
        field isa Expr && field.head === :(::) && length(field.args) == 2 &&
            field.args[1] isa Symbol || throw(ArgumentError("command fields need an explicit type"))
        field_name, field_type = field.args
        field_name in names && throw(ArgumentError("duplicate field: $field_name"))
        push!(names, field_name)
        kind === :flag && field_type !== :Bool && field_type !== GlobalRef(Core, :Bool) &&
            throw(ArgumentError("@flag requires a Bool field"))
        kind === :positional && has_default &&
            throw(ArgumentError("positional defaults are not supported"))
        if kind !== :positional
            spelling = replace(string(field_name), '_' => '-')
            occursin(_NAME_PATTERN, spelling) ||
                throw(ArgumentError("invalid option name: $field_name"))
            spellings = kind === :flag ? ("--$spelling", "--no-$spelling") : ("--$spelling",)
            isnothing(short) || (spellings = (spellings..., "-$short"))
            for option in spellings
                option in option_names && throw(ArgumentError("duplicate or reserved option $option"))
                push!(option_names, option)
            end
        end

        default = if has_default
            :(() -> $(declaration.args[2]))
        elseif kind === :flag
            :(() -> false)
        elseif kind === :option
            :($(GlobalRef(@__MODULE__, :_implicit_default))($field_type))
        else
            nothing
        end
        push!(fields.args, field)
        push!(
            specs.args, :(
                $(GlobalRef(@__MODULE__, :ArgumentSpec))(
                    $(QuoteNode(field_name)), $(QuoteNode(kind)), $description, $default, $short,
                )
            )
        )
        description = ""
    end
    isempty(description) || throw(ArgumentError("unused field description"))
    new_struct = Expr(:struct, definition.args[1], name, fields)
    spec_fn = GlobalRef(@__MODULE__, :command_spec)
    is_command_fn = GlobalRef(@__MODULE__, :_is_command)
    return esc(
        quote
            Base.@__doc__ $new_struct
            $spec_fn(::Type{$name}) = $specs
            $is_command_fn(::Type{$name}) = true
        end
    )
end

"""
    @subcommands Group Cmd1 Cmd2 ...
    @subcommands Group Cmd1 "alias" => Cmd2

Declare a nominal subcommand group referencing existing `@command` structs in
help order. Default subcommand names are derived in kebab-case from each type
name; pass `"name" => Type` to override one. Names must consist of ASCII letters,
digits and hyphens, and start with a letter or digit.

`Group` must be a new name or an existing group. It only identifies the set of
commands: they do not subtype it, and `Arguably.parse(Group, argv)` returns the command
itself. Handlers therefore need methods for the command types, not for `Group`.

A string immediately above `@subcommands` becomes the group's CLI help summary.
"""
macro subcommands(name, commands...)
    name isa Symbol || throw(ArgumentError("@subcommands requires a plain type name"))
    isempty(commands) && throw(ArgumentError("@subcommands requires at least one command"))
    entry_fn = GlobalRef(@__MODULE__, :_subcommand_entry)
    entries = Any[]
    for item in commands
        if item isa Expr && item.head === :call && item.args[1] === :(=>) && length(item.args) == 3
            push!(entries, :($entry_fn($(item.args[2]), $(item.args[3]))))
        else
            push!(entries, :($entry_fn($item)))
        end
    end
    check_fn = GlobalRef(@__MODULE__, :_check_group_name)
    build_fn = GlobalRef(@__MODULE__, :_build_subcommands)
    subcommands_fn = GlobalRef(@__MODULE__, :subcommands)
    specs = gensym(:subcommands)
    return esc(
        quote
            $check_fn($__module__, $(QuoteNode(name)))
            # Evaluate the arguments once, and validate them before declaring the group.
            # A `const` because `abstract type` is not allowed inside a `let` block.
            const $specs = $build_fn($(entries...))
            Base.@__doc__ abstract type $name end
            $subcommands_fn(::Type{$name}) = $specs
        end
    )
end
