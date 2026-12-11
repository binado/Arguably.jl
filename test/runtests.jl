using Arguably
using Test

const DEFAULT_COUNT = 3

"Inspect a simulated catalog."
@command struct Inspect
    "Catalog identifier."
    @positional catalog::String
    "Scale to apply."
    @positional scale::Float64
    "Number of attempts."
    @option retries::Int = DEFAULT_COUNT
    "Print extra details."
    @flag verbose::Bool
end

@command struct Required
    @option output_file::String
end

@command struct Empty end

@command struct Defaults
    @flag decorate::Bool = true
end

struct Key
    text::String
end
Arguably.parse_value(::Type{Key}, text::AbstractString) = Key(uppercase(text))

@command struct Custom
    @positional key::Key
end

@enum OutputFormat json = 7 csv = 1

@command struct ChoiceOptions
    "Output encoding."
    @option format::OutputFormat = json
end

@command struct ChoicePositional
    "Output encoding."
    @positional format::OutputFormat
end

struct Alignment
    value::Symbol
end

Arguably.choices(::Type{Alignment}) = ("left", "right")
function Arguably.parse_value(::Type{Alignment}, text::AbstractString)
    text in Arguably.choices(Alignment) || throw(ArgumentError("invalid alignment"))
    return Alignment(Symbol(text))
end

@command struct CustomChoices
    @option alignment::Alignment
end

"Export catalog data."
@command struct ExportCatalog
    @option output_file::String
end

@command struct HTTPServer
    @option port::Int = 8080
end

"Manage simulated catalogs."
@subcommands CatalogTool Inspect ExportCatalog

@subcommands ReversedTool ExportCatalog Inspect
@subcommands AliasedTool Inspect "export" => Required HTTPServer
@subcommands SingleGroup Inspect

@enum Level low high

@command struct Optionals
    "Maximum number of rows."
    @option limit::Union{Nothing, Int} = nothing
    "Minimum level."
    @option level::Union{Nothing, Level} = nothing
    @option separator::Char = ','
end

"Build artifacts."
@command struct Repeated
    "Tag to attach."
    @option tags::Vector{String}
    "Port to expose."
    @option ports::AbstractVector{Int} = [80, 443]
    "Output encoding."
    @option formats::Vector{OutputFormat}
    @option name::String = "build"
end

@command struct Anything
    @option value::Any = nothing
end

struct Unparseable
    x::Int
end

@command struct UsesUnparseable
    @positional value::Unparseable
end

struct Buggy
    x::Int
end
Arguably.parse_value(::Type{Buggy}, text::AbstractString) = Buggy(text)  # wrong type: a MethodError

@command struct UsesBuggy
    @positional value::Buggy
end

@command struct QualifiedMarkers
    Arguably.@positional path::String
    Arguably.@option retries::Int = 1
    Arguably.@flag dry_run::Bool
end

struct NotACommand
    x::Int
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
    @flag verbose::Bool short = 'v'
    @flag quiet::Bool short = 'q'
    "Number of attempts."
    @option retries::Int = 1
    "Tags to attach."
    @option tags::Vector{String} short = 't'
end

@command struct ShortFlag
    @flag verbose::Bool short = 'v'
end

@command struct ShortOption
    @option version::OutputFormat = json short = 'v'
end

@subcommands ShortTool "flag" => ShortFlag "option" => ShortOption

@command struct _Hidden end

module ImportedCommands
    using Arguably
    export Imported
    @command struct Imported end
end
using .ImportedCommands

incomplete_handler(::Inspect) = :ok

complete_handler(cmd::Inspect) = (:inspect, cmd.catalog)
complete_handler(cmd::ExportCatalog) = (:export, cmd.output_file)

throwing_handler(::Inspect) = error("boom")
throwing_handler(::ExportCatalog) = :ok

@testset "Public API" begin
    for sym in (:CLIError, :ColorTheme, :HelpRequested, :choices, :completion, :completion_hint, :help, :main, :parse, :parse_value)
        @test Base.ispublic(Arguably, sym)
        @test !Base.isexported(Arguably, sym)
    end
    for sym in Symbol.(("@command", "@subcommands", "@positional", "@option", "@flag"))
        @test Base.isexported(Arguably, sym)
    end
