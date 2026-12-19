module LauncherTests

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

struct NotACommand
    x::Int
end

"Manage simulated catalogs."
@subcommands CatalogTool Inspect ExportCatalog

incomplete_handler(::Inspect) = :ok

complete_handler(cmd::Inspect) = (:inspect, cmd.catalog)
complete_handler(cmd::ExportCatalog) = (:export, cmd.output_file)

throwing_handler(::Inspect) = error("boom")
throwing_handler(::ExportCatalog) = :ok

@testset "Launcher" begin
    out, err = IOBuffer(), IOBuffer()
    received = Any[]
    handler = Base.Fix1(push!, received)

    @test Arguably.main(handler, CatalogTool, ["--help"]; program = "tool", out, err, color = :never) == 0
    help_text = String(take!(out))
    @test occursin("Usage: tool [OPTIONS]\n       tool <COMMAND>", help_text)
    @test occursin("Manage simulated catalogs.", help_text)
    @test occursin("Inspect a simulated catalog.", help_text)
    @test isempty(received)

    @test Arguably.main(handler, CatalogTool, ["-h"]; program = "tool", out, err, color = :never) == 0
    @test occursin("Usage: tool [OPTIONS]\n       tool <COMMAND>", String(take!(out)))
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

@testset "Short alias launcher" begin
    out, err = IOBuffer(), IOBuffer()
    received = Any[]
    handler = Base.Fix1(push!, received)
    help = Arguably.help(Fetch; long = false)

    @test Arguably.main(handler, Fetch, ["-vqoout", "src"]; out, err, color = :never) == 0
    @test only(received).output == "out"
    for (argv, message) in (
            (["-x"], "unknown option -x; use -- before a positional starting with -"),
            (["-vx"], "unknown option -x in -vx"),
            (["src", "-o"], "missing value for --output"),
            (["-o", "-x", "src"], "unknown option -x; use --output=-x to pass it as a value"),
            (["-l", "-3", "src"], "unexpected argument -3 for --level; use --level=-3"),
            (["-v=1", "src"], "flag --verbose does not take a value"),
        )
        @test Arguably.main(handler, Fetch, argv; out, err, color = :never) == 2
        @test String(take!(err)) == "fetch: $message\nTry 'fetch --help' for more information.\n"
        @test isempty(take!(out))
    end
    @test Arguably.main(handler, Fetch, ["-vh"]; out, err, color = :never) == 0
    @test String(take!(out)) == help
    @test isempty(take!(err))
    @test length(received) == 1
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

@command struct LauncherChild
    @option level::Int
    @option name::String = "n"
end

@command struct LauncherFlat
    @positional src::String
    @flatten child::LauncherChild
end

struct LauncherProgrammatic
    a::Int
end

Arguably.schema(::Type{LauncherProgrammatic}) = Arguably.CommandSchema(
    LauncherProgrammatic,
    (Arguably.OptionSpec(:a, Int),);
    description = "Programmatic command.",
)

@subcommands LauncherMixed LauncherFlat LauncherProgrammatic

@testset "Launcher with programmatic and flattened commands" begin
    function launch(T, argv)
        out, err, got = IOBuffer(), IOBuffer(), Ref{Any}(nothing)
        status = Arguably.main(cmd -> got[] = cmd, T, argv; program = "tool", out, err, color = :never)
        return status, String(take!(out)), String(take!(err)), got[]
    end
    try_help(prefix) = "Try '$prefix --help' for more information.\n"

    @test launch(LauncherFlat, ["x", "--level", "2"]) == (0, "", "", LauncherFlat("x", LauncherChild(2, "n")))
    @test launch(LauncherFlat, ["x"]) ==
        (2, "", "tool: missing required argument --level\n" * try_help("tool"), nothing)
    @test launch(LauncherFlat, ["x", "--level", "z"]) ==
        (2, "", "tool: invalid value \"z\" for --level (expected Int64)\n" * try_help("tool"), nothing)
    @test launch(LauncherProgrammatic, ["--a", "3"]) == (0, "", "", LauncherProgrammatic(3))
    @test launch(LauncherProgrammatic, String[]) ==
        (2, "", "tool: missing required argument --a\n" * try_help("tool"), nothing)
    @test launch(LauncherProgrammatic, ["--a", "z"]) ==
        (2, "", "tool: invalid value \"z\" for --a (expected Int64)\n" * try_help("tool"), nothing)

    @test launch(LauncherMixed, ["launcher-flat", "x", "--level", "2"]) ==
        (0, "", "", LauncherFlat("x", LauncherChild(2, "n")))
    @test launch(LauncherMixed, ["launcher-flat", "x"]) == (
        2, "", "tool launcher-flat: missing required argument --level\n" * try_help("tool launcher-flat"), nothing,
    )
    @test launch(LauncherMixed, ["launcher-flat", "x", "--level=z"]) == (
        2, "", "tool launcher-flat: invalid value \"z\" for --level (expected Int64)\n" * try_help("tool launcher-flat"), nothing,
    )
    @test launch(LauncherMixed, ["launcher-programmatic", "--a", "3"]) == (0, "", "", LauncherProgrammatic(3))
    @test launch(LauncherMixed, ["launcher-programmatic"]) == (
        2, "", "tool launcher-programmatic: missing required argument --a\n" * try_help("tool launcher-programmatic"), nothing,
    )
    @test launch(LauncherMixed, ["launcher-programmatic", "--a", "z"]) == (
        2, "", "tool launcher-programmatic: invalid value \"z\" for --a (expected Int64)\n" * try_help("tool launcher-programmatic"), nothing,
    )
    @test launch(LauncherMixed, ["launcher-programmatic", "--help"]) ==
        (0, Arguably.help(LauncherProgrammatic; program = "tool launcher-programmatic"), "", nothing)
    @test startswith(launch(LauncherMixed, ["launcher-programmatic", "--help"])[2], "Programmatic command.\n\nUsage: tool launcher-programmatic ")
end

end
