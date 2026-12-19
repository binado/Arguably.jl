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
    @test occursin("Usage: tool inspect [OPTIONS] <catalog> <scale>", help)
    @test occursin("Inspect a simulated catalog.", help)
    @test occursin("Catalog identifier.", help)
    @test occursin("Number of attempts.", help)
    required_help = Arguably.help(Required)
    @test !occursin("No documentation found", required_help)
    @test startswith(required_help, "Usage: required --output-file <String>\n")
    publish_help = Arguably.help(Publish)
    @test startswith(publish_help, "Usage: publish [OPTIONS] --destination <String> <file>\n")
    @test occursin("  -d, --destination <String>\n          Where to publish.\n", publish_help)
    @test !occursin("(required)", publish_help)

    fetch_help = Arguably.help(Fetch)
    @test occursin("\n  -o, --output <String>\n          Write output to a file.\n", fetch_help)
    @test occursin("\n  -v, --verbose / --no-verbose\n          Print progress.\n", fetch_help)
    @test occursin("\n  -q, --quiet / --no-quiet\n", fetch_help)
    @test occursin("\n  --retries <$(Int)>\n          Number of attempts.\n", fetch_help)
    @test occursin("\n  -t, --tags <String>...\n          Tags to attach.\n", fetch_help)
    @test occursin("\n  -h, --help\n          Print help (see a summary with '-h')\n", fetch_help)

    group_help = Arguably.help(CatalogTool)
    @test occursin("Usage: catalog-tool [OPTIONS]\n       catalog-tool <COMMAND>", group_help)
    @test occursin("Manage simulated catalogs.", group_help)
    @test occursin("Inspect a simulated catalog.", group_help)
    @test occursin("Export catalog data.", group_help)
    @test findfirst("  inspect", group_help) < findfirst("  export-catalog", group_help)

    reversed_help = Arguably.help(ReversedTool)
    @test findfirst("  export-catalog", reversed_help) < findfirst("  inspect", reversed_help)

    help_default_calls[] = 0
    copy_help = Arguably.help(CopyOptional)
    @test help_default_calls[] == 0
    @test startswith(copy_help, "Usage: copy-optional <source> [destination] [limit] [extras]...\n")
    @test occursin("  <source>\n          Source file.\n", copy_help)
    @test occursin("  [destination]\n          Destination path.\n", copy_help)
    @test occursin("  [limit]\n          Optional limit.\n", copy_help)
    @test occursin("  [extras]...\n          Extra paths.\n", copy_help)
    @test !occursin("(optional)", copy_help)

    req_coll_help = Arguably.help(CopyRequiredCollection)
    @test startswith(req_coll_help, "Usage: copy-required-collection --tags <String>... <destination> <sources>...\n")
    @test occursin("  <destination>\n          Destination directory.\n", req_coll_help)
    @test occursin("  <sources>...\n          Source files.\n", req_coll_help)
    @test !occursin("(optional)", req_coll_help)
    @test !occursin("(required)", req_coll_help)
    @test occursin("  -t, --tags <String>...\n          Labels to attach.\n", req_coll_help)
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
        for (args, long) in ((["inspect", "-h"], false), (["inspect", "--help"], true))
            caught = try
                Arguably.parse(CatalogTool, args; program = "tool")
            catch err
                err
            end
            @test caught isa Arguably.HelpRequested
            @test caught.text == Arguably.help(Inspect; program = "tool inspect", long)
            if long
                @test sprint(showerror, caught; context = :color => true) == child_help
            end
        end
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
    @test occursin("Usage: tool [OPTIONS] --identity <String>", text)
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
    @test occursin("Usage: throwing-hooks-help [OPTIONS] <port>", rendered)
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
        Usage: custom-help [OPTIONS] --output <DEST> <SRC> <FILE>...

        Arguments:
          <SRC>
                  Input file.

          <FILE>...
                  Extra files.

        Options:
          --output <DEST>
                  Destination path.

          -c, --config <FILE>
                  Optional config.

          --tags <TAG>...
                  Tags to attach.

                  [possible values: json, csv]

          -h, --help
                  Print help (see a summary with '-h')
        """

    optional_text = Arguably.help(CustomOptionalHelp)
    @test optional_text == """
        Usage: custom-optional-help <SRC> [FMT]

        Arguments:
          <SRC>
                  Input file.

          [FMT]
                  Output format.

                  [possible values: json, csv]

        Options:
          -h, --help
                  Print help (see a summary with '-h')
        """

    only_hidden = Arguably.help(OnlyHiddenOptions)
    @test only_hidden == """
        Usage: only-hidden-options <HOST>

        Arguments:
          <HOST>
                  Target.

        Options:
          -h, --help
                  Print help (see a summary with '-h')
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
    @test occursin("Usage: tool [OPTIONS] --output-file <String>", text)
    @test occursin("-o, --output-file <String>", text)
    @test occursin("--dry-run / --no-dry-run", text)
    @test !occursin("--target", text)
    @test !occursin("--dest", text)
    @test !occursin("--simulate", text)
    @test !occursin("--no-simulate", text)
