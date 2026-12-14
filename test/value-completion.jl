module CompletionValueTests

using Arguably, Test

@enum CompletionFormat json ndjson csv

struct CompletionSpecial end
Arguably.choices(::Type{CompletionSpecial}) = ("has space", "dollar\$literal", "quote'mark")

@command struct CompleteExport
    @positional format::CompletionFormat
    @positional source::String
    @option kind::CompletionFormat = json short = 'k'
    @option destination::String short = 'd'
    @option special::CompletionSpecial
    @option formats::Vector{CompletionFormat}
    @option verbose::Bool short = 'v'
    @option quiet::Bool short = 'q'
end

Arguably.completion_hint(::Type{CompleteExport}, ::Val{:source}) = :file
Arguably.completion_hint(::Type{CompleteExport}, ::Val{:destination}) = :directory
Arguably.completion_hint(::Type{CompleteExport}, ::Val{:kind}) = :file # choices win

@command struct CompleteFormats
    @positional output::String
    @positional formats::Vector{CompletionFormat}
    @option verbose::Bool
end

@command struct CompleteRequiredFormats
    @positional output::String
    @positional formats::Vector{CompletionFormat} required
    @option verbose::Bool
end

@command struct CompleteDirectories
    @positional directories::Vector{String}
end
Arguably.completion_hint(::Type{CompleteDirectories}, ::Val{:directories}) = :directory

@command struct CompleteRenamed
    @option output_format::CompletionFormat long = "fmt" short
end

@command struct CompleteLongAliases
    @positional format::CompletionFormat
    @positional source::String hint = :file
    @option kind::CompletionFormat = json aliases = ("fmt", "output-kind") short = 'k'
    @option destination::String aliases = ("dest",) hint = :directory
    @option verbose::Bool aliases = ("loud",) short = 'v'
end

const FIELD_DIR_HINT = :directory

@command struct CompleteFieldHints
    @positional source::String hint = :file
    @positional suppressed_dir::String hint = :none
    @positional fallback_dir::String
    @positional items::Vector{String} hint = :directory
    @option kind::CompletionFormat = json short = 'k' hint = :directory
    @option destination::String short = 'd' hint = FIELD_DIR_HINT
    @option targets::Vector{String} hint = :directory
end
Arguably.completion_hint(::Type{CompleteFieldHints}, ::Val{:source}) = :directory
Arguably.completion_hint(::Type{CompleteFieldHints}, ::Val{:suppressed_dir}) = :directory
Arguably.completion_hint(::Type{CompleteFieldHints}, ::Val{:fallback_dir}) = :directory
Arguably.completion_hint(::Type{CompleteFieldHints}, ::Val{:destination}) = :file

@command struct CompleteFieldHintsPlain
    @positional source::String
    @positional suppressed_dir::String
    @positional fallback_dir::String
    @positional items::Vector{String}
    @option kind::CompletionFormat = json short = 'k'
    @option destination::String short = 'd'
    @option targets::Vector{String}
end

@subcommands HintGroup CompleteFieldHints CompleteFormats

@command struct InvalidCompletionHint
    @positional path::String
end
Arguably.completion_hint(::Type{InvalidCompletionHint}, ::Val{:path}) = :unknown

@command struct HiddenValueCompletion
    @positional first_kind::CompletionFormat
    @positional destination::String
    @option secret::CompletionFormat = json short = 's' hidden
    @option debug::Bool short = 'd' hidden
end

