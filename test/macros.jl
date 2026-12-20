module MacroTests

using Arguably
using Test

const DEFAULT_COUNT = 3
const DEFAULT_HINT = :directory

"Inspect a simulated catalog."
@command struct Inspect
    "Catalog identifier."
    @positional catalog::String
    "Scale to apply."
    @positional scale::Float64
    "Number of attempts."
    @option retries::Int = DEFAULT_COUNT
    "Print extra details."
    @option verbose::Bool
end

@command struct ExportCatalog
    @option output_file::String
end

@command struct QualifiedMarkers
    Arguably.@positional path::String
    Arguably.@option retries::Int = 1
    Arguably.@option dry_run::Bool
end

@command struct _Hidden end

struct NotACommand
    x::Int
end

module ImportedCommands
    using Arguably
    export Imported
    @command struct Imported end
end
using .ImportedCommands

@subcommands CatalogTool Inspect ExportCatalog

@testset "Public API" begin
    for sym in (:CLIError, :ColorTheme, :CommandSchema, :FlattenSpec, :HelpRequested, :OptionSpec, :Partial, :PositionalSpec, :Unset, :choices, :completion, :completion_hint, :help, :main, :parse, :parse_value, :schema, :unset)
        @test Base.ispublic(Arguably, sym)
        @test !Base.isexported(Arguably, sym)
    end
    for sym in Symbol.(("@command", "@subcommands", "@positional", "@option", "@flatten"))
        @test Base.isexported(Arguably, sym)
    end
    @test !isdefined(Arguably, Symbol("@flag"))
    @test !Base.isexported(Arguably, Symbol("@flag"))
end

@testset "Field markers" begin
    parsed = Arguably.parse(QualifiedMarkers, ["here", "--retries=2", "--dry-run"])
    @test parsed.path == "here" && parsed.retries == 2 && parsed.dry_run
    for marker in ("@positional", "@option", "@flatten")
        err = try
            Core.eval(Module(), Meta.parse("using Arguably; $marker x::Bool"))
        catch err
            err
        end
        @test err isa LoadError
        @test err.error == ArgumentError("$marker can only mark a field inside an @command struct")
    end
    unknown_flag = try
        Core.eval(Module(), Meta.parse("using Arguably; @command struct BadFlag; @flag verbose::Bool; end"))
    catch err
        err
    end
    @test unknown_flag isa LoadError
    @test unknown_flag.error == ArgumentError("unknown field marker: @flag")
end

@command struct SpacedAttributes
    @positional target::String hint = :file
    @option port::Int = 1 + 2 short = 'p' hint = DEFAULT_HINT
    @option verbose::Bool = true short = 'v'
end

@command struct ParenthesizedAttributes
    @positional(target::String, hint = :file)
    @option(port::Int = 1 + 2, short = 'p', hint = DEFAULT_HINT)
    @option(verbose::Bool = true, short = 'v')
end

