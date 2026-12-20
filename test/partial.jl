module PartialTests

using Arguably
using Test

struct LoggingConfig
    level::String
    verbose::Bool
end

const _LOGGING_SCHEMA = Arguably.CommandSchema(
    LoggingConfig,
    (
        Arguably.OptionSpec(:level, String; default = () -> "info"),
        Arguably.OptionSpec(:verbose, Bool; short = 'v'),
    ),
)

@command struct PartialOptions
    @positional input::String
    @option workers::Int = 4
    @option verbose::Bool
    @option ratio::Float64 = 1.0 parser = (s -> Base.parse(Int, s))
    @option output::Union{Nothing, String} parser = (s -> s == "none" ? nothing : s)
    @option tags::Vector{String}
end

@command struct ValuesFieldCommand
    @option values::Int = 1
    @option name::String = "a"
end

struct Unconstructible
    x::Int
    function Unconstructible(::Int)
        error("constructor should not be called in partial mode")
    end
end

const _THROWING_DEFAULT_SCHEMA = Arguably.CommandSchema(
    Unconstructible,
    (Arguably.OptionSpec(:x, Int; default = () -> error("default should not be evaluated")),),
)

const _VIEW_SCHEMA = Arguably.CommandSchema(
    (
        Arguably.OptionSpec(:port, Int),
        Arguably.OptionSpec(:verbose, Bool; short = 'v'),
    );
    description = "Network options",
)

struct VectorDefaults
    xs::Vector{String}
end

const _VECTOR_DEFAULT_SCHEMA = Arguably.CommandSchema(
    VectorDefaults,
    (Arguably.OptionSpec(:xs, Vector{String}; default = ["a"]),),
)

@command struct SubA
    @option x::Int = 1
end

@subcommands PartialGroup "a" => SubA

