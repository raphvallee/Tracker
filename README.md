# Tracker

**Plan your training, log it at the gym, and see whether you get stronger.** Everything stays on your phone: no server, no account.

![Four pages of the app: a running workout, logging a set, the graphs in the Feed, and the estimated 1RM of the bench press](.github/readme/hero.webp)

> [!NOTE]
> Tracker is in development and not in a store yet. A new version can change how data is stored without converting what you already logged, so do not trust it yet with a log you cannot lose.

## What you get

- **One next step.** During a workout the next set is always one button at the bottom of the screen, with last time's numbers beside it.
- **Splits that fit your gym.** Plan days with sets, rep targets, rest times and supersets. Plan a movement instead of an exercise, and pick the machine when you get there.
- **Weights that travel.** The same weight feels different on another machine. Tracker works out how your gyms' machines compare from your own workouts, and says nothing when it cannot know.
- **Numbers you can trust.** Estimated 1RM, records and volume, with [the formula and the evidence behind it](docs/internals/08_one-rep-max.md).
- **Training blocks.** Start again from zero after a break or an injury without losing what came before.
- **Your data is yours.** Export everything as JSON and CSV, and restore it. Share a split as a file, a QR code or text, without your weights in it.

It runs on iOS, Android, Windows, macOS and Linux. The phone comes first.

## Install

Builds for Android, iOS and Windows are attached to every [release](https://github.com/raphvallee/Tracker/releases). The iOS one is unsigned, so sign it yourself first, with Xcode, Sideloadly or AltStore. There is also [a script that does it from a Windows PC](docs/operations/04_iphone-from-windows.md).

## Run it from source

You need [FVM](https://fvm.app), which brings the right Flutter version ([how to install it](docs/operations/00_development.md#install-fvm)).

```bash
git clone https://github.com/raphvallee/Tracker.git
cd Tracker
git config core.hooksPath .husky
cd tracker
fvm flutter pub get
fvm flutter run
```

To look around, turn on **Test mode** in Settings: it opens a separate database filled with sample workouts. [Development](docs/operations/00_development.md) has the rest.

## How it is built

A Flutter app with a local [Isar](https://github.com/isar-community/isar-community) database, in three layers that only depend downwards:

```text
tracker/lib/
├── main.dart      opens the database and starts the app
├── routing/       the five tabs
├── ui/            one folder per feature: widgets and view models
├── data/          repositories and services, the only code that touches the database
└── domain/        models and pure logic: analytics, planning, sharing, backup
```

Start with [Architecture](docs/internals/01_architecture.md), then pick your area from the [documentation index](docs/README.md).

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) first. Coding agents start from [AGENTS.md](AGENTS.md), which is a good summary for people too.