@testset "Short alias declarations" begin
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
            ("@option help_me::Bool short='h'", ArgumentError("duplicate or reserved option -h")),
            ("@option help_me::Bool short", ArgumentError("duplicate or reserved option -h")),
            ("@option host::String short", ArgumentError("duplicate or reserved option -h")),
            ("@option host::String short='H'", nothing),
            ("@option _x::Int short", letter_error("'_'")),
            ("@option a::Int short='o'\n@option b::Bool short='o'", ArgumentError("duplicate or reserved option -o")),
            ("@option a::Int short\n@option b::Bool short='a'", ArgumentError("duplicate or reserved option -a")),
            ("@option a::Int short='A'\n@option b::Bool short='a'", nothing),
            ("@option a::Int short='1'", letter_error("'1'")),
            ("@option a::Int short=\"a\"", letter_error("\"a\"")),
            ("@option a::Int short='é'", letter_error("'é'")),
            ("@option a::Int short='-'", letter_error("'-'")),
            ("@positional a::Int short='a'", ArgumentError("positional arguments cannot have a short alias")),
            ("@positional(a::Int, short='a')", ArgumentError("positional arguments cannot have a short alias")),
            ("@positional a::Int short", ArgumentError("positional arguments cannot have a short alias")),
            ("@positional a::Int long=\"a\"", ArgumentError("positional arguments cannot have a long name")),
            ("@positional a::Int long", ArgumentError("positional arguments cannot have a long name")),
            ("@positional a::Int aliases=(\"a\",)", ArgumentError("positional arguments cannot have aliases")),
            ("@positional a::Int aliases", ArgumentError("positional arguments cannot have aliases")),
            ("@option a::Int short='a' short='b'", ArgumentError("short alias given twice")),
            ("@option(a::Int, short='a', short='b')", ArgumentError("short alias given twice")),
            ("@option a::Bool short='a' short='b'", ArgumentError("short alias given twice")),
            ("@option a::Int short short='a'", ArgumentError("short alias given twice")),
            ("@option a::Int short='a' short", ArgumentError("short alias given twice")),
            ("@option a::Bool short short", ArgumentError("short alias given twice")),
            ("@option a::Int short", nothing),
            ("@option a::Bool short", nothing),
            ("@option identity_file::String long=\"identity\"", nothing),
            ("@option dry_run::Bool long=\"custom\" short", nothing),
            ("@option a::Int long", ArgumentError("long option name requires a value such as long=\"name\"")),
            ("@option a::Bool long", ArgumentError("long option name requires a value such as long=\"name\"")),
            ("@option a::Int long=\"a\" long=\"b\"", ArgumentError("long option name given twice")),
            ("@option a::Bool long=\"a\" long=\"b\"", ArgumentError("long option name given twice")),
            ("@option a::Int long='a'", ArgumentError("long option name must be a string such as long=\"name\", got 'a'")),
            ("@option a::Int long=123", ArgumentError("long option name must be a string such as long=\"name\", got 123")),
            ("@option a::Int long=\"\"", ArgumentError("invalid option name: \"\"")),
            ("@option a::Int long=\"--foo\"", ArgumentError("invalid option name: \"--foo\"")),
            ("@option a::Int long=\"foo_bar\"", ArgumentError("invalid option name: \"foo_bar\"")),
            ("@option a::Int long=\"foo\\nbar\"", ArgumentError("invalid option name: \"foo\\nbar\"")),
            ("@option a::Int long=\"help\"", ArgumentError("duplicate or reserved option --help")),
            ("@option a::Bool long=\"help\"", ArgumentError("duplicate or reserved option --help")),
            ("@option a::Int long=\"b\"\n@option b::Int", ArgumentError("duplicate or reserved option --b")),
            ("@option a::Bool\n@option b::Int long=\"no-a\"", ArgumentError("duplicate or reserved option --no-a")),
            ("@option a::Int aliases=(\"b\",)", nothing),
            ("@option a::Int aliases=(\"b\", \"c\")", nothing),
            ("@option a::Int aliases=[\"b\", \"c\"]", nothing),
            ("@option a::Int aliases=()", nothing),
            ("@option a::Bool aliases=(\"b\",) short", nothing),
            ("@option a::Int aliases", ArgumentError("aliases requires a value such as aliases=(\"name\",)")),
            ("@option a::Bool aliases", ArgumentError("aliases requires a value such as aliases=(\"name\",)")),
            ("@option a::Int aliases=(\"b\",) aliases=(\"c\",)", ArgumentError("aliases given twice")),
            ("@option a::Bool aliases=(\"b\",) aliases=(\"c\",)", ArgumentError("aliases given twice")),
            ("@option a::Int aliases=\"key\"", ArgumentError("aliases must be a tuple or vector of strings, got \"key\"")),
            ("@option a::Int aliases=123", ArgumentError("aliases must be a tuple or vector of strings, got 123")),
            ("@option a::Int aliases=('a',)", ArgumentError("alias must be a string, got 'a'")),
            ("@option a::Int aliases=(\"\",)", ArgumentError("invalid option alias: \"\"")),
            ("@option a::Int aliases=(\"--foo\",)", ArgumentError("invalid option alias: \"--foo\"")),
            ("@option a::Int aliases=(\"foo_bar\",)", ArgumentError("invalid option alias: \"foo_bar\"")),
            ("@option a::Int aliases=(\"foo\\nbar\",)", ArgumentError("invalid option alias: \"foo\\nbar\"")),
            ("@option a::Int aliases=(\"b\", \"b\")", ArgumentError("duplicate or reserved option --b")),
            ("@option a::Int aliases=(\"a\",)", ArgumentError("duplicate or reserved option --a")),
            ("@option a::Int long=\"x\" aliases=(\"x\",)", ArgumentError("duplicate or reserved option --x")),
            ("@option a::Bool aliases=(\"no-a\",)", ArgumentError("duplicate or reserved option --no-a")),
            ("@option a::Int aliases=(\"help\",)", ArgumentError("duplicate or reserved option --help")),
            ("@option a::Bool aliases=(\"help\",)", ArgumentError("duplicate or reserved option --help")),
            ("@option a::Int aliases=(\"b\",)\n@option b::Int", ArgumentError("duplicate or reserved option --b")),
            ("@option a::Int aliases=(\"x\",)\n@option b::Int aliases=(\"x\",)", ArgumentError("duplicate or reserved option --x")),
            ("@option a::Bool\n@option b::Int aliases=(\"no-a\",)", ArgumentError("duplicate or reserved option --no-a")),
            ("@option a::Int hidden", nothing),
            ("@option a::Bool hidden", nothing),
            ("@positional a::Int hidden", ArgumentError("positional arguments cannot be hidden")),
            ("@option a::Int hidden=true", ArgumentError("hidden does not take a value; write hidden without =")),
            ("@option a::Bool hidden=false", ArgumentError("hidden does not take a value; write hidden without =")),
            ("@option a::Int hidden hidden", ArgumentError("hidden given twice")),
            ("@option a::Bool hidden hidden", ArgumentError("hidden given twice")),
            ("@option a::Bool value_name=\"FLAG\"", ArgumentError("Boolean switches cannot have a value_name")),
            ("@option a::Int value_name", ArgumentError("value_name requires a string such as value_name=\"FILE\"")),
            ("@positional a::Int value_name", ArgumentError("value_name requires a string such as value_name=\"FILE\"")),
            ("@option a::Int value_name=\"A\" value_name=\"B\"", ArgumentError("value_name given twice")),
            ("@positional a::Int value_name=\"A\" value_name=\"B\"", ArgumentError("value_name given twice")),
            ("@option a::Int value_name=123", ArgumentError("value_name must be a non-empty single-line string, got 123")),
            ("@option a::Int value_name=\"\"", ArgumentError("value_name must be a non-empty single-line string, got \"\"")),
            ("@option a::Int value_name=\"   \"", ArgumentError("value_name must be a non-empty single-line string, got \"   \"")),
            ("@option a::Int value_name=\"A\\nB\"", ArgumentError("value_name must be a non-empty single-line string, got \"A\\nB\"")),
            ("@option a::Int value_name=\"A\\rB\"", ArgumentError("value_name must be a non-empty single-line string, got \"A\\rB\"")),
            ("@positional a::Int value_name=\"PORT\"", nothing),
            ("@option a::Int value_name=\"PORT\" short='p' hidden", nothing),
            ("@option(a::Int, value_name=\"PORT\", hidden)", nothing),
            ("@option(a::Bool, short='a', hidden)", nothing),
            ("@option a::Int 123", ArgumentError("malformed field setting: 123")),
            ("@option a::Int foo()", ArgumentError("malformed field setting: foo()")),
            ("@option a::Int a + b", ArgumentError("malformed field setting: a + b")),
            ("@option a::Int 1 = 2", ArgumentError("malformed field setting: 1 = 2")),
            ("@option port::Int = 1 + 2 short='p'", nothing),
            ("@option(port::Int = 1 + 2, short='p')", nothing),
            ("@option a::Bool = true short='a'", nothing),
            ("Arguably.@option a::Int short='a'", nothing),
            ("@positional sources::Vector{String} required", nothing),
            ("@option tags::Vector{String} required", nothing),
            ("@option(tags::Vector{String}, short='t', required)", nothing),
            ("@option tags::Vector{String} required short='t'", nothing),
            ("@positional sources::Vector{String} required=true", ArgumentError("required does not take a value")),
            ("@option tags::Vector{String} required=false", ArgumentError("required does not take a value")),
            ("@positional sources::Vector{String} required required", ArgumentError("required given twice")),
            ("@option tags::Vector{String} required required", ArgumentError("required given twice")),
            ("@option verbose::Bool required", ArgumentError("required is only supported on vector fields, got Bool")),
            (
                "@positional sources::Vector{String} = [\"a\"] required",
                ArgumentError("required cannot be combined with a default value"),
            ),
            (
                "@option tags::Vector{String} = [\"a\"] required",
                ArgumentError("required cannot be combined with a default value"),
            ),
            ("@positional name::String required", ArgumentError("required is only supported on vector fields, got String")),
            ("@option count::Int required", ArgumentError("required is only supported on vector fields, got $Int")),
            (
                "@positional maybe::Union{Nothing, Vector{String}} required",
                ArgumentError("required is only supported on vector fields, got Union{Nothing, Vector{String}}"),
            ),
            (
                "@option maybe::Union{Nothing, Vector{String}} required",
                ArgumentError("required is only supported on vector fields, got Union{Nothing, Vector{String}}"),
            ),
        )
        @test declaration_error(fields) == expected
    end
