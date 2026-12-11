using Arguably
using Documenter
using DocumenterVitepress

const REPOSITORY = "github.com/binado/Arguably.jl"

makedocs(;
    root = @__DIR__,
    sitename = "Arguably.jl",
    modules = [Arguably],
    checkdocs = :all,
    format = DocumenterVitepress.MarkdownVitepress(;
        repo = REPOSITORY,
        devbranch = "main",
        devurl = "dev",
    ),
    pages = [
        "Home" => "index.md",
        "Guide" => [
            "Run a command" => "getting-started.md",
            "Parse arguments and generate help" => "parse-and-help.md",
            "Group commands into subcommands" => "subcommands.md",
            "Generate shell completions" => "completions.md",
        ],
        "API reference" => "api/reference.md",
    ],
)

if get(ENV, "GITHUB_ACTIONS", "") == "true" && !isempty(get(ENV, "GITHUB_TOKEN", ""))
    DocumenterVitepress.deploydocs(;
        root = @__DIR__,
        repo = REPOSITORY,
        target = "build",
        branch = "gh-pages",
        devbranch = "main",
    )
end
