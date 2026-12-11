using Arguably

module CheckoutExample
    include("sync.jl")
end

if length(ARGS) != 1 || only(ARGS) ∉ ("bash", "zsh")
    println(stderr, "Usage: julia --project examples/completion.jl <bash|zsh>")
    exit(2)
end
Arguably.completion(stdout, CheckoutExample.Checkout, Symbol(only(ARGS)); program = "checkout")