end

@testset "Spaced and parenthesized field attributes" begin
    spaced_default = Arguably.parse(SpacedAttributes, ["src"])
    paren_default = Arguably.parse(ParenthesizedAttributes, ["src"])
    @test (spaced_default.target, spaced_default.port, spaced_default.verbose) == ("src", 3, true)
    @test (paren_default.target, paren_default.port, paren_default.verbose) == ("src", 3, true)

    spaced_custom = Arguably.parse(SpacedAttributes, ["dst", "-p", "22", "--no-verbose"])
    paren_custom = Arguably.parse(ParenthesizedAttributes, ["dst", "-p", "22", "--no-verbose"])
    @test (spaced_custom.target, spaced_custom.port, spaced_custom.verbose) == ("dst", 22, false)
    @test (paren_custom.target, paren_custom.port, paren_custom.verbose) == ("dst", 22, false)

    spaced_specs = Arguably.schema(SpacedAttributes).specs
    paren_specs = Arguably.schema(ParenthesizedAttributes).specs
    @test length(spaced_specs) == length(paren_specs) == 3
    @test spaced_specs[1].hint === paren_specs[1].hint === :file
    @test spaced_specs[2].short === paren_specs[2].short === 'p'
    @test spaced_specs[2].hint === paren_specs[2].hint === :directory
    @test spaced_specs[3].short === paren_specs[3].short === 'v'
