using StructCLI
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
StructCLI.parse_value(::Type{Key}, text::AbstractString) = Key(uppercase(text))

@command struct Custom
    @positional key::Key
end

@testset "Typed results and defaults" begin
    parsed = parse_cli(Inspect, ["sample", "-1.25"])
    @test parsed isa Inspect
    @test parsed.catalog == "sample"
    @test parsed.scale == -1.25
    @test parsed.retries == DEFAULT_COUNT
    @test !parsed.verbose
    parsed = parse_cli(Inspect, ["--retries=-2", "--verbose", "sample", "1"])
    @test parsed.retries == -2
    @test parsed.verbose
    @test parse_cli(Inspect, ["--", "--catalog", "1"]).catalog == "--catalog"
    @test parse_cli(Required, ["--output-file", "x"]).output_file == "x"
    @test parse_cli(Required, ["--output-file=--"]).output_file == "--"
    @test parse_cli(Empty, String[]) isa Empty
    @test parse_cli(Defaults, String[]).decorate
    @test !parse_cli(Defaults, ["--no-decorate"]).decorate
    @test parse_cli(Custom, ["abc"]).key.text == "ABC"
end

@testset "Help and errors" begin
    help = cli_help(Inspect; program = "tool inspect")
    @test occursin("Usage: tool inspect [options] <catalog> <scale>", help)
    @test occursin("Inspect a simulated catalog.", help)
    @test occursin("Catalog identifier.", help)
    @test occursin("Number of attempts.", help)
    @test !occursin("No documentation found", cli_help(Required))
    @test_throws StructCLI.HelpRequested parse_cli(Inspect, ["--help"])
    for argv in (
            ["--unknown"], ["--retries", "--verbose"], ["--retries=wat", "a", "1"],
            ["--verbose", "--verbose", "a", "1"], ["--verbose=false", "a", "1"], ["a", "1", "extra"],
        )
        @test_throws StructCLI.CLIError parse_cli(Inspect, argv)
    end
    @test_throws StructCLI.CLIError parse_cli(Required, String[])
end

@testset "Launcher" begin
    out, err = IOBuffer(), IOBuffer()
    received = Any[]
    handler = Base.Fix1(push!, received)
    commands = (inspect = Inspect, export_catalog = Required)
    @test cli_main(handler, commands, ["--help"]; program = "tool", out, err) == 0
    @test occursin("Inspect a simulated catalog.", String(take!(out)))
    @test isempty(received)
    @test cli_main(handler, commands, ["inspect", "-h"]; program = "tool", out, err) == 0
    @test occursin("Usage: tool inspect", String(take!(out)))
    @test cli_main(handler, commands, ["missing"]; program = "tool", out, err) == 2
    @test occursin("unknown command", String(take!(err)))
    @test cli_main(handler, commands, ["inspect", "a", "1"]; program = "tool", out, err) == 0
    @test only(received) isa Inspect
end
