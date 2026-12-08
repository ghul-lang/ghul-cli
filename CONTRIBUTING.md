# contributing to ghul-cli

To build ghul-cli from source and run its tests:

```sh
dotnet tool restore
dotnet build
dotnet test unit-tests
./tests/smoke.sh
```

[AGENTS.md](AGENTS.md) describes the layout of the repository and its conventions.