end

@testset "Completion hint declarations" begin
    function declaration_error(fields)
        code = "using Arguably; @command struct BadHint\n$fields\nend"
        return try
            Core.eval(Module(), Meta.parse(code))
            nothing
        catch err
            err isa LoadError ? err.error : err
        end
    end
    hint_error(value) = ArgumentError("invalid completion hint $value; expected :file, :directory, or :none")
    for (fields, expected) in (
            ("@positional a::String hint=:file", nothing),
            ("@positional a::String hint=:directory", nothing),
            ("@positional a::String hint=:none", nothing),
            ("@option a::String hint=:file", nothing),
            ("@option a::String short='a' hint=:directory", nothing),
            ("@option(a::String, hint=:none, short='a')", nothing),
            ("Arguably.@positional a::String hint=:file", nothing),
            ("Arguably.@option a::String hint=:directory", nothing),
            ("@option a::Bool hint=:file", ArgumentError("Boolean switches cannot have a completion hint")),
            ("@option(a::Bool, hint=:none)", ArgumentError("Boolean switches cannot have a completion hint")),
            ("@option a::Bool hint", ArgumentError("completion hint requires a value such as hint=:file")),
            ("@positional a::String hint", ArgumentError("completion hint requires a value such as hint=:file")),
            ("@option a::String hint", ArgumentError("completion hint requires a value such as hint=:file")),
            ("@positional a::String hint=:file hint=:directory", ArgumentError("completion hint given twice")),
            ("@option(a::String, hint=:file, hint=:none)", ArgumentError("completion hint given twice")),
            ("@option a::String hint=nothing hint=:file", ArgumentError("completion hint given twice")),
            ("@positional a::String hint=:unknown", hint_error(":unknown")),
            ("@option a::String hint=:unknown", hint_error(":unknown")),
            ("@positional a::String hint=\"file\"", hint_error("\"file\"")),
            ("@option a::String hint=123", hint_error("123")),
        )
        @test declaration_error(fields) == expected
    end
end

@testset "Subcommand declarations" begin
    @test_throws ArgumentError @eval @subcommands BadNotCommand NotACommand
    @test_throws ArgumentError @eval @subcommands BadDuplicate Inspect "inspect" => ExportCatalog
    @test_throws ArgumentError @eval @subcommands BadName "--help" => Inspect
    @test_throws LoadError @eval @subcommands BadEmpty
    @test !isdefined(@__MODULE__, :BadDuplicate)

    @test_throws ArgumentError @eval @subcommands BadNewline "inspect\n" => Inspect
    @test_throws ArgumentError @eval @subcommands BadDerived _Hidden
    @eval @subcommands RenamedTool "hidden" => _Hidden
    @test Arguably.subcommands(RenamedTool) == ("hidden" => _Hidden,)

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

@testset "Schema types" begin
    schema = Arguably.schema(Inspect)
    @test schema isa Arguably.CommandSchema
    @test schema.type === Inspect
    @test schema.specs[1] isa Arguably.PositionalSpec
    @test schema.specs[1].type === String
    @test isnothing(schema.specs[1].hint)
    @test schema.specs[3] isa Arguably.OptionSpec
    @test schema.specs[3].long == "--retries"
    @test isnothing(schema.specs[3].hint)
    @test schema.specs[4] isa Arguably.FlagSpec
    @test schema.specs[4].negated == "--no-verbose"

    group_schema = Arguably.schema(CatalogTool)
    @test group_schema isa Arguably.GroupSchema
    @test group_schema.type === CatalogTool
    @test_throws ArgumentError Arguably.command_spec(CatalogTool)

    pos_default = Arguably.PositionalSpec(:x, Int; description = "desc")
    @test isnothing(pos_default.parser) && isnothing(pos_default.validate)
    opt_default = Arguably.OptionSpec(:x, Int; description = "desc", short = 'x')
    @test isnothing(opt_default.parser) && isnothing(opt_default.validate) && isnothing(opt_default.delimiter)
end

