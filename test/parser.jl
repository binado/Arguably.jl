module ParserTests

using Arguably
using Test

const DEFAULT_COUNT = 3

"Inspect a simulated catalog."
@command struct Inspect
    "Catalog identifier."
    @positional catalog::String
    "Scale to apply."
    @positional scale::Float64 allow_negative
    "Number of attempts."
    @option retries::Int = DEFAULT_COUNT allow_negative
    "Print extra details."
    @option verbose::Bool
end

@command struct Required
    @option output_file::String
end

@command struct Empty end

@command struct Defaults
    @option decorate::Bool = true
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

@command struct ShortFlag
    @option verbose::Bool short = 'v'
end

@command struct ShortOption
    @option version::OutputFormat = json short = 'v'
end

@subcommands ShortTool "flag" => ShortFlag "option" => ShortOption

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
    @test occursin("Output encoding.\n\n          [possible values: json, csv]", Arguably.help(ChoiceOptions))
    @test occursin("Output encoding.\n\n          [possible values: json, csv]", Arguably.help(ChoicePositional))
    @test occursin("[possible values: left, right]", Arguably.help(CustomChoices))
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
    @test occursin("--limit <$(Int)>\n          Maximum number of rows.", help)
    @test occursin("Minimum level.\n\n          [possible values: low, high]", help)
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

@command struct CopyKeys
    @positional destination::String
    @positional sources::Vector{Key}
    @option count::Int = 1
    @option verbose::Bool
end

@command struct RequiredCopyKeys
    @positional destination::String
    @positional sources::Vector{Key} required
    @option count::Int = 1
    @option verbose::Bool
end

@command struct Formats
    @positional formats::AbstractVector{OutputFormat}
end

@command struct RequiredFormats
    @positional formats::AbstractVector{OutputFormat} required
end

const vec_default_calls = Ref(0)
function default_vec()
    vec_default_calls[] += 1
    return String["fallback"]
end

@command struct LazyVectorDefaults
    @positional items::Vector{String} = default_vec()
    @option tags::Vector{String} = default_vec()
end

@command struct OptionalBeforeDefaultVector
    @positional first::String = "a"
    @positional rest::Vector{String}
end

@command struct NullableBeforeDefaultVector
    @positional first::Union{Nothing, Int}
    @positional rest::Vector{String}
end

@command struct RequiredVectorOption
    @option tags::Vector{String} required short = 't'
    @option count::Int = 1
end