end

struct HelpQuotedChoice end
Arguably.choices(::Type{HelpQuotedChoice}) = ("fast", "has space", "")

@command struct QuotedChoices
    "Speed setting."
    @option mode::HelpQuotedChoice
end

@testset "Clap help layout" begin
    long = Arguably.help(Inspect; program = "tool inspect")
    @test long == """
        Inspect a simulated catalog.

        Usage: tool inspect [OPTIONS] <catalog> <scale>

        Arguments:
          <catalog>
                  Catalog identifier.

          <scale>
                  Scale to apply.

        Options:
          --retries <$(Int)>
                  Number of attempts.

          --verbose / --no-verbose
                  Print extra details.

          -h, --help
                  Print help (see a summary with '-h')
        """
    @test !occursin("Arguments:", Arguably.help(Required))
    @test !occursin("Commands:", long)
    @test !endswith(long, "\n\n")
    positions = [findfirst(label, long) for label in ("Usage:", "Arguments:", "Options:")]
    @test all(!isnothing, positions)
    @test issorted(first.(positions))

    short = Arguably.help(Inspect; program = "tool inspect", long = false)
    @test short == """
        Inspect a simulated catalog.

        Usage: tool inspect [OPTIONS] <catalog> <scale>

        Arguments:
          <catalog>  Catalog identifier.
          <scale>    Scale to apply.

        Options:
          --retries <$(Int)>         Number of attempts.
          --verbose / --no-verbose  Print extra details.
          -h, --help                Print help (see more with '--help')
        """
    @test !occursin("\n\n  --verbose", short)

    group = Arguably.help(CatalogTool)
    @test group == """
        Manage simulated catalogs.

        Usage: catalog-tool [OPTIONS]
               catalog-tool <COMMAND>

        Commands:
          inspect         Inspect a simulated catalog.
          export-catalog  Export catalog data.

        Options:
          -h, --help
                  Print help (see a summary with '-h')
        """
    @test !occursin("Arguments:", group)
    short_group = Arguably.help(CatalogTool; long = false)
    @test occursin("  inspect         Inspect a simulated catalog.\n", short_group)
    @test occursin("  export-catalog  Export catalog data.\n", short_group)
    @test occursin("  -h, --help  Print help (see more with '--help')\n", short_group)

    sub_long = Arguably.help(Inspect; program = "catalog-tool inspect")
    sub_short = Arguably.help(Inspect; program = "catalog-tool inspect", long = false)
    @test startswith(sub_long, "Inspect a simulated catalog.\n\nUsage: catalog-tool inspect [OPTIONS] <catalog> <scale>\n")
    @test occursin("  <catalog>\n          Catalog identifier.\n", sub_long)
    @test occursin("  <catalog>  Catalog identifier.\n", sub_short)

    quoted = Arguably.help(QuotedChoices)
    mode = "--mode <$(HelpQuotedChoice)>"
    @test occursin("$mode\n          Speed setting.\n\n          [possible values: fast, \"has space\", \"\"]\n", quoted)
    @test !occursin("Possible values:", quoted)
    quoted_short = Arguably.help(QuotedChoices; long = false)
    @test occursin("$mode  Speed setting. [possible values: fast, \"has space\", \"\"]\n", quoted_short)
    @test !occursin("Possible values:", quoted_short)

    for (args, long_form) in ((["-h"], false), (["--help"], true), (["-vh"], false))
        caught = try
            Arguably.parse(Fetch, args)
        catch err
            err
        end
        @test caught isa Arguably.HelpRequested
        @test caught.text == Arguably.help(Fetch; long = long_form)
    end

    for (args, long_form) in ((String[], true), (["-h"], false), (["--help"], true))
        caught = try
            Arguably.parse(CatalogTool, args)
        catch err
            err
        end
        @test caught isa Arguably.HelpRequested
        @test caught.text == Arguably.help(CatalogTool; long = long_form)
    end
