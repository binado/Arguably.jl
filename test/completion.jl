module CompletionTests

using Arguably
using Test

@enum OutputFormat json = 7 csv = 1

@command struct Inspect
    @positional catalog::String
    @positional scale::Float64
    @option retries::Int = 3
    @option verbose::Bool
end

@command struct Required
    @option output_file::String
end

@command struct HTTPServer
    @option port::Int = 8080
end

@command struct CompletionRenamedOptions
    @option identity_file::String long = "identity" short
    @option port_num::Int = 22 short
    @option dry_run::Bool long = "custom" short
end

@subcommands AliasedTool Inspect "export" => Required HTTPServer

@command struct ShortFlag
    @option verbose::Bool short = 'v'
end

@command struct ShortOption
    @option version::OutputFormat = json short = 'v'
end

@subcommands ShortTool "flag" => ShortFlag "option" => ShortOption

@command struct FlagPositional
    @positional format::OutputFormat
    @option verbose::Bool
end

@command struct HiddenCompletionOptions
    @positional format::OutputFormat
    @option visible::String = "a" short = 'v'
    @option secret::OutputFormat = json short = 's' hidden
    @option debug::Bool short = 'd' hidden
end

@command struct OnlyHiddenCompletionOptions
    @option secret::String = "a" short = 's' hidden
    @option debug::Bool short = 'd' hidden
end

@command struct CompletionLongAliases
    @option output_file::String aliases = ("out", "dest") short
    @option dry_run::Bool aliases = ("simulate",) short
    @option secret::String = "a" aliases = ("hidden-alias",) hidden
end

struct NotACommand
    x::Int
end

