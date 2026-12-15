# Group commands into subcommands

Declare one `@command` struct per operation, then collect them with
[`@subcommands`](@ref). Save this script as `notes.jl` and run it with Julia
1.11 or later from the Arguably checkout, or from a project that has Arguably
installed.

```julia
using Arguably

"Count the characters in a note."
@command struct CountChars
    "Text of the note."
    @positional text::String
end

"Print a note in uppercase."
@command struct Shout
    "Text of the note."
    @positional text::String
end

"Work with short notes."
@subcommands Notes CountChars Shout

handle(cmd::CountChars) = println(length(cmd.text))
handle(cmd::Shout) = println(uppercase(cmd.text))

function (@main)(args)
    return Arguably.main(handle, Notes, args)
end
```

Command names default to kebab-case, so `CountChars` becomes `count-chars`.
The argument vector starts with the command name. `Arguably.main` selects
the command and calls the matching handler method. Define one handler method
for each command type in the group.

```console
$ julia --project=. notes.jl count-chars "hello world"
11
$ julia --project=. notes.jl shout "hello world"
HELLO WORLD
```

Use `--help` on the group to list the commands, or after a command name to see
its arguments.

```console
$ julia --project=. notes.jl --help
Work with short notes.

Usage: notes [OPTIONS]
       notes <COMMAND>

Commands:
  count-chars  Count the characters in a note.
  shout        Print a note in uppercase.

Options:
  -h, --help
          Print help (see a summary with '-h')
```

`-h` prints the same sections with descriptions on one line. A subcommand's
`--help` uses this layout for that command's arguments and options.

To choose a different name, replace `CountChars` in the group declaration
with `"count" => CountChars`. The handler still takes a `CountChars`.
