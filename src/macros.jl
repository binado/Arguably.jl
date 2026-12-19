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

const _FIELD_MARKERS = (positional = Symbol("@positional"), option = Symbol("@option"), flatten = Symbol("@flatten"))

# `@command` reads the field markers from the unexpanded struct body, so these
# macros only run when a marker is used on its own. They exist so that the markers
# are documented, resolvable by tooling, and fail with a clear message.
_misplaced_marker(marker) =
    throw(ArgumentError("$marker can only mark a field inside an @command struct"))

"""
    @positional name::Type
    @positional name::Type = default
    @positional name::AbstractVector{T} required
    @positional name::Type parser=f validate=pred
    @positional name::Type value_name="NAME"
    @positional name::Type = default hint=:file
    @positional name::Type allow_negative

Mark a positional argument inside an [`@command`](@ref) struct. Positionals are
read in declaration order and are required unless a default is given, the field
type is `Union{Nothing, T}` (which defaults to `nothing`), or the field type is
`AbstractVector{T}` (which defaults to an empty vector). Optional positionals
must follow all required positionals. The last positional may have type
`AbstractVector{T}` to collect zero or more values parsed as `T`; add `required`
to require at least one value.

Trailing `parser=f` overrides [`Arguably.parse_value`](@ref) for this field
(or for each element of a vector field), calling `f(text)` when an argument is
supplied. Trailing `validate=pred` calls `pred(value)::Bool` after conversion
and rejects `false` as an invalid value. Neither hook runs on defaults, help,
or completion.

A trailing `value_name="NAME"` overrides the placeholder shown in help output
without changing parsing, diagnostics, or the struct field name. A trailing
`hint=:file`, `hint=:directory` or `hint=:none` sets the shell completion hint
for the field, overriding [`Arguably.completion_hint`](@ref).

An argument that starts with `-` is an option, not a value. Bare `allow_negative`
lets this positional take negative numbers such as `-3` or `-.5`; any other
dash-led argument still needs `--` before it.
"""
macro positional(args...)
    return _misplaced_marker("@positional")
end

