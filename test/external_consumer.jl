module ExternalConsumerTests

using Arguably
using Test

const NETWORK_VIEW = Arguably.CommandSchema(
    (
        Arguably.OptionSpec(:port, Int; description = "Port to listen on."),
        Arguably.OptionSpec(:verbose, Bool; short = 'v', description = "Enable verbose logging."),
    );
    description = "Network options.",
)

function merge_network(
        base::NamedTuple{(:port, :verbose), Tuple{Int, Bool}},
        overrides::Arguably.Partial,
    )
    return (
        port = overrides.port === Arguably.unset ? base.port : overrides.port,
        verbose = overrides.verbose === Arguably.unset ? base.verbose : overrides.verbose,
    )
end

@command struct ServeCommand
    "Input file path."
    @positional input::String

    @flatten network::Arguably.Partial schema = NETWORK_VIEW partial
end

struct CollidingPortParent
    port::Int
    network::Any
end

struct CollidingShortParent
    v_flag::Bool
    network::Any
end

struct NeverConstructed
    port::Int
    verbose::Bool
    function NeverConstructed(::Int, ::Bool)
        error("NeverConstructed constructor must not be called")
    end
end

const THROWING_SCHEMA = Arguably.CommandSchema(
    NeverConstructed,
    (
        Arguably.OptionSpec(:port, Int; default = () -> error("default must not be evaluated")),
        Arguably.OptionSpec(:verbose, Bool; short = 'v'),
    );
    description = "Schema with throwing default.",
)

const TYPED_VIEW = Arguably.CommandSchema(
    (
        Arguably.OptionSpec(:level, String; default = () -> "info"),
        Arguably.OptionSpec(:verbose, Bool; short = 'v'),
        Arguably.OptionSpec(
            :output,
            Union{Nothing, String};
            parser = s -> s == "none" ? nothing : String(s),
        ),
    );
    description = "Typed view.",
)

@testset "External consumer acceptance scenarios" begin
    @testset "1. Standalone CLI view with help and completion" begin
        help_text = Arguably.help(NETWORK_VIEW)
        @test occursin("Network options.", help_text)
        @test occursin("Usage: command [OPTIONS] --port <Int64>", help_text)
        @test occursin("--port <Int64>", help_text)
        @test occursin("-v, --verbose / --no-verbose", help_text)

        partial_help = Arguably.help(NETWORK_VIEW; partial = true)
        @test occursin("Usage: command [OPTIONS]", partial_help)
        @test !occursin("Usage: command [OPTIONS] --port", partial_help)

        for shell in (:bash, :zsh)
            comp = Arguably.completion(NETWORK_VIEW, shell)
            @test occursin("--port", comp)
            @test occursin("--verbose", comp)
            @test occursin("--no-verbose", comp)
            @test occursin("-v", comp)
        end
    end

    @testset "2. Standalone partial parse and consumer merge" begin
        base_cfg = (port = 8080, verbose = true)

        p_empty = Arguably.parse(NETWORK_VIEW, String[]; partial = true)
        @test p_empty isa Arguably.Partial{Nothing}
        @test p_empty.port === Arguably.unset
        @test p_empty.verbose === Arguably.unset
        @test merge_network(base_cfg, p_empty) == (port = 8080, verbose = true)

        p_negated = Arguably.parse(NETWORK_VIEW, ["--no-verbose"]; partial = true)
        @test p_negated.port === Arguably.unset
        @test p_negated.verbose === false
        @test merge_network(base_cfg, p_negated) == (port = 8080, verbose = false)

        p_port = Arguably.parse(NETWORK_VIEW, ["--port", "9090"]; partial = true)
        @test p_port.port == 9090
        @test p_port.verbose === Arguably.unset
        @test merge_network(base_cfg, p_port) == (port = 9090, verbose = true)
    end

    @testset "3. Embed view in command with required positional" begin
        @test_throws Arguably.CLIError Arguably.parse(ServeCommand, String[])

        cmd_omitted = Arguably.parse(ServeCommand, ["config.toml"])
        @test cmd_omitted.input == "config.toml"
        @test cmd_omitted.network isa Arguably.Partial{Nothing}
        @test cmd_omitted.network.port === Arguably.unset
        @test cmd_omitted.network.verbose === Arguably.unset

        cmd_supplied = Arguably.parse(ServeCommand, ["config.toml", "--port", "9000", "-v"])
        @test cmd_supplied.input == "config.toml"
        @test cmd_supplied.network.port == 9000
        @test cmd_supplied.network.verbose === true
    end

    @testset "4. Collision rejection and lazy default/constructor avoidance" begin
        @test_throws ArgumentError Arguably.CommandSchema(
            CollidingPortParent,
            (
                Arguably.OptionSpec(:port, Int),
                Arguably.FlattenSpec(:network, NETWORK_VIEW; partial = true),
            ),
        )
        @test_throws ArgumentError Arguably.CommandSchema(
            CollidingShortParent,
            (
                Arguably.OptionSpec(:v_flag, Bool; short = 'v'),
                Arguably.FlattenSpec(:network, NETWORK_VIEW; partial = true),
            ),
        )

        p_omitted = Arguably.parse(THROWING_SCHEMA, String[]; partial = true)
        @test p_omitted isa Arguably.Partial{NeverConstructed}
        @test p_omitted.port === Arguably.unset
        @test p_omitted.verbose === Arguably.unset

        p_port = Arguably.parse(THROWING_SCHEMA, ["--port", "4000"]; partial = true)
        @test p_port.port == 4000
        @test p_port.verbose === Arguably.unset

        @test occursin("--port <Int64>", Arguably.help(THROWING_SCHEMA))
        @test occursin("Usage: never-constructed [OPTIONS]", Arguably.help(THROWING_SCHEMA; partial = true))
        @test_throws ErrorException Arguably.parse(THROWING_SCHEMA, String[])
    end

    @testset "5. Concrete partial type identity and pairs with nothing" begin
        p_omitted = Arguably.parse(TYPED_VIEW, String[]; partial = true)
        p_negated = Arguably.parse(TYPED_VIEW, ["--no-verbose"]; partial = true)
        p_default = Arguably.parse(TYPED_VIEW, ["--level", "info"]; partial = true)
        p_nothing = Arguably.parse(TYPED_VIEW, ["--output", "none"]; partial = true)

        @test typeof(p_omitted) === typeof(p_negated) === typeof(p_default) === typeof(p_nothing)
        @test isempty(collect(pairs(p_omitted)))
        @test collect(pairs(p_negated)) == [:verbose => false]
        @test collect(pairs(p_default)) == [:level => "info"]
        @test collect(pairs(p_nothing)) == [:output => nothing]
        @test p_nothing.output === nothing
        @test p_nothing.level === Arguably.unset
        @test p_nothing.verbose === Arguably.unset
    end
end

end