@testset "Partial parsing" begin
    @testset "Type stability across omitted, negated, and explicit defaults" begin
        a = Arguably.parse(_LOGGING_SCHEMA, String[]; partial = true)
        b = Arguably.parse(_LOGGING_SCHEMA, ["--level", "info"]; partial = true)
        c = Arguably.parse(_LOGGING_SCHEMA, ["--no-verbose"]; partial = true)

        @test a isa Arguably.Partial{LoggingConfig}
        @test typeof(a) === typeof(b) === typeof(c)
        @test a.level === Arguably.unset && a.verbose === Arguably.unset
        @test b.level == "info" && b.verbose === Arguably.unset
        @test c.level === Arguably.unset && c.verbose === false
        @test Arguably.parse(_LOGGING_SCHEMA, String[]) == LoggingConfig("info", false)
    end

    @testset "Nullable, convertible, and repeated fields" begin
        omitted = Arguably.parse(PartialOptions, String[]; partial = true)
        explicit_nothing = Arguably.parse(PartialOptions, ["--output", "none", "--ratio", "3"]; partial = true)
        explicit_value = Arguably.parse(
            PartialOptions,
            ["data.csv", "--output", "out.txt", "--no-verbose", "--tags", "a", "--tags", "b"];
            partial = true,
        )

        @test typeof(omitted) === typeof(explicit_nothing) === typeof(explicit_value)
        @test omitted.output === Arguably.unset
        @test explicit_nothing.output === nothing
        @test explicit_nothing.ratio === 3.0
        @test explicit_value.input == "data.csv"
        @test explicit_value.output == "out.txt"
        @test explicit_value.verbose === false
        @test explicit_value.tags == ["a", "b"]
        @test isempty(Test.detect_ambiguities(Arguably))
    end

    @testset "pairs vs propertynames, show, equality, and values field" begin
        p = Arguably.parse(PartialOptions, ["--no-verbose", "--output", "none"]; partial = true)
        @test propertynames(p) == (:input, :workers, :verbose, :ratio, :output, :tags)
        @test collect(pairs(p)) == [:verbose => false, :output => nothing]

        empty_p = Arguably.parse(PartialOptions, String[]; partial = true)
        @test isempty(collect(pairs(empty_p)))

        s = sprint(show, p)
        @test startswith(s, "Partial{")
        @test occursin("verbose=false", s)
        @test occursin("output=nothing", s)
        @test !occursin("workers=", s)

        p2 = Arguably.parse(PartialOptions, ["--tags", "x"]; partial = true)
        p3 = Arguably.parse(PartialOptions, ["--tags", "x"]; partial = true)
        @test p2 == p3
        @test hash(p2) == hash(p3)

        vf = Arguably.parse(ValuesFieldCommand, ["--values", "42"]; partial = true)
        @test vf.values == 42
        @test vf.name === Arguably.unset
        @test propertynames(vf) == (:values, :name)
        @test collect(pairs(vf)) == [:values => 42]
    end

    @testset "Defaults, required checks, and constructors are skipped" begin
        p = Arguably.parse(_THROWING_DEFAULT_SCHEMA, String[]; partial = true)
        @test p.x === Arguably.unset
        @test isempty(collect(pairs(p)))

        vp = Arguably.parse(_VIEW_SCHEMA, ["--port", "8080"]; partial = true)
        @test vp isa Arguably.Partial{Nothing}
        @test vp.port == 8080
        @test vp.verbose === Arguably.unset
        @test isempty(collect(pairs(Arguably.parse(_VIEW_SCHEMA, String[]; partial = true))))
    end

    @testset "HelpRequested with partial=true" begin
        for (argv, long) in ((["--help"], true), (["-h"], false))
            err = try
                Arguably.parse(_VIEW_SCHEMA, argv; partial = true)
                nothing
            catch err
                err
            end
            @test err isa Arguably.HelpRequested
            @test err.text == Arguably.help(_VIEW_SCHEMA; partial = true, long)
            @test err.text != Arguably.help(_VIEW_SCHEMA; partial = false, long)
            usage = first(filter(startswith("Usage:"), split(err.text, '\n')))
            @test usage == "Usage: command [OPTIONS]"
            @test occursin("Usage: command [OPTIONS] --port <Int64>", Arguably.help(_VIEW_SCHEMA; long))
        end
    end

    @testset "Equality, isequal, and hash" begin
        a = Arguably.parse(_LOGGING_SCHEMA, ["--level", "info"]; partial = true)
        b = Arguably.parse(_LOGGING_SCHEMA, ["--level", "debug"]; partial = true)
        c = Arguably.parse(_LOGGING_SCHEMA, ["--level", "info"]; partial = true)
        @test a == c && isequal(a, c) && hash(a) == hash(c)
        @test a != b && !isequal(a, b)
        @test a != Arguably.parse(_LOGGING_SCHEMA, String[]; partial = true)

        zero_schema = Arguably.CommandSchema((Arguably.OptionSpec(:x, Float64),))
        pos = Arguably.parse(zero_schema, ["--x", "0.0"]; partial = true)
        neg = Arguably.parse(zero_schema, ["--x=-0.0"]; partial = true)
        @test pos == neg
        @test !isequal(pos, neg)
        @test hash(pos) != hash(neg)
        nan1 = Arguably.parse(zero_schema, ["--x", "NaN"]; partial = true)
        nan2 = Arguably.parse(zero_schema, ["--x", "NaN"]; partial = true)
        @test nan1 != nan2
        @test isequal(nan1, nan2) && hash(nan1) == hash(nan2)

        nullable = Arguably.CommandSchema((Arguably.OptionSpec(:o, Union{Nothing, String}),))
        @test isequal(Arguably.parse(nullable, String[]; partial = true), Arguably.parse(nullable, String[]; partial = true))
        @test isequal(
            Arguably.parse(nullable, ["--o", "x"]; partial = true),
            Arguably.parse(nullable, ["--o", "x"]; partial = true),
        )
    end

    @testset "Vector defaults are copied on each parse" begin
        first_parse = Arguably.parse(_VECTOR_DEFAULT_SCHEMA, String[])
        push!(first_parse.xs, "b")
        @test Arguably.parse(_VECTOR_DEFAULT_SCHEMA, String[]).xs == ["a"]
        @test Arguably.parse(_VECTOR_DEFAULT_SCHEMA, String[]).xs !== first_parse.xs
    end

    @testset "Error paths" begin
        for argv in (String[], ["--help"], ["a"])
            @test_throws ArgumentError Arguably.parse(PartialGroup, argv; partial = true)
        end
        @test_throws ArgumentError Arguably.parse(_VIEW_SCHEMA, ["--port", "8080"])
        @test_throws Arguably.CLIError Arguably.parse(_LOGGING_SCHEMA, ["--unknown"]; partial = true)
        @test_throws Arguably.CLIError Arguably.parse(_LOGGING_SCHEMA, ["-v", "--no-verbose"]; partial = true)
    end
end

end