end

@testset "Typed results and defaults" begin
    parsed = Arguably.parse(Inspect, ["sample", "-1.25"])
    @test parsed isa Inspect
    @test parsed.catalog == "sample"
    @test parsed.scale == -1.25
    @test parsed.retries == DEFAULT_COUNT
    @test !parsed.verbose
    parsed = Arguably.parse(Inspect, ["--retries=-2", "--verbose", "sample", "1"])
    @test parsed.retries == -2
    @test parsed.verbose
    @test Arguably.parse(Inspect, ["--", "--catalog", "1"]).catalog == "--catalog"
    @test Arguably.parse(Required, ["--output-file", "x"]).output_file == "x"
    @test Arguably.parse(Required, ["--output-file=--"]).output_file == "--"
    @test Arguably.parse(Empty, String[]) isa Empty
    @test Arguably.parse(Defaults, String[]).decorate
    @test !Arguably.parse(Defaults, ["--no-decorate"]).decorate
    @test Arguably.parse(Custom, ["abc"]).key.text == "ABC"
end

@testset "Typed choices" begin
    @test Arguably.choices(OutputFormat) == ("json", "csv")
    @test Arguably.choices(String) === ()
    @test Arguably.parse_value(OutputFormat, "csv") === csv
    @test_throws ArgumentError Arguably.parse_value(OutputFormat, "1")
    @test Arguably.parse(ChoiceOptions, String[]).format === json
    @test Arguably.parse(ChoiceOptions, ["--format=csv"]).format === csv
    @test Arguably.parse(ChoiceOptions, ["--format", "csv"]).format === csv
    @test Arguably.parse(ChoicePositional, ["csv"]).format === csv
    @test Arguably.parse(CustomChoices, ["--alignment", "right"]).alignment.value === :right
    @test occursin("Output encoding. [possible values: \"json\", \"csv\"]", Arguably.help(ChoiceOptions))
    @test occursin("Output encoding. [possible values: \"json\", \"csv\"]", Arguably.help(ChoicePositional))
    @test occursin("[possible values: \"left\", \"right\"]", Arguably.help(CustomChoices))
    @test !occursin("possible values", Arguably.help(Inspect))
    for value in ("CSV", "1", "xml")
        err = try
            Arguably.parse(ChoiceOptions, ["--format", value]; program = "example export")
        catch err
            err
        end
        @test err isa Arguably.CLIError
        @test err.program == "example export"
        @test err.message == "invalid value $(repr(value)) for --format (expected one of: \"json\", \"csv\")"
    end
    @test_throws Arguably.CLIError Arguably.parse(ChoicePositional, ["xml"])
    @test_throws Arguably.CLIError Arguably.parse(CustomChoices, ["--alignment", "center"])
end

@testset "Optional values and conversion" begin
    parsed = Arguably.parse(Optionals, String[])
    @test isnothing(parsed.limit) && isnothing(parsed.level)
    @test parsed.separator == ','
    parsed = Arguably.parse(Optionals, ["--limit", "3", "--level=high", "--separator", ";"])
    @test parsed.limit == 3
    @test parsed.level === high
    @test parsed.separator == ';'
    @test Arguably.choices(Union{Nothing, Level}) == ("low", "high")
    help = Arguably.help(Optionals)
    @test occursin("--limit <Int64>  Maximum number of rows.", help)
    @test occursin("Minimum level. [possible values: \"low\", \"high\"]", help)
    for (argv, message) in (
            (["--limit", "x"], "invalid value \"x\" for --limit (expected Int64)"),
            (["--level", "mid"], "invalid value \"mid\" for --level (expected one of: \"low\", \"high\")"),
            (["--separator", "ab"], "invalid value \"ab\" for --separator (expected Char)"),
        )
        err = try
            Arguably.parse(Optionals, argv)
        catch err
            err
        end
        @test err isa Arguably.CLIError
        @test err.message == message
    end
    # `Union{Nothing, Any}` is `Any`: the optional methods must not forward to themselves.
    @test Arguably.choices(Any) === ()
    @test isnothing(Arguably.parse(Anything, String[]).value)
    @test occursin("--value <Any>", Arguably.help(Anything))
    @test occursin("--value", Arguably.completion(Anything, :bash))
    @test_throws MethodError Arguably.parse_value(Any, "x")
    # A missing converter or a bug in one is a programming error, not bad input.
    @test_throws MethodError Arguably.parse(UsesUnparseable, ["1"])
    @test_throws MethodError Arguably.parse(UsesBuggy, ["1"])