Arguably.completion_hint(::Type{HiddenValueCompletion}, ::Val{:destination}) = :directory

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
            # Short aliases: listed after a lone `-`, and completing values like long options.
            @test candidates("tool -", "-", ["-"]) == [
                "-h", "--help", "-k", "--kind", "-d", "--destination", "--special",
                "--formats", "-v", "--verbose", "--no-verbose", "-q", "--quiet", "--no-quiet",
            ]
            @test candidates("tool -k", "-k", ["-k"]) == ["-k"]
            @test candidates("tool -k j", "j", ["-k", "j"]) == ["json"]
            @test candidates("tool -vk j", "j", ["-vk", "j"]) == ["json"]
            @test candidates("tool -qvk n", "n", ["-qvk", "n"]) == ["ndjson"]
            @test candidates("tool -k path", "path", ["-k", "path"]) == []
            # A consumed value, an inline value and a flag do not shift positionals.
            @test candidates("tool -k json j", "j", ["-k", "json", "j"]) == ["json"]
            @test candidates("tool -kjson j", "j", ["-kjson", "j"]) == ["json"]
            @test candidates("tool -vq j", "j", ["-vq", "j"]) == ["json"]
            @test candidates("tool -h j", "j", ["-h", "j"]) == []
            if shell === :bash
                @test candidates("tool -kj", "-kj", ["-kj"]) == ["-kjson"]
                @test candidates("tool -vkn", "-vkn", ["-vkn"]) == ["-vkndjson"]
                @test candidates("tool -d path", "path", ["-d", "path"]) == ["path-directory"]
                @test candidates("tool -vdpath", "-vdpath", ["-vdpath"]) == ["-vdpath-directory"]
                # A negative number is a positional, not a bundle.
                @test Set(candidates("tool -1 path", "path", ["-1", "path"])) == Set(("path-directory", "path-file"))
                @test Set(candidates("tool -- -v path", "path", ["--", "-v", "path"])) == Set(("path-directory", "path-file"))
                # A positional starting with an alias letter is not a bundle.
                @test Set(candidates("tool vendor path", "path", ["vendor", "path"])) == Set(("path-directory", "path-file"))
                @test Set(candidates("tool kj path", "path", ["kj", "path"])) == Set(("path-directory", "path-file"))
            else
                @test candidates("tool -kj", "-kj", ["-kj"]) == ["inline:-k", "json"]
                @test candidates("tool -vkn", "-vkn", ["-vkn"]) == ["inline:-vk", "ndjson"]
                @test candidates("tool -d path", "path", ["-d", "path"]) == ["paths:-/-file"]
                @test candidates("tool -vdpath", "-vdpath", ["-vdpath"]) == ["inline:-vd", "paths:-/-file"]
                @test candidates("tool -1 path", "path", ["-1", "path"]) == ["paths:-file"]
                @test candidates("tool -- -v path", "path", ["--", "-v", "path"]) == ["paths:-file"]
                @test candidates("tool vendor path", "path", ["vendor", "path"]) == ["paths:-file"]
                @test candidates("tool kj path", "path", ["kj", "path"]) == ["paths:-file"]
            end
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
            write(path, Arguably.completion(CompleteFormats, shell; program = "tool"))
            @test candidates("tool out json --verbose n", "n", ["out", "json", "--verbose", "n"]) == ["ndjson"]
            @test candidates("tool out -- json csv j", "j", ["out", "--", "json", "csv", "j"]) == ["json"]
            write(path, Arguably.completion(CompleteRequiredFormats, shell; program = "tool"))
            @test candidates("tool out json --verbose n", "n", ["out", "json", "--verbose", "n"]) == ["ndjson"]
            @test candidates("tool out -- json csv j", "j", ["out", "--", "json", "csv", "j"]) == ["json"]
            write(path, Arguably.completion(CompleteDirectories, shell; program = "tool"))
            expected = shell === :bash ? ["path-directory"] : ["paths:-/-file"]
            @test candidates("tool . path", "path", [".", "path"]) == expected
            write(path, Arguably.completion(CompleteRenamed, shell; program = "tool"))
            @test candidates("tool --fmt j", "j", ["--fmt", "j"]) == ["json"]
            @test candidates("tool -o n", "n", ["-o", "n"]) == ["ndjson"]
            if shell === :bash
                @test candidates("tool --fmt=j", "j", ["--fmt", "=", "j"]) == ["json"]
            else
                @test candidates("tool --fmt=j", "j", ["--fmt=j"]) == ["inline:--fmt=", "json"]
            end
            # Hidden options and switches still complete values and preserve positional indices when typed.
            write(path, Arguably.completion(HiddenValueCompletion, shell; program = "tool"))
            @test candidates("tool --secret j", "j", ["--secret", "j"]) == ["json"]
            @test candidates("tool -s j", "j", ["-s", "j"]) == ["json"]
            @test candidates("tool --secret json j", "j", ["--secret", "json", "j"]) == ["json"]
            @test candidates("tool -s json j", "j", ["-s", "json", "j"]) == ["json"]
            @test candidates("tool -sjson j", "j", ["-sjson", "j"]) == ["json"]
            @test candidates("tool --debug j", "j", ["--debug", "j"]) == ["json"]
            @test candidates("tool -d j", "j", ["-d", "j"]) == ["json"]
            @test candidates("tool --no-debug j", "j", ["--no-debug", "j"]) == ["json"]
            @test candidates("tool -ds json j", "j", ["-ds", "json", "j"]) == ["json"]
            if shell === :bash
                @test candidates("tool --secret=j", "j", ["--secret", "=", "j"]) == ["json"]
                @test candidates("tool --secret=j", "--secret=j", ["--secret=j"]) == ["--secret=json"]
                @test candidates("tool --secret=json j", "j", ["--secret", "=", "json", "j"]) == ["json"]
                @test candidates("tool -sj", "-sj", ["-sj"]) == ["-sjson"]
                @test candidates("tool -d json path", "path", ["-d", "json", "path"]) == ["path-directory"]
            else
                @test candidates("tool --secret=j", "j", ["--secret=j"]) == ["inline:--secret=", "json"]
                @test candidates("tool --secret=json j", "j", ["--secret=json", "j"]) == ["json"]
                @test candidates("tool -sj", "-sj", ["-sj"]) == ["inline:-s", "json"]
                @test candidates("tool -d json path", "path", ["-d", "json", "path"]) == ["paths:-/-file"]
            end

            write(path, Arguably.completion(CompleteFieldHints, shell; program = "tool"))
            dir_only = shell === :bash ? ["path-directory"] : ["paths:-/-file"]
            file_or_dir = shell === :bash ? Set(("path-directory", "path-file")) : Set(("paths:-file",))
            # Choices take precedence over field hint.
            @test candidates("tool --kind j", "j", ["--kind", "j"]) == ["json"]
            @test candidates("tool -k n", "n", ["-k", "n"]) == ["ndjson"]
            # Field hint overrides completion_hint method (including via constant symbol).
            @test candidates("tool --destination path", "path", ["--destination", "path"]) == dir_only
            @test candidates("tool -d path", "path", ["-d", "path"]) == dir_only
            @test Set(candidates("tool path", "path", ["path"])) == file_or_dir
            # Explicit hint=:none suppresses a completion_hint method returning :directory.
            @test Set(candidates("tool src path", "path", ["src", "path"])) == file_or_dir
            # Omitted hint falls back to completion_hint method.
            @test candidates("tool src sup path", "path", ["src", "sup", "path"]) == dir_only
            # Vector positional and vector option with hint.
            @test candidates("tool src sup dir path", "path", ["src", "sup", "dir", "path"]) == dir_only
            @test candidates("tool src sup dir one path", "path", ["src", "sup", "dir", "one", "path"]) == dir_only
            @test candidates("tool --targets path", "path", ["--targets", "path"]) == dir_only
            @test candidates("tool --targets one --targets path", "path", ["--targets", "one", "--targets", "path"]) == dir_only

            # Subcommand group with field hints.
            write(path, Arguably.completion(HintGroup, shell; program = "tool"))
            @test candidates("tool complete-field-hints --destination path", "path", ["complete-field-hints", "--destination", "path"]) == dir_only
            @test candidates("tool complete-field-hints src sup path", "path", ["complete-field-hints", "src", "sup", "path"]) == dir_only
            @test candidates("tool complete-field-hints --kind j", "j", ["complete-field-hints", "--kind", "j"]) == ["json"]
            @test candidates("tool complete-formats out j", "j", ["complete-formats", "out", "j"]) == ["json"]

            # Long aliases: value completion and positional tracking in bash and zsh.
            write(path, Arguably.completion(CompleteLongAliases, shell; program = "tool"))
            @test candidates("tool --fmt j", "j", ["--fmt", "j"]) == ["json"]
            @test candidates("tool --output-kind n", "n", ["--output-kind", "n"]) == ["ndjson"]
            @test candidates("tool --dest path", "path", ["--dest", "path"]) == dir_only
            @test candidates("tool --fmt json j", "j", ["--fmt", "json", "j"]) == ["json"]
            @test candidates("tool --fmt=json j", "j", shell === :bash ? ["--fmt", "=", "json", "j"] : ["--fmt=json", "j"]) == ["json"]
            @test candidates("tool --loud j", "j", ["--loud", "j"]) == ["json"]
            @test candidates("tool --loud=false j", "j", shell === :bash ? ["--loud", "=", "false", "j"] : ["--loud=false", "j"]) == ["json"]
            @test Set(candidates("tool --fmt json csv path", "path", ["--fmt", "json", "csv", "path"])) == file_or_dir
            @test Set(candidates("tool --loud json path", "path", ["--loud", "json", "path"])) == file_or_dir
            if shell === :bash
                @test candidates("tool --fmt=j", "j", ["--fmt", "=", "j"]) == ["json"]
                @test candidates("tool --output-kind=", "", ["--output-kind", "="]) == ["json", "ndjson", "csv"]
                @test candidates("tool --fmt=j", "--fmt=j", ["--fmt=j"]) == ["--fmt=json"]
                @test candidates("tool --dest=path", "path", ["--dest", "=", "path"]) == ["path-directory"]
            else
                @test candidates("tool --fmt=j", "j", ["--fmt=j"]) == ["inline:--fmt=", "json"]
                @test candidates("tool --output-kind=", "", ["--output-kind="]) == ["inline:--output-kind=", "json", "ndjson", "csv"]
                @test candidates("tool --dest=path", "path", ["--dest=path"]) == ["inline:--dest=", "paths:-/-file"]
            end
        end
    end

    # Parsing and help are unchanged by field completion hints.
    parsed = Arguably.parse(
        CompleteFieldHints,
        ["src.txt", "sup", "fb", "a", "b", "--kind=csv", "-d", "out", "--targets", "t1", "--targets", "t2"],
    )
    @test parsed.source == "src.txt"
    @test parsed.suppressed_dir == "sup"
    @test parsed.fallback_dir == "fb"
    @test parsed.items == ["a", "b"]
    @test parsed.kind == csv
    @test parsed.destination == "out"
    @test parsed.targets == ["t1", "t2"]
    @test sprint(io -> Arguably.help(io, CompleteFieldHints; program = "tool")) ==
        sprint(io -> Arguably.help(io, CompleteFieldHintsPlain; program = "tool"))
end

end