@testset "Trailing vector positionals" begin
    # Default zero-or-more positional vectors
    empty_copy = Arguably.parse(CopyKeys, ["out", "--verbose"])
    @test empty_copy.destination == "out"
    @test empty_copy.sources == Key[] && empty_copy.sources isa Vector{Key}
    @test empty_copy.verbose
    @test Arguably.parse(CopyKeys, ["out"]).sources !== empty_copy.sources

    parsed = Arguably.parse(CopyKeys, ["out", "a", "--count", "2", "b", "--verbose", "--", "--help"])
    @test parsed.destination == "out"
    @test parsed.sources == Key[Key("A"), Key("B"), Key("--HELP")]
    @test parsed.count == 2 && parsed.verbose
    @test occursin("<destination> [sources]...", Arguably.help(CopyKeys))

    empty_formats = Arguably.parse(Formats, String[])
    @test empty_formats.formats == OutputFormat[]
    @test Arguably.parse(Formats, String[]).formats !== empty_formats.formats
    @test Arguably.parse(Formats, ["json"]).formats == [json]
    @test Arguably.parse(Formats, ["json", "csv"]).formats == [json, csv]
    @test_throws "invalid value \"xml\" for formats (expected one of: \"json\", \"csv\")" Arguably.parse(Formats, ["csv", "xml"])

    # Required one-or-more positional vectors
    req_parsed = Arguably.parse(RequiredCopyKeys, ["out", "a", "--count", "2", "b", "--verbose", "--", "--help"])
    @test req_parsed.destination == "out"
    @test req_parsed.sources == Key[Key("A"), Key("B"), Key("--HELP")]
    @test req_parsed.count == 2 && req_parsed.verbose
    @test occursin("<destination> <sources>...", Arguably.help(RequiredCopyKeys))
    @test_throws "missing required argument sources" Arguably.parse(RequiredCopyKeys, ["out", "--verbose"])
    @test Arguably.parse(RequiredFormats, ["json"]).formats == [json]
    @test Arguably.parse(RequiredFormats, ["json", "csv"]).formats == [json, csv]
    @test_throws "missing required argument formats" Arguably.parse(RequiredFormats, String[])
    @test_throws "invalid value \"xml\" for formats (expected one of: \"json\", \"csv\")" Arguably.parse(RequiredFormats, ["csv", "xml"])

    # Lazy explicit defaults on vector positionals and options
    vec_default_calls[] = 0
    lazy_empty = Arguably.parse(LazyVectorDefaults, String[])
    @test lazy_empty.items == ["fallback"]
    @test lazy_empty.tags == ["fallback"]
    @test vec_default_calls[] == 2
    lazy_given = Arguably.parse(LazyVectorDefaults, ["one", "--tags", "t1"])
    @test lazy_given.items == ["one"]
    @test lazy_given.tags == ["t1"]
    @test vec_default_calls[] == 2

    # Optional scalar before default zero-or-more vector positional is allowed
    @test Arguably.parse(OptionalBeforeDefaultVector, String[]).first == "a"
    @test Arguably.parse(OptionalBeforeDefaultVector, String[]).rest == String[]
    @test Arguably.parse(OptionalBeforeDefaultVector, ["b", "c", "d"]).rest == ["c", "d"]
    @test isnothing(Arguably.parse(NullableBeforeDefaultVector, String[]).first)
    @test Arguably.parse(NullableBeforeDefaultVector, String[]).rest == String[]
    @test Arguably.parse(NullableBeforeDefaultVector, ["5", "x"]).first == 5
    @test Arguably.parse(NullableBeforeDefaultVector, ["5", "x"]).rest == ["x"]

    @test_throws ArgumentError @eval @command struct MisplacedVector
        @positional sources::Vector{String}
        @option verbose::Bool
        @positional destination::String
    end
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
    @test occursin("--tags <String>...\n          Tag to attach.\n", help)
    @test occursin("--ports <$(Int)>...\n          Port to expose.\n", help)
    @test occursin("--formats <$(OutputFormat)>...\n          Output encoding.\n\n          [possible values: json, csv]\n", help)
    @test !occursin("(required)", help)
    @test_throws "missing required argument --tags" Arguably.parse(RequiredVectorOption, String[])
    req_opt = Arguably.parse(RequiredVectorOption, ["-ta", "--tags=b"])
    @test req_opt.tags == ["a", "b"] && req_opt.count == 1
    req_opt_help = Arguably.help(RequiredVectorOption)
    @test startswith(req_opt_help, "Usage: required-vector-option [OPTIONS] --tags <String>...\n")
    @test occursin("  -t, --tags <String>...\n", req_opt_help)
    @test !occursin("(required)", req_opt_help)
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

