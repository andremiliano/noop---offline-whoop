# Yoop - offline WHOOP companion app for iPhone and Mac

<img src="StrandiOS/Resources/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="96" alt="Yoop app icon: a white Y inside three coloured arcs">

Yoop reads a WHOOP 4.0, WHOOP 5.0 or WHOOP MG strap over Bluetooth and works out recovery, strain (Effort), sleep stages, resting heart rate and heart rate variability (HRV) on your own iPhone or Mac. There is no account, no subscription, no Yoop server and no analytics. The source code is public.

It is a fork of [NOOP](https://github.com/ryanbr/noop) and is built on the work of [NOOP's contributors](https://github.com/ryanbr/noop/graphs/contributors). The full NOOP history is in this repository, and parts of the code still use the NOOP name.

## Which straps work

WHOOP 4.0, WHOOP 5.0 and WHOOP MG. Yoop is used every day with a WHOOP 5.0, and the WHOOP 4.0 and MG support comes from NOOP. Some readings depend on the strap: the app says so where a model does not provide one.

## What is different from NOOP

- A Today screen, called Glance, that fits the day on one page, with arrows and a calendar for changing day.
- Workouts are detected and saved automatically, with a banner to change the type or dismiss one.
- A strength training timer.
- A shorter daily summary and a more direct Ask Coach.
- New home screen and lock screen widgets, including steps.
- European Portuguese.
- A choice of app icons.
- Charts scroll with the page. Press and hold to read a value.
- Changes to several calculations, including sleep scores on short nights, Body Age and workout steps.

These changes are in the iPhone and Mac code. Most of them are not in the Android code here, so on Android use [NOOP](https://github.com/ryanbr/noop) itself.

## Your data

Readings are stored in a database on your device. Once a day the app checks GitHub for a new Yoop release. That sends no health data, and you can turn it off in Settings, About. Some optional features send data when you turn them on, such as the coach when you connect it to an outside AI service with your own key. [docs/PRIVACY_SECURITY.md](docs/PRIVACY_SECURITY.md) lists every network path.

## Build it

You need a Mac with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
git clone https://github.com/andremiliano/yoop.git
cd yoop
xcodegen generate
open Strand.xcodeproj
```

Choose the `NOOPiOS` scheme for iPhone or `Strand` for Mac. Signing is covered in [docs/IOS.md](docs/IOS.md) and [docs/BUILD.md](docs/BUILD.md). The other documents in `docs` come from NOOP, and some describe the original app.

## Problems

Open an issue here, not on NOOP, and say which strap, phone and iOS version you have. Issues are public, so leave out health data, location and anything else private. Check a strap log before you attach it.

## Credits and license

Yoop uses the same license as NOOP, the [PolyForm Noncommercial License 1.0.0](LICENSE). You can read, use, change and share the code for non-commercial purposes. You cannot sell it.

Required Notice: Copyright 2026 NoopApp

[ATTRIBUTION.md](ATTRIBUTION.md) and [NOTICE](NOTICE) credit the projects NOOP was built on.

Yoop is not affiliated with, endorsed by or connected to WHOOP, Inc. The WHOOP name is used only to say which straps the app works with. Yoop is not a medical device, and its numbers are estimates. See [DISCLAIMER.md](DISCLAIMER.md).