end

@testset "Repeatable vector options" begin
    parsed = Arguably.parse(Repeated, String[])
    @test parsed.tags == String[] && parsed.tags isa Vector{String}
    @test parsed.ports == [80, 443]
    @test parsed.formats == OutputFormat[]
    # A fresh vector on each parse, so callers may mutate it.
    @test Arguably.parse(Repeated, String[]).tags !== parsed.tags
    parsed = Arguably.parse(Repeated, ["--tags", "a", "--tags=b", "--ports", "8080", "--tags", "a"])
    @test parsed.tags == ["a", "b", "a"]
    # Given values replace the default rather than extend it.
    @test parsed.ports == [8080]
    parsed = Arguably.parse(Repeated, ["--formats=csv", "--formats", "json"])
    @test parsed.formats == [csv, json]
    @test Arguably.choices(Vector{OutputFormat}) == ("json", "csv")
    @test Arguably.choices(AbstractVector{OutputFormat}) == ("json", "csv")
    @test Arguably.choices(Vector{String}) === ()
    help = Arguably.help(Repeated)
    @test occursin("--tags <String>...  Tag to attach.\n", help)
    @test occursin("--ports <Int64>...  Port to expose.\n", help)
    @test occursin("--formats <OutputFormat>...  Output encoding. [possible values: \"json\", \"csv\"]\n", help)
    @test !occursin("(required)", help)
    for (argv, message) in (
            (["--ports", "80", "--ports", "x"], "invalid value \"x\" for --ports (expected Int64)"),
            (["--formats", "xml"], "invalid value \"xml\" for --formats (expected one of: \"json\", \"csv\")"),
            (["--tags"], "missing value for --tags"),
            (["--name", "a", "--name", "b"], "option --name was given twice"),
        )
        err = try
            Arguably.parse(Repeated, argv)
        catch err
            err
        end
        @test err isa Arguably.CLIError
        @test err.message == message
    end
end

@testset "Field markers" begin
    parsed = Arguably.parse(QualifiedMarkers, ["here", "--retries=2", "--dry-run"])
    @test parsed.path == "here" && parsed.retries == 2 && parsed.dry_run
    for marker in ("@positional", "@option", "@flag")
        err = try
            Core.eval(Module(), Meta.parse("using Arguably; $marker x::Bool"))
        catch err
            err
        end
        @test err isa LoadError
        @test err.error == ArgumentError("$marker can only mark a field inside an @command struct")
    end
end

@testset "Help and errors" begin
    help = Arguably.help(Inspect; program = "tool inspect")
    @test occursin("Usage: tool inspect [options] <catalog> <scale>", help)
    @test occursin("Inspect a simulated catalog.", help)
    @test occursin("Catalog identifier.", help)
    @test occursin("Number of attempts.", help)
    @test !occursin("No documentation found", Arguably.help(Required))
    @test_throws Arguably.HelpRequested Arguably.parse(Inspect, ["--help"])
    for argv in (
            ["--unknown"], ["--retries", "--verbose"], ["--retries=wat", "a", "1"],
            ["--verbose", "--verbose", "a", "1"], ["--verbose=false", "a", "1"], ["a", "1", "extra"],
        )
        @test_throws Arguably.CLIError Arguably.parse(Inspect, argv)
    end
    @test_throws Arguably.CLIError Arguably.parse(Required, String[])
end