@testset "Parse errors" begin
    @test_throws Arguably.HelpRequested Arguably.parse(Inspect, ["--help"])
    for argv in (
            ["--unknown"], ["--retries", "--verbose"], ["--retries=wat", "a", "1"],
            ["--verbose", "--verbose", "a", "1"], ["--no-verbose=false", "a", "1"], ["--verbose=true", "a", "1"], ["a", "1", "extra"],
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

@command struct BoolOption
    @option flag::Bool = false
end

@testset "Switches reject attached values" begin
    for token in ("--verbose=true", "--verbose=false", "--verbose=1", "--verbose=0", "--verbose=", "--verbose=yes")
        err = try
            Arguably.parse(Inspect, [token, "a", "1"])
        catch err
            err
        end
        @test err isa Arguably.CLIError
        @test err.message == "flag --verbose does not take a value"
    end
    @test_throws "flag --decorate does not take a value" Arguably.parse(Defaults, ["--decorate=false"])
    @test !Arguably.parse(Defaults, ["--no-decorate"]).decorate
    @test Arguably.parse(Defaults, ["--decorate"]).decorate

    # Positive flag never consumes the following positional token.
    parsed = Arguably.parse(Inspect, ["--verbose", "false", "1"])
    @test parsed.verbose
    @test parsed.catalog == "false"
    @test parsed.scale == 1.0

    for (argv, message) in (
            (["--verbose=", "a", "1"], "flag --verbose does not take a value"),
            (["--no-verbose=false", "a", "1"], "flag --no-verbose does not take a value"),
            (["--no-verbose=true", "a", "1"], "flag --no-verbose does not take a value"),
            (["--no-verbose=", "a", "1"], "flag --no-verbose does not take a value"),
        )
        err = try
            Arguably.parse(Inspect, argv)
        catch err
            err
        end
        @test err isa Arguably.CLIError
        @test err.message == message
    end

    # `@option x::Bool` is inferred as a Boolean switch.
    @test Arguably.parse(BoolOption, String[]).flag === false
    @test_throws "flag --flag does not take a value" Arguably.parse(BoolOption, ["--flag=true"])
    @test Arguably.parse(BoolOption, ["--flag"]).flag === true
    @test Arguably.parse(BoolOption, ["--no-flag"]).flag === false
    @test_throws Arguably.CLIError Arguably.parse(BoolOption, ["--flag", "true"])
    @test_throws Arguably.CLIError Arguably.parse(BoolOption, ["--flag", "0"])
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

    # Attach a literal that would otherwise start another option.
    @test parse_fetch("--output=-v", "src").output == "-v"
    @test parse_fetch("-o-v", "src").output == "-v"
    @test parse_fetch("-o=x", "src").output == "x"
    @test parse_fetch("-o==x", "src").output == "=x"
    @test parse_fetch("-o=", "src").output == ""
    @test parse_fetch("-o", "-", "src").output == "-"

    # Negative numbers need `allow_negative`; attached forms always work.
    @test parse_fetch("-l-3", "src").level == -3
    @test parse_fetch("-vl-3", "src").level == -3
    @test parse_fetch("-o-5", "src").output == "-5"
    @test parse_fetch("--output=-5", "src").output == "-5"
    @test parse_fetch("--", "-v").source == "-v"
    @test parse_fetch("--", "-1").source == "-1"
    @test Arguably.parse(Inspect, ["a", "-.5"]).scale == -0.5
    @test Arguably.parse(Inspect, ["a", "-1e3"]).scale == -1000.0
    @test Arguably.parse(Inspect, ["a", "1", "--retries", "-2"]).retries == -2
    for (argv, message) in (
            (["-1"], "unexpected argument -1; use -- before a positional starting with -"),
            (["-.5"], "unexpected argument -.5; use -- before a positional starting with -"),
            (["-1abc"], "unknown option -1abc; use -- before a positional starting with -"),
            (["-l", "-3", "src"], "unexpected argument -3 for --level; use --level=-3"),
            (["--output", "-5", "src"], "unexpected argument -5 for --output; use --output=-5"),
            (["-o", "-x", "src"], "unknown option -x; use --output=-x to pass it as a value"),
            (["--output", "--nope", "src"], "unknown option --nope"),
            (["-v=1", "src"], "flag --verbose does not take a value"),
            (["-vq=1", "src"], "flag --quiet does not take a value"),
        )
        err = fetch_error(argv...)
        @test err isa Arguably.CLIError
        @test err.message == message
    end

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
            (["-v", "--no-verbose", "src"], conflict),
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
            (["src", "-o"], "missing value for --output"),
            (["src", "-vo"], "missing value for --output"),
            (["-o", "--verbose", "src"], "missing value for --output"),
            (["--output", "-v", "src"], "missing value for --output"),
            (["-o", "-vq", "src"], "missing value for --output"),
            (["-vo", "-l2", "src"], "missing value for --output"),
            (["-o", "--", "src"], "missing value for --output"),
            (["-o", "-h", "src"], "missing value for --output"),
            (["-lx", "src"], "invalid value \"x\" for --level (expected Int64)"),
            (["-r", "2", "src"], "unknown option -r; use -- before a positional starting with -"),
        )
        err = fetch_error(argv...)
        @test err isa Arguably.CLIError
        @test err.message == message
    end

    # Aliases belong to each command schema.
    @test Arguably.parse(ShortTool, ["flag", "-v"]).verbose
    @test Arguably.parse(ShortTool, ["option", "-v", "csv"]).version === csv
    @test Arguably.parse(ShortTool, ["option", "-vcsv"]).version === csv
    @test_throws Arguably.CLIError Arguably.parse(ShortTool, ["-v", "flag"])
    @test_throws Arguably.CLIError Arguably.parse(ShortTool, ["flag", "-v", "csv"])
