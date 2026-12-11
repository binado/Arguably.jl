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
        "Getting started" => "getting-started.md",
        "API reference" => "api/reference.md",
    ],
)

if get(ENV, "DOCUMENTER_KEY", "") != ""
    DocumenterVitepress.deploydocs(;
        root = @__DIR__,
        repo = REPOSITORY,
        target = "build",
        branch = "gh-pages",
        devbranch = "main",
    )
end
