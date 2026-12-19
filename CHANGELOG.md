# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Public `CommandSchema`, `OptionSpec`, `PositionalSpec` and `FlattenSpec` types, and `schema`, for building command definitions programmatically.
- `parse(...; partial=true)`, returning a `Partial` whose omitted fields are `Unset` (`unset`), without defaults, required checks or construction.
- `help(...; partial=true)` to fold options without defaults into `[OPTIONS]`.
- Direct `CommandSchema` support in `parse`, `help` and `completion`.
- `@flatten field::Type [schema=expr] [partial] [build=fn]` to embed a child option group in a command.

## [0.4.0] - 2026-12-15

### Added

- Declaration-first field attributes on `@positional` and `@option`:
  - `short` (inferred from the field name) and `short='x'` on `@option`.
  - `long="custom-name"` and `aliases=("alias1", "alias2")` on `@option`.
  - `required` on `AbstractVector{T}` positionals and options to require at least one value.
  - `delimiter=','` (any `Char`) on `AbstractVector{T}` options to split each supplied value into elements.
  - `parser=f` and `validate=pred` for field-level conversion and validation.
  - `value_name="NAME"` to customize help placeholders, and `hidden` on `@option` to omit options and switches from help and shell completion suggestions.
  - `hint=:file`, `hint=:directory`, and `hint=:none` on `@positional` and `@option` for static shell completion hints.
- Bare `allow_negative` on `@positional` and `@option` to accept negative numbers such as `-3`, `-.5` or `1e-3` as values, modelled on clap's `allow_negative_numbers`. It is not allowed on Boolean switches.
- Positional defaults (`@positional name::Type = default`) in both struct and function commands.

### Fixed

- `-o=x` passes `x` to the option instead of `=x`, matching clap. `-o==x` passes `=x` and `-o=` passes an empty value.

### Changed

- **Breaking:** Removed `@flag`. Declare Boolean switches with `@option name::Bool` (including `Bool` type aliases), which defaults to `false` unless a default is given.
  - Before: `@flag verbose::Bool`
  - After: `@option verbose::Bool`
- **Breaking:** `--verbose false` now enables the switch and leaves `false` for positional parsing. Pass `--no-verbose` instead. (`Union{Nothing, Bool}`, `Vector{Bool}`, and positional `Bool` arguments still take explicit values.)
  - Before: `my-cli --verbose false`
  - After: `my-cli --no-verbose`
- **Breaking:** Option parsing follows clap more closely, so some input that was accepted is now an error.
  - Switches reject attached values: `--verbose=true`, `--verbose=false`, `--verbose=1`, `--verbose=0` and `-v=1` fail with `flag --verbose does not take a value`. Use `--verbose` or `--no-verbose`. The `conflicting values for option` message is gone.
  - A value or positional that starts with `-` and is a negative number needs `allow_negative` on its field, or `--` for a positional. Before: `--retries -2` and a positional `-3` were accepted. After: `--retries=-2`, `--retries -2` with `@option retries::Int allow_negative`, or `-- -3`. A token such as `-1abc` is an unknown option.
  - An undeclared dash token after a value-taking option is an error instead of its value. `--out -x` fails with `unknown option -x; use --out=-x to pass it as a value`, and `--out --nope` fails with `unknown option --nope`. Attached forms (`--out=-x`, `-o-x`) still take their text verbatim.
- **Breaking:** `Union{Nothing, T}` positionals and options without an explicit default now default to `nothing` instead of being required.
  - Before: `@positional dest::Union{Nothing, String}` required an argument.
  - After: `@positional dest::Union{Nothing, String}` is optional and defaults to `nothing`.
- **Breaking:** Final `AbstractVector{T}` positionals without an explicit default now default to an empty vector (zero-or-more) instead of requiring at least one value. Add bare `required` to keep one-or-more semantics.
  - Before: `@positional files::Vector{String}` required at least one file.
  - After: `@positional files::Vector{String} required`
- **Breaking:** Help text follows clap's long-help layout. `--help` prints each option and positional on its own line, with the description indented underneath and a blank line between items. `-h` prints the same sections with the description on the item's line. Usage alternatives are stacked under the program name. Command names in `Commands:` are padded to a shared column. Optional positionals are `[name]` and required positionals are `<name>`; help no longer appends `(optional)` or `(required)`.
  - Before: `Usage: greet [options] <name>` with `  --times <Int64>  Number of greetings.`
  - After: `Usage: greet [OPTIONS] <name>` with the description on the following line. `-h` keeps a one-line summary.
- **Breaking:** Choice names in help are unquoted unless the name is empty or contains whitespace (`[possible values: json, csv]`). `-h` appends that list to the description. `--help` places it on the next indented paragraph. Per-value descriptions are not available, so help does not print clap's `Possible values:` list.
- Help usage lines place `[OPTIONS]` before required options, matching clap. `[OPTIONS]` is omitted when every user option is required.

## [0.3.0] - 2026-12-13

### Added

- Commands declared from typed Julia functions, inferred from argument names,
  types, and defaults.
- Typed CLI `choices`, validated while parsing, with static choices and path
  hints in shell completions.
- Static Bash and Zsh completion scripts.
- Optional `Union{Nothing, T}` arguments, parsed as `T`.
- `Char` arguments, which accept a single character.
- Repeatable `AbstractVector{T}` options: each `--name value` is parsed as `T`
  and appended, the default is an empty vector, help shows `--name <T>...`, and
  `choices` and shell completion use the element type.
- A final `@positional` of type `AbstractVector{T}` collects one or more values
  parsed as `T`, with help and shell completion for repeated values.
- Documented, exported `@positional`, `@option` and `@flag` macros. Used outside
  `@command` they throw a clear error, and `Arguably.@option` and the like are
  accepted inside it.
- Short aliases for options and flags, declared with a trailing `short='o'`.
  They accept `-o value`, `-ovalue` and bundles such as `-vq` and `-vo value`,
  appear in help as `-o, --output`, and are completed by the Bash and Zsh scripts.

### Changed

- **Breaking:** a field type with no `parse_value` or `Base.parse` method, or a
  `MethodError` inside a `parse_value` method, now propagates as a `MethodError`
  instead of being reported as an invalid value with exit status 2.

### Fixed

- Giving a flag together with its negation, such as `--push --no-push`, now
  reports `option --push and --no-push conflict` instead of claiming that
  `--no-push` was given twice. Repeating an option or flag stays an error: the
  last occurrence deliberately does not win.
- Required options are shown in command usage.
- A missing option value is reported before recognized short options.

## [0.2.0] - 2026-12-10

### Added

- `@subcommands` groups for independent `@command` structs behind one nominal type.

### Changed

- Renamed the package and module from Chave to Arguably.
- **Breaking:** adopt the `@main` entry point for script entry points.

## [0.1.0] - 2026-12-10

### Added

- Typed Julia CLI commands derived from structs with `@command`, `@positional`,
  `@option`, and `@flag`, plus help rendering and a script launcher.