end

const MaybeInt = Union{Nothing, Int}
const pos_default_calls = Ref(0)
next_pos_default() = (pos_default_calls[] += 1)

@command struct PositionalDefaults
    @positional source::String
    @positional destination::String = "out"
    @positional count::Int = next_pos_default()
end

@command struct NullablePositionals
    @positional required::String
    @positional limit::Union{Nothing, Int}
    @positional alias_limit::MaybeInt
    @positional level::Union{Nothing, Level}
    @positional overridden::Union{Nothing, Int} = 5
    @positional explicit_nothing::Union{Nothing, Int} = nothing
end

@command struct ImplicitNullableOption
    @option limit::Union{Nothing, Int}
    @option alias_limit::MaybeInt
    @option overridden::Union{Nothing, Int} = 5
end

@command struct RequiredOptionOptionalPositional
    @option target::String
    @positional source::String = "default-src"
end

@command struct RequiredAnyPositional
    @positional value::Any
end

@command struct RequiredNothingPositional
    @positional value::Nothing
end

@command struct RequiredAnyOption
    @option value::Any
end

@command struct RequiredNothingOption
    @option value::Nothing
end

@command struct PositionalBool
    @positional required_flag::Bool
    @positional optional_flag::Bool = true
end

@testset "Optional positionals and nullable scalars" begin
    # Explicit positional defaults and lazy evaluation
    pos_default_calls[] = 0
    parsed = Arguably.parse(PositionalDefaults, ["src"])
    @test parsed.source == "src"
    @test parsed.destination == "out"
    @test parsed.count == 1
    @test pos_default_calls[] == 1

    parsed = Arguably.parse(PositionalDefaults, ["src", "dest", "99"])
    @test parsed.source == "src"
    @test parsed.destination == "dest"
    @test parsed.count == 99
    @test pos_default_calls[] == 1

    @test Arguably.parse(PositionalDefaults, ["--", "--flag", "--other"]).destination == "--other"
    @test pos_default_calls[] == 2
    @test Arguably.parse(PositionalDefaults, ["--", "--flag"]).destination == "out"
    @test pos_default_calls[] == 3

    # Nullable positionals (including type aliases, override, and explicit nothing)
    parsed = Arguably.parse(NullablePositionals, ["req"])
    @test parsed.required == "req"
    @test isnothing(parsed.limit)
    @test isnothing(parsed.alias_limit)
    @test isnothing(parsed.level)
    @test parsed.overridden == 5
    @test isnothing(parsed.explicit_nothing)

    parsed = Arguably.parse(NullablePositionals, ["req", "10", "20", "high", "30", "40"])
    @test parsed.limit == 10
    @test parsed.alias_limit == 20
    @test parsed.level === high
    @test parsed.overridden == 30
    @test parsed.explicit_nothing == 40

    # Implicit nullable options (including type aliases and override)
    parsed = Arguably.parse(ImplicitNullableOption, String[])
    @test isnothing(parsed.limit)
    @test isnothing(parsed.alias_limit)
    @test parsed.overridden == 5

    parsed = Arguably.parse(ImplicitNullableOption, ["--limit", "7", "--alias-limit=8", "--overridden=9"])
    @test parsed.limit == 7
    @test parsed.alias_limit == 8
    @test parsed.overridden == 9

    # Required option remains required when positionals are optional
    @test_throws "missing required argument --target" Arguably.parse(RequiredOptionOptionalPositional, String[])
    parsed = Arguably.parse(RequiredOptionOptionalPositional, ["--target", "t"])
    @test parsed.target == "t"
    @test parsed.source == "default-src"

    # Any and Nothing remain required without an explicit default
    @test_throws "missing required argument value" Arguably.parse(RequiredAnyPositional, String[])
    @test_throws "missing required argument value" Arguably.parse(RequiredNothingPositional, String[])
    @test_throws "missing required argument --value" Arguably.parse(RequiredAnyOption, String[])
    @test_throws "missing required argument --value" Arguably.parse(RequiredNothingOption, String[])

    # Positional Bool parses Boolean tokens normally
    parsed = Arguably.parse(PositionalBool, ["true"])
    @test parsed.required_flag === true
    @test parsed.optional_flag === true
    parsed = Arguably.parse(PositionalBool, ["false", "false"])
    @test parsed.required_flag === false
    @test parsed.optional_flag === false

    # Invalid optional-before-required positional order
    @test_throws ArgumentError @eval @command struct OptionalBeforeRequiredScalar
        @positional first::String = "a"
        @positional second::String
    end
    @test_throws ArgumentError @eval @command struct NullableBeforeRequiredScalar
        @positional first::Union{Nothing, Int}
        @positional second::String
    end
    @test_throws ArgumentError @eval @command struct OptionalBeforeRequiredVector
        @positional first::String = "a"
        @positional rest::Vector{String} required
    end
    @test_throws ArgumentError @eval @command struct NullableBeforeRequiredVector
        @positional first::MaybeInt
        @positional rest::Vector{String} required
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

    @test_throws Arguably.HelpRequested Arguably.parse(CatalogTool, String[])
    @test_throws Arguably.HelpRequested Arguably.parse(CatalogTool, ["--help"])
    @test_throws Arguably.HelpRequested Arguably.parse(CatalogTool, ["inspect", "-h"])
    @test_throws Arguably.CLIError Arguably.parse(CatalogTool, ["missing"])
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