@testset "Repeated options" begin
    conflict = "option --verbose and --no-verbose conflict"
    for (argv, message) in (
            (["--verbose", "--no-verbose"], conflict),
            (["--no-verbose", "--verbose"], conflict),
            (["--verbose", "--verbose"], "option --verbose was given twice"),
            (["--no-verbose", "--no-verbose"], "option --no-verbose was given twice"),
            (["--retries", "1", "--retries", "2"], "option --retries was given twice"),
            (["--retries=1", "--retries=2"], "option --retries was given twice"),
            (["--retries=1", "--retries", "2"], "option --retries was given twice"),
        )
        err = try
            Arguably.parse(Inspect, ["a", "1", argv...])
        catch err
            err
        end
        @test err isa Arguably.CLIError
        @test err.message == message
    end
end

@testset "Short aliases" begin
    parse_fetch(argv...) = Arguably.parse(Fetch, collect(argv))
    function fetch_error(argv...)
        return try
            parse_fetch(argv...)
        catch err
            err
        end
    end

    parsed = parse_fetch("src")
    @test parsed.output == "-" && parsed.level == 0 && !parsed.verbose && !parsed.quiet
    @test parse_fetch("-o", "out.txt", "src").output == "out.txt"
    @test parse_fetch("-oout.txt", "src").output == "out.txt"
    @test parse_fetch("src", "-o--").output == "--"
    @test parse_fetch("-o-", "src").output == "-"
    @test parse_fetch("-v", "src").verbose
    for argv in (["-vq", "src"], ["-qv", "src"], ["-v", "-q", "src"], ["-v", "--quiet", "src"])
        parsed = Arguably.parse(Fetch, argv)
        @test parsed.verbose && parsed.quiet
    end
    for argv in (["-vo", "out", "src"], ["-voout", "src"], ["-vqoout", "src"], ["src", "-qvo", "out"])
        parsed = Arguably.parse(Fetch, argv)
        @test parsed.verbose && parsed.output == "out"
    end
    # The value of a short option is the rest of the bundle, letters included.
    @test parse_fetch("-ovq", "src").output == "vq"
    @test !parse_fetch("-ovq", "src").verbose

    # Negative numbers stay positionals and values.
    @test parse_fetch("-1").source == "-1"
    @test parse_fetch("-.5").source == "-.5"
    @test parse_fetch("-l", "-3", "src").level == -3
    @test parse_fetch("-l-3", "src").level == -3
    @test parse_fetch("-vl-3", "src").level == -3
    @test parse_fetch("-o", "-2", "-v", "src").output == "-2"
    @test parse_fetch("--", "-v").source == "-v"

    # Help stays reserved, also inside a bundle.
    @test_throws Arguably.HelpRequested parse_fetch("-h")
    @test_throws Arguably.HelpRequested parse_fetch("-vh")
    @test_throws Arguably.HelpRequested parse_fetch("src", "-hv")

    # Either spelling reaches the duplicate check, and diagnostics use the long spelling.
    twice = "option --verbose was given twice"
    conflict = "option --verbose and --no-verbose conflict"
    for (argv, message) in (
            (["-v", "-v", "src"], twice), (["-vv", "src"], twice), (["-v", "--verbose", "src"], twice),
            (["--verbose", "-v", "src"], twice), (["-v", "--no-verbose", "src"], conflict),
            (["--no-verbose", "-v", "src"], conflict), (["-qv", "--no-verbose", "src"], conflict),
            (["-o", "a", "--output", "b", "src"], "option --output was given twice"),
            (["-oa", "-ob", "src"], "option --output was given twice"),
        )
        err = fetch_error(argv...)
        @test err isa Arguably.CLIError
        @test err.message == message
    end

    # A repeatable vector option collects through either spelling.
    @test parse_fetch("src").tags == String[]
    @test parse_fetch("-t", "a", "-t", "b", "src").tags == ["a", "b"]
    @test parse_fetch("-ta", "-tb", "src").tags == ["a", "b"]
    @test parse_fetch("-vta", "--tags", "b", "-t", "c", "src").tags == ["a", "b", "c"]

    for (argv, message) in (
            (["-x"], "unknown option -x; use -- before a positional starting with -"),
            (["-xv"], "unknown option -xv; use -- before a positional starting with -"),
            (["-vx", "src"], "unknown option -x in -vx"),
            (["-v=1", "src"], "unknown option -= in -v=1"),
            (["src", "-o"], "missing value for --output"),
            (["src", "-vo"], "missing value for --output"),
            (["-o", "--verbose", "src"], "missing value for --output"),
            (["-o", "-h", "src"], "missing value for --output"),
            (["-lx", "src"], "invalid value \"x\" for --level (expected Int64)"),
            (["-r", "2", "src"], "unknown option -r; use -- before a positional starting with -"),
        )
        err = fetch_error(argv...)
        @test err isa Arguably.CLIError
        @test err.message == message
    end

    help = Arguably.help(Fetch)
    @test occursin("\n  -o, --output <String>  Write output to a file.\n", help)
    @test occursin("\n  -v, --verbose / --no-verbose  Print progress.\n", help)
    @test occursin("\n  -q, --quiet / --no-quiet  \n", help)
    @test occursin("\n  --retries <Int64>  Number of attempts.\n", help)
    @test occursin("\n  -t, --tags <String>...  Tags to attach.\n", help)
    @test occursin("\n  -h, --help  Show this help.\n", help)

    # Aliases belong to each command schema.
    @test Arguably.parse(ShortTool, ["flag", "-v"]).verbose
    @test Arguably.parse(ShortTool, ["option", "-v", "csv"]).version === csv
    @test Arguably.parse(ShortTool, ["option", "-vcsv"]).version === csv
    @test_throws Arguably.CLIError Arguably.parse(ShortTool, ["-v", "flag"])
    @test_throws Arguably.CLIError Arguably.parse(ShortTool, ["flag", "-v", "csv"])

    out, err = IOBuffer(), IOBuffer()
    received = Any[]
    handler = Base.Fix1(push!, received)
    @test Arguably.main(handler, Fetch, ["-vqoout", "src"]; out, err, color = :never) == 0
    @test only(received).output == "out"
    for (argv, message) in (
            (["-x"], "unknown option -x; use -- before a positional starting with -"),
            (["-vx"], "unknown option -x in -vx"),
            (["src", "-o"], "missing value for --output"),
        )
        @test Arguably.main(handler, Fetch, argv; out, err, color = :never) == 2
        @test String(take!(err)) == "fetch: $message\nTry 'fetch --help' for more information.\n"
        @test isempty(take!(out))
    end
    @test Arguably.main(handler, Fetch, ["-vh"]; out, err, color = :never) == 0
    @test String(take!(out)) == help
    @test isempty(take!(err))
    @test length(received) == 1

    function declaration_error(fields)
        code = "using Arguably; @command struct BadShort\n$fields\nend"
        return try
            Core.eval(Module(), Meta.parse(code))
            nothing
        catch err
            err isa LoadError ? err.error : err
        end
    end
    letter_error(value) = ArgumentError("short alias must be an ASCII letter such as short='o', got $value")
    for (fields, expected) in (
            ("@flag help_me::Bool short='h'", ArgumentError("duplicate or reserved option -h")),
            ("@option a::Int short='o'\n@flag b::Bool short='o'", ArgumentError("duplicate or reserved option -o")),
            ("@option a::Int short='A'\n@flag b::Bool short='a'", nothing),
            ("@option a::Int short='1'", letter_error("'1'")),
            ("@option a::Int short=\"a\"", letter_error("\"a\"")),
            ("@option a::Int short='é'", letter_error("'é'")),
            ("@option a::Int short='-'", letter_error("'-'")),
            ("@positional a::Int short='a'", ArgumentError("positional arguments cannot have a short alias")),
            ("@option a::Int short='a' short='b'", ArgumentError("short alias given twice")),
            ("@option a::Int long='a'", ArgumentError("unknown field setting: long = 'a'")),
            ("@flag a::Bool = true short='a'", nothing),
            ("Arguably.@option a::Int short='a'", nothing),
        )
        @test declaration_error(fields) == expected
    end
