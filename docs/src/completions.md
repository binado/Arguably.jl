# Generate shell completions

Arguably can generate a static completion script for Bash or Zsh from a
command or subcommand group. The shell suggests subcommands and options,
including both forms of Boolean flags. Tab completion does not start Julia.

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

The scripts do not generate suggestions for option values. When there are
no Arguably suggestions, the shell can still complete file paths.
