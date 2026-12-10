# Repository guidance

- Keep the runtime dependency-free. The parser must not read source files, print, exit, or run handlers.
- Keep declaration expansion, token parsing, and CLI dispatch separate.
- Use Julia-style docstrings on public APIs, Runic formatting, and Conventional Commits.
- Run Pkg.test() and the example entry point for changes. Test error output and status codes when altering the launcher.
- Use a non-main branch and open a focused pull request when a remote is configured.
