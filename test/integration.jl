module IntegrationTests

using Arguably
using Test

@command struct Copy
    @positional source::String
    @positional destination::String = "."
    @option host::String short = 'H'
    @option port::Int = 22 short validate = in(1:65535)
    @option identity_file::Union{Nothing, String} long = "identity" aliases = ("key",) value_name = "FILE" hint = :file
    @option exclude::Vector{String} delimiter = ','
    @option verbose::Bool short
end

@command struct HiddenAliasCmd
    @positional target::String
    @option secret::String = "init" aliases = ("hidden-alias",) short = 's' hidden
end

@command struct RenamedBoolConflict
    @option dry_run::Bool long = "custom" aliases = ("pretend",) short = 'c'
end

@command struct RequiredDelimitedTags
    @option tags::Vector{Int} required delimiter = ',' validate = >(0)
end

@command struct OptionalPosVector
    @positional first::String
    @positional second::Union{Nothing, String}
    @positional rest::Vector{Int}
end

@command struct RequiredPosVector
    @positional first::String
    @positional rest::Vector{Int} required
end

@command function ping(host::String; count::Int = 1, quiet::Bool = false)
    return quiet ? count : count + 1
end

@subcommands CopyTool Copy Ping

@enum Mode automatic manual
parse_mode(text) = text == "a" ? automatic : throw(ArgumentError("expected a"))

@command struct CustomModes
    @positional mode::Mode parser = parse_mode
    @option modes::Vector{Mode} parser = parse_mode delimiter = ','
end

@testset "Custom parsers replace type-level choices" begin
    cmd = Arguably.parse(CustomModes, ["a", "--modes=a,a"])
    @test cmd.mode === automatic
    @test cmd.modes == [automatic, automatic]
    @test_throws "expected $Mode" Arguably.parse(CustomModes, ["automatic"])
    @test_throws "expected $Mode" Arguably.parse(CustomModes, ["a", "--modes=manual"])
    @test !occursin("automatic", Arguably.help(CustomModes))
    for shell in (:bash, :zsh)
        @test !occursin("automatic", Arguably.completion(CustomModes, shell))
    end
end

@testset "Epic #35 integrated Copy command" begin
    cmd = Arguably.parse(Copy, ["src", "-H", "example.org", "--exclude=a,b", "--exclude", "c", "--verbose=false"])
    @test cmd.source == "src"
    @test cmd.destination == "."
    @test cmd.host == "example.org"
    @test cmd.port == 22
    @test isnothing(cmd.identity_file)
    @test cmd.exclude == ["a", "b", "c"]
    @test cmd.verbose === false

    cmd2 = Arguably.parse(Copy, ["src", "dst", "--host=example.org", "--key=id_ed25519", "-p", "2222", "-v"])
    @test cmd2.destination == "dst"
    @test cmd2.identity_file == "id_ed25519"
    @test cmd2.port == 2222
    @test cmd2.verbose === true

    missing_host = try
        Arguably.parse(Copy, ["src"])
        nothing
    catch err
        err
    end
    @test missing_host isa Arguably.CLIError
    @test occursin("missing required argument --host", missing_host.message)

    bad_port = try
        Arguably.parse(Copy, ["src", "-H", "example.org", "--port=70000"])
        nothing
    catch err
        err
    end
    @test bad_port isa Arguably.CLIError
    @test occursin("--port", bad_port.message)

    help_text = Arguably.help(Copy)
    @test occursin("Usage: copy [OPTIONS] --host <String> <source> [destination]", help_text)
    @test occursin("--identity <FILE>", help_text)
    @test !occursin("--key", help_text)
    @test occursin("\n  [destination]\n", help_text)
    @test !occursin("(optional)", help_text)
    @test occursin("-H, --host <String>\n", help_text)
    @test !occursin("(required)", help_text)
    @test occursin("-v, --verbose / --no-verbose", help_text)

    for shell in (:bash, :zsh)
        script = Arguably.completion(Copy, shell; program = "copy")
        @test occursin("-H", script)
        @test occursin("--host", script)
        @test occursin("--identity", script)
        @test occursin("--exclude", script)
        @test occursin("--verbose", script)
        @test occursin("--no-verbose", script)
        @test occursin("0:--identity|0:--key) mode=file ;;", script)
        @test occursin("0:--host|0:-H", script)
        @test occursin("0:--port|0:-p", script)
    end

    bash = Sys.which("bash")
    zsh = Sys.which("zsh")
    bash_driver = raw"""
    compgen() { return 1; }
    source "$1"
    read -r _ _ fn _ < <(complete -p copy)
    shift
    COMP_WORDS=(copy "$@")
    COMP_CWORD=$#
    "$fn"
    for match in "${COMPREPLY[@]}"; do printf '%s\n' "$match"; done
    """
    zsh_driver = raw"""
    compdef() { fn="$1"; }
    compadd() { shift; printf '%s\n' "$@"; }
    _files() { printf '__FILE__\n'; }
    source "$1"
    shift
    words=(copy "$@")
    CURRENT=$#words
    "$fn"
    """
    for (shell, executable, driver) in ((:bash, bash, bash_driver), (:zsh, zsh, zsh_driver))
        isnothing(executable) && continue
        mktemp() do path, io
            Arguably.completion(io, Copy, shell; program = "copy")
            flush(io)
            opts = split(read(`$executable -c $driver completion-test $path -`, String), '\n'; keepempty = false)
            @test opts == ["-h", "--help", "-H", "--host", "-p", "--port", "--identity", "--exclude", "-v", "--verbose", "--no-verbose"]
            @test !("--key" in opts)
            # Positional tracking: --key consumes its value without advancing positional count.
            @test split(read(`$executable -c $driver completion-test $path --key id_ed25519 -`, String), '\n'; keepempty = false) == opts
            if shell === :zsh
                @test read(`$executable -c $driver completion-test $path --identity ""`, String) == "__FILE__\n"
                @test read(`$executable -c $driver completion-test $path --key ""`, String) == "__FILE__\n"
            end
        end
    end