end

@testset "Subcommands" begin
    @test Arguably.subcommands(CatalogTool) == ("inspect" => Inspect, "export-catalog" => ExportCatalog)
    @test Arguably.subcommands(ReversedTool) == ("export-catalog" => ExportCatalog, "inspect" => Inspect)
    @test Arguably.subcommands(AliasedTool) == (
        "inspect" => Inspect, "export" => Required, "http-server" => HTTPServer,
    )
    @test Arguably.subcommands(SingleGroup) == ("inspect" => Inspect,)

    parsed_inspect = Arguably.parse(CatalogTool, ["inspect", "sample", "2.5"])
    @test parsed_inspect isa Inspect
    @test parsed_inspect.catalog == "sample"

    parsed_export = Arguably.parse(CatalogTool, ["export-catalog", "--output-file", "out.csv"])
    @test parsed_export isa ExportCatalog
    @test parsed_export.output_file == "out.csv"

    parsed_alias = Arguably.parse(AliasedTool, ["export", "--output-file", "x"])
    @test parsed_alias isa Required && parsed_alias.output_file == "x"
    @test Arguably.parse(AliasedTool, ["http-server"]).port == 8080

    help = Arguably.help(CatalogTool)
    @test occursin("Usage: catalog-tool <command> [arguments]", help)
    @test occursin("Manage simulated catalogs.", help)
    @test occursin("Inspect a simulated catalog.", help)
    @test occursin("Export catalog data.", help)
    @test findfirst("  inspect  ", help) < findfirst("  export-catalog  ", help)

    reversed_help = Arguably.help(ReversedTool)
    @test findfirst("  export-catalog  ", reversed_help) < findfirst("  inspect  ", reversed_help)

    @test_throws Arguably.HelpRequested Arguably.parse(CatalogTool, String[])
    @test_throws Arguably.HelpRequested Arguably.parse(CatalogTool, ["--help"])
    @test_throws Arguably.HelpRequested Arguably.parse(CatalogTool, ["inspect", "-h"])
    @test_throws Arguably.CLIError Arguably.parse(CatalogTool, ["missing"])

    @test_throws ArgumentError @eval @subcommands BadNotCommand NotACommand
    @test_throws ArgumentError @eval @subcommands BadDuplicate Inspect "inspect" => Required
    @test_throws ArgumentError @eval @subcommands BadName "--help" => Inspect
    @test_throws LoadError @eval @subcommands BadEmpty
    @test !isdefined(@__MODULE__, :BadDuplicate)

    @test_throws ArgumentError @eval @subcommands BadNewline "inspect\n" => Inspect
    @test_throws ArgumentError @eval @subcommands BadDerived _Hidden
    @eval @subcommands RenamedTool "hidden" => _Hidden

    # Each argument is evaluated once, so the stored names are the validated ones.
    @eval aliases = ["first", "second"]
    @eval @subcommands OnceTool pop!(aliases) => Inspect
    @test @eval aliases == ["first"]
    @test @eval Arguably.parse(OnceTool, ["second", "a", "1"]) isa Inspect

    # A forgotten group name must not replace the first command.
    @test_throws ArgumentError @eval @subcommands Inspect ExportCatalog
    @test Arguably.parse(Inspect, ["a", "1"]) isa Inspect
    @test_throws ArgumentError @eval @subcommands DEFAULT_COUNT Inspect
    if VERSION >= v"1.12"
        @test_throws ArgumentError @eval @subcommands Imported Inspect
    end
    # A name that `Base` merely exports is still free to use.
    @eval @subcommands Text Inspect
    @test Arguably.parse(Text, ["inspect", "a", "1"]) isa Inspect
    # An existing group can be declared again, as when reloading a script.
    @test isnothing(Arguably._check_group_name(@__MODULE__, :CatalogTool))
