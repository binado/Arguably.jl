using Arguably

"Sync a local checkout with its remote."
@command struct Sync
    "Path to the local checkout."
    @positional path::String
    "Maximum number of retries."
    @option retries::Int = 3 short = 'r'
    "Enable push mode."
    @option push::Bool = false short = 'p'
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