@testset "Field parser and validator declarations" begin
    function declaration_error(fields)
        code = "using Arguably; @command struct BadHooks\n$fields\nend"
        return try
            Core.eval(Module(), Meta.parse(code))
            nothing
        catch err
            err isa LoadError ? err.error : err
        end
    end

    for (fields, expected) in (
            ("@option a::Bool parser=identity", ArgumentError("Boolean switches cannot have a custom parser")),
            ("@option a::Bool parser", ArgumentError("parser requires a value such as parser=f")),
            ("@option a::Bool validate=identity", ArgumentError("Boolean switches cannot have a validation predicate")),
            ("@option a::Bool validate", ArgumentError("validate requires a value such as validate=f")),
            ("@option a::Int parser", ArgumentError("parser requires a value such as parser=f")),
            ("@positional a::Int parser", ArgumentError("parser requires a value such as parser=f")),
            ("@option a::Int validate", ArgumentError("validate requires a value such as validate=f")),
            ("@positional a::Int validate", ArgumentError("validate requires a value such as validate=f")),
            ("@option a::Int parser=identity parser=identity", ArgumentError("parser given twice")),
            ("@positional a::Int parser=identity parser=identity", ArgumentError("parser given twice")),
            ("@option a::Int parser=nothing parser=nothing", ArgumentError("parser given twice")),
            ("@option a::Int validate=isodd validate=iseven", ArgumentError("validate given twice")),
            ("@positional a::Int validate=isodd validate=iseven", ArgumentError("validate given twice")),
            ("@option a::Int validate=nothing validate=nothing", ArgumentError("validate given twice")),
            ("@option a::Int short='a' parser=identity validate=isodd", nothing),
            ("@option(a::Int, short='a', parser=identity, validate=isodd)", nothing),
            ("@positional a::Int parser=identity validate=isodd", nothing),
            ("@positional(a::Int, parser=identity, validate=isodd)", nothing),
        )
        @test declaration_error(fields) == expected
    end

    # Raw expressions resolve in the caller's module.
    caller = Module()
    Core.eval(caller, :(using Arguably))
    Core.eval(
        caller,
        quote
            struct LocalParser end
            (::LocalParser)(s) = parse(Int, s) + 1
            local_ok(x) = x > 0
            @command struct LocalHooks
                @positional p::Int parser = LocalParser() validate = local_ok
                @option o::Int = 10 short = 'o' parser = LocalParser() validate = local_ok
            end
        end,
    )
    parsed = Arguably.parse(caller.LocalHooks, ["4", "-o", "9"])
    @test parsed.p == 5
    @test parsed.o == 10
end

const Switch = Bool

@command struct InferredSwitches
    @positional flag::Bool
    @option plain::Bool
    @option aliased::Switch
    @option base_bool::Base.Bool = true
    @option core_bool::Core.Bool = false
    @option maybe::Union{Nothing, Bool}
    @option flags::Vector{Bool}
end

@testset "Boolean switch inference" begin
    specs = Arguably.schema(InferredSwitches).specs
    @test specs[1] isa Arguably.PositionalSpec
    @test specs[2] isa Arguably.FlagSpec
    @test specs[3] isa Arguably.FlagSpec
    @test specs[4] isa Arguably.FlagSpec
    @test specs[5] isa Arguably.FlagSpec
    @test specs[6] isa Arguably.OptionSpec
    @test specs[7] isa Arguably.OptionSpec

    defaults = Arguably.parse(InferredSwitches, ["true"])
    @test defaults.flag === true
    @test defaults.plain === false
    @test defaults.aliased === false
    @test defaults.base_bool === true
    @test defaults.core_bool === false
    @test isnothing(defaults.maybe)
    @test defaults.flags == Bool[]

    parsed = Arguably.parse(
        InferredSwitches,
        ["false", "--plain", "--aliased", "--no-base-bool", "--core-bool", "--maybe", "true", "--flags", "true", "--flags", "false"],
    )
    @test parsed.flag === false
    @test parsed.plain === true
    @test parsed.aliased === true
    @test parsed.base_bool === false
    @test parsed.core_bool === true
    @test parsed.maybe === true
    @test parsed.flags == [true, false]

    for fields in (
            "@option debug::Main.MacroTests.Switch\n@option no_debug::String",
            "@option no_debug::String\n@option debug::Main.MacroTests.Switch",
        )
        err = try
            Core.eval(Module(), Meta.parse("using Arguably; @command struct NegCollision\n$fields\nend"))
            nothing
        catch e
            e isa LoadError ? e.error : e
        end
        @test err == ArgumentError("duplicate or reserved option --no-debug")
    end

    help_err = try
        Core.eval(Module(), Meta.parse("using Arguably; @command struct HelpCollision; @option help::Bool; end"))
        nothing
    catch e
        e isa LoadError ? e.error : e
    end
    @test help_err == ArgumentError("duplicate or reserved option --help")
end

@command struct InferredAndRenamed
    @option identity_file::String long = "identity" short
    @option file_path::String = "a" short long = "output"
    @option dry_run::Bool long = "custom" short