@command struct RenamedOptions
    "Identity file."
    @option identity_file::String long = "identity" short

    "Port number."
    @option port_num::Int = 22 short

    "Dry run."
    @option dry_run::Bool long = "custom" short
end

@testset "Inferred short aliases and long name overrides" begin
    cmd = Arguably.parse(RenamedOptions, ["--identity", "id_rsa", "-p", "2222", "--custom"])
    @test cmd.identity_file == "id_rsa"
    @test cmd.port_num == 2222
    @test cmd.dry_run === true

    cmd2 = Arguably.parse(RenamedOptions, ["-iid_rsa", "--no-custom"])
    @test cmd2.identity_file == "id_rsa"
    @test cmd2.port_num == 22
    @test cmd2.dry_run === false

    err_conflict = try
        Arguably.parse(RenamedOptions, ["--identity=key", "--no-custom", "-d"])
    catch err
        err
    end
    @test err_conflict isa Arguably.CLIError
    @test err_conflict.message == "option --custom and --no-custom conflict"

    cmd4 = Arguably.parse(RenamedOptions, ["--identity=key", "--no-custom"])
    @test cmd4.identity_file == "key"
    @test cmd4.dry_run === false

    for (argv, message) in (
            (["--identity-file", "id_rsa"], "unknown option --identity-file"),
            (["--identity", "id_rsa", "--dry-run"], "unknown option --dry-run"),
            (["--identity", "id_rsa", "--no-dry-run"], "unknown option --no-dry-run"),
            (["--identity"], "missing value for --identity"),
            (["-i"], "missing value for --identity"),
            (["--identity", "id_rsa", "--port-num", "abc"], "invalid value \"abc\" for --port-num (expected Int64)"),
            (["--identity", "id_rsa", "-p", "abc"], "invalid value \"abc\" for --port-num (expected Int64)"),
            (["--identity", "a", "--identity", "b"], "option --identity was given twice"),
            (["--identity", "a", "--custom", "--no-custom"], "option --custom and --no-custom conflict"),
            (["--identity", "a", "--no-custom", "--no-custom"], "option --no-custom was given twice"),
        )
        err = try
            Arguably.parse(RenamedOptions, argv)
        catch err
            err
        end
        @test err isa Arguably.CLIError
        @test err.message == message
    end