end

@testset "Feature combinations" begin
    # Aliases with hidden options
    help_hidden = Arguably.help(HiddenAliasCmd)
    @test !occursin("--secret", help_hidden)
    @test !occursin("--hidden-alias", help_hidden)
    @test !occursin("-s", help_hidden)

    @test Arguably.parse(HiddenAliasCmd, ["ok", "--secret", "v1"]).secret == "v1"
    @test Arguably.parse(HiddenAliasCmd, ["ok", "--hidden-alias", "v2"]).secret == "v2"
    @test Arguably.parse(HiddenAliasCmd, ["ok", "-s", "v3"]).secret == "v3"
    @test_throws Arguably.CLIError Arguably.parse(HiddenAliasCmd, ["ok", "--secret", "a", "--hidden-alias", "b"])

    for shell in (:bash, :zsh)
        script = Arguably.completion(HiddenAliasCmd, shell; program = "hidden-alias-cmd")
        @test !occursin("--secret ", script)
        @test !occursin("--hidden-alias ", script)
        @test occursin("0:--secret|0:--hidden-alias|0:-s", script)
    end

    # Renamed Boolean conflicts
    @test Arguably.parse(RenamedBoolConflict, ["--pretend"]).dry_run === true
    @test Arguably.parse(RenamedBoolConflict, ["--no-custom"]).dry_run === false
    @test Arguably.parse(RenamedBoolConflict, ["-c"]).dry_run === true

    err_conflict = try
        Arguably.parse(RenamedBoolConflict, ["--pretend", "--no-custom"])
        nothing
    catch err
        err
    end
    @test err_conflict isa Arguably.CLIError
    @test err_conflict.message == "option --custom and --no-custom conflict"

    err_attached = try
        Arguably.parse(RenamedBoolConflict, ["--pretend", "--custom=false"])
        nothing
    catch err
        err
    end
    @test err_attached isa Arguably.CLIError
    @test err_attached.message == "conflicting values for option --custom"

    err_repeat = try
        Arguably.parse(RenamedBoolConflict, ["--pretend", "--custom"])
        nothing
    catch err
        err
    end
    @test err_repeat isa Arguably.CLIError
    @test err_repeat.message == "option --custom was given twice"

    err_neg_alias = try
        Arguably.parse(RenamedBoolConflict, ["--no-pretend"])
        nothing
    catch err
        err
    end
    @test err_neg_alias isa Arguably.CLIError
    @test err_neg_alias.message == "unknown option --no-pretend"

    # Required delimited vectors with predicates
    @test_throws Arguably.CLIError Arguably.parse(RequiredDelimitedTags, String[])
    @test Arguably.parse(RequiredDelimitedTags, ["--tags=1,2", "--tags", "3"]).tags == [1, 2, 3]
    err_tag = try
        Arguably.parse(RequiredDelimitedTags, ["--tags=1,0"])
        nothing
    catch err
        err
    end
    @test err_tag isa Arguably.CLIError
    @test err_tag.message == "invalid value \"0\" for --tags"
    help_tags = Arguably.help(RequiredDelimitedTags)
    @test occursin("Usage: required-delimited-tags --tags <$(Int)>...", help_tags)
    @test !occursin("(required)", help_tags)

    # Optional positional usage & ordering
    @test occursin("Usage: optional-pos-vector <first> [second] [rest]...", Arguably.help(OptionalPosVector))
    p1 = Arguably.parse(OptionalPosVector, ["a"])
    @test (p1.first, p1.second, p1.rest) == ("a", nothing, Int[])
    p2 = Arguably.parse(OptionalPosVector, ["a", "b", "1", "2"])
    @test (p2.first, p2.second, p2.rest) == ("a", "b", [1, 2])

    @test occursin("Usage: required-pos-vector <first> <rest>...", Arguably.help(RequiredPosVector))
    @test_throws Arguably.CLIError Arguably.parse(RequiredPosVector, ["a"])
    @test Arguably.parse(RequiredPosVector, ["a", "10", "20"]).rest == [10, 20]

    bad_order = try
        Core.eval(
            @__MODULE__,
            :(
                @command struct BadPositionalOrder
                    @positional opt::String = "x"
                    @positional req::Vector{Int} required
                end
            ),
        )
        nothing
    catch err
        err
    end
    @test bad_order isa ArgumentError
