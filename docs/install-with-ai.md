# Install flavor_guard with a developer

You are an AI assistant adding `flavor_guard` to the developer's Flutter app. Work through the steps in order, together with the developer. The [README](../README.md) is the reference for every setting and command; read it first: https://raw.githubusercontent.com/meemdtt/flavor_guard/main/README.md

The goal: an app published with the production app ID can only use production settings.

## Working rules

- **The developer decides** app IDs, URLs, environment names and versions. Show the value you found and where, and ask them to confirm it. An ID that is already published must stay exactly the same.
- **Key values stay in files.** Refer to keys by name in chat, in commands and in commits. Let the developer fill in `env/*.env`, or move values between files without showing them.
- **Production releases are the developer's.** They type `PRODUCTION` themselves.
- **Keep a list of recommendations** as you go, and give it to them in the last step.

## 1. Look at the app

Read only. Find out:

- Flutter version (`.fvmrc`, `pubspec.yaml`, `flutter --version`). Below 3.29, stop: the app must be upgraded first.
- Android and iOS IDs, and app names in each language.
- Existing flavors: `productFlavors` in `android/app`, `flavorizr.yaml`, or schemes other than `Runner` in `ios/`.
- Every place that chooses an environment today: base URLs, a debug/release or dev/prod constant, `--dart-define`, `main_*.dart` files, dotenv.
- Images and colors that differ per environment.
- App icons and splash screens: `flutter_launcher_icons*.yaml`, `flutter_native_splash*.yaml`, or the same sections in `pubspec.yaml`. If there are none, look at `mipmap-*` on Android and `Assets.xcassets` on iOS. Note the source images and their sizes.
- API keys in Dart, `AndroidManifest.xml`, `Info.plist` and `AppDelegate`.
- Firebase files and `firebase_options*.dart`.
- Background entry points (`@pragma('vm:entry-point')`).
- App IDs that differ between files, such as `flavorizr.yaml` and the Xcode project. Ask the developer which one is right.
- Uncommitted changes in git, and whether the local branch is behind the remote.
- Scripts and CI jobs that run `flutter build` or `flutter run`.
- The Firebase project in **each** native file. On iOS, one shared `GoogleService-Info.plist` means staging contains the production project.

**Done when** you have shown the developer a short summary of each item, including the ones you did not find.

## 2. Agree on the settings

Ask, in one message, only what the code could not answer:

1. Which environments? `production` is required.
2. Are these IDs and URLs right, and which belong to which environment? Other environments get the production ID plus `.<environment>`, so write `android_id` or `ios_id` for them only when it differs.
3. What name does the phone show in each environment? The same in every language, or one per language?
4. Is there one Firebase project per environment? If they share one, recommend separating them.
5. Which icon does each environment use? Ask for a square image of at least 1024×1024 without transparency, and a background color for Android. Recommend a clearly different staging icon, such as another background color, so testers can tell the apps apart.
6. Is the splash screen the same everywhere, or different per environment? Recommend the same: a different one needs extra steps in Xcode. Ask for its background color and image, and whether dark mode needs its own.
7. Should production releases be limited to one git branch?

Show them the complete `flavor_guard.yaml` you intend to write, and the icon and splash settings. **Done when** they approve it.

## 3. Install

1. Work on a new branch from the latest code. If there are uncommitted changes, leave them alone and use a separate folder (`git worktree add`), or ask the developer to commit first.
2. Add the packages as shown under *Install* in the README, then run `flutter pub get`.
3. Write `flavor_guard.yaml`.
4. If the app has no icon or splash tool yet, and the developer wants one: `flutter pub add dev:flutter_launcher_icons dev:flutter_native_splash`.
5. If the app has keys, write `env/.env.example` with names only, and add `env/*.env` to `.gitignore` **before** creating the env files.
6. If they use Firebase files, put them in `firebase/<environment>/`.

**Done when** `dart run flavor_guard prepare <environment>` succeeds for every environment. It lists all problems at once.

## 4. Prepare Android and iOS

**No flavors yet:** tell the developer what `dart run flavor_guard setup` changes, then run it. It runs `flutter_flavorizr` for you with only the steps it needs. Run on its own, `flutter_flavorizr` also replaces `lib/main.dart` and the app icons. Extra options go under `flavorizr` in `flavor_guard.yaml`. It asks `Continue? [y/N]`; answer `y` once they agree. Review the git diff with them.

**The app already has flavors:** `setup` stops, on purpose. Follow *Apps that already have flavors* in the README. Compare the IDs in the Android and Xcode projects with `flavor_guard.yaml` one by one. Where files disagree, ask the developer which ID is right. If they keep their own `flavorizr.yaml`, its IDs and names must match `flavor_guard.yaml`, and its `instructions` must leave out `flutter:*`, `ide:config`, `ios:launchScreen`, `*:icons` and `*:dummyAssets`, which would bring back files you replace in the next steps.

