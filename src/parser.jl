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
    Arguably.parse_value(T, text)

Convert one argument to type `T`. Extend for your own types when the default
`Base.parse` fallback is not suitable.
"""
parse_value(::Type{String}, text::AbstractString) = String(text)
parse_value(::Type{Symbol}, text::AbstractString) = Symbol(text)
parse_value(::Type{T}, text::AbstractString) where {T} = Base.parse(T, text)

function _convert_argument(T, text, label)
    try
        return parse_value(T, text)
    catch err
        err isa Union{ArgumentError, DomainError, InexactError, OverflowError, MethodError} ||
            rethrow()
        throw(CLIError("invalid value $(repr(text)) for $label (expected $T)"))
    end
end

"""
    Arguably.parse(T, argv=ARGS; program=Arguably._kebab_case(nameof(T)), defaults=nothing)

Return a typed command without printing, exiting, or running it.
Accepts a `@command` struct type or a `@subcommands` group type.

Options and flags are resolved from the CLI, their declared environment variable,
application-provided `defaults`, then the struct default, in that order. An empty
environment variable is an explicit string value. Supply `defaults` as a
`NamedTuple` or dictionary keyed by Julia field names (symbols or strings).
For a group, pass a dictionary from command types to such entries. Values must
already match the field type or be strings accepted by [`Arguably.parse_value`](@ref).
Throw a [`Arguably.CLIError`](@ref) on invalid input or [`Arguably.HelpRequested`](@ref) for `--help`.
"""
function parse(::Type{T}, argv = ARGS; program = _kebab_case(nameof(T)), defaults = nothing) where {T}
    target = try
        return _parse(T, argv, program, defaults)
    catch err
        err isa _HelpTarget || rethrow()
        err
    end
    throw(HelpRequested(help(target.command; program = target.program)))
end

function _parse(::Type{T}, argv, program, defaults) where {T}
    group = subcommands(T)
    try
        isnothing(group) || return _parse_subcommands(T, group, argv, program, defaults)
        return _parse_command(T, argv, program, defaults)
    catch err
        err isa CLIError && isnothing(err.program) || rethrow()
        throw(CLIError(err.message, string(program)))
    end
end

function _parse_subcommands(::Type{T}, group, argv, program, defaults) where {T}
    args = collect(argv)
    if isempty(args) || first(args) in ("-h", "--help")
        throw(_HelpTarget(T, string(program)))
    end
    name = first(args)
    for (subname, command) in group
        if subname == name
            if !isnothing(defaults)
                defaults isa AbstractDict ||
                    throw(ArgumentError("defaults for a subcommand group must be a dictionary keyed by command type"))
                for key in keys(defaults)
                    any(entry -> last(entry) === key, group) ||
                        throw(ArgumentError("unknown command type in defaults: $(repr(key))"))
                end
            end
            selected = isnothing(defaults) ? nothing : get(defaults, command, nothing)
            return _parse(command, @view(args[2:end]), "$program $subname", selected)
        end
    end
    throw(CLIError("unknown command $(repr(name))"))
end

# Resolve defaults only after scanning CLI tokens. When an explicit CLI value wins,
# neither the environment nor the config value for that field is converted.
function _config_defaults(specs, defaults)
    isnothing(defaults) && return nothing
    defaults isa Union{NamedTuple, AbstractDict} ||
        throw(ArgumentError("defaults must be a NamedTuple or dictionary keyed by field name"))
    result = Dict{Symbol, Any}()
    for (key, value) in pairs(defaults)
        key isa Union{Symbol, AbstractString} ||
            throw(ArgumentError("defaults keys must be field names (symbols or strings)"))
        name = Symbol(key)
        any(spec -> spec.field === name && spec.kind !== :positional, specs) ||
            throw(CLIError("unknown option or flag in defaults: $(repr(key))"))
        haskey(result, name) && throw(CLIError("duplicate field in defaults: $name"))
        result[name] = value
    end
    return result
end

function _convert_default(::Type{T}, raw, label, source) where {T}
    raw isa T && return raw
    if raw isa AbstractString
        try
            value = parse_value(T, raw)
            value isa T && return value
        catch err
            err isa Union{CLIError, ArgumentError, DomainError, InexactError, OverflowError, MethodError} ||
                rethrow()
        end
    end
    # Defaults may hold credentials. Do not echo the value, even via a custom parser.
    throw(CLIError("invalid $source for $label (expected $T)"))
end

function _parse_command(::Type{T}, argv, program, defaults) where {T}
    specs = command_spec(T)
    positional = findall(spec -> spec.kind === :positional, specs)
    options = Dict{String, Tuple{Int, Bool}}()
    for (idx, spec) in pairs(specs)
        spec.kind === :positional && continue
        name = _option_name(spec.field)
        options[name] = (idx, true)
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
        elseif !stop_options && startswith(arg, "--")
            pieces = split(arg, '='; limit = 2)
            name = first(pieces)
            idx, flag_value = get(options, name, (0, false))
            idx != 0 || throw(CLIError("unknown option $name"))
            !isassigned(values, idx) || throw(CLIError("option $name was given twice"))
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
                values[idx] = _convert_argument(fieldtype(T, idx), value, name)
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
    config = _config_defaults(specs, defaults)
    for (idx, spec) in pairs(specs)
        isassigned(values, idx) && continue
        label = spec.kind === :positional ? string(spec.field) : _option_name(spec.field)
        env = spec.env
        if !isnothing(env) && haskey(ENV, env)
            values[idx] = _convert_default(fieldtype(T, idx), ENV[env], label, "value from environment variable $env")
        elseif !isnothing(config) && haskey(config, spec.field)
            values[idx] = _convert_default(fieldtype(T, idx), config[spec.field], label, "configuration default")
        elseif isnothing(spec.default)
            throw(CLIError("missing required argument $label"))
        else
            values[idx] = spec.default()
        end
    end
    return T(values...)
end
