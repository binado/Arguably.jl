# API reference

```@meta
CurrentModule = Arguably
```

## Command declarations

```@docs
@command
@positional
@option
@flatten
@subcommands
```

## Programmatic schemas

```@docs
Arguably.CommandSchema
Arguably.OptionSpec
Arguably.PositionalSpec
Arguably.FlattenSpec
Arguably.Partial
Arguably.Unset
Arguably.unset
Arguably.schema
```

## Parsing and dispatch

```@docs
Arguably.ColorTheme
Arguably.parse
Arguably.help
Arguably.completion
Arguably.completion_hint
Arguably.main
Arguably.parse_value
Arguably.choices
```

## Exceptions

```@docs
Arguably.CLIError
Arguably.HelpRequested
```