**Done when** every environment has the right ID in the Android and Xcode projects.

## 5. Icons and splash screens

Do this after step 4: both tools write into the folders of each flavor. Skip whatever the developer wants to keep as it is.

**Icons.** Keep the source images outside the `assets` folders, for example in `branding/<environment>/`, so they aren't packed into the app. Write one file for **every** environment, even if they share an image: the iOS flavors look for an icon set named `AppIcon-<environment>`.

```yaml
# flutter_launcher_icons-staging.yaml
flutter_launcher_icons:
  image_path: "branding/staging/icon.png"
  android: true
  ios: true
  remove_alpha_ios: true
  adaptive_icon_background: "#FF9800"
  adaptive_icon_foreground: "branding/staging/icon.png"
  adaptive_icon_foreground_inset: 18
```

```bash
dart run flutter_launcher_icons
```

This reads every `flutter_launcher_icons-<environment>.yaml`.

**The same splash screen everywhere:**

```yaml
# flutter_native_splash.yaml
flutter_native_splash:
  color: "#FFFFFF"
  image: branding/splash.png
  android_12: # Android 12 and later ignore the settings above
    color: "#FFFFFF"
    image: branding/splash.png
```

```bash
dart run flutter_native_splash:create
```

**A different one per environment:** write `flutter_native_splash-<environment>.yaml` for each, and run:

```bash
dart run flutter_native_splash:create --flavors production,staging
```

- Android needs nothing else. Each flavor gets its own `styles.xml`, which hides changes the developer made to the one in `main`, so copy those over.
- iOS keeps showing the old splash screen until the developer follows the tool's [Xcode steps](https://pub.dev/packages/flutter_native_splash#ios-setup) on a Mac: add the new `LaunchScreen<Environment>.storyboard` files to the project, then choose one per flavor. Put this under *Do this yourself*.

The splash tool also rewrites `Info.plist` with different indentation. Check that its values are unchanged.

**Done when** each environment has its icons in `android/app/src/<environment>/res` and `ios/Runner/Assets.xcassets/AppIcon-<environment>.appiconset`, and the developer has seen them on a device or listed them as not checked.

## 6. Use it in the code

1. In `main()`, call `await FlavorGuard.init();` before anything that uses a URL, key or Firebase.
2. Call it first in every background entry point from step 1.
3. Replace every environment choice from step 1 with `FlavorGuard`, then delete the old constants and switches. A leftover switch can still send a production app to the staging server.
   - Replace a dev/release switch with `AppMode.current`, and an environment switch with `AppEnvironment.current` from the generated `lib/app_environment.g.dart`. Both are constants.
   - Test for production in the condition and leave the other environments to the `else`, or use a `switch` that names each one.
4. Update every script and CI job from step 1. Before building it must run `dart run flavor_guard prepare <environment>`, then pass `--flavor <environment> --dart-define-from-file=.dart_tool/flavor_guard/<environment>.json`. Without them the app refuses to start.
5. In app tests that need settings, call `FlavorGuard.setForTesting(...)`.
6. Offer `FlavorGuardBanner`, which marks production debug builds.

**Done when** a search for every old URL and switch finds nothing in `lib/`, and `flutter analyze` and the app's tests pass.

## 7. Check it

1. `dart run flavor_guard run staging debug`. Ask the developer to confirm the app opens with the staging name, icon and splash screen, and shows staging data.
2. `dart run flavor_guard build staging release --platform android --output apk`. It asks for a version and saves it in `pubspec.yaml`; let the developer choose.
3. iOS needs a Mac. Follow *First time on a Mac* in the README, or list it as not checked.

If a check blocks the build, fix the cause. `skip_checks` is for a check that does not fit the app, and only the developer can choose it.

**Done when** each item is either passed or listed as not checked.

## 8. Report to the developer

Use these headings, and leave out empty ones:

- **Done:** what changed, in a few lines.
- **Not checked:** for example iOS, or production.
- **Do this yourself:** Apple signing, Firebase projects, filling in keys, committing.
- **Recommendations:** only what applies to this app. For example:
  - Change any key, password or signing file that is or was in git. Deleting the file does not remove it from the history.
  - Restrict each API key to its app ID at the provider.
  - Move real secrets to the server; anyone can read keys inside an app.
  - Use separate Firebase projects for production and staging.
  - Set `production_branch`.
  - Leave other environments' images out with Flutter's assets per flavor.
  - Release with `flavor_guard build` where possible. CI jobs that call `flutter build` skip the check of the finished file, because `flavor_guard build` asks questions and does not run on CI yet.
- **Daily commands:** the `run` and `build` commands for this app, ready to copy.
