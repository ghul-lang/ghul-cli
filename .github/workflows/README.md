# CI pipeline

`ci.yml` runs on every pull request and on push to `main`. Jobs:

- Create a version number
- Unit tests
- Build, run the smoke test, and pack the tool
- Publish to NuGet.org (push to `main` only, via trusted publishing)
- Build the Native AOT archives for Linux x64 and arm64, macOS arm64 and
  Windows x64 and arm64, each checked on its own platform (push to `main`
  only; the macOS and Windows jobs also run for a pull request from a branch
  whose name holds `platform-archive`)
- Create a GitHub release (push to `main` only)
- Cloud code review (pull requests only)

`platform-smoke.yml` runs daily and on demand: it installs the published
release on macOS with `install.sh` and on Windows x64 and arm64 with
`install.ps1`, with neither .NET nor Node.js on the PATH, and makes, runs and
tests a project with it. If GitHub has no macOS runner for it, the run
passes with a warning.