end

struct HexIntParser
    calls::Ref{Int}
end
function (p::HexIntParser)(text::AbstractString)
    p.calls[] += 1
    startswith(text, "0x") || throw(ArgumentError("expected 0x prefix"))
    return parse(Int, text[3:end]; base = 16)
end

struct RangeValidator
    lo::Int
    hi::Int
    calls::Ref{Int}
end
function (v::RangeValidator)(x::Int)
    v.calls[] += 1
    return v.lo <= x <= v.hi
end

const PARSER_CALLS = Ref(0)
const VALIDATOR_CALLS = Ref(0)
const CALLABLE_PARSER = HexIntParser(PARSER_CALLS)
const CALLABLE_VALIDATOR = RangeValidator(10, 20, VALIDATOR_CALLS)

function _parse_millis(text::AbstractString)
    endswith(text, "ms") || throw(Arguably.CLIError("expected milliseconds ending in ms"))
    return Base.parse(Int, chop(text; tail = 2))
end

@command struct FieldHooks
    @positional id::Int parser = CALLABLE_PARSER validate = CALLABLE_VALIDATOR
    @positional extras::Vector{Int} = Int[] parser = s -> parse(Int, s) * 2 validate = iseven
    @option port::Int = 0 validate = in(1:65535)
    @option timeout::Int = -1 parser = _parse_millis validate = >(0)
    @option tags::Vector{Int} parser = s -> parse(Int, s) + 1 validate = >(0)
    @option maybe_limit::Union{Nothing, Int} parser = (s -> (PARSER_CALLS[] += 1; parse(Int, s))) validate = (x -> (VALIDATOR_CALLS[] += 1; x > 0))
end

@command struct HookErrors
    @positional bad_method::Int parser = s -> s == "bad" ? uppercase(12345) : parse(Int, s)
    @option bad_validate::Int = 1 validate = x -> x
    @option domain_err::Int = 1 parser = s -> Int(sqrt(parse(Int, s)))
end

@command struct OddPositionalVector
    @positional nums::Vector{Int} validate = isodd
end

@testset "Field parsers and validators" begin
    @test !(CALLABLE_PARSER isa Function)
    @test !(CALLABLE_VALIDATOR isa Function)

    # Defaults and omitted Union{Nothing, T} never invoke parser or validate.
    PARSER_CALLS[] = 0
    VALIDATOR_CALLS[] = 0
    parsed = Arguably.parse(FieldHooks, ["0x0a"])
    @test parsed.id == 10
    @test isempty(parsed.extras)
    @test parsed.port == 0 # default bypasses validate = in(1:65535)
    @test parsed.timeout == -1 # default bypasses parser and validate = >(0)
    @test isempty(parsed.tags)
    @test isnothing(parsed.maybe_limit)
    @test PARSER_CALLS[] == 1
    @test VALIDATOR_CALLS[] == 1

    # Distinct parser/validate on same-type fields, vector options/positionals, and nullable supplied.
    PARSER_CALLS[] = 0
    VALIDATOR_CALLS[] = 0
    parsed = Arguably.parse(
        FieldHooks,
        ["0x14", "3", "4", "--port", "65535", "--timeout=250ms", "--tags", "0", "--tags=5", "--maybe-limit", "7"],
    )
    @test parsed.id == 20
    @test parsed.extras == [6, 8]
    @test parsed.port == 65535
    @test parsed.timeout == 250
    @test parsed.tags == [1, 6]
    @test parsed.maybe_limit == 7
    @test PARSER_CALLS[] == 2
    @test VALIDATOR_CALLS[] == 2

    # Validation failures produce field-specific CLIError.
    err = try
        Arguably.parse(FieldHooks, ["0x09"]; program = "srv")
    catch e
        e
    end
    @test err isa Arguably.CLIError
    @test err.message == "invalid value \"0x09\" for id"
    @test err.program == "srv"

    @test_throws Arguably.CLIError("invalid value \"0\" for --port", "srv") Arguably.parse(FieldHooks, ["0x0a", "--port", "0"]; program = "srv")
    @test_throws Arguably.CLIError("invalid value \"65536\" for --port", "srv") Arguably.parse(FieldHooks, ["0x0a", "--port", "65536"]; program = "srv")
    @test_throws Arguably.CLIError("invalid value \"-5ms\" for --timeout", "srv") Arguably.parse(FieldHooks, ["0x0a", "--timeout=-5ms"]; program = "srv")
    @test_throws Arguably.CLIError("invalid value \"-1\" for --tags", "srv") Arguably.parse(FieldHooks, ["0x0a", "--tags", "1", "--tags=-1"]; program = "srv")
    @test_throws Arguably.CLIError("invalid value \"0\" for --maybe-limit", "srv") Arguably.parse(FieldHooks, ["0x0a", "--maybe-limit", "0"]; program = "srv")

    # Vector positional validation failure.
    @test_throws Arguably.CLIError("invalid value \"4\" for nums", "odd-positional-vector") Arguably.parse(OddPositionalVector, ["1", "4"])

    # Conversion error boundary: ArgumentError / DomainError -> CLIError, CLIError preserved, MethodError / TypeError surface.
    @test_throws Arguably.CLIError("invalid value \"10\" for id (expected Int64)", "srv") Arguably.parse(FieldHooks, ["10"]; program = "srv")
    @test_throws Arguably.CLIError("expected milliseconds ending in ms", "srv") Arguably.parse(FieldHooks, ["0x0a", "--timeout", "250"]; program = "srv")
    @test_throws Arguably.CLIError("invalid value \"-1\" for --domain-err (expected Int64)", "srv") Arguably.parse(HookErrors, ["1", "--domain-err=-1"]; program = "srv")
    @test_throws MethodError Arguably.parse(HookErrors, ["bad"])
    @test_throws TypeError Arguably.parse(HookErrors, ["1", "--bad-validate", "2"])