end

@testset "Short and long name inference and overrides" begin
    specs = Arguably.schema(InferredAndRenamed).specs
    @test specs[1].field === :identity_file
    @test specs[1].long == "--identity"
    @test specs[1].short === 'i'

    @test specs[2].field === :file_path
    @test specs[2].long == "--output"
    @test specs[2].short === 'f'

    @test specs[3].field === :dry_run
    @test specs[3].long == "--custom"
    @test specs[3].negated == "--no-custom"
    @test specs[3].short === 'd'
end

@testset "Vector option delimiter declarations" begin
    function declaration_error(fields)
        code = "using Arguably; @command struct BadDelimiter\n$fields\nend"
        return try
            Core.eval(Module(), Meta.parse(code))
            nothing
        catch err
            err isa LoadError ? err.error : err
        end
    end

    for (fields, expected) in (
            ("@positional a::Vector{String} delimiter=','", ArgumentError("positional arguments cannot have a delimiter")),
            ("@positional a::String delimiter=','", ArgumentError("positional arguments cannot have a delimiter")),
            ("@option a::String delimiter=','", ArgumentError("delimiter is only supported on vector options, got String")),
            ("@option a::Union{Nothing, String} delimiter=','", ArgumentError("delimiter is only supported on vector options, got Union{Nothing, String}")),
            ("@option a::Union{Nothing, Vector{String}} delimiter=','", ArgumentError("delimiter is only supported on vector options, got Union{Nothing, Vector{String}}")),
            ("@option a::Bool delimiter=','", ArgumentError("delimiter is only supported on vector options, got Bool")),
            ("@option a::Vector{String} delimiter=\",\"", ArgumentError("delimiter must be a single Char such as delimiter=',', got \",\"")),
            ("@option a::Vector{String} delimiter", ArgumentError("delimiter requires a character such as delimiter=','")),
            ("@option a::Vector{String} delimiter=',' delimiter=':'", ArgumentError("delimiter given twice")),
            ("@option a::Vector{String} delimiter=nothing delimiter=','", ArgumentError("delimiter given twice")),
            ("@option a::Vector{String} delimiter=','", nothing),
            ("@option(a::Vector{String}, short='a', delimiter=':')", nothing),
        )
        @test declaration_error(fields) == expected
    end

    # Raw delimiter expression resolves in the caller's module.
    caller = Module()
    Core.eval(caller, :(using Arguably))
    Core.eval(
        caller,
        quote
            const LOCAL_DELIM = ';'
            @command struct LocalDelimiter
                @option tags::Vector{String} delimiter = LOCAL_DELIM
            end
        end,
    )
    parsed = Arguably.parse(caller.LocalDelimiter, ["--tags=a;b"])
    @test parsed.tags == ["a", "b"]
end

@testset "allow_negative declarations" begin
    function declaration_error(fields)
        code = "using Arguably; @command struct BadNegative\n$fields\nend"
        return try
            Core.eval(Module(), Meta.parse(code))
            nothing
        catch err
            err isa LoadError ? err.error : err
        end
    end

    @test declaration_error("@option a::Int allow_negative") === nothing
    @test declaration_error("@positional a::Int allow_negative") === nothing
    @test declaration_error("@option a::Int allow_negative=true") ==
        ArgumentError("allow_negative does not take a value; write allow_negative without =")
    @test declaration_error("@option a::Int allow_negative allow_negative") ==
        ArgumentError("allow_negative given twice")
    @test declaration_error("@option a::Bool allow_negative") ==
        ArgumentError("Boolean switches cannot allow negative numbers")

    caller = Module()
    Core.eval(caller, :(using Arguably))
    Core.eval(
        caller, quote
            @command struct Negatives
                @positional p::Int allow_negative
                @option n::Int = 0 allow_negative
                @option m::Int = 0
            end
        end
    )
    @test all(spec -> spec.allow_negative, Arguably.command_spec(caller.Negatives)[1:2])
    @test !Arguably.command_spec(caller.Negatives)[3].allow_negative
    parsed = Arguably.parse(caller.Negatives, ["-4", "--n", "-5"])
    @test (parsed.p, parsed.n, parsed.m) == (-4, -5, 0)
    @test_throws "unexpected argument -5 for --m; use --m=-5" Arguably.parse(caller.Negatives, ["1", "--m", "-5"])
end

const MODULE_OPTION_ALIASES = ("out", "dest")

@command struct LongAliasAttributes
    @option output_file::String aliases = ("key",)
    @option target_path::String = "a" long = "dest-path" aliases = MODULE_OPTION_ALIASES
    @option dry_run::Bool aliases = ("simulate", "check") short
end

