using Arguably

@enum OutputFormat json csv

"Select the output encoding for an export."
@command struct ExportCatalog
    "Output encoding."
    @option format::OutputFormat = json
end

function handle(cmd::ExportCatalog)
    println("format=", cmd.format)
    return nothing
end

function (@main)(args)
    return Arguably.main(handle, ExportCatalog, args)
end
