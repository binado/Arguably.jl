# Repository guidance

- Keep the runtime dependency-free. The parser must not read source files, print, exit, or run handlers.
- Keep declaration expansion, token parsing, and CLI dispatch separate.
- Use Julia-style docstrings on public APIs, Runic formatting, and Conventional Commits.
- Run Pkg.test() and the example entry point for changes. Test error output and status codes when altering the launcher.
- Use a non-main branch and open a focused pull request when a remote is configured.

## Releasing

- Bump `version` in `Project.toml` and finalize `CHANGELOG.md` in a pull request.
  For `0.x`, breaking changes and new features bump the minor version; fixes bump the patch.
- After the bump merges to `main`, trigger Registrator with a commit comment on the
  merge commit: `@JuliaRegistrator register`. Pull request comments do not trigger it.
- For a breaking release, add `Release notes:` with a `## Breaking changes` section
  explaining the break and the upgrade path, and link the changelog. AutoMerge rejects
  breaking registrations without release notes. To fix a failed registration, retrigger
  Registrator on the same commit with notes; do not change the version.
- Do not tag manually. TagBot (`.github/workflows/TagBot.yml`) creates the git tag and
  GitHub release after the registry pull request merges. It needs the repo workflow
  permissions set to read and write.
