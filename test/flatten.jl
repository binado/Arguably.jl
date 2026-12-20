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

@command struct ShortChild
    @option port::Int = 80 short = 'p'
end

@command struct ShortParent
    @option verbose::Bool short = 'v'
    @flatten child::ShortChild
end

struct MidOpts
    name::String
    net::NetworkView
end

struct MidPartialOpts
    name::String
    net::Arguably.Partial
end

const _MID_SCHEMA = Arguably.CommandSchema(
    MidOpts,
    (
        Arguably.OptionSpec(:name, String; default = () -> "mid"),
        Arguably.FlattenSpec(:net, _NETWORK_VIEW_SCHEMA; partial = true, build = _build_network),
    ),
)

const _MID_PARTIAL_SCHEMA = Arguably.CommandSchema(
    MidPartialOpts,
    (
        Arguably.OptionSpec(:name, String; default = () -> "mid"),
        Arguably.FlattenSpec(:net, _NETWORK_VIEW_SCHEMA; partial = true),
    ),
)

Arguably.schema(::Type{MidOpts}) = _MID_SCHEMA
Arguably.schema(::Type{MidPartialOpts}) = _MID_PARTIAL_SCHEMA

@command struct NestedBuiltParent
    @flatten mid::MidOpts
end

@command struct NestedPartialParent
    @flatten mid::MidPartialOpts
end

# Field order differs from spec order.
struct Conn
    user::String
    host::String
end

const _CONN_SCHEMA = Arguably.CommandSchema(
    Conn,
    (Arguably.OptionSpec(:host, String), Arguably.OptionSpec(:user, String)),
)

struct Wide
    a::Int
    b::Int
    c::Int
    Wide(a::Int, b::Int) = new(a, b, 0)
end

const _WIDE_VIEW = Arguably.CommandSchema(
    Wide,
    (Arguably.OptionSpec(:a, Int), Arguably.OptionSpec(:b, Int)),
)

struct Pair2
    x::Int
    y::Int
end

const _PAIR_VIEW = Arguably.CommandSchema(Pair2, (Arguably.OptionSpec(:x, Int),))

abstract type AbstractThing end
struct ConcreteThing <: AbstractThing
    n::Int
end
AbstractThing(n::Int) = ConcreteThing(n)

const _ABSTRACT_SCHEMA = Arguably.CommandSchema(AbstractThing, (Arguably.OptionSpec(:n, Int),))

struct ThrowingCtor
    n::Int
    ThrowingCtor(::Int) = error("constructor failure")
end

const _THROWING_CTOR_SCHEMA = Arguably.CommandSchema(ThrowingCtor, (Arguably.OptionSpec(:n, Int),))

const _CALLS = Symbol[]

struct Inner
    level::String
end

struct Outer
    inner::Inner
    input::String
end

const _INNER_SCHEMA = Arguably.CommandSchema(
    Inner,
    (Arguably.OptionSpec(:level, String; default = () -> (push!(_CALLS, :default); "info")),),
)

function _recording_build(inner)
    push!(_CALLS, :build)
    return inner
end

const _OUTER_SCHEMA = Arguably.CommandSchema(
    Outer,
    (
        Arguably.FlattenSpec(:inner, _INNER_SCHEMA; build = _recording_build),
        Arguably.OptionSpec(:input, String),
    ),
)

Arguably.schema(::Type{Outer}) = _OUTER_SCHEMA

struct RecordingChild
    n::Int
    RecordingChild(n::Int) = (push!(_CALLS, :child); new(n))
end

struct ChildParent
    child::RecordingChild
    input::String
end

const _CHILD_SCHEMA = Arguably.CommandSchema(
    RecordingChild,
    (Arguably.OptionSpec(:n, Int; default = () -> (push!(_CALLS, :child_default); 1)),),
)

const _CHILD_PARENT_SCHEMA = Arguably.CommandSchema(
    ChildParent,
    (Arguably.FlattenSpec(:child, _CHILD_SCHEMA), Arguably.PositionalSpec(:input, String)),
)

struct ViewParent
    net::Arguably.Partial
    name::String
end

