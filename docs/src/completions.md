# Generate shell completions

Arguably can generate a static completion script for Bash or Zsh from a
command, subcommand group, or standalone
[`Arguably.CommandSchema`](@ref). The shell suggests subcommands and options,
including both forms of Boolean flags and short aliases such as `-v` after a
lone `-`. Tab completion does not start Julia.

For an installed launcher called `checkout`, use the same `Checkout` type you
pass to `Arguably.main`:

```julia
open("checkout.bash", "w") do io
    Arguably.completion(io, Checkout, :bash; program = "checkout")
end
```

Use `:zsh` in place of `:bash` to generate the Zsh script. The
`program` argument is the executable basename, not its full path. To try
generation using the repository's example:

```sh
julia --project examples/completion.jl bash > checkout.bash
julia --project examples/completion.jl zsh > checkout.zsh
```

In Bash, run `source checkout.bash`. In Zsh, run `autoload -Uz compinit; compinit`
if completion is not already initialized, then run `source ./checkout.zsh`.
To keep completion enabled for future sessions, source the generated file
from your shell startup configuration. Regenerate it when the command
schema changes.

## Complete values and paths

Static completion uses the same `Arguably.choices(T)` metadata as help and
diagnostics. An `@enum` used as an option or positional gets suggestions without
another declaration. A custom `parser` suppresses type-level choices for that
field, so any applicable path hint takes effect. Both `--format <TAB>` and `--format=<TAB>` complete choices,
and so do `-f <TAB>`, `-f<TAB>` and a bundle such as `-vf <TAB>` when the option
declares `short='f'`.

To mark a path field, pass `hint=:file` or `hint=:directory` directly on
`@positional` or `@option`:

```julia
@enum OutputFormat json csv

@command struct ExportCatalog
    @positional source::String hint=:file
    @option destination::String hint=:directory
    @option format::OutputFormat = json
end

Arguably.completion(stdout, ExportCatalog, :bash; program = "export-catalog")
```

You can also extend `Arguably.completion_hint` for a command and field, which is
used when a field omits `hint`:

```julia
Arguably.completion_hint(::Type{ExportCatalog}, ::Val{:source}) = :file
```

`:file` uses the shell's file-path completion (including directories for
navigation), `:directory` offers only directories, and `:none` suppresses any
`Arguably.completion_hint` method on that field. Hints don't validate paths
during parsing. Nonempty choices take precedence over field `hint`s, which in
turn take precedence over `Arguably.completion_hint` methods. When a field has
no hint or choices, ordinary filename completion is the fallback.

## Flattened options and schemas

For an option brought in with `@flatten`, define the `completion_hint` method on
the child type, not the parent. A schema without a type has no type to extend, so
use `hint=` on the spec instead:

```julia
Arguably.OptionSpec(:config, String; hint = :file)
```
