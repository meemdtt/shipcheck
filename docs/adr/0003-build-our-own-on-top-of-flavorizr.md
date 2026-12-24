# Build our own, on top of flavorizr

Existing tools such as `flavorpilot` and `flutter_buildkit` cover flavor setup, builds and version bumps. We found none that compares the installed app ID with its settings or checks the finished file, which is the reason this package exists. We build only that safety layer, and use `flutter_flavorizr` for native setup and Flutter for builds.

`flutter_flavorizr` stays a dev dependency of each app, not of this package: its 2.5 and later versions need Dart 3.9, and we support Dart 3.7.
