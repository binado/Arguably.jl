module MacroTests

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

@command struct ExportCatalog
    @option output_file::String
end

@command struct QualifiedMarkers
    Arguably.@positional path::String
    Arguably.@option retries::Int = 1
    Arguably.@flag dry_run::Bool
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
    for sym in (:CLIError, :ColorTheme, :HelpRequested, :choices, :completion, :completion_hint, :help, :main, :parse, :parse_value)
        @test Base.ispublic(Arguably, sym)
        @test !Base.isexported(Arguably, sym)
    end
    for sym in Symbol.(("@command", "@subcommands", "@positional", "@option", "@flag"))
        @test Base.isexported(Arguably, sym)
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
    schema = Arguably._schema(Inspect)
    @test schema isa Arguably.CommandSchema
    @test schema.type === Inspect
    @test schema.specs[1] isa Arguably.PositionalSpec
    @test schema.specs[1].type === String
    @test schema.specs[3] isa Arguably.OptionSpec
    @test schema.specs[3].long == "--retries"
    @test schema.specs[4] isa Arguably.FlagSpec
    @test schema.specs[4].negated == "--no-verbose"

    group_schema = Arguably._schema(CatalogTool)
    @test group_schema isa Arguably.GroupSchema
    @test group_schema.type === CatalogTool
    @test_throws ArgumentError Arguably.command_spec(CatalogTool)
end

end
