const _COMPLETION_PROGRAM = r"^[a-zA-Z0-9][a-zA-Z0-9._+-]*\z"

"""
    Arguably.completion_hint(CommandType, Val(:field))

Return the shell completion hint for a command's positional or option field:
`:none` (the default), `:file` or `:directory`. Extend this method on your command
type to control path suggestions without changing the parser, or declare `hint=:file`,
`hint=:directory` or `hint=:none` directly on the field. A field-level `hint`
overrides this method, and nonempty [`Arguably.choices`](@ref) take precedence
over both.

For an option brought in with `@flatten`, extend the method on the child type, not
the parent. For a [`Arguably.CommandSchema`](@ref) without a type, use `hint=` on
the spec. Scripts can also be generated from a standalone `CommandSchema`.
"""
completion_hint(::Type, ::Val) = :none

_shell_quote(value) = "'" * replace(string(value), "'" => "'\\''") * "'"
_shell_words(values) = join(_shell_quote.(values), ' ')

struct _CommandCompletion
    index::Int
    options::Vector{String}
    flag_letters::String
    value_letters::String
    repeated_position::Union{Nothing, Int}
end

struct _CompletionModel
    subcommand_names::Union{Nothing, Vector{String}}
    commands::Vector{_CommandCompletion}
    option_values::Vector{String}
    metadata_cases::Vector{String}
end

function _completion_model(cmd_schema::CommandSchema)
    return _build_completion_model((0 => cmd_schema,), nothing)
end

function _completion_model(group::GroupSchema)
    commands = Tuple(i => schema(command) for (i, (_, command)) in enumerate(group.commands))
    subcommand_names = String[first(entry) for entry in group.commands]
    return _build_completion_model(commands, subcommand_names)
end

function _collect_completion_specs!(out, cmd_schema::CommandSchema)
    for spec in cmd_schema.specs
        if spec isa FlattenSpec
            _collect_completion_specs!(out, spec.schema)
        else
            push!(out, (spec = spec, owner = cmd_schema.type))
        end
    end
    return out
end

function _build_completion_model(commands, subcommand_names)
    cmd_entries = _CommandCompletion[]
    option_values = String[]
    metadata_cases = String[]
    for (idx, cmd_schema) in commands
        options = String[]
        flag_letters = value_letters = ""
        position = 0
        repeated_position = nothing
        specs_with_owners = NamedTuple{(:spec, :owner), Tuple{ArgumentSpec, Type}}[]
        _collect_completion_specs!(specs_with_owners, cmd_schema)
        for (; spec, owner) in specs_with_owners
            if spec isa PositionalSpec
                target = "$idx:$position"
                _is_repeated(spec) && (repeated_position = position)
                position += 1
            else
                short = spec.short
                if !spec.hidden
                    short isa Char && push!(options, "-$(short)")
                    push!(options, spec.long)
                end
                if spec isa FlagSpec
                    short isa Char && (flag_letters *= short)
                    spec.hidden || push!(options, spec.negated)
                    continue
                end
                target = "$idx:$(spec.long)"
                for alias in spec.aliases
                    target *= "|$idx:$alias"
                end
                if short isa Char
                    value_letters *= short
                    target *= "|$idx:-$(short)"
                end
                push!(option_values, target)
            end
            hint = isnothing(spec.hint) ? completion_hint(owner, Val(spec.field)) : spec.hint
            hint in (:none, :file, :directory) ||
                throw(ArgumentError("invalid completion hint $(repr(hint)) for $(owner).$(spec.field)"))
            allowed = _field_choices(spec)
            if !isempty(allowed)
                push!(metadata_cases, "        $target) values=($(_shell_words(allowed))); mode=choices ;;")
            elseif hint !== :none
                push!(metadata_cases, "        $target) mode=$hint ;;")
            end
        end
        push!(cmd_entries, _CommandCompletion(idx, options, flag_letters, value_letters, repeated_position))
    end
    return _CompletionModel(subcommand_names, cmd_entries, option_values, metadata_cases)
end

"""
    Arguably.completion(T, shell; program=_kebab_case(nameof(T)))
    Arguably.completion(schema::Arguably.CommandSchema, shell; program=...)
    Arguably.completion(io, T, shell; program=_kebab_case(nameof(T)))
    Arguably.completion(io, schema::Arguably.CommandSchema, shell; program=...)

Generate a static shell completion script for a command, subcommand group, or
standalone [`Arguably.CommandSchema`](@ref). Use `:bash` or `:zsh` for `shell`
and set `program` to the installed executable's basename. For a standalone
`CommandSchema`, `program` defaults to `Arguably._kebab_case(nameof(schema.type))`,
or `"command"` when `schema.type === Nothing`. The script completes command and
option names, enumerated choices, and paths based on [`Arguably.completion_hint`](@ref),
without running Julia. It can be sourced in Bash, or in Zsh after running `compinit`.
"""
completion(T::Type, shell::Symbol; kwargs...) = sprint(io -> completion(io, T, shell; kwargs...))
completion(schema::CommandSchema, shell::Symbol; kwargs...) = sprint(io -> completion(io, schema, shell; kwargs...))

