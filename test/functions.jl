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

@command function switches(; verbose::Switch, color::Base.Bool = true)
    return (verbose, color)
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

@testset "Unsupported function signatures" begin
    for signature in (:(bad(x)), :(bad(x::Int = 1)), :(bad(xs::Int...)), :(bad(; x = 1)))
        definition = Expr(:function, signature, Expr(:block))
        @test_throws ArgumentError macroexpand(@__MODULE__, :(@command $definition))
    end
end

end