end

@testset "Grouped, function, and launcher dispatch" begin
    @test ping("example.org"; count = 3) == 4
    @test Arguably.parse(Ping, ["example.org", "--quiet"]).quiet === true
    @test Arguably.parse(CopyTool, ["copy", "src", "-H", "example.org"]) isa Copy
    @test Arguably.parse(CopyTool, ["ping", "example.org", "--count=2"]) isa Ping

    group_help = Arguably.help(CopyTool)
    @test occursin("copy", group_help)
    @test occursin("ping", group_help)

    called = Any[]
    handle(cmd::Copy) = (push!(called, cmd); return nothing)
    handle(cmd::Ping) = ping(cmd)

    # Normal dispatch: nothing -> 0, integer passthrough -> 7
    out, err = IOBuffer(), IOBuffer()
    @test Arguably.main(handle, CopyTool, ["copy", "src", "-H", "example.org"]; out, err, color = :never) == 0
    @test length(called) == 1 && called[1] isa Copy && called[1].destination == "."
    @test isempty(take!(out))
    @test isempty(take!(err))

    @test Arguably.main(handle, CopyTool, ["ping", "example.org", "--count=6"]; out, err, color = :never) == 7
    @test isempty(take!(out))
    @test isempty(take!(err))

    # --help -> stdout + status 0
    @test Arguably.main(handle, CopyTool, ["--help"]; program = "copytool", out, err, color = :never) == 0
    @test occursin("Usage: copytool [OPTIONS]\n       copytool <COMMAND>", String(take!(out)))
    @test isempty(take!(err))

    # Invalid input -> stderr with program name & help hint + status 2
    @test Arguably.main(handle, CopyTool, ["copy", "src"]; program = "copytool", out, err, color = :never) == 2
    @test isempty(take!(out))
    err_text = String(take!(err))
    @test occursin("copytool copy:", err_text)
    @test occursin("Try 'copytool copy --help' for more information.", err_text)
end

end