end

@testset "Standalone CommandSchema and partial help" begin
    view_schema = Arguably.CommandSchema(
        (
            Arguably.PositionalSpec(:input, String; description = "Input path."),
            Arguably.OptionSpec(:output_file, String; short = 'o', description = "Output path."),
            Arguably.OptionSpec(:verbose, Bool; short = 'v', description = "Verbose output."),
        );
        description = "Process an input file.",
    )
    rendered = Arguably.help(view_schema)
    @test startswith(rendered, "Process an input file.\n\nUsage: command [OPTIONS] --output-file <String> <input>\n")
    @test occursin("  -o, --output-file <String>", rendered)

    io = IOBuffer()
    @test Arguably.help(io, view_schema; program = "proc", long = false) === nothing
    short_rendered = String(take!(io))
    @test startswith(short_rendered, "Process an input file.\n\nUsage: proc [OPTIONS] --output-file <String> <input>\n")

    # type=Nothing with empty description must not render Core.Nothing's docstring.
    no_desc = Arguably.CommandSchema((Arguably.OptionSpec(:port, Int),))
    @test startswith(Arguably.help(no_desc), "Usage: command --port <Int64>\n")

    # Typed CommandSchema falls back to type docstring when description is empty, and overrides when non-empty.
    typed_fallback = Arguably.CommandSchema(ExportCatalog, (Arguably.OptionSpec(:output_file, String),))
    @test startswith(Arguably.help(typed_fallback), "Export catalog data.\n\nUsage: export-catalog --output-file <String>\n")
    typed_override = Arguably.CommandSchema(
        ExportCatalog,
        (Arguably.OptionSpec(:output_file, String),);
        description = "Custom summary.",
    )
    @test startswith(Arguably.help(typed_override), "Custom summary.\n\nUsage: export-catalog --output-file <String>\n")

    # partial=true folds options without defaults into [OPTIONS] while keeping positionals.
    @test startswith(Arguably.help(Required; partial = true), "Usage: required [OPTIONS]\n")
    @test startswith(Arguably.help(Publish; partial = true), "Usage: publish [OPTIONS] <file>\n")
    @test startswith(Arguably.help(view_schema; partial = true), "Process an input file.\n\nUsage: command [OPTIONS] <input>\n")

    io_partial = IOBuffer()
    @test Arguably.help(io_partial, view_schema; program = "proc", partial = true) === nothing
    @test startswith(String(take!(io_partial)), "Process an input file.\n\nUsage: proc [OPTIONS] <input>\n")

    # A command with no visible options does not gain [OPTIONS] under partial=true.
    positional_only = Arguably.CommandSchema((Arguably.PositionalSpec(:input, String),))
    @test startswith(Arguably.help(positional_only; partial = true), "Usage: command <input>\n")

    # Throwing default thunks must not be evaluated during partial=true help.
    help_default_calls[] = 0
    throwing_schema = Arguably.CommandSchema(
        (
            Arguably.OptionSpec(:dest, String; default = throwing_default),
            Arguably.OptionSpec(:required_opt, String),
        )
    )
    @test startswith(Arguably.help(throwing_schema; partial = true), "Usage: command [OPTIONS]\n")
    @test help_default_calls[] == 0
end

@command struct FlattenLogging
    "Log level."
    @option level::String = "info"
    "Verbose logging."
    @option verbose::Bool short = 'v'
    @option secret::String = "x" hidden
end

@command struct FlattenAuth
    "API token."
    @option token::String
    @option internal_key::String hidden
end

@command struct FlattenNestedMid
    "Mid-level option."
    @option region::String
    @flatten logging::FlattenLogging
end

