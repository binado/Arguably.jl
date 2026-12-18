module FlattenTests

using Arguably
using Test

@command struct LoggingOpts
    @option level::String = "info" aliases = ("log-level",)
    @option verbose::Bool short = 'v'
end

@command struct OutputOpts
    @option format::String = "text"
    @flatten logging::LoggingOpts
end

@command struct RequiredChildOpts
    @option tags::Vector{String} required
end

struct NetworkView
    port::Int
    tls::Bool
end

const _NETWORK_VIEW_SCHEMA = Arguably.CommandSchema(
    (
        Arguably.OptionSpec(:port, Int; default = () -> error("default should not be evaluated")),
        Arguably.OptionSpec(:tls, Bool; short = 't'),
        Arguably.OptionSpec(:hosts, Vector{String}; required = true),
    );
    description = "Network options",
)

function _build_network(p::Arguably.Partial)
    return NetworkView(
        p.port === Arguably.unset ? 8080 : p.port,
        p.tls === Arguably.unset ? false : p.tls,
    )
end

@command struct RunCommand
    @positional input::String
    @flatten logging::LoggingOpts
    @option dry_run::Bool
end

@command struct NestedParent
    @positional target::String
    @flatten output::OutputOpts
end

@command struct PartialChildParent
    @positional input::String
    @flatten net::Arguably.Partial schema = _NETWORK_VIEW_SCHEMA partial
end

@command struct BuiltPartialChildParent
    @positional input::String
    @flatten built::NetworkView schema = _NETWORK_VIEW_SCHEMA partial build = _build_network
end

@command struct RequiredChildParent
    @flatten req::RequiredChildOpts
end

struct ProgrammaticParent
    input::String
    logging::LoggingOpts
    net::NetworkView
end

const _PROGRAMMATIC_PARENT_SCHEMA = Arguably.CommandSchema(
    ProgrammaticParent,
    (
        Arguably.PositionalSpec(:input, String),
        Arguably.FlattenSpec(:logging, LoggingOpts; build = l -> LoggingOpts(uppercase(l.level), l.verbose)),
        Arguably.FlattenSpec(:net, _NETWORK_VIEW_SCHEMA; partial = true, build = _build_network),
    ),
)

@testset "Flattened option parsing" begin
    @testset "Regular @flatten full parse" begin
        cmd = Arguably.parse(RunCommand, ["data.csv", "--level", "debug", "-v"])
        @test cmd == RunCommand("data.csv", LoggingOpts("debug", true), false)

        defaults = Arguably.parse(RunCommand, ["data.csv", "--no-verbose", "--log-level=warn"])
        @test defaults == RunCommand("data.csv", LoggingOpts("warn", false), false)

        @test_throws Arguably.CLIError Arguably.parse(RunCommand, String[])
        @test_throws Arguably.CLIError Arguably.parse(RunCommand, ["data.csv", "-v", "--no-verbose"])
        @test_throws Arguably.CLIError Arguably.parse(RequiredChildParent, String[])
        req_ok = Arguably.parse(RequiredChildParent, ["--tags", "a", "--tags", "b"])
        @test req_ok.req.tags == ["a", "b"]
    end

    @testset "Nested @flatten" begin
        cmd = Arguably.parse(NestedParent, ["out.txt", "--format", "json", "--level", "error", "-v"])
        @test cmd == NestedParent("out.txt", OutputOpts("json", LoggingOpts("error", true)))

        defaults = Arguably.parse(NestedParent, ["out.txt"])
        @test defaults == NestedParent("out.txt", OutputOpts("text", LoggingOpts("info", false)))
    end

    @testset "Partial child under full parent parse" begin
        @test_throws Arguably.CLIError Arguably.parse(PartialChildParent, String[])

        cmd = Arguably.parse(PartialChildParent, ["in.csv", "--port", "9090", "-t"])
        @test cmd.input == "in.csv"
        @test cmd.net isa Arguably.Partial{Nothing}
        @test cmd.net.port == 9090
        @test cmd.net.tls === true
        @test cmd.net.hosts === Arguably.unset

        omitted = Arguably.parse(PartialChildParent, ["in.csv"])
        @test omitted.net.port === Arguably.unset
        @test omitted.net.tls === Arguably.unset
        @test isempty(collect(pairs(omitted.net)))

        built_cmd = Arguably.parse(BuiltPartialChildParent, ["in.csv", "--port", "9090", "-t"])
        @test built_cmd.built == NetworkView(9090, true)

        built_omitted = Arguably.parse(BuiltPartialChildParent, ["in.csv"])
        @test built_omitted.built == NetworkView(8080, false)
    end

    @testset "Programmatic FlattenSpec with build" begin
        cmd = Arguably.parse(_PROGRAMMATIC_PARENT_SCHEMA, ["file.jl", "--level", "warn", "--port", "3000"])
        @test cmd == ProgrammaticParent("file.jl", LoggingOpts("WARN", false), NetworkView(3000, false))
    end

    @testset "Parent-following partial propagation and pairs" begin
        empty_p = Arguably.parse(RunCommand, String[]; partial = true)
        @test empty_p isa Arguably.Partial{RunCommand}
        @test empty_p.input === Arguably.unset
        @test empty_p.dry_run === Arguably.unset
        @test empty_p.logging isa Arguably.Partial{LoggingOpts}
        @test empty_p.logging.level === Arguably.unset
        @test empty_p.logging.verbose === Arguably.unset
        @test isempty(collect(pairs(empty_p)))

        child_only = Arguably.parse(RunCommand, ["--no-verbose"]; partial = true)
        @test typeof(child_only) === typeof(empty_p)
        @test child_only.logging.verbose === false
        @test child_only.logging.level === Arguably.unset
        @test collect(pairs(child_only)) == [:logging => child_only.logging]
        @test collect(pairs(child_only.logging)) == [:verbose => false]

        nested_empty = Arguably.parse(NestedParent, ["x"]; partial = true)
        @test nested_empty isa Arguably.Partial{NestedParent}
        @test nested_empty.target == "x"
        @test nested_empty.output isa Arguably.Partial{OutputOpts}
        @test nested_empty.output.logging isa Arguably.Partial{LoggingOpts}
        @test nested_empty.output.logging.level === Arguably.unset
        @test collect(pairs(nested_empty)) == [:target => "x"]

        nested_leaf = Arguably.parse(NestedParent, ["-v"]; partial = true)
        @test collect(pairs(nested_leaf)) == [:output => nested_leaf.output]
        @test collect(pairs(nested_leaf.output)) == [:logging => nested_leaf.output.logging]
        @test collect(pairs(nested_leaf.output.logging)) == [:verbose => true]

        # Parent partial=true overrides partial-child build and skips required checks/defaults
        p_child_parent = Arguably.parse(BuiltPartialChildParent, String[]; partial = true)
        @test p_child_parent.built isa Arguably.Partial{Nothing}
        @test p_child_parent.built.port === Arguably.unset
        @test isempty(collect(pairs(p_child_parent)))
        @test isempty(Test.detect_ambiguities(Arguably))
    end
end

end
