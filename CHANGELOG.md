# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Renamed the package and module from Chave to Arguably.

## [0.2.0] - 2026-12-10

### Added

- `@subcommands` groups for independent `@command` structs behind one nominal type.

### Changed

- **Breaking:** adopt the `@main` entry point for script entry points.

## [0.1.0] - 2026-12-10

### Added

- Typed Julia CLI commands derived from structs with `@command`, `@positional`,
  `@option`, and `@flag`, plus help rendering and a script launcher.