const _NOTHING_CHILD_PARENT = Arguably.CommandSchema(
    ViewParent,
    (Arguably.FlattenSpec(:net, _NETWORK_VIEW_SCHEMA), Arguably.OptionSpec(:name, String; default = "x")),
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

    @testset "Short options of a flattened child" begin
        @test Arguably.parse(ShortParent, ["-p", "9090"]) == ShortParent(false, ShortChild(9090))
        @test Arguably.parse(ShortParent, ["-p9090"]) == ShortParent(false, ShortChild(9090))
        @test Arguably.parse(ShortParent, ["-vp9090"]) == ShortParent(true, ShortChild(9090))
        @test Arguably.parse(ShortParent, ["-vp", "7"]) == ShortParent(true, ShortChild(7))
        @test Arguably.parse(ShortParent, String[]) == ShortParent(false, ShortChild(80))
    end

    @testset "partial and build on a flatten nested in a regular child" begin
        built = Arguably.parse(NestedBuiltParent, ["--port", "9090", "-t"])
        @test built == NestedBuiltParent(MidOpts("mid", NetworkView(9090, true)))
        @test Arguably.parse(NestedBuiltParent, String[]).mid.net == NetworkView(8080, false)

        kept = Arguably.parse(NestedPartialParent, ["--name", "n", "--port", "9090"])
        @test kept.mid.name == "n"
        @test kept.mid.net isa Arguably.Partial{Nothing}
        @test kept.mid.net.port == 9090
        @test kept.mid.net.tls === Arguably.unset

        # With partial=true on the parent, build is not called and every child is a Partial.
        p = Arguably.parse(NestedBuiltParent, ["--port", "9090"]; partial = true)
        @test p.mid isa Arguably.Partial{MidOpts}
        @test p.mid.net isa Arguably.Partial{Nothing}
        @test p.mid.net.port == 9090
    end

    @testset "Values follow field order when specs are a permutation" begin
        conn = Arguably.parse(_CONN_SCHEMA, ["--host", "H", "--user", "U"])
        @test conn == Conn("U", "H")
        help = Arguably.help(_CONN_SCHEMA)
        @test first(findfirst("--host", help)) < first(findfirst("--user", help))
    end

    @testset "Views keep spec order and report a missing constructor" begin
        @test Arguably.parse(_WIDE_VIEW, ["--a", "1", "--b", "2"]) == Wide(1, 2)

        err = try
            Arguably.parse(_PAIR_VIEW, ["--x", "1"])
            nothing
        catch err
            err
        end
        @test err isa ArgumentError
        @test occursin("Pair2", err.msg) && occursin("x", err.msg)
        @test occursin("no matching constructor", err.msg) && occursin("partial=true", err.msg)

        @test Arguably.parse(_ABSTRACT_SCHEMA, ["--n", "3"]) == ConcreteThing(3)

        # Errors thrown inside a constructor propagate unchanged.
        @test_throws ErrorException("constructor failure") Arguably.parse(_THROWING_CTOR_SCHEMA, ["--n", "1"])
    end

    @testset "Required arguments are checked before anything runs" begin
        empty!(_CALLS)
        err = try
            Arguably.parse(_OUTER_SCHEMA, String[])
            nothing
        catch err
            err
        end
        @test err isa Arguably.CLIError
        @test err.message == "missing required argument --input"
        @test isempty(_CALLS)

        empty!(_CALLS)
        @test_throws Arguably.CLIError Arguably.parse(_CHILD_PARENT_SCHEMA, String[])
        @test isempty(_CALLS)

        out, errio = IOBuffer(), IOBuffer()
        status = Arguably.main(identity, Outer, String[]; out, err = errio)
        @test status == 2
        @test occursin("missing required argument --input", String(take!(errio)))
        @test isempty(_CALLS)

        ok = Arguably.parse(_OUTER_SCHEMA, ["--input", "x"])
        @test ok == Outer(Inner("info"), "x")
        @test _CALLS == [:default, :build]
    end

    @testset "Flattening a schema without a type" begin
        @test Arguably.FlattenSpec(:net, _NETWORK_VIEW_SCHEMA) isa Arguably.FlattenSpec
        err = try
            Arguably.parse(_NOTHING_CHILD_PARENT, String[])
            nothing
        catch err
            err
        end
        @test err isa ArgumentError
        @test occursin("net", err.msg) && occursin("mark that flatten `partial`", err.msg)
        @test !occursin("pass partial=true", err.msg)

        top = try
            Arguably.parse(_NETWORK_VIEW_SCHEMA, String[])
            nothing
        catch err
            err
        end
        @test top isa ArgumentError && occursin("pass partial=true", top.msg)

        p = Arguably.parse(_NOTHING_CHILD_PARENT, ["--port", "1"]; partial = true)
        @test p.net.port == 1
    end
end

end