"""
    @option name::Type
    @option name::Type = default
    @option name::Type = default short
    @option name::Type = default short='n'
    @option name::Type = default long="custom-name"
    @option name::Type = default aliases=("alias1", "alias2")
    @option name::AbstractVector{T} required
    @option name::AbstractVector{T} delimiter=','
    @option name::Type = default parser=f validate=pred
    @option name::Type = default value_name="NAME" hidden
    @option name::Type = default hint=:file
    @option name::Type = default allow_negative

Mark a named `--name value` argument inside an [`@command`](@ref) struct. Underscores
in `name` become hyphens by default; pass `long="custom-name"` to override the
long option spelling while keeping the Julia field name unchanged. The option is
required unless a default is given or the field type is `Union{Nothing, T}`
(which defaults to `nothing`); the default expression is evaluated on each parse
where the option is absent. Giving the option more than once is an error; the
last value does not win.

When the resolved field type is exact `Bool` (including aliases such as
`const Switch = Bool`), `@option` defines a Boolean switch set with `--name`
and cleared with `--no-name`, defaulting to `false` unless specified. Switches
never take a value: `--name=true` and `-n=1` are errors, and `--name` does not
consume the following argument, so `--name false` sets the switch and leaves
`false` for positional parsing. Giving `--name` and `--no-name` together is
reported as a conflict, and repeating the same spelling is reported as given
twice.

Options typed as `Union{Nothing, Bool}`, `Vector{Bool}`, or positional
`Bool` arguments are not switches and still take explicit values.

The exception to single-occurrence rules is an option whose type is an
`AbstractVector{T}`, which may be repeated: each `--name value` parses
`value` as `T` and appends it, replacing the default. Without an explicit
default, it defaults to an empty vector unless marked `required`, which requires
at least one occurrence. Add `delimiter=','` (any `Char`) to also split each
supplied `--name value` on that single character (preserving empty pieces, with
no quoting or escape syntax), parsing and validating each piece as `T` and
appending them in order. Repeating the option still appends, so
`--tag=a,b --tag c` yields `["a", "b", "c"]`. Note that shells do not split
inside quotes, and shell completion of partial delimited segments is deferred.

A trailing `short='n'` (or bare `short` to use the first letter of `name`) also
accepts `-n value`, `-nvalue` and `-n=value` (a single `=` right after the letter
is dropped, so `-n==x` gives `=x`) (or sets a Boolean switch with `-n`; there is no
short form that clears a switch). Short switches can be bundled, as in `-nq`,
and the last letter of a bundle may be an option that takes a value. The alias
must be an ASCII letter other than `h`, and unique within the command.

A trailing `long="custom-name"` overrides the derived `--name` spelling (and
`--no-custom-name` for Boolean switches) without changing the Julia field name.
A trailing `aliases=("alias",)` or `aliases=("alias1", "alias2")` registers
additional `--alias` spellings for the option without changing the Julia field
name or help output. For Boolean switches, aliases accept `--alias` without
generating `--no-alias` negative forms. Aliases must
follow the same naming rules as long option names and must not collide with any
option, alias, `--help`, or generated `--no-...` flag.

Trailing `parser=f` overrides [`Arguably.parse_value`](@ref) for this field
(or for each element of a vector field), calling `f(text)` when an argument is
supplied. Trailing `validate=pred` calls `pred(value)::Bool` after conversion
and rejects `false` as an invalid value. Neither hook runs on defaults, help,
or completion.

A trailing `value_name="NAME"` overrides the value placeholder shown in help
output, and bare `hidden` omits the option (including its `--no-name` switch
form) from help and shell completion suggestions while still parsing it
normally. Hiding a required option does not make it optional.

A trailing `hint=:file`, `hint=:directory` or `hint=:none` sets the shell
completion hint for the field, overriding [`Arguably.completion_hint`](@ref).

A value that starts with `-` is read as an option. After `--name`, an undeclared
dash-led token is an error and a negative number is accepted only when the
field has bare `allow_negative`. Attached forms (`--name=-5`, `-n-5`) always take
their text verbatim. Boolean switches cannot use `allow_negative`.
"""
macro option(args...)
    return _misplaced_marker("@option")
end

"""
    @flatten field::Type
    @flatten field::Type schema=expr
    @flatten field::Type partial
    @flatten field::Type schema=expr partial build=fn

Embed an option-only child command or [`Arguably.CommandSchema`](@ref) inside an
[`@command`](@ref) struct so its options are accepted at the parent's CLI level.

By default `schema` is resolved via `Arguably.schema(fieldtype(Parent, idx))`. Pass
`schema=expr` to supply an explicit [`Arguably.CommandSchema`](@ref) (or another type
with an [`Arguably.schema`](@ref) method).

Add bare `partial` to always parse the child into an [`Arguably.Partial`](@ref) even
during a full parse of the parent, and `build=fn` to transform the parsed child value
(or `Partial`) before constructing the parent command. The child must be option-only,
though it may flatten further option-only schemas. With `partial=true` on the parent,
every child becomes a `Partial` and `build` is not called.

Without `build`, a `partial` child is stored in the field as an
[`Arguably.Partial`](@ref), so the field type must accept one (`Arguably.Partial` with
`schema=`, or `Any`). `@command` rejects other field types: pass `build=fn`, type the
field `Arguably.Partial`, or drop `partial`.
"""
macro flatten(args...)
    return _misplaced_marker("@flatten")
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
    infer_short = false
    long = nothing
    aliases = ()
    required = false
    parser = nothing
    validate = nothing
    value_name = nothing
    hidden = false
    hint = nothing
    delimiter = nothing
    allow_negative = false
    seen = Set{Symbol}()
    for setting in settings
        name, has_value, value = _parse_field_setting(setting)
        if name in seen
            label = name === :short ? "short alias" :
                name === :long ? "long option name" :
                name === :hint ? "completion hint" : string(name)
            throw(ArgumentError("$label given twice"))
        end
        if name === :short
            kind === :positional && throw(ArgumentError("positional arguments cannot have a short alias"))
            if has_value
                short = value
            else
                infer_short = true
            end
        elseif name === :long
            kind === :positional && throw(ArgumentError("positional arguments cannot have a long name"))
            has_value || throw(ArgumentError("long option name requires a value such as long=\"name\""))
            long = value
        elseif name === :aliases
            kind === :positional && throw(ArgumentError("positional arguments cannot have aliases"))
            has_value || throw(ArgumentError("aliases requires a value such as aliases=(\"name\",)"))
            aliases = value
        elseif name === :required
            has_value && throw(ArgumentError("required does not take a value"))
            required = true
        elseif name === :parser
            has_value || throw(ArgumentError("parser requires a value such as parser=f"))
            parser = value
        elseif name === :validate
            has_value || throw(ArgumentError("validate requires a value such as validate=f"))
            validate = value
        elseif name === :value_name
            has_value || throw(ArgumentError("value_name requires a string such as value_name=\"FILE\""))
            value_name = value
        elseif name === :hidden
            kind === :positional && throw(ArgumentError("positional arguments cannot be hidden"))
            has_value && throw(ArgumentError("hidden does not take a value; write hidden without ="))
            hidden = true
        elseif name === :hint
            has_value || throw(ArgumentError("completion hint requires a value such as hint=:file"))
            hint = value
        elseif name === :delimiter
            kind === :positional && throw(ArgumentError("positional arguments cannot have a delimiter"))
            has_value || throw(ArgumentError("delimiter requires a character such as delimiter=','"))
            delimiter = value
        elseif name === :allow_negative
            has_value && throw(ArgumentError("allow_negative does not take a value; write allow_negative without ="))
            allow_negative = true
        else
            throw(ArgumentError("unknown field setting: $setting"))
        end
        push!(seen, name)
    end
    return (; short, infer_short, long, aliases, required, parser, validate, value_name, hidden, hint, delimiter, allow_negative)