function completion(io::IO, T::Type, shell::Symbol; program = _kebab_case(nameof(T)))
    return _completion(io, schema(T), shell; program)
end

function completion(io::IO, schema::CommandSchema, shell::Symbol; program = _default_program(schema))
    return _completion(io, schema, shell; program)
end

function _completion(io::IO, cli_schema::CLISchema, shell::Symbol; program)
    shell in (:bash, :zsh) || throw(ArgumentError("unsupported completion shell: $shell"))
    occursin(_COMPLETION_PROGRAM, program) ||
        throw(ArgumentError("invalid completion program basename: $(repr(program))"))
    model = _completion_model(cli_schema)

    # Encode the basename so e.g. foo-bar and foo_bar don't share shell functions.
    fn = "_arguably_" * bytes2hex(codeunits(program))
    println(io, "# Generated by Arguably.jl for ", program, " (", shell, ")")
    _emit_short_helper(io, fn)
    _emit_find_helper(io, fn, model)
    println(io, fn, "() {")
    if shell === :bash
        _bash_completion(io, fn, program)
    else
        _zsh_completion(io, fn, program)
    end
    return nothing
end

# Walk a bundle of short options such as -vo, stopping at the first letter that
# takes a value. Fails when the word does not start with a known letter.
function _emit_short_helper(io, fn)
    println(io, fn, "_short() {")
    print(
        io, raw"""
            case "$1" in
                -[!-]*) ;;
                *) return 1 ;;
            esac
            short_rest=${1#-}
            short_value=''
            case "$flag_letters$value_letters" in
                *"${short_rest:0:1}"*) ;;
                *) return 1 ;;
            esac
            while [ -n "$short_rest" ]; do
                letter=${short_rest:0:1}
                short_rest=${short_rest:1}
                case "$value_letters" in *"$letter"*) short_value="-$letter"; return 0 ;; esac
                case "$flag_letters" in *"$letter"*) ;; *) return 0 ;; esac
            done
            return 0
        }
        """
    )
    return nothing
end

function _emit_find_helper(io, fn, model::_CompletionModel)
    println(io, fn, "_find() {")
    print(
        io, raw"""
            local candidate arg key selected=0 position=0 repeated_position=-1 stop=0 pending='' target=''
            local letter short_rest short_value flag_letters='' value_letters=''
            local prefix="$1"
            local -a options=(-h --help) values=()
            shift
        """
    )
    if !isnothing(model.subcommand_names)
        println(io, "    if [ \"\$#\" -eq 0 ]; then")
        println(io, "        options+=(", _shell_words(model.subcommand_names), ")")
        println(io, "    else")
        println(io, "        case \"\$1\" in")
        for (idx, name) in enumerate(model.subcommand_names)
            println(io, "            ", name, ") selected=", idx, " ;;")
        end
        println(io, "            *) return 0 ;;")
        println(io, "        esac")
        println(io, "        shift")
        println(io, "    fi")
    end
    println(io, "    case \"\$selected\" in")
    for cmd in model.commands
        println(io, "        ", cmd.index, ")")
        isempty(cmd.options) || println(io, "            options+=(", _shell_words(cmd.options), ")")
        isempty(cmd.flag_letters) || println(io, "            flag_letters='", cmd.flag_letters, "'")
        isempty(cmd.value_letters) || println(io, "            value_letters='", cmd.value_letters, "'")
        isnothing(cmd.repeated_position) || println(io, "            repeated_position=", cmd.repeated_position)
        println(io, "            ;;")
    end
    println(io, "    esac")
    print(
        io, raw"""
            for arg in "$@"; do
                if [ "$stop" -eq 0 ]; then
                    case "$arg" in
                        --) stop=1; pending=''; continue ;;
                        -h|--help) return 0 ;;
                    esac
                    if [ -n "$pending" ]; then
                        pending=''
                        continue
                    fi
                    case "$selected:$arg" in
        """
    )
    if !isempty(model.option_values)
        println(io, "                ", join(model.option_values, '|'), ") pending=\"\$arg\"; continue ;;")
    end
    print(
        io, raw"""
                    esac
                    case "$arg" in --*) continue ;; esac
        """
    )
    println(io, "            if ", fn, raw"""_short "$arg"; then""")
    print(
        io, raw"""
                        if [ -n "$short_value" ] && [ -z "$short_rest" ]; then
                            pending="$short_value"
                        fi
                        continue
                    fi
                fi
                [ "$position" -eq "$repeated_position" ] || position=$((position+1))
            done
            fragment="$prefix"
            if [ -n "$pending" ]; then
                target="$pending"
            elif [ "$stop" -eq 1 ]; then
                target="$position"
            else
                case "$prefix" in
                    --*=*)
                        key="${prefix%%=*}"
                        case "$selected:$key" in
        """
    )
    if !isempty(model.option_values)
        println(io, "                        ", join(model.option_values, '|'), ") target=\"\$key\" ;;")
    end
    print(
        io, raw"""
                            *) return 0 ;;
                        esac
                        inline="$key="
                        fragment="${prefix#*=}"
                        ;;
                    -*)
        """
    )
    println(io, "                if ", fn, raw"""_short "$prefix" && [ -n "$short_value" ] && [ -n "$short_rest" ]; then""")
    print(
        io, raw"""
                            target="$short_value"
                            fragment="${short_rest#=}"
                            inline="${prefix%"$fragment"}"
                        fi
                        ;;
                    *) target="$position" ;;
                esac
            fi
            case "$selected:$target" in
        """
    )
    foreach(line -> println(io, line), model.metadata_cases)
    print(
        io, raw"""
            esac
            if [ "$mode" = none ]; then
                if [ -n "$pending" ] || [ -n "$inline" ] || [ "$stop" -eq 1 ]; then
                    mode=fallback
                else
                    mode=words
                    values=("${options[@]}")
                fi
            fi
            for candidate in "${values[@]}"; do
                case "$candidate" in
                    "$fragment"*) matches+=("$candidate") ;;
                esac
            done
            return 0
        }
        """
    )
    return nothing