end

@command struct HiddenAndPlaceholders
    @positional target::Int value_name = "PORT"
    @option output_file::String value_name = "DEST"
    @option secret_token::String short = 's' hidden
    @option debug::Bool short = 'd' hidden
end

@testset "Placeholders and hidden options parsing" begin
    # Field names, diagnostics, and requiredness are unaffected by value_name and hidden.
    @test fieldnames(HiddenAndPlaceholders) == (:target, :output_file, :secret_token, :debug)
    parsed = Arguably.parse(HiddenAndPlaceholders, ["8080", "--output-file", "out.txt", "-s", "tok", "-d"])
    @test parsed.target == 8080
    @test parsed.output_file == "out.txt"
    @test parsed.secret_token == "tok"
    @test parsed.debug === true

    parsed_neg = Arguably.parse(HiddenAndPlaceholders, ["8080", "--output-file=out.txt", "--secret-token=tok", "--no-debug"])
    @test parsed_neg.debug === false

    err_missing_hidden = try
        Arguably.parse(HiddenAndPlaceholders, ["8080", "--output-file", "out.txt"])
    catch err
        err
    end
    @test err_missing_hidden isa Arguably.CLIError
    @test err_missing_hidden.message == "missing required argument --secret-token"

    err_invalid_pos = try
        Arguably.parse(HiddenAndPlaceholders, ["nope", "--output-file", "out.txt", "-s", "tok"])
    catch err
        err
    end
    @test err_invalid_pos isa Arguably.CLIError
    @test err_invalid_pos.message == "invalid value \"nope\" for target (expected Int64)"
end

@command struct DelimitedOptions
    @positional items::Vector{String}
    @option tag::Vector{String} short = 't' delimiter = ','
    @option plain::Vector{String}
    @option nums::Vector{Int} delimiter = ','
    @option ports::Vector{Int} delimiter = ',' validate = in(1:65535)
    @option scaled::Vector{Int} delimiter = ':' parser = s -> parse(Int, s) * 10
end