end

@testset "Launcher" begin
    out, err = IOBuffer(), IOBuffer()
    received = Any[]
    handler = Base.Fix1(push!, received)

    @test Arguably.main(handler, CatalogTool, ["--help"]; program = "tool", out, err, color = :never) == 0
    help_text = String(take!(out))
    @test occursin("Usage: tool <command> [arguments]", help_text)
    @test occursin("Manage simulated catalogs.", help_text)
    @test occursin("Inspect a simulated catalog.", help_text)
    @test isempty(received)

    @test Arguably.main(handler, CatalogTool, ["-h"]; program = "tool", out, err, color = :never) == 0
    @test occursin("Usage: tool <command> [arguments]", String(take!(out)))
    @test isempty(take!(err))

    @test Arguably.main(handler, CatalogTool, ["inspect", "-h"]; program = "tool", out, err, color = :never) == 0
    @test occursin("Usage: tool inspect", String(take!(out)))

    @test Arguably.main(handler, CatalogTool, ["missing"]; program = "tool", out, err, color = :never) == 2
    @test occursin("tool: unknown command", String(take!(err)))

    argv = ["inspect", "a", "1", "--no-verbose", "--verbose"]
    @test Arguably.main(handler, CatalogTool, argv; program = "tool", out, err, color = :never) == 2
    @test String(take!(err)) ==
        "tool inspect: option --verbose and --no-verbose conflict\nTry 'tool inspect --help' for more information.\n"

    @test Arguably.main(handler, CatalogTool, ["inspect"]; program = "tool", out, err, color = :never) == 2
    @test String(take!(err)) ==
        "tool inspect: missing required argument catalog\nTry 'tool inspect --help' for more information.\n"
    @test isempty(take!(out))
    @test isempty(received)

    @test Arguably.main(handler, CatalogTool, ["inspect", "a", "1"]; program = "tool", out, err, color = :never) == 0
    @test only(received) isa Inspect

    @test Arguably.main(complete_handler, CatalogTool, ["export-catalog", "--output-file=a"]; out, err) == 0

    seen = Ref{Any}(nothing)
    @test Arguably.main(Inspect, ["sample", "1.5"]; out, err) do cmd
        seen[] = cmd
    end == 0
    @test seen[] isa Inspect && seen[].catalog == "sample"

    @test_throws ArgumentError Arguably.main(incomplete_handler, CatalogTool, ["--help"]; out, err)
    @test_throws ArgumentError Arguably.main(incomplete_handler, CatalogTool, ["inspect", "a", "1"]; out, err)
    @test_throws ArgumentError Arguably.main(incomplete_handler, ExportCatalog, String[]; out, err)
    @test_throws ArgumentError Arguably.main(handler, NotACommand, String[]; out, err)
    group_handler(::CatalogTool) = nothing
    @test_throws "Commands are not subtypes of" Arguably.main(group_handler, CatalogTool, String[]; out, err)

    for (result, status) in ((3, 3), (0x02, 2), (nothing, 0), (true, 0), (false, 0), ("text", 0))
        @test Arguably.main(_ -> result, Inspect, ["a", "1"]; out, err) == status
    end
    @test_throws ErrorException Arguably.main(throwing_handler, CatalogTool, ["inspect", "a", "1"]; out, err)
    # Parser exception types raised by a handler are not parse failures.
    for exception in (Arguably.CLIError("from handler"), Arguably.HelpRequested("from handler"))
        @test_throws typeof(exception) Arguably.main(Inspect, ["a", "1"]; out, err) do _
            throw(exception)
        end
    end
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

