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

The pre-commit hook formats the Dart files you staged. See [Commit](docs/operations/00_development.md#commit).

## Pull requests

- **One problem per pull request.** The title follows the commit rules.
- **Pull requests are squashed**, the only way to merge here, and their branch is deleted. The text of your commits becomes the message on `main`, so write it for someone who reads the history.
- **Describe what changes for the person using the app**, then how. The template asks for the rest.
- **Show every visible change before and after.** This is required, see [below](#before-and-after).
- **Say how you verified it**, with what you ran and what it said. If you did not check something, write that down.
- **Say what happens to stored data**: nothing, or that the change needs a reinstall or a data reset.
- **Tests** only where they clear the [keep bar](docs/internals/13_testing.md#what-to-test).
- **Docs** only when a decision, a constraint or a procedure changed ([the rules](AGENTS.md#documentation)).

The repository is public. Keep device ids, accounts, tokens and real workout data out of code, images, videos and descriptions.

### Before and after

A pull request that changes what a person sees is not merged without them:

| What changed | Required |
| --- | --- |
| Something that stands still: a layout, a color, a text, an empty state | An **image** before and an **image** after |
| Something that moves: an animation, a transition, a gesture | A **video** before and a **video** after |
| Both | Both |

- **Same page, same state, same size** in both, on sample data only.
- **One pair for every page that changed.** A shared widget changes every page that uses it: show the ones where it looks different.
- **Something new** has "Not present" as its before, something removed has "Removed" as its after.
- **Nothing visible changed?** Write "No visible change" in that section of the template. Do not leave it empty.
- **You cannot capture one?** Open the pull request as a draft and say which one is missing. Images do not stand in for a video.

[Before and after for a pull request](docs/operations/01_screenshots-and-video.md#before-and-after-for-a-pull-request) has the steps.
