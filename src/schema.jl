struct ArgumentSpec
    field::Symbol
    kind::Symbol
    description::String
    default::Union{Nothing, Function}
end

command_spec(::Type{T}) where {T} = throw(ArgumentError("$T was not declared with @command"))

"""
    @command struct Name ... end

Declare a command whose fields are marked with one of the following:
- @positional: required positional (in declaration order);
- @option: named value (required unless a default is supplied);
- @flag: Boolean switch with a default of false unless specified.

A string immediately above a declaration becomes its CLI help text.
"""
macro command(definition)
    definition isa Expr && definition.head === :struct ||
        throw(ArgumentError("@command expects a plain struct definition"))
    _, name, body = definition.args
    name isa Symbol || throw(ArgumentError("@command requires a non-parametric struct"))
    fields = Expr(:block)
    specs = Expr(:tuple)
    names = Set{Symbol}()
    option_names = Set(["--help"])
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

        item isa Expr && item.head === :macrocall && length(item.args) == 3 ||
            throw(ArgumentError("use @positional, @option or @flag for each field"))
        marker, _, declaration = item.args
        if marker === Symbol("@positional")
            kind = :positional
        elseif marker === Symbol("@option")
            kind = :option
        elseif marker === Symbol("@flag")
            kind = :flag
        else
            throw(ArgumentError("unknown field marker: $marker"))
        end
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
            occursin(r"^[a-zA-Z0-9][a-zA-Z0-9-]*$", spelling) ||
                throw(ArgumentError("invalid option name: $field_name"))
            spellings = kind === :flag ? ("--$spelling", "--no-$spelling") : ("--$spelling",)
            for option in spellings
                option in option_names && throw(ArgumentError("duplicate or reserved option $option"))
                push!(option_names, option)
            end
        end

        default = if has_default
            :(() -> $(declaration.args[2]))
        elseif kind === :flag
            :(() -> false)
        else
            nothing
        end
        push!(fields.args, field)
        push!(
            specs.args, :(
                $(GlobalRef(@__MODULE__, :ArgumentSpec))(
                    $(QuoteNode(field_name)), $(QuoteNode(kind)), $description, $default,
                )
            )
        )
        description = ""
    end
    isempty(description) || throw(ArgumentError("unused field description"))
    new_struct = Expr(:struct, definition.args[1], name, fields)
    spec_fn = GlobalRef(@__MODULE__, :command_spec)
    return esc(
        quote
            Base.@__doc__ $new_struct
            $spec_fn(::Type{$name}) = $specs
        end
    )
end
