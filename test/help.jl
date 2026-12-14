module HelpTests

using Arguably
using Test

"Inspect a simulated catalog."
@command struct Inspect
    "Catalog identifier."
    @positional catalog::String
    "Scale to apply."
    @positional scale::Float64
    "Number of attempts."
    @option retries::Int = 3
    "Print extra details."
    @option verbose::Bool
end

@command struct Required
    @option output_file::String
end

@command struct Publish
    @positional file::String
    @option verbose::Bool
    "Where to publish."
    @option destination::String short = 'd'
end

"Export catalog data."
@command struct ExportCatalog
    @option output_file::String
end

"Fetch a resource."
@command struct Fetch
    "Resource to fetch."
    @positional source::String
    "Write output to a file."
    @option output::String = "-" short = 'o'
    "Nesting level."
    @option level::Int = 0 short = 'l'
    "Print progress."
    @option verbose::Bool short = 'v'
    @option quiet::Bool short = 'q'
    "Number of attempts."
    @option retries::Int = 1
    "Tags to attach."
    @option tags::Vector{String} short = 't'
end

"Manage simulated catalogs."
@subcommands CatalogTool Inspect ExportCatalog
@subcommands ReversedTool ExportCatalog Inspect

complete_handler(cmd::Inspect) = (:inspect, cmd.catalog)
complete_handler(cmd::ExportCatalog) = (:export, cmd.output_file)

const help_default_calls = Ref(0)
function throwing_default()
    help_default_calls[] += 1
    error("default should not be evaluated during help")
end

@command struct CopyOptional
    "Source file."
    @positional source::String
    "Destination path."
    @positional destination::String = throwing_default()
    "Optional limit."
    @positional limit::Union{Nothing, Int}
    "Extra paths."
    @positional extras::Vector{String}
end

@command struct CopyRequiredCollection
    "Destination directory."
    @positional destination::String
    "Source files."
    @positional sources::Vector{String} required
    "Labels to attach."
    @option tags::Vector{String} required short = 't'
end

@testset "Help formatting" begin
    help = Arguably.help(Inspect; program = "tool inspect")
    @test occursin("Usage: tool inspect [options] <catalog> <scale>", help)
    @test occursin("Inspect a simulated catalog.", help)
    @test occursin("Catalog identifier.", help)
    @test occursin("Number of attempts.", help)
    required_help = Arguably.help(Required)
    @test !occursin("No documentation found", required_help)
    @test startswith(required_help, "Usage: required --output-file <String>\n")
    publish_help = Arguably.help(Publish)
    @test startswith(publish_help, "Usage: publish --destination <String> [options] <file>\n")
    @test occursin("  -d, --destination <String>  Where to publish. (required)", publish_help)

    fetch_help = Arguably.help(Fetch)
    @test occursin("\n  -o, --output <String>  Write output to a file.\n", fetch_help)
    @test occursin("\n  -v, --verbose / --no-verbose  Print progress.\n", fetch_help)
    @test occursin("\n  -q, --quiet / --no-quiet  \n", fetch_help)
    @test occursin("\n  --retries <Int64>  Number of attempts.\n", fetch_help)
    @test occursin("\n  -t, --tags <String>...  Tags to attach.\n", fetch_help)
    @test occursin("\n  -h, --help  Show this help.\n", fetch_help)

    group_help = Arguably.help(CatalogTool)
    @test occursin("Usage: catalog-tool <command> [arguments]", group_help)
    @test occursin("Manage simulated catalogs.", group_help)
    @test occursin("Inspect a simulated catalog.", group_help)
    @test occursin("Export catalog data.", group_help)
    @test findfirst("  inspect  ", group_help) < findfirst("  export-catalog  ", group_help)

    reversed_help = Arguably.help(ReversedTool)
    @test findfirst("  export-catalog  ", reversed_help) < findfirst("  inspect  ", reversed_help)

    help_default_calls[] = 0
    copy_help = Arguably.help(CopyOptional)
    @test help_default_calls[] == 0
    @test startswith(copy_help, "Usage: copy-optional <source> [destination] [limit] [extras]...\n")
    @test occursin("  source  Source file.\n", copy_help)
    @test occursin("  destination  Destination path. (optional)\n", copy_help)
    @test occursin("  limit  Optional limit. (optional)\n", copy_help)
    @test occursin("  extras  Extra paths. (optional)\n", copy_help)

    req_coll_help = Arguably.help(CopyRequiredCollection)
    @test startswith(req_coll_help, "Usage: copy-required-collection --tags <String>... <destination> <sources>...\n")
    @test occursin("  destination  Destination directory.\n", req_coll_help)
    @test occursin("  sources  Source files.\n", req_coll_help)
    @test !occursin("(optional)", req_coll_help)
    @test occursin("  -t, --tags <String>...  Labels to attach. (required)\n", req_coll_help)