@testset "Long alias declarations" begin
    specs = Arguably.schema(LongAliasAttributes).specs
    @test specs[1].field === :output_file
    @test specs[1].long == "--output-file"
    @test specs[1].aliases == ("--key",)

    @test specs[2].field === :target_path
    @test specs[2].long == "--dest-path"
    @test specs[2].aliases == ("--out", "--dest")

    @test specs[3].field === :dry_run
    @test specs[3].long == "--dry-run"
    @test specs[3].negated == "--no-dry-run"
    @test specs[3].aliases == ("--simulate", "--check")
    @test specs[3].short === 'd'
end

@command struct FlattenLogging
    @option level::String = "info" aliases = ("log-level",)
    @option verbose::Bool short
end

@command struct FlattenNested
    @flatten logging::FlattenLogging
    @option format::String = "text" short = 'f'
end

const _CUSTOM_FLATTEN_VIEW = Arguably.CommandSchema(
    (
        Arguably.OptionSpec(:port, Int; default = 8080, short = 'p'),
        Arguably.OptionSpec(:tls, Bool),
    )
)

@command struct FlattenParent
    @positional input::String
    @flatten logging::FlattenLogging
    Arguably.@flatten(net::Any, schema = _CUSTOM_FLATTEN_VIEW, partial, build = identity)
    @option dry_run::Bool
end

@testset "Flatten declarations and collisions" begin
    parent_specs = Arguably.schema(FlattenParent).specs
    @test parent_specs[1] isa Arguably.PositionalSpec
    @test parent_specs[2] isa Arguably.FlattenSpec
    @test parent_specs[2].field === :logging
    @test parent_specs[2].schema === Arguably.schema(FlattenLogging)
    @test parent_specs[2].partial === false
    @test parent_specs[2].build === nothing

    @test parent_specs[3] isa Arguably.FlattenSpec
    @test parent_specs[3].field === :net
    @test parent_specs[3].schema === _CUSTOM_FLATTEN_VIEW
    @test parent_specs[3].partial === true
    @test parent_specs[3].build === identity

    # Programmatic FlattenSpec construction
    direct = Arguably.FlattenSpec(:log, FlattenLogging)
    @test direct.field === :log
    @test direct.schema === Arguably.schema(FlattenLogging)
    @test !direct.partial
    @test direct.build === nothing

    from_schema = Arguably.FlattenSpec(:net, _CUSTOM_FLATTEN_VIEW; partial = true, build = identity)
    @test from_schema.schema === _CUSTOM_FLATTEN_VIEW
    @test from_schema.partial
    @test from_schema.build === identity

    # Option-only child and GroupSchema rejections
    @test_throws ArgumentError Arguably.FlattenSpec(:bad, Inspect)
    @test_throws ArgumentError Arguably.FlattenSpec(:bad, CatalogTool)
    @test_throws ArgumentError Arguably.FlattenSpec(:bad, NotACommand)
    pos_schema = Arguably.CommandSchema((Arguably.PositionalSpec(:x, Int),))
    @test_throws ArgumentError Arguably.FlattenSpec(:bad, pos_schema)

    # Programmatic CommandSchema collision checks
    @test_throws ArgumentError Arguably.CommandSchema(
        (
            Arguably.FlattenSpec(:log, FlattenLogging),
            Arguably.OptionSpec(:level, String),
        )
    )
    @test_throws ArgumentError Arguably.CommandSchema(
        (
            Arguably.FlattenSpec(:log, FlattenLogging),
            Arguably.OptionSpec(:other, String; short = 'v'),
        )
    )
    @test_throws ArgumentError Arguably.CommandSchema(
        (
            Arguably.FlattenSpec(:log, FlattenLogging),
            Arguably.OptionSpec(:other, String; aliases = ("log-level",)),
        )
    )
    @test_throws ArgumentError Arguably.CommandSchema(
        (
            Arguably.FlattenSpec(:log, FlattenLogging),
            Arguably.OptionSpec(:no_verbose, String; default = nothing),
        )
    )
    @test_throws ArgumentError Arguably.CommandSchema(
        (
            Arguably.FlattenSpec(:nested, FlattenNested),
            Arguably.OptionSpec(:other, String; long = "level"),
        )
    )
    @test_throws ArgumentError Arguably.CommandSchema(
        (
            Arguably.FlattenSpec(:log, FlattenLogging),
            Arguably.FlattenSpec(:log, _CUSTOM_FLATTEN_VIEW),
        )
    )

    # Macro declaration errors
    function flatten_error(fields)
        m = Module()
        Core.eval(m, :(using Arguably))
        Core.eval(m, :(const _FLATTEN_LOG = $FlattenLogging))
        Core.eval(m, :(const _FLATTEN_NESTED = $FlattenNested))
        Core.eval(m, :(const _FLATTEN_POS = $Inspect))
        Core.eval(m, :(const _FLATTEN_GROUP = $CatalogTool))
        Core.eval(m, :(const _FLATTEN_NOT_CMD = $NotACommand))
        code = "using Arguably; @command struct BadFlatten\n$fields\nend"
        return try
            Core.eval(m, Meta.parse(code))
            nothing
        catch err
            err isa LoadError ? err.error : err
        end
    end

    @test flatten_error("@flatten log::FlattenLogging = 1") isa ArgumentError
    @test flatten_error("@flatten log::FlattenLogging short='l'") isa ArgumentError
    @test flatten_error("@flatten log::FlattenLogging partial=true") isa ArgumentError
    @test flatten_error("@flatten log::FlattenLogging schema") isa ArgumentError
    @test flatten_error("@flatten log::FlattenLogging build") isa ArgumentError
    @test flatten_error("@flatten log::FlattenLogging partial partial") isa ArgumentError
    @test flatten_error("@flatten bad::Any schema=_FLATTEN_POS") isa ArgumentError
    @test flatten_error("@flatten bad::Any schema=_FLATTEN_GROUP") isa ArgumentError
    @test flatten_error("@flatten bad::Any schema=_FLATTEN_NOT_CMD") isa ArgumentError
    @test flatten_error("@flatten log::Any schema=_FLATTEN_LOG\n@option level::String") isa ArgumentError
    @test flatten_error("@flatten log::Any schema=_FLATTEN_LOG\n@option v::String short") isa ArgumentError
    @test flatten_error("@flatten log::Any schema=_FLATTEN_LOG\n@option other::String aliases=(\"log-level\",)") isa ArgumentError
    @test flatten_error("@flatten log::Any schema=_FLATTEN_LOG\n@option no_verbose::String = \"x\"") isa ArgumentError
    @test flatten_error("@flatten nested::Any schema=_FLATTEN_NESTED\n@option format::String") isa ArgumentError

    function error_message(fields)
        err = flatten_error(fields)
        @test err isa ArgumentError
        return err isa ArgumentError ? err.msg : ""
    end

    @test error_message("@flatten log::Any schema=_FLATTEN_LOG\n@flatten log::Any schema=_FLATTEN_NESTED") == "duplicate field: log"
    @test error_message("@option a::Int\n@option a::String") == "duplicate field: a"
    @test error_message("@positional a::Int\n@flatten a::Any schema=_FLATTEN_LOG") == "duplicate field: a"

    # A description above @flatten would be dropped silently.
    @test occursin("unused field description", error_message("\"Logging options.\"\n@flatten log::_FLATTEN_LOG"))

    # A partial flatten without build stores a Partial, so the field must accept one.
    msg = error_message("@flatten log::_FLATTEN_LOG partial")
    @test occursin("log", msg) && occursin("build=fn", msg) && occursin("Arguably.Partial", msg) && occursin("drop partial", msg)
    @test isnothing(flatten_error("@flatten log::Arguably.Partial schema=_FLATTEN_LOG partial"))
    @test isnothing(flatten_error("@flatten log::Any schema=_FLATTEN_LOG partial"))
    @test isnothing(flatten_error("@flatten log::_FLATTEN_LOG partial build=identity"))
    @test isnothing(flatten_error("@flatten log::_FLATTEN_LOG"))
