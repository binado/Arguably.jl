using Arguably

"Sync a local checkout with its remote."
@command struct Sync
    "Path to the local checkout."
    @positional path::String
    "Maximum number of retries."
    @option retries::Int = 3 env = "ARGUABLY_CHECKOUT_RETRIES"
    "Enable push mode."
    @flag push::Bool = false env = "ARGUABLY_CHECKOUT_PUSH"
end

"Show the checkout path."
@command struct Status
    "Path to inspect."
    @positional path::String
end

"Manage local checkouts."
@subcommands Checkout Sync Status

handle(cmd::Sync) = println("path=", cmd.path, " retries=", cmd.retries, " push=", cmd.push)
handle(cmd::Status) = println("path=", cmd.path)

function (@main)(args)
    return Arguably.main(handle, Checkout, args)
end