end

@testset "Terminal styling" begin
    buffer = IOBuffer()
    styled = IOContext(buffer, :color => true)
    plain = IOContext(buffer, :color => false)
    strip_sgr(text) = replace(text, r"\e\[[0-9;]*m" => "")
    has_sgr(text) = occursin("\e[", text)
    child_help = Arguably.help(Inspect; program = "tool inspect")
    error_text = "tool inspect: missing required argument catalog\nTry 'tool inspect --help' for more information.\n"

    withenv("NO_COLOR" => nothing, "FORCE_COLOR" => nothing) do
        @test isnothing(Arguably.help(buffer, Inspect; program = "tool inspect"))
        @test String(take!(buffer)) == child_help
        Arguably.help(styled, Inspect; program = "tool inspect")
        rendered = String(take!(buffer))
        @test has_sgr(rendered)
        @test strip_sgr(rendered) == child_help

        for (out, err) in ((styled, plain), (plain, styled))
            @test Arguably.main(complete_handler, CatalogTool, ["inspect", "--help"]; program = "tool", out, err) == 0
            rendered = String(take!(buffer))
            @test has_sgr(rendered) == (out === styled)
            @test strip_sgr(rendered) == child_help

            @test Arguably.main(complete_handler, CatalogTool, ["inspect"]; program = "tool", out, err) == 2
            rendered = String(take!(buffer))
            @test has_sgr(rendered) == (err === styled)
            @test strip_sgr(rendered) == error_text
        end
    end

    theme = Arguably.ColorTheme(highlight = :magenta, error = :yellow)
    Arguably.help(buffer, Inspect; program = "tool inspect", color = :always, theme)
    @test occursin("\e[35m", String(take!(buffer)))
    Arguably.help(styled, Inspect; program = "tool inspect", color = :never, theme)
    @test String(take!(buffer)) == child_help

    group_help = Arguably.help(CatalogTool)
    for (no_color, force_color, color, expected) in (
            ("1", "1", :auto, false),
            ("", "1", :auto, true),
            (nothing, "", :auto, false),
            ("1", nothing, :always, true),
            (nothing, "1", :never, false),
        )
        withenv("NO_COLOR" => no_color, "FORCE_COLOR" => force_color) do
            @test Arguably.main(complete_handler, CatalogTool, String[]; out = buffer, color) == 0
            rendered = String(take!(buffer))
            @test has_sgr(rendered) == expected
            @test strip_sgr(rendered) == group_help
            @test Arguably.help(CatalogTool) == group_help
        end
    end
    @test_throws ArgumentError Arguably.help(buffer, Inspect; color = "always")
    @test_throws ArgumentError Arguably.main(complete_handler, CatalogTool, ["--help"]; color = :invalid)

    withenv("FORCE_COLOR" => "1", "NO_COLOR" => nothing) do
        caught = try
            Arguably.parse(CatalogTool, ["inspect", "-h"]; program = "tool")
        catch err
            err
        end
        @test caught isa Arguably.HelpRequested
        @test caught.text == child_help
        @test sprint(showerror, caught; context = :color => true) == child_help
        @test Arguably.HelpRequested("custom").text == "custom"
    end
