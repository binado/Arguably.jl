# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