@testset "Program name in errors" begin
    function program_of(T, argv)
        return try
            Arguably.parse(T, argv; program = "tool")
        catch err
            err.program
        end
    end
    @test program_of(CatalogTool, ["missing"]) == "tool"
    @test program_of(CatalogTool, ["inspect", "a", "wat"]) == "tool inspect"
    @test program_of(Required, String[]) == "tool"
    @test isnothing(Arguably.CLIError("custom").program)
end

@testset "Handler exit status" begin
    project = joinpath(@__DIR__, "..")
    script = """
    using Arguably
    @command struct Fail end
    handle(::Fail) = 3
    function (@main)(args)
        return Arguably.main(handle, Fail, args)
    end
    """
    mktemp() do path, io
        write(io, script)
        close(io)
        cmd = `$(Base.julia_cmd()) --startup-file=no --project=$project $path`
        @test run(ignorestatus(cmd)).exitcode == 3
    end
end

@testset "Example entry point" begin
    example = joinpath(@__DIR__, "..", "examples", "sync.jl")
    project = joinpath(@__DIR__, "..")

    function run_example(args; force_color = nothing, custom_theme = false)
        out, err = Pipe(), Pipe()
        # Base.julia_cmd() can inherit --color=yes from the test runner.
        julia = `$(Base.julia_cmd()) --color=auto --startup-file=no --project=$project`
        cmd = if custom_theme
            script = """
            theme = Arguably.ColorTheme(highlight = :magenta, error = :yellow)
            exit(Arguably.main(handle, Checkout, ARGS; theme))
            """
            `$julia -L $example -e $script -- $args`
        else
            `$julia $example $args`
        end
        cmd = addenv(cmd, "NO_COLOR" => nothing, "FORCE_COLOR" => force_color)
        proc = run(pipeline(ignorestatus(cmd); stdout = out, stderr = err))
        close(out.in)
        close(err.in)
        return (code = proc.exitcode, out = read(out, String), err = read(err, String))
    end

    res_help = run_example(["--help"])
    @test res_help.code == 0
    @test occursin("Usage: checkout <command> [arguments]", res_help.out)
    @test occursin("Manage local checkouts.", res_help.out)
    @test isempty(res_help.err)

    res_sync = run_example(["sync", ".", "--retries=2", "--push"])
    @test res_sync.code == 0
    @test strip(res_sync.out) == "path=. retries=2 push=true"
    @test isempty(res_sync.err)

    res_short = run_example(["sync", ".", "-pr2"])
    @test res_short.code == 0
    @test strip(res_short.out) == "path=. retries=2 push=true"
    @test isempty(res_short.err)
    @test occursin("  -r, --retries <Int64>  Maximum number of retries.", run_example(["sync", "-h"]).out)

    res_short_err = run_example(["sync", ".", "-p", "-r"])
    @test res_short_err.code == 2
    @test isempty(res_short_err.out)
    @test res_short_err.err == "checkout sync: missing value for --retries\nTry 'checkout sync --help' for more information.\n"

    res_err = run_example(["unknown"])
    @test res_err.code == 2
    @test isempty(res_err.out)
    @test occursin("checkout: unknown command", res_err.err)
    @test occursin("Try 'checkout --help' for more information.", res_err.err)
    for (args, stream) in ((["sync", "--help"], :out), (["sync"], :err))
        plain = run_example(args)
        styled = run_example(args; force_color = "1")
        @test plain.code == styled.code == (stream === :out ? 0 : 2)
        @test isempty(getproperty(styled, stream === :out ? :err : :out))
        @test !occursin("\e[", getproperty(plain, stream))
        @test occursin("\e[", getproperty(styled, stream))
        if stream === :err
            @test occursin("\e[91m", styled.err)
        end
        @test replace(getproperty(styled, stream), r"\e\[[0-9;]*m" => "") == getproperty(plain, stream)

        themed = run_example(args; force_color = "1", custom_theme = true)
        @test themed.code == plain.code
        @test isempty(getproperty(themed, stream === :out ? :err : :out))
        @test occursin(stream === :out ? "\e[35m" : "\e[33m", getproperty(themed, stream))
        @test replace(getproperty(themed, stream), r"\e\[[0-9;]*m" => "") == getproperty(plain, stream)
    end

    @test run_example(["sync", ".", "--retries=2", "--push"]; force_color = "1") == res_sync

end

@testset "Choices example entry point" begin
    project = joinpath(@__DIR__, "..")
    example = joinpath(project, "examples", "export-catalog.jl")
    julia = `$(Base.julia_cmd()) --color=auto --startup-file=no --project=$project`
    for (args, expected) in (
            (["--format=csv"], 0),
            (["--help"], 0),
            (["--format=xml"], 2),
        )
        out, err = Pipe(), Pipe()
        cmd = addenv(`$julia $example $args`, "NO_COLOR" => "1", "FORCE_COLOR" => nothing)
        proc = run(pipeline(ignorestatus(cmd); stdout = out, stderr = err))
        close(out.in)
        close(err.in)
        stdout_text, stderr_text = read(out, String), read(err, String)
        @test proc.exitcode == expected
        if args == ["--help"]
            @test occursin("[possible values: \"json\", \"csv\"]", stdout_text)
            @test isempty(stderr_text)
        elseif expected == 0
            @test stdout_text == "format=csv\n"
            @test isempty(stderr_text)
        else
            @test isempty(stdout_text)
            @test occursin("invalid value \"xml\" for --format (expected one of: \"json\", \"csv\")", stderr_text)
        end
    end
end

include("completion.jl")

include("value-completion.jl")
