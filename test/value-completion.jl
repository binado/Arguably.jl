module CompletionValueTests

using Arguably, Test

@enum CompletionFormat json ndjson csv

struct CompletionSpecial end
Arguably.choices(::Type{CompletionSpecial}) = ("has space", "dollar\$literal", "quote'mark")

@command struct CompleteExport
    @positional format::CompletionFormat
    @positional source::String
    @option kind::CompletionFormat = json
    @option destination::String
    @option special::CompletionSpecial
    @option formats::Vector{CompletionFormat}
    @flag verbose::Bool
end

Arguably.completion_hint(::Type{CompleteExport}, ::Val{:source}) = :file
Arguably.completion_hint(::Type{CompleteExport}, ::Val{:destination}) = :directory
Arguably.completion_hint(::Type{CompleteExport}, ::Val{:kind}) = :file # choices win

@command struct InvalidCompletionHint
    @positional path::String
end
Arguably.completion_hint(::Type{InvalidCompletionHint}, ::Val{:path}) = :unknown

@testset "Static value completions" begin
    @test_throws ArgumentError Arguably.completion(InvalidCompletionHint, :bash)
    bash_driver = raw"""
    source "$1"
    read -r _ _ fn _ < <(complete -p tool)
    shift
    COMP_LINE=$1
    replacement=$2
    shift 2
    COMP_WORDS=(tool "$@")
    COMP_CWORD=$#
    "$fn" tool "$replacement" ""
    for match in "${COMPREPLY[@]}"; do printf '%s\n' "$match"; done
    """
    zsh_driver = raw"""
    compdef() { fn="$1"; }
    compadd() { shift; printf '%s\n' "$@"; }
    compset() { printf 'inline:%s\n' "$2"; }
    _files() { printf 'paths:%s\n' "$1-file"; }
    source "$1"
    shift
    shift 2
    words=(tool "$@")
    CURRENT=$#words
    "$fn"
    """

    mktempdir() do dir
        mkpath(joinpath(dir, "path-directory"))
        touch(joinpath(dir, "path-file"))
        for (shell, driver) in ((:bash, bash_driver), (:zsh, zsh_driver))
            executable = Sys.which(string(shell))
            isnothing(executable) && continue
            path = joinpath(dir, string(shell))
            write(path, Arguably.completion(CompleteExport, shell; program = "tool"))
            function candidates(line, replacement, words)
                cmd = Cmd(`$executable -c $driver completion-test $path $line $replacement $words`; dir)
                return split(read(cmd, String), '\n'; keepempty = false)
            end
            @test candidates("tool j", "j", ["j"]) == ["json"]
            @test candidates("tool -- j", "j", ["--", "j"]) == ["json"]
            @test candidates("tool --kind j", "j", ["--kind", "j"]) == ["json"]
            @test candidates("tool --kind n", "n", ["--kind", "n"]) == ["ndjson"]
            @test candidates("tool --kind path", "path", ["--kind", "path"]) == []
            @test candidates("tool --special q", "q", ["--special", "q"]) == ["quote'mark"]
            @test candidates("tool --special d", "d", ["--special", "d"]) == ["dollar\$literal"]
            @test candidates("tool --special h", "h", ["--special", "h"]) == ["has space"]
            @test candidates("tool --v", "--v", ["--v"]) == ["--verbose"]
            # A repeated option completes its element choices on each occurrence.
            @test candidates("tool --formats j", "j", ["--formats", "j"]) == ["json"]
            @test candidates("tool --formats json --formats n", "n", ["--formats", "json", "--formats", "n"]) == ["ndjson"]
            @test candidates("tool --formats json --f", "--f", ["--formats", "json", "--f"]) == ["--formats"]
            if shell === :bash
                @test candidates("tool --kind=j", "j", ["--kind", "=", "j"]) == ["json"]
                @test candidates("tool --kind=", "", ["--kind", "="]) == ["json", "ndjson", "csv"]
                @test candidates("tool --formats=csv --formats=n", "n", ["--formats", "=", "csv", "--formats", "=", "n"]) == ["ndjson"]
                # Readline can be configured not to split at '='.
                @test candidates("tool --kind=j", "--kind=j", ["--kind=j"]) == ["--kind=json"]
                @test candidates("tool --destination=path", "path", ["--destination", "=", "path"]) == ["path-directory"]
                @test candidates("tool --destination path", "path", ["--destination", "path"]) == ["path-directory"]
                @test Set(candidates("tool json path", "path", ["json", "path"])) == Set(("path-directory", "path-file"))
            else
                @test candidates("tool --kind=j", "j", ["--kind=j"]) == ["inline:--kind=", "json"]
                @test candidates("tool --kind=", "", ["--kind="]) == ["inline:--kind=", "json", "ndjson", "csv"]
                @test candidates("tool --formats=csv --formats=n", "n", ["--formats=csv", "--formats=n"]) == ["inline:--formats=", "ndjson"]
                @test candidates("tool --destination=path", "path", ["--destination=path"]) == ["inline:--destination=", "paths:-/-file"]
                @test candidates("tool --destination path", "path", ["--destination", "path"]) == ["paths:-/-file"]
                @test candidates("tool json path", "path", ["json", "path"]) == ["paths:-file"]
            end
        end
    end
end

end