end

@command struct HelpRenamedOptions
    "Identity file."
    @option identity_file::String long = "identity" short

    "Port number."
    @option port_num::Int = 22 short

    "Dry run."
    @option dry_run::Bool long = "custom" short
end

@testset "Help with inferred short aliases and long name overrides" begin
    text = Arguably.help(HelpRenamedOptions; program = "tool")
    @test occursin("Usage: tool --identity <String> [options]", text)
    @test occursin("-i, --identity <String>", text)
    @test occursin("-p, --port-num <Int64>", text)
    @test occursin("-d, --custom", text)
    @test !occursin("--identity-file", text)
    @test !occursin("--dry-run", text)
end

@command struct ThrowingHooksHelp
    "Port number."
    @positional port::Int parser = (_ -> error("parser should not run")) validate = (_ -> error("validate should not run"))
    "Limit value."
    @option limit::Int = 10 parser = (_ -> error("parser should not run")) validate = (_ -> error("validate should not run"))
end

@testset "Help skips field hooks" begin
    rendered = Arguably.help(ThrowingHooksHelp)
    @test occursin("Usage: throwing-hooks-help [options] <port>", rendered)
    @test occursin("--limit <Int64>", rendered)
end

@enum HelpFormat json csv

@command struct CustomHelp
    "Input file."
    @positional input::String value_name = "SRC"

    "Extra files."
    @positional extras::Vector{String} value_name = "FILE" required

    "Destination path."
    @option output::String value_name = "DEST"

    "Optional config."
    @option config::Union{Nothing, String} value_name = "FILE" short = 'c'

    "Tags to attach."
    @option tags::Vector{HelpFormat} value_name = "TAG"

    "Internal token."
    @option secret_token::String = "dev" short = 's' hidden

    "Hidden required key."
    @option api_key::String hidden

    "Internal flag."
    @option debug::Bool short = 'd' hidden
end

@command struct CustomOptionalHelp
    "Input file."
    @positional input::String value_name = "SRC"

    "Output format."
    @positional format::Union{Nothing, HelpFormat} value_name = "FMT"
end

@command struct OnlyHiddenOptions
    "Target."
    @positional target::String value_name = "HOST"

    "Hidden option."
    @option token::String = "none" hidden

    "Hidden flag."
    @option trace::Bool short = 't' hidden
end

@testset "Custom placeholders and hidden options" begin
    text = Arguably.help(CustomHelp)
    @test text == """
        Usage: custom-help --output <DEST> [options] <SRC> <FILE>...

        Arguments:
          SRC  Input file.
          FILE  Extra files.

        Options:
          --output <DEST>  Destination path. (required)
          -c, --config <FILE>  Optional config.
          --tags <TAG>...  Tags to attach. [possible values: "json", "csv"]
          -h, --help  Show this help.
        """

    optional_text = Arguably.help(CustomOptionalHelp)
    @test optional_text == """
        Usage: custom-optional-help <SRC> [FMT]

        Arguments:
          SRC  Input file.
          FMT  Output format. [possible values: "json", "csv"] (optional)

        Options:
          -h, --help  Show this help.
        """

    only_hidden = Arguably.help(OnlyHiddenOptions)
    @test only_hidden == """
        Usage: only-hidden-options <HOST>

        Arguments:
          HOST  Target.

        Options:
          -h, --help  Show this help.
        """
end

@command struct HelpLongAliases
    "Output file."
    @option output_file::String aliases = ("target", "dest") short

    "Dry run."
    @option dry_run::Bool aliases = ("simulate",)
end

@testset "Help keeps option names canonical with aliases" begin
    text = Arguably.help(HelpLongAliases; program = "tool")
    @test occursin("Usage: tool --output-file <String> [options]", text)
    @test occursin("-o, --output-file <String>", text)
    @test occursin("--dry-run / --no-dry-run", text)
    @test !occursin("--target", text)
    @test !occursin("--dest", text)
    @test !occursin("--simulate", text)
    @test !occursin("--no-simulate", text)
end

end