end

function _flatten_attributes(settings)
    schema_expr = nothing
    partial = false
    build = nothing
    seen = Set{Symbol}()
    for setting in settings
        name, has_value, value = _parse_field_setting(setting)
        name in seen && throw(ArgumentError("$name given twice"))
        if name === :schema
            has_value || throw(ArgumentError("schema requires a value such as schema=my_schema"))
            schema_expr = value
        elseif name === :partial
            has_value && throw(ArgumentError("partial does not take a value; write partial without ="))
            partial = true
        elseif name === :build
            has_value || throw(ArgumentError("build requires a value such as build=fn"))
            build = value
        else
            throw(ArgumentError("unknown @flatten setting: $setting"))
        end
        push!(seen, name)
    end
    return (; schema_expr, partial, build)
end

"""
    @command struct Name ... end
    @command function name(arg::Type; option::Type = default) ... end

Declare a command whose fields are marked with one of the following:
- [`@positional`](@ref): positional argument (in declaration order; required unless a default is given, the type is `Union{Nothing, T}`, or the type is `AbstractVector{T}`);
- [`@option`](@ref): named option (required unless a default is supplied, the type is `Union{Nothing, T}`, or the type is `AbstractVector{T}`; exact `Bool` fields become Boolean switches defaulting to `false`);
- [`@flatten`](@ref): embedded option-only child schema whose options are exposed at the same CLI level.

A string immediately above a declaration becomes its CLI help text. Options
accept trailing `short` or `short='x'` settings for a one-letter alias,
`long="name"` to override the long option name, `aliases=("a", "b")` to add
long option aliases, `required` on vector fields to require at least one value,
`delimiter=','` on vector options to split each supplied value on a `Char`, and
bare `hidden` to omit them from help and
completion suggestions. Positionals and options also accept trailing
`parser=f`, `validate=pred`, `value_name="NAME"`, and `hint=:file` settings, and
bare `allow_negative` to accept negative numbers as values.

The function form generates a command type (e.g. `sync_files` becomes `SyncFiles`)
and a method that forwards an instance to the original function. Pass both to
`Arguably.main(sync_files, SyncFiles, args)`. All parameters need explicit types.
Positional parameters may have defaults or use `Union{Nothing, T}`; optional
positionals must follow required ones. Keywords become options, and exact `Bool`
keywords become Boolean switches. Defaults follow the struct rules and cannot depend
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
    command = _struct_command(Expr(:struct, false, name, fields))
    return quote
        $command
        Base.@__doc__ $(esc(definition))
        $(esc(:($fn($cmd::$name) = $call)))
    end
end

# Without `build`, a partial flattened child is stored in the field as a `Partial`.
function _check_partial_field(spec::FlattenSpec, field_type::Type)
    _partial_type(spec.schema) <: field_type ||
        throw(
        ArgumentError(
            "@flatten field $(spec.field)::$field_type cannot hold the Partial of a `partial` flatten; " *
                "pass build=fn, type the field Arguably.Partial with schema=, or drop partial"
        )
    )
    return spec
end

function _struct_command(definition)
    _, name, body = definition.args
    name isa Symbol || throw(ArgumentError("@command requires a non-parametric struct"))
    fields = Expr(:block)
    specs = Expr(:tuple)
    description = ""
    field_idx = 0
    seen_fields = Set{Symbol}()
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
            throw(ArgumentError("use @positional, @option, or @flatten for each field"))
        marker, _, declaration, settings... = item.args
        kind = findfirst(==(_marker_name(marker)), _FIELD_MARKERS)
        isnothing(kind) && throw(ArgumentError("unknown field marker: $marker"))
        has_default = declaration isa Expr && declaration.head === :(=)
        field = has_default ? declaration.args[1] : declaration
        field isa Expr && field.head === :(::) && length(field.args) == 2 &&
            field.args[1] isa Symbol || throw(ArgumentError("command fields need an explicit type"))
        field_name, _ = field.args
        field_name in seen_fields && throw(ArgumentError("duplicate field: $field_name"))
        push!(seen_fields, field_name)

        field_idx += 1
        push!(fields.args, field)
        type_expr = :(fieldtype($name, $field_idx))
        spec_expr = if kind === :flatten
            has_default && throw(ArgumentError("@flatten fields cannot have a default value"))
            isempty(description) || throw(ArgumentError("unused field description above @flatten field $field_name"))
            attrs = _flatten_attributes(settings)
            schema_expr = isnothing(attrs.schema_expr) ?
                :($(GlobalRef(@__MODULE__, :schema))($type_expr)) :
                attrs.schema_expr
            flatten_expr = :($(GlobalRef(@__MODULE__, :FlattenSpec))($(QuoteNode(field_name)), $schema_expr; partial = $(attrs.partial), build = $(attrs.build)))
            if attrs.partial && isnothing(attrs.build)
                flatten_expr = :($(GlobalRef(@__MODULE__, :_check_partial_field))($flatten_expr, $type_expr))
            end
            flatten_expr
        else
            attrs = _field_attributes(kind, settings)
            short = attrs.infer_short ? first(string(field_name)) : attrs.short
            default_expr = has_default ? :(() -> $(declaration.args[2])) : GlobalRef(@__MODULE__, :unset)
            if kind === :positional
                :($(GlobalRef(@__MODULE__, :PositionalSpec))($(QuoteNode(field_name)), $type_expr; description = $description, default = $default_expr, required = $(attrs.required), parser = $(attrs.parser), validate = $(attrs.validate), value_name = $(attrs.value_name), hint = $(attrs.hint), allow_negative = $(attrs.allow_negative)))
            else
                :($(GlobalRef(@__MODULE__, :OptionSpec))($(QuoteNode(field_name)), $type_expr; description = $description, default = $default_expr, required = $(attrs.required), short = $short, long = $(attrs.long), aliases = $(attrs.aliases), parser = $(attrs.parser), validate = $(attrs.validate), value_name = $(attrs.value_name), hidden = $(attrs.hidden), hint = $(attrs.hint), delimiter = $(attrs.delimiter), allow_negative = $(attrs.allow_negative)))
            end
        end
        push!(specs.args, spec_expr)
        description = ""
    end
    isempty(description) || throw(ArgumentError("unused field description"))
    new_struct = Expr(:struct, definition.args[1], name, fields)
    command_schema_ctor = GlobalRef(@__MODULE__, :CommandSchema)
    schema_fn = GlobalRef(@__MODULE__, :schema)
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
    schema_fn = GlobalRef(@__MODULE__, :schema)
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
