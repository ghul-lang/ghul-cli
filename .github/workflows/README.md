# CI pipeline

`ci.yml` runs on every pull request and on push to `main`. Jobs:

- Create a version number
- Unit tests
- Build, run the smoke test, and pack the tool
- Publish to NuGet.org (push to `main` only, via trusted publishing)
- Build the Native AOT archives for Linux x64, Linux arm64 and macOS arm64,
  each checked on its own platform (push to `main` only; the macOS job also
  runs for a pull request from a branch whose name holds `platform-archive`)
- Create a GitHub release (push to `main` only)
- Cloud code review (pull requests only)

`platform-smoke.yml` runs daily and on demand: it installs the published
release with `install.sh` on macOS, with neither .NET nor Node.js on the
PATH, and makes and runs a project with it.