end

@testset "Direct spec and schema rejections" begin
    function message(f)
        err = try
            f()
            nothing
        catch err
            err
        end
        @test err isa ArgumentError
        return err isa ArgumentError ? err.msg : ""
    end

    @test message(() -> Arguably.OptionSpec(:a, String; long = "--x")) == "invalid option name: \"--x\""
    @test message(() -> Arguably.OptionSpec(:a, String; short = "v")) ==
        "short alias must be an ASCII letter such as short='o', got \"v\""
    @test message(() -> Arguably.OptionSpec(:a, Int; required = true)) ==
        "required is only supported on vector fields, got Int64"
    @test message(() -> Arguably.CommandSchema((Arguably.OptionSpec(:a, Bool; parser = identity),))) ==
        "Boolean switches cannot have a custom parser"
    @test message(() -> Arguably.CommandSchema((1,))) ==
        "CommandSchema specs must be PositionalSpec, OptionSpec, or FlattenSpec values"
    @test message(
        () -> Arguably.CommandSchema(
            (Arguably.PositionalSpec(:a, Vector{String}), Arguably.PositionalSpec(:b, String)),
        )
    ) == "only the last positional argument may be a vector"

    from_vector = Arguably.CommandSchema([Arguably.OptionSpec(:a, Int), Arguably.PositionalSpec(:b, String)])
    @test from_vector.specs isa Tuple
    @test length(from_vector.specs) == 2

    @test occursin("was not declared with @command", message(() -> Arguably.schema(NotACommand)))
    @test occursin("Arguably.schema", message(() -> Arguably.command_spec(NotACommand)))
end

end
