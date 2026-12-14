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

function _build_subcommands(entries::Pair{String, <:Type}...)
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

const _FIELD_MARKERS = (positional = Symbol("@positional"), option = Symbol("@option"), flag = Symbol("@flag"))

# `@command` reads the field markers from the unexpanded struct body, so these
# macros only run when a marker is used on its own. They exist so that the markers
# are documented, resolvable by tooling, and fail with a clear message.
_misplaced_marker(marker) =
    throw(ArgumentError("$marker can only mark a field inside an @command struct"))

"""
    @positional name::Type
    @positional name::Type = default

Mark a positional argument inside an [`@command`](@ref) struct. Positionals are
read in declaration order and are required unless a default is given or the
field type is `Union{Nothing, T}` (which defaults to `nothing`). Optional
positionals must follow all required positionals. The last positional may have
type `AbstractVector{T}` to collect one or more values parsed as `T`.
"""
macro positional(args...)
    return _misplaced_marker("@positional")
end

"""
    @option name::Type
    @option name::Type = default
    @option name::Type = default short='n'

Mark a named `--name value` argument inside an [`@command`](@ref) struct. Underscores
in `name` become hyphens. The option is required unless a default is given or
the field type is `Union{Nothing, T}` (which defaults to `nothing`); the default
expression is evaluated on each parse where the option is absent. Giving the
option more than once is an error; the last value does not win.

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
cleared with `--no-name`. The default is `false` unless specified. The positive
spelling also accepts an attached Boolean value (`--name=true`, `--name=false`,
`--name=1`, `--name=0`), while `--name` never consumes the following argument and
`--no-name` does not take a value.

Each flag may be given at most once. Giving opposite values (such as `--name` with
`--no-name`, or `--name --name=false`) is reported as a conflict, and repeating the
same effective value is reported as given twice. Arguably deliberately does not
let the last occurrence win.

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

# Parse one trailing field setting as `(name, has_value, value)`.
function _parse_field_setting(setting)
    setting isa Symbol && return (setting, false, nothing)
    setting isa Expr && setting.head === :(=) && length(setting.args) == 2 &&
        setting.args[1] isa Symbol && return (setting.args[1], true, setting.args[2])
    throw(ArgumentError("malformed field setting: $setting"))
end

# Read trailing field attributes from a field declaration.
function _field_attributes(kind, settings)
    short = nothing
    for setting in settings
        name, has_value, value = _parse_field_setting(setting)
        if name === :short
            kind === :positional && throw(ArgumentError("positional arguments cannot have a short alias"))
            has_value || throw(ArgumentError("short alias requires a value such as short='o'"))
            isnothing(short) || throw(ArgumentError("short alias given twice"))
            value isa Char && isascii(value) && isletter(value) ||
                throw(ArgumentError("short alias must be an ASCII letter such as short='o', got $(repr(value))"))
            short = value
        else
            throw(ArgumentError("unknown field setting: $setting"))
        end
    end
    return (; short)
end

"""
    @command struct Name ... end
    @command function name(arg::Type; option::Type = default) ... end

Declare a command whose fields are marked with one of the following:
- [`@positional`](@ref): positional argument (in declaration order; required unless a default is given or the type is `Union{Nothing, T}`);
- [`@option`](@ref): named value (required unless a default is supplied or the type is `Union{Nothing, T}`);
- [`@flag`](@ref): Boolean switch with a default of false unless specified.

A string immediately above a declaration becomes its CLI help text. Options and
flags accept a trailing `short='x'` setting for a one-letter alias.