@testset "Delimited vector options" begin
    # Split and repeat in mixed forms.
    parsed = Arguably.parse(DelimitedOptions, ["--tag=a,b", "--tag", "c"])
    @test parsed.tag == ["a", "b", "c"]

    mixed = Arguably.parse(DelimitedOptions, ["--tag", "a", "--tag", "b,c"])
    @test mixed.tag == ["a", "b", "c"]

    short_mixed = Arguably.parse(DelimitedOptions, ["-ta,b", "-t", "c"])
    @test short_mixed.tag == ["a", "b", "c"]

    # Empty string elements are preserved.
    @test Arguably.parse(DelimitedOptions, ["--tag=a,,b"]).tag == ["a", "", "b"]
    @test Arguably.parse(DelimitedOptions, ["--tag="]).tag == [""]
    @test Arguably.parse(DelimitedOptions, ["--tag=,"]).tag == ["", ""]

    # No quoting or escaping is interpreted inside delimited values.
    @test Arguably.parse(DelimitedOptions, ["--tag=\"a,b\""]).tag == ["\"a", "b\""]

    # Without delimiter, neither vector options nor vector positionals split.
    no_split = Arguably.parse(DelimitedOptions, ["x,y", "--plain=a,b"])
    @test no_split.items == ["x,y"]
    @test no_split.plain == ["a,b"]

    # Custom parser combined with delimiter.
    scaled = Arguably.parse(DelimitedOptions, ["--scaled=2:3", "--scaled", "4"])
    @test scaled.scaled == [20, 30, 40]

    # Numeric conversion failure on a delimited element.
    @test_throws Arguably.CLIError("invalid value \"bad\" for --nums (expected Int64)", "delim") Arguably.parse(
        DelimitedOptions, ["--nums=1,bad,3"]; program = "delim"
    )

    # Validation predicate failure on the second element.
    @test_throws Arguably.CLIError("invalid value \"70000\" for --ports", "delim") Arguably.parse(
        DelimitedOptions, ["--ports=80,70000"]; program = "delim"
    )
end

@command struct LongAliasOptions
    @option output_file::String aliases = ("out", "dest") short
    @option tags::Vector{String} aliases = ("tag",)
    @option dry_run::Bool aliases = ("simulate", "check") short
end

@testset "Long aliases for named options" begin
    @test fieldnames(LongAliasOptions) == (:output_file, :tags, :dry_run)

    cmd = Arguably.parse(LongAliasOptions, ["--out", "a.txt", "--tags", "t1", "--tag", "t2", "--tags=t3", "--tag=t4", "--simulate"])
    @test cmd.output_file == "a.txt"
    @test cmd.tags == ["t1", "t2", "t3", "t4"]
    @test cmd.dry_run === true

    cmd2 = Arguably.parse(LongAliasOptions, ["--dest=b.txt"])
    @test cmd2.output_file == "b.txt"
    @test cmd2.tags == String[]
    @test cmd2.dry_run === false

    cmd3 = Arguably.parse(LongAliasOptions, ["--out=c.txt", "--check"])
    @test cmd3.dry_run === true

    @test_throws "flag --simulate does not take a value" Arguably.parse(LongAliasOptions, ["--out=d.txt", "--simulate=0"])

    for (argv, message) in (
            (["--output-file", "a", "--out", "b"], "option --out was given twice"),
            (["--out", "a", "--dest", "b"], "option --dest was given twice"),
            (["--out", "a", "--output-file", "b"], "option --output-file was given twice"),
            (["-o", "a", "--out", "b"], "option --out was given twice"),
            (["--out", "a", "--simulate", "--no-dry-run"], "option --dry-run and --no-dry-run conflict"),
            (["--out", "a", "--no-dry-run", "--simulate"], "option --dry-run and --no-dry-run conflict"),
            (["--out", "a", "--simulate", "--dry-run"], "option --dry-run was given twice"),
            (["--out", "a", "--dry-run", "--simulate"], "option --simulate was given twice"),
            (["--out", "a", "--simulate", "--dry-run=false"], "flag --dry-run does not take a value"),
            (["--out", "a", "--simulate=false"], "flag --simulate does not take a value"),
            (["--out", "a", "--no-simulate"], "unknown option --no-simulate"),
        )
        err = try
            Arguably.parse(LongAliasOptions, argv)
        catch err
            err
        end
        @test err isa Arguably.CLIError
        @test err.message == message
    end
end

end