@command struct FlattenParentRegular
    @positional input::String
    @option dry_run::Bool
    @flatten logging::FlattenLogging
    @flatten auth::FlattenAuth
    @option format::String
end

@command struct FlattenParentPartialChild
    @positional input::String
    @option env::String
    @flatten auth::Arguably.Partial schema = Arguably.schema(FlattenAuth) partial
end

@command struct FlattenParentNested
    @positional input::String
    @flatten mid::FlattenNestedMid
end

@command struct FlattenParentNestedPartial
    @positional input::String
    @option env::String
    @flatten mid::Arguably.Partial schema = Arguably.schema(FlattenNestedMid) partial
end

@command struct FlattenOnlyHiddenChild
    @option hidden_flag::Bool hidden
end

@command struct FlattenParentHiddenOnly
    @option required_opt::String
    @flatten hidden_child::FlattenOnlyHiddenChild
end

@testset "Flattened options in help" begin
    regular = Arguably.help(FlattenParentRegular)
    @test startswith(regular, "Usage: flatten-parent-regular [OPTIONS] --token <String> --format <String> <input>\n")
    # Visible options appear once in declaration order; hidden child options stay omitted.
    options_section = last(split(regular, "Options:\n"; limit = 2))
    dry_idx = findfirst("  --dry-run / --no-dry-run", options_section)
    level_idx = findfirst("  --level <String>", options_section)
    verbose_idx = findfirst("  -v, --verbose / --no-verbose", options_section)
    token_idx = findfirst("  --token <String>", options_section)
    format_idx = findfirst("  --format <String>", options_section)
    @test !isnothing(dry_idx) && !isnothing(level_idx) && !isnothing(verbose_idx) && !isnothing(token_idx) && !isnothing(format_idx)
    @test first(dry_idx) < first(level_idx) < first(verbose_idx) < first(token_idx) < first(format_idx)
    @test length(findall("  --level <String>", options_section)) == 1
    @test length(findall("  --token <String>", options_section)) == 1
    @test !occursin("--secret", regular)
    @test !occursin("--internal-key", regular)

    # Partial flattened child folds its required options into [OPTIONS] while keeping parent required options/positionals.
    partial_child = Arguably.help(FlattenParentPartialChild)
    @test startswith(partial_child, "Usage: flatten-parent-partial-child [OPTIONS] --env <String> <input>\n")
    @test occursin("  --token <String>", partial_child)
    @test !occursin("--internal-key", partial_child)

    # help(...; partial=true) folds both parent and regular child required options into [OPTIONS].
    parent_partial = Arguably.help(FlattenParentRegular; partial = true)
    @test startswith(parent_partial, "Usage: flatten-parent-regular [OPTIONS] <input>\n")

    # Nested flatten preserves declaration order and partial propagation.
    nested = Arguably.help(FlattenParentNested)
    @test startswith(nested, "Usage: flatten-parent-nested [OPTIONS] --region <String> <input>\n")
    @test first(findfirst("--region <String>", nested)) <
        first(findfirst("--level <String>", nested)) <
        first(findfirst("-v, --verbose / --no-verbose", nested))

    nested_partial = Arguably.help(FlattenParentNestedPartial)
    @test startswith(nested_partial, "Usage: flatten-parent-nested-partial [OPTIONS] --env <String> <input>\n")
    @test occursin("  --region <String>", nested_partial)

    # A child with only hidden options does not add [OPTIONS] to Usage:.
    hidden_only = Arguably.help(FlattenParentHiddenOnly)
    @test startswith(hidden_only, "Usage: flatten-parent-hidden-only --required-opt <String>\n")
    @test !occursin("--hidden-flag", hidden_only)

    # Programmatic FlattenSpec with partial=true on a standalone CommandSchema.
    prog_schema = Arguably.CommandSchema(
        (
            Arguably.PositionalSpec(:target, String),
            Arguably.FlattenSpec(:auth, FlattenAuth; partial = true),
            Arguably.OptionSpec(:mode, String),
        );
        description = "Programmatic flatten.",
    )
    prog_help = Arguably.help(prog_schema; program = "prog")
    @test startswith(prog_help, "Programmatic flatten.\n\nUsage: prog [OPTIONS] --mode <String> <target>\n")
    @test occursin("  --token <String>", prog_help)
end

end