The function form generates a command type (e.g. `sync_files` becomes `SyncFiles`)
and a method that forwards an instance to the original function. Pass both to
`Arguably.main(sync_files, SyncFiles, args)`. All parameters need explicit types.
Positional parameters may have defaults or use `Union{Nothing, T}`; optional
positionals must follow required ones. Keywords become options, except that
`Bool` keywords become flags. Defaults follow the struct rules and cannot depend
on other arguments. Use the struct form for field descriptions and short aliases.
"""
macro command(definition)
    if Meta.isexpr(definition, :function)
        return _function_command(definition, __source__)
    end
    Meta.isexpr(definition, :struct) ||
        throw(ArgumentError("@command expects a plain struct or function definition"))
    return _struct_command(definition)
end

function _function_command(definition, source)
    signature = definition.args[1]
    Meta.isexpr(signature, :call) && signature.args[1] isa Symbol ||
        throw(ArgumentError("@command requires a plain function signature"))
    fn, positionals... = signature.args
    name = Symbol(join(uppercasefirst.(split(string(fn), '_'))))
    name === fn && throw(ArgumentError("function name must differ from generated command type $name"))
    keywords = !isempty(positionals) && Meta.isexpr(first(positionals), :parameters) ? popfirst!(positionals).args : ()

    fields = Expr(:block)
    cmd = gensym(:cmd)
    call = Expr(:call, fn, Expr(:parameters))
    for (is_keyword, parameters) in ((false, positionals), (true, keywords))
        for arg in parameters
            has_default = Meta.isexpr(arg, :kw)
            field = has_default ? arg.args[1] : arg
            Meta.isexpr(field, :(::), 2) && field.args[1] isa Symbol ||
                throw(ArgumentError("command parameters need a name and explicit type"))
            key = field.args[1]
            kind = is_keyword ? :option : :positional
            declaration = has_default ? Expr(:(=), field, arg.args[2]) : field
            push!(fields.args, Expr(:macrocall, _FIELD_MARKERS[kind], source, declaration))
            value = :($cmd.$key)
            if is_keyword
                push!(call.args[2].args, Expr(:kw, key, value))
            else
                push!(call.args, value)
            end
        end
    end
    command = _struct_command(Expr(:struct, false, name, fields), :_function_schema)
    return quote
        $command
        Base.@__doc__ $(esc(definition))
        $(esc(:($fn($cmd::$name) = $call)))
    end
end

# Only function keywords infer flags. Wait for fieldtype to resolve aliases and
# qualified names, then check the extra spelling introduced by each flag.
function _function_schema(T, specs)
    resolved = map(specs) do spec
        spec isa OptionSpec && spec.type === Bool || return spec
        default = something(spec.default, () -> false)
        flag = FlagSpec(spec.field, spec.description, default, spec.short)
        any(other -> other isa OptionSpec && other.long == flag.negated, specs) &&
            throw(ArgumentError("duplicate or reserved option $(flag.negated)"))
        return flag
    end
    return CommandSchema(T, resolved)
end

function _struct_command(definition, schema_ctor = :CommandSchema)
    _, name, body = definition.args
    name isa Symbol || throw(ArgumentError("@command requires a non-parametric struct"))
    fields = Expr(:block)
    specs = Expr(:tuple)
    names = Set{Symbol}()
    option_names = Set(["--help", "-h"])
    description = ""
    field_idx = 0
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
        attrs = _field_attributes(kind, settings)
        short = attrs.short
        has_default = declaration isa Expr && declaration.head === :(=)
        field = has_default ? declaration.args[1] : declaration
        field isa Expr && field.head === :(::) && length(field.args) == 2 &&
            field.args[1] isa Symbol || throw(ArgumentError("command fields need an explicit type"))
        field_name, field_type = field.args
        field_name in names && throw(ArgumentError("duplicate field: $field_name"))
        push!(names, field_name)
        kind === :flag && field_type !== :Bool && field_type !== GlobalRef(Core, :Bool) &&
            throw(ArgumentError("@flag requires a Bool field"))
        if kind !== :positional
            spelling = _kebab_field(field_name)
            occursin(_NAME_PATTERN, spelling) ||
                throw(ArgumentError("invalid option name: $field_name"))
            spellings = kind === :flag ?
                (_option_name(field_name), _negated_option_name(field_name)) :
                (_option_name(field_name),)
            isnothing(short) || (spellings = (spellings..., "-$short"))
            for option in spellings
                option in option_names && throw(ArgumentError("duplicate or reserved option $option"))
                push!(option_names, option)
            end
        end

        field_idx += 1
        push!(fields.args, field)
        type_expr = :(fieldtype($name, $field_idx))
        spec_expr = if kind === :positional
            default = has_default ?
                :(() -> $(declaration.args[2])) :
                :($(GlobalRef(@__MODULE__, :_implicit_positional_default))($type_expr))
            :($(GlobalRef(@__MODULE__, :PositionalSpec))($(QuoteNode(field_name)), $type_expr, $description, $default))
        elseif kind === :flag
            default = has_default ? :(() -> $(declaration.args[2])) : :(() -> false)
            :($(GlobalRef(@__MODULE__, :FlagSpec))($(QuoteNode(field_name)), $description, $default, $short))
        else
            default = has_default ?
                :(() -> $(declaration.args[2])) :
                :($(GlobalRef(@__MODULE__, :_implicit_default))($type_expr))
            :($(GlobalRef(@__MODULE__, :OptionSpec))($(QuoteNode(field_name)), $type_expr, $description, $default, $short))
        end
        push!(specs.args, spec_expr)
        description = ""
    end
    isempty(description) || throw(ArgumentError("unused field description"))
    new_struct = Expr(:struct, definition.args[1], name, fields)
    command_schema_ctor = GlobalRef(@__MODULE__, schema_ctor)
    schema_fn = GlobalRef(@__MODULE__, :_schema)
    is_command_fn = GlobalRef(@__MODULE__, :_is_command)
    schema_sym = gensym(:command_schema)
    return esc(
        quote
            Base.@__doc__ $new_struct
            const $schema_sym = $command_schema_ctor($name, $specs)
            $schema_fn(::Type{$name}) = $schema_sym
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
    group_schema_ctor = GlobalRef(@__MODULE__, :GroupSchema)
    schema_fn = GlobalRef(@__MODULE__, :_schema)
    subcommands_fn = GlobalRef(@__MODULE__, :subcommands)
    specs = gensym(:subcommands)
    schema_sym = gensym(:group_schema)
    return esc(
        quote
            $check_fn($__module__, $(QuoteNode(name)))
            # Evaluate the arguments once, and validate them before declaring the group.
            # A `const` because `abstract type` is not allowed inside a `let` block.
            const $specs = $build_fn($(entries...))
            Base.@__doc__ abstract type $name end
            const $schema_sym = $group_schema_ctor($name, $specs)
            $schema_fn(::Type{$name}) = $schema_sym
            $subcommands_fn(::Type{$name}) = $specs
        end
    )
end
