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
        # Build one site at the root of the Pages artifact.
        deploy_decision = Documenter.DeployDecision(; all_ok = false),
        noindex_non_stable = false,
    ),
    pages = [
        "Home" => "index.md",
        "Getting started" => "getting-started.md",
        "API reference" => "api/reference.md",
    ],
)
