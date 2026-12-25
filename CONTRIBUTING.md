# Contributing

Set up your checkout with [Development](docs/operations/00_development.md). [AGENTS.md](AGENTS.md) has what the project does not compromise on, where code lives and how a change is verified. It applies to people as much as to agents.

## Before you start

- **Open an issue before a large change** or a new feature, so nobody builds something that does not fit.
- **Read the doc of the area you change.** The [index](docs/README.md) lists them. They hold the decisions and traps the code does not show.

## Commit messages

Commits follow [Conventional Commits](https://www.conventionalcommits.org/): `type(scope): description`.

- **Types:** `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.
- **Scope** is optional and names the feature: `workout`, `splits`, `history`.
- **The subject** is lowercase, imperative and has no trailing period.

```text
feat(workout): add warmup set toggle
fix: clamp chart height
```

The pre-commit hook formats the code and stages everything under `tracker/`. See [Commit](docs/operations/00_development.md#commit).

## Pull requests

- **One problem per pull request.** The title follows the commit rules.
- **Describe what changes for the person using the app**, then how. The template asks for the rest.
- **Before and after images** for every visible change, or a video for a motion. [Screenshots and video](docs/operations/01_screenshots-and-video.md) explains how to make them, on sample data only.
- **Say how you verified it**, with what you ran and what it said. If you did not check something, write that down.
- **Say what happens to stored data**: nothing, or that the change needs a reinstall or a data reset.
- **Tests** only where they clear the [keep bar](docs/internals/13_testing.md#what-to-test).
- **Docs** only when a decision, a constraint or a procedure changed ([the rules](AGENTS.md#documentation)).

The repository is public. Keep device ids, accounts, tokens and real workout data out of code, images and descriptions.
