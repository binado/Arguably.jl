module ExampleTests

using Test

@testset "Example entry point" begin
    example = joinpath(@__DIR__, "..", "examples", "sync.jl")
    project = joinpath(@__DIR__, "..")

    function run_example(args; force_color = nothing, custom_theme = false)
        out, err = Pipe(), Pipe()
        # Base.julia_cmd() can inherit --color=yes from the test runner.
        julia = `$(Base.julia_cmd()) --color=auto --startup-file=no --project=$project`
        cmd = if custom_theme
            script = """
            theme = Arguably.ColorTheme(highlight = :magenta, error = :yellow)
            exit(Arguably.main(handle, Checkout, ARGS; theme))
            """
            `$julia -L $example -e $script -- $args`
        else
            `$julia $example $args`
        end
        cmd = addenv(cmd, "NO_COLOR" => nothing, "FORCE_COLOR" => force_color)
        proc = run(pipeline(ignorestatus(cmd); stdout = out, stderr = err))
        close(out.in)
        close(err.in)
        return (code = proc.exitcode, out = read(out, String), err = read(err, String))
    end

    res_help = run_example(["--help"])
    @test res_help.code == 0
    @test occursin("Usage: checkout [OPTIONS]\n       checkout <COMMAND>", res_help.out)
    @test occursin("Manage local checkouts.", res_help.out)
    @test isempty(res_help.err)

    res_sync = run_example(["sync", ".", "--retries=2", "--push"])
    @test res_sync.code == 0
    @test strip(res_sync.out) == "path=. retries=2 push=true"
    @test isempty(res_sync.err)

    res_short = run_example(["sync", ".", "-pr2"])
    @test res_short.code == 0
    @test strip(res_short.out) == "path=. retries=2 push=true"
    @test isempty(res_short.err)
    @test occursin("-r, --retries <$(Int)>", run_example(["sync", "-h"]).out)
    @test occursin("Maximum number of retries.", run_example(["sync", "-h"]).out)
    @test occursin("Print help (see more with '--help')", run_example(["sync", "-h"]).out)

    res_short_err = run_example(["sync", ".", "-p", "-r"])
    @test res_short_err.code == 2
    @test isempty(res_short_err.out)
    @test res_short_err.err == "checkout sync: missing value for --retries\nTry 'checkout sync --help' for more information.\n"

    res_err = run_example(["unknown"])
    @test res_err.code == 2
    @test isempty(res_err.out)
    @test occursin("checkout: unknown command", res_err.err)
    @test occursin("Try 'checkout --help' for more information.", res_err.err)
    for (args, stream) in ((["sync", "--help"], :out), (["sync"], :err))
        plain = run_example(args)
        styled = run_example(args; force_color = "1")
        @test plain.code == styled.code == (stream === :out ? 0 : 2)
        @test isempty(getproperty(styled, stream === :out ? :err : :out))
        @test !occursin("\e[", getproperty(plain, stream))
        @test occursin("\e[", getproperty(styled, stream))
        if stream === :err
            @test occursin("\e[91m", styled.err)
        end
        @test replace(getproperty(styled, stream), r"\e\[[0-9;]*m" => "") == getproperty(plain, stream)

        themed = run_example(args; force_color = "1", custom_theme = true)
        @test themed.code == plain.code
        @test isempty(getproperty(themed, stream === :out ? :err : :out))
        @test occursin(stream === :out ? "\e[35m" : "\e[33m", getproperty(themed, stream))
        @test replace(getproperty(themed, stream), r"\e\[[0-9;]*m" => "") == getproperty(plain, stream)
    end

    @test run_example(["sync", ".", "--retries=2", "--push"]; force_color = "1") == res_sync
end

@testset "Choices example entry point" begin
    project = joinpath(@__DIR__, "..")
    example = joinpath(project, "examples", "export-catalog.jl")
    julia = `$(Base.julia_cmd()) --color=auto --startup-file=no --project=$project`
    for (args, expected) in (
            (["--format=csv"], 0),
            (["--help"], 0),
            (["--format=xml"], 2),
        )
        out, err = Pipe(), Pipe()
        cmd = addenv(`$julia $example $args`, "NO_COLOR" => "1", "FORCE_COLOR" => nothing)
        proc = run(pipeline(ignorestatus(cmd); stdout = out, stderr = err))
        close(out.in)
        close(err.in)
        stdout_text, stderr_text = read(out, String), read(err, String)
        @test proc.exitcode == expected
        if args == ["--help"]
            @test occursin("[possible values: json, csv]", stdout_text)
            @test isempty(stderr_text)
        elseif expected == 0
            @test stdout_text == "format=csv\n"
            @test isempty(stderr_text)
        else
            @test isempty(stdout_text)
            @test occursin("invalid value \"xml\" for --format (expected one of: \"json\", \"csv\")", stderr_text)
        end
    end
end

end
