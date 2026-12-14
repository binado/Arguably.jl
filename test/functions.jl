module FunctionCommandTests

using Arguably
using Test

const calls = Ref(0)
const defaults = Ref(0)
next_retry() = (defaults[] += 1)

"Sync a local checkout."
@command function sync(path::String; retries::Int = next_retry(), push::Bool = false)
    calls[] += 1
    return push ? retries : 0
end

@command function copy_files(from::String, to::String; max_size::Int, verify::Bool = true)
    return (from, to, max_size, verify)
end

@command function echo(text::String)
    return text
end

@testset "Function commands" begin
    @test occursin("Sync a local checkout.", Arguably.help(Sync))
    @test occursin("Sync a local checkout.", string(@doc sync))
    @test defaults[] == calls[] == 0
    cmd = Arguably.parse(Sync, ["here", "--retries=4", "--push"])
    @test (cmd.path, cmd.retries, cmd.push) == ("here", 4, true)
    @test defaults[] == calls[] == 0
    @test Arguably.parse(Sync, ["here"]).retries == 1
    @test Arguably.parse(Sync, ["here"]).retries == 2
    @test calls[] == 0
    @test sync(cmd) == sync("here"; retries = 4, push = true) == 4
    @test Arguably.main(sync, Sync, ["here", "--push"]) == 3
    @test calls[] == 3

    @test_throws Arguably.CLIError Arguably.parse(CopyFiles, ["a", "b"])
    copy = Arguably.parse(CopyFiles, ["a", "b", "--max-size", "10", "--no-verify"])
    @test copy_files(copy) == ("a", "b", 10, false)
    @test echo(Arguably.parse(Echo, ["hello"])) == "hello"

    @test Arguably.parse(Sync, ["here", "--push=true"]).push === true
    @test Arguably.parse(Sync, ["here", "--push=false"]).push === false
    @test Arguably.parse(Sync, ["here", "--push=1"]).push === true
    @test Arguably.parse(Sync, ["here", "--push=0"]).push === false
    @test_throws "flag --no-push does not take a value" Arguably.parse(Sync, ["here", "--no-push=false"])
    @test_throws "conflicting values for option --push" Arguably.parse(Sync, ["here", "--push", "--push=false"])
    @test_throws "option --push was given twice" Arguably.parse(Sync, ["here", "--push", "--push=true"])
    @test_throws "option --push was given twice" Arguably.parse(Sync, ["here", "--no-push", "--push=false"])
    @test_throws "option --push and --no-push conflict" Arguably.parse(Sync, ["here", "--push=true", "--no-push"])
end

const Switch = Bool
const MaybeInt = Union{Nothing, Int}
const pos_defaults = Ref(0)
next_pos_default() = (pos_defaults[] += 1)

@command function switches(; verbose::Switch, color::Base.Bool = true)
    return (verbose, color)
end

@command function copy_with_defaults(
        source::String,
        limit::MaybeInt,
        destination::String = "out",
        count::Int = next_pos_default();
        tag::Union{Nothing, String},
        extra::MaybeInt,
    )
    return (source, limit, destination, count, tag, extra)
end

@command function nullable_then_vector(a::MaybeInt, bs::Vector{String})
    return (a, bs)
end

@testset "Resolved Boolean keywords" begin
    @test switches(Arguably.parse(Switches, String[])) == (false, true)
    @test switches(Arguably.parse(Switches, ["--verbose", "--no-color"])) == (true, false)
    @test switches(Arguably.parse(Switches, ["--no-verbose", "--color"])) == (false, true)
    @test occursin("--verbose / --no-verbose", Arguably.help(Switches))
    @test_throws ArgumentError @eval @command function conflicting(; debug::Switch, no_debug::String)
        return nothing
    end
end

@testset "Function positional defaults and nullable parameters" begin
    pos_defaults[] = 0
    cmd = Arguably.parse(CopyWithDefaults, ["src"])
    @test copy_with_defaults(cmd) == ("src", nothing, "out", 1, nothing, nothing)
    @test pos_defaults[] == 1

    cmd = Arguably.parse(CopyWithDefaults, ["src", "5", "dst", "42", "--tag=v1", "--extra", "7"])
    @test copy_with_defaults(cmd) == ("src", 5, "dst", 42, "v1", 7)
    @test pos_defaults[] == 1

    @test_throws ErrorException @eval @command function bad_pos_order(a::String = "x", b::String)
        return (a, b)
    end
    @test_throws ArgumentError @eval @command function bad_nullable_order(a::MaybeInt, b::String)
        return (a, b)
    end
    @test nullable_then_vector(Arguably.parse(NullableThenVector, String[])) == (nothing, String[])
    @test nullable_then_vector(Arguably.parse(NullableThenVector, ["5", "x", "y"])) == (5, ["x", "y"])
end

@testset "Unsupported function signatures" begin
    for signature in (:(bad(x)), :(bad(xs::Int...)), :(bad(; x = 1)))
        definition = Expr(:function, signature, Expr(:block))
        @test_throws ArgumentError macroexpand(@__MODULE__, :(@command $definition))
    end
end

end