@testset "Static shell completions" begin
    @test_throws ArgumentError Arguably.completion(Inspect, :fish)
    @test_throws ArgumentError Arguably.completion(Inspect, :bash; program = "bad;command")
    @test_throws ArgumentError Arguably.completion(NotACommand, :bash)
    @test Arguably.completion(Inspect, :bash) isa String
    @test Arguably.completion(Inspect, :bash) != Arguably.completion(Inspect, :zsh)

    bash = Sys.which("bash")
    zsh = Sys.which("zsh")
    cases = (
        ([""], ["-h", "--help", "inspect", "export", "http-server"]),
        (["ex"], ["export"]),
        (["inspect", ""], ["-h", "--help", "--retries", "--verbose", "--no-verbose"]),
        (["inspect", "--v"], ["--verbose"]),
        (["inspect", "--no"], ["--no-verbose"]),
        (["export", "--o"], ["--output-file"]),
        (["inspect", "--retries", ""], String[]),
        (["inspect", "--retries=3", "--v"], ["--verbose"]),
        (["inspect", "--no-verbose", "--r"], ["--retries"]),
        (["inspect", "--no-verbose", ""], ["-h", "--help", "--retries", "--verbose", "--no-verbose"]),
        (["inspect", "--retries", "3", "--v"], ["--verbose"]),
        (["inspect", "--", "--v"], String[]),
        (["inspect", "--help", ""], String[]),
        (["unknown", ""], String[]),
    )
    bash_driver = raw"""
    compgen() { return 1; }
    source "$1"
    read -r _ _ fn _ < <(complete -p tool)
    shift
    COMP_LINE=${COMP_LINE_TEST:-}
    COMP_WORDS=(tool "$@")
    COMP_CWORD=$#
    "$fn"
    for match in "${COMPREPLY[@]}"; do printf '%s\n' "$match"; done
    """
    zsh_driver = raw"""
    compdef() { fn="$1"; }
    compadd() { shift; printf '%s\n' "$@"; }
    _files() { return 0; }
    source "$1"
    shift
    words=(tool "$@")
    CURRENT=$#words
    "$fn"
    """
    for (shell, executable, driver) in ((:bash, bash, bash_driver), (:zsh, zsh, zsh_driver))
        isnothing(executable) && continue
        mktemp() do path, io
            @test Arguably.completion(io, AliasedTool, shell; program = "tool") === nothing
            flush(io)
            @test read(path, String) == Arguably.completion(AliasedTool, shell; program = "tool")
            for (words, expected) in cases
                @test split(read(`$executable -c $driver completion-test $path $words`, String), '\n'; keepempty = false) == expected
            end
        end
        if shell === :bash
            mktemp() do path, io
                Arguably.completion(io, AliasedTool, shell; program = "tool")
                flush(io)
                split_cases = (
                    ("tool export --output-file= --h", ["export", "--output-file", "=", "--h"], "--help\n"),
                    ("tool export --output-file=report --h", ["export", "--output-file", "=", "report", "--h"], "--help\n"),
                    ("tool export --output-file=-- --h", ["export", "--output-file", "=", "--", "--h"], "--help\n"),
                    ("tool export --output-file= -- --h", ["export", "--output-file", "=", "--", "--h"], ""),
                    ("tool export --output-file = --h", ["export", "--output-file", "=", "--h"], "--help\n"),
                    ("tool export --output-file=--h", ["export", "--output-file", "=", "--h"], ""),
                    ("tool inspect --no-verbose --r", ["inspect", "--no-verbose", "--r"], "--retries\n"),
                    ("tool inspect --verbose= --h", ["inspect", "--verbose", "=", "--h"], "--help\n"),
                    ("tool inspect --verbose=", ["inspect", "--verbose", "="], ""),
                )
                for (line, words, expected) in split_cases
                    cmd = `$executable -c $driver completion-test $path $words`
                    @test read(addenv(cmd, "COMP_LINE_TEST" => line), String) == expected
                end
            end
        end
        # Aliases are completed per subcommand.
        mktemp() do path, io
            Arguably.completion(io, ShortTool, shell; program = "tool")
            flush(io)
            for (words, expected) in (
                    (["flag", "-"], ["-h", "--help", "-v", "--verbose", "--no-verbose"]),
                    (["flag", "-v", "-"], ["-h", "--help", "-v", "--verbose", "--no-verbose"]),
                    (["option", "-"], ["-h", "--help", "-v", "--version"]),
                    (["option", "-v", ""], ["json", "csv"]),
                    (["option", "-v", "json", "-"], ["-h", "--help", "-v", "--version"]),
                    (["option", "-vj"], shell === :bash ? ["-vjson"] : ["json"]),
                    (["option", "-v=j"], shell === :bash ? ["-v=json"] : ["json"]),
                    (["option", "-v="], shell === :bash ? ["-v=json", "-v=csv"] : ["json", "csv"]),
                )
                @test split(read(`$executable -c $driver completion-test $path $words`, String), '\n'; keepempty = false) == expected
            end
        end
        mktemp() do path, io
            Arguably.completion(io, Inspect, shell; program = "tool")
            flush(io)
            @test read(`$executable -c $driver completion-test $path --re`, String) == "--retries\n"
        end
        # Attached Boolean value on a flag must not consume the next word or advance position.
        mktemp() do path, io
            Arguably.completion(io, FlagPositional, shell; program = "tool")
            flush(io)
            for (words, expected) in (
                    (["--no-verbose", ""], ["json", "csv"]),
                    (["--no-verbose", "json", ""], ["-h", "--help", "--verbose", "--no-verbose"]),
                )
                @test split(read(`$executable -c $driver completion-test $path $words`, String), '\n'; keepempty = false) == expected
            end
            if shell === :bash
                cmd = `$executable -c $driver completion-test $path --verbose = false ""`
                @test read(addenv(cmd, "COMP_LINE_TEST" => "tool --verbose=false "), String) == "json\ncsv\n"
            end
        end
        # Renamed long options, renamed flag negatives, and inferred short aliases.
        mktemp() do path, io
            Arguably.completion(io, CompletionRenamedOptions, shell; program = "tool")
            flush(io)
            @test split(read(`$executable -c $driver completion-test $path -`, String), '\n'; keepempty = false) ==
                ["-h", "--help", "-i", "--identity", "-p", "--port-num", "-d", "--custom", "--no-custom"]
            @test read(`$executable -c $driver completion-test $path --no-`, String) == "--no-custom\n"
            @test read(`$executable -c $driver completion-test $path --identity-`, String) == ""
        end
        # Hidden options and switches are omitted from suggestions, including their short and negative forms.
        mktemp() do path, io
            Arguably.completion(io, HiddenCompletionOptions, shell; program = "tool")
            flush(io)
            @test split(read(`$executable -c $driver completion-test $path -`, String), '\n'; keepempty = false) ==
                ["-h", "--help", "-v", "--visible"]
            @test read(`$executable -c $driver completion-test $path --se`, String) == ""
            @test read(`$executable -c $driver completion-test $path --de`, String) == ""
            @test read(`$executable -c $driver completion-test $path --no-de`, String) == ""
        end
        mktemp() do path, io
            Arguably.completion(io, OnlyHiddenCompletionOptions, shell; program = "tool")
            flush(io)
            @test split(read(`$executable -c $driver completion-test $path -`, String), '\n'; keepempty = false) ==
                ["-h", "--help"]
        end
        # Option name suggestions remain canonical when long aliases are declared.
        mktemp() do path, io
            Arguably.completion(io, CompletionLongAliases, shell; program = "tool")
            flush(io)
            @test split(read(`$executable -c $driver completion-test $path -`, String), '\n'; keepempty = false) ==
                ["-h", "--help", "-o", "--output-file", "-d", "--dry-run", "--no-dry-run"]
            @test read(`$executable -c $driver completion-test $path --ou`, String) == "--output-file\n"
            @test read(`$executable -c $driver completion-test $path --sim`, String) == ""
            @test read(`$executable -c $driver completion-test $path --no-sim`, String) == ""
            @test read(`$executable -c $driver completion-test $path --hid`, String) == ""
        end
    end