end

function _bash_completion(io, fn, program)
    print(
        io, raw"""
            local candidate current="${COMP_WORDS[COMP_CWORD]:-}" mode=none inline='' fragment=''
            local rest="${COMP_LINE:-}" token trimmed i n=0 retained='' paths=0 quote=0
            local replacement="${2-$current}"
            local -a previous=("${COMP_WORDS[@]:1:COMP_CWORD-1}") joined=() matches=()
            # Readline splits --key=value at '='. Rejoin adjacent pieces
            # using the original line, keeping --key= distinct from --key =.
            if [[ $rest == *"="* ]]; then
                for ((i=0; i<=COMP_CWORD; i++)); do
                    token=${COMP_WORDS[i]:-}
                    trimmed=${rest#"${rest%%[![:space:]]*}"}
                    [[ $trimmed == "$token"* ]] || break
                    if (( n > 0 )) && [[ $trimmed == "$rest" && -n $token ]]; then
                        joined[n-1]+="$token"
                    else
                        joined[n]=$token
                        n=$((n+1))
                    fi
                    rest=${trimmed#"$token"}
                done
                if (( i > COMP_CWORD && n >= 2 )); then
                    current=${joined[n-1]}
                    previous=("${joined[@]:1:n-2}")
                fi
            fi
            if [[ $current == *"$replacement" ]]; then
                retained=${current%"$replacement"}
            fi
            COMPREPLY=()
        """
    )
    println(io, "    ", fn, raw"""_find "$current" "${previous[@]}" """)
    print(
        io, raw"""
            case "$mode" in
                directory)
                    paths=1
                    while IFS= read -r candidate; do matches+=("$candidate"); done < <(compgen -d -- "$fragment")
                    ;;
                file|fallback|words)
                    if [ "${#matches[@]}" -eq 0 ]; then
                        paths=1
                        while IFS= read -r candidate; do matches+=("$candidate"); done < <(compgen -f -- "$fragment")
                    fi
                    ;;
            esac
            if [ -n "${COMP_TYPE:-}" ]; then
                if [ "$paths" -eq 1 ]; then
                    # Bash 3.2 has no compopt; quote path candidates ourselves there.
                    compopt -o filenames 2>/dev/null || quote=1
                elif [ "$mode" = choices ]; then
                    # Readline must not turn a choice into a directory path.
                    quote=1
                fi
            fi
            for candidate in "${matches[@]}"; do
                if [ "$paths" -eq 1 ] && [ "$quote" -eq 1 ] && [ -d "$candidate" ]; then
                    candidate="${candidate%/}/"
                fi
                candidate="$inline$candidate"
                candidate=${candidate#"$retained"}
                if [ "$quote" -eq 1 ]; then
                    printf -v candidate '%q' "$candidate"
                fi
                COMPREPLY+=("$candidate")
            done
            return 0
        }
        """
    )
    println(io, "complete -F ", fn, " '", program, "'")
    return nothing
end

function _zsh_completion(io, fn, program)
    print(
        io, raw"""
            emulate -L zsh
            setopt extendedglob
            local mode=none inline='' fragment=''
            local -a matches=()
        """
    )
    println(io, "    ", fn, raw"""_find "${words[CURRENT]}" "${(@)words[2,CURRENT-1]}" """)
    print(
        io, raw"""
            if [[ -n $inline ]]; then
                compset -P "$inline"
            fi
            if (( ${#matches} )); then
                compadd -- "${matches[@]}"
            else
                case "$mode" in
                    directory) _files -/ ;;
                    file|fallback|words) _files ;;
                esac
            fi
        }
        """
    )
    println(io, "compdef ", fn, " '", program, "'")
    return nothing
end