end

@command struct ThrowingHooksCompletion
    @positional port::Int parser = (_ -> error("parser should not run")) validate = (_ -> error("validate should not run"))
    @option limit::Int = 10 parser = (_ -> error("parser should not run")) validate = (_ -> error("validate should not run"))
end

@testset "Completion skips field hooks" begin
    for shell in (:bash, :zsh)
        script = Arguably.completion(ThrowingHooksCompletion, shell)
        @test occursin("--limit", script)
    end
end

@testset "Standalone CommandSchema completion" begin
    view_schema = Arguably.CommandSchema(
        (
            Arguably.PositionalSpec(:format, OutputFormat),
            Arguably.OptionSpec(:output, String; short = 'o', hint = :file),
            Arguably.OptionSpec(:verbose, Bool; short = 'v'),
        )
    )
    for shell in (:bash, :zsh)
        script = Arguably.completion(view_schema, shell)
        @test occursin("Generated by Arguably.jl for command ($shell)", script)
        @test occursin("--output", script)
        @test occursin("--no-verbose", script)
        @test occursin("mode=choices", script)
        @test occursin("mode=file", script)

        io = IOBuffer()
        @test Arguably.completion(io, view_schema, shell; program = "my-view") === nothing
        @test occursin("Generated by Arguably.jl for my-view ($shell)", String(take!(io)))
    end

    typed_schema = Arguably.CommandSchema(HTTPServer, (Arguably.OptionSpec(:port, Int; default = () -> 8080),))
    @test Arguably.completion(typed_schema, :bash) == Arguably.completion(HTTPServer, :bash)
end

@command struct FlattenCompletionLeaf
    @option config_file::String
    @option verbose::Bool short = 'v'
    @option secret::String = "x" hidden
end

Arguably.completion_hint(::Type{FlattenCompletionLeaf}, ::Val{:config_file}) = :file

@command struct FlattenCompletionMid
    @option cache_dir::String = "/tmp"
    @flatten leaf::FlattenCompletionLeaf
end

Arguably.completion_hint(::Type{FlattenCompletionMid}, ::Val{:cache_dir}) = :directory

@command struct FlattenCompletionParent
    @positional target::String
    @option dry_run::Bool
    @flatten mid::FlattenCompletionMid
    @option output::String
end

@testset "Flattened options and child hints in completion" begin
    for shell in (:bash, :zsh)
        script = Arguably.completion(FlattenCompletionParent, shell; program = "flat-tool")
        # Child-defined completion_hint methods are honored for flattened and nested-flattened options.
        @test occursin("0:--config-file) mode=file ;;", script)
        @test occursin("0:--cache-dir) mode=directory ;;", script)
        # Hidden child options are omitted from suggestions.
        @test !occursin("'--secret'", script)
        # Visible options appear once in declaration order in the generated option list.
        dry_idx = findfirst("--dry-run", script)
        cache_idx = findfirst("--cache-dir", script)
        cfg_idx = findfirst("--config-file", script)
        v_idx = findfirst("-v", script)
        out_idx = findfirst("--output", script)
        @test !isnothing(dry_idx) && !isnothing(cache_idx) && !isnothing(cfg_idx) && !isnothing(v_idx) && !isnothing(out_idx)
        @test first(dry_idx) < first(cache_idx) < first(cfg_idx) < first(v_idx) < first(out_idx)
        # Each option is collected exactly once.
        @test occursin(
            "            options+=('--dry-run' '--no-dry-run' '--cache-dir' '--config-file' '-v' '--verbose' '--no-verbose' '--output')\n",
            script,
        )
    end

    # Programmatic FlattenSpec also preserves child completion_hint.
    prog_schema = Arguably.CommandSchema(
        (
            Arguably.FlattenSpec(:leaf, FlattenCompletionLeaf),
            Arguably.OptionSpec(:mode, OutputFormat; default = json),
        )
    )
    for shell in (:bash, :zsh)
        script = Arguably.completion(prog_schema, shell; program = "prog-flat")
        @test occursin("0:--config-file) mode=file ;;", script)
        @test occursin("0:--mode) values=('json' 'csv'); mode=choices ;;", script)
        @test !occursin("'--secret'", script)
    end
end

end
