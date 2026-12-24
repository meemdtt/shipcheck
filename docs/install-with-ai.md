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
- API keys in Dart, `AndroidManifest.xml`, `Info.plist` and `AppDelegate`.
- Firebase files and `firebase_options*.dart`.
- Background entry points (`@pragma('vm:entry-point')`).
- Uncommitted changes in git.

**Done when** you have shown the developer a short summary of each item, including the ones you did not find.

## 2. Agree on the settings

Ask, in one message, only what the code could not answer:

1. Which environments? `production` is required.
2. Are these IDs and URLs right, and which belong to which environment?
3. Is there one Firebase project per environment? If they share one, recommend separating them.
4. Should production releases be limited to one git branch?

Show them the complete `flavor_guard.yaml` you intend to write. **Done when** they approve it.

## 3. Install

1. Ask the developer to commit or stash their changes, so `setup` can be reviewed and undone.
2. Add the packages as shown under *Install* in the README, then run `flutter pub get`.
3. Write `flavor_guard.yaml`.
4. If the app has keys, write `env/.env.example` with names only, and add `env/*.env` to `.gitignore` **before** creating the env files.
5. If they use Firebase files, put them in `firebase/<environment>/`.

**Done when** `dart run flavor_guard prepare <environment>` succeeds for every environment. It lists all problems at once.

## 4. Prepare Android and iOS

**No flavors yet:** tell the developer what `dart run flavor_guard setup` changes, then run it. It asks `Continue? [y/N]`; answer `y` once they agree. Review the git diff with them.

**The app already has flavors:** `setup` stops, on purpose. Follow *Apps that already have flavors* in the README. Compare the IDs in the Android and Xcode projects with `flavor_guard.yaml` one by one; the native projects are what is published, so correct the YAML, not the app.

**Done when** every environment has the right ID in the Android and Xcode projects.

## 5. Use it in the code

1. In `main()`, call `await FlavorGuard.init();` before anything that uses a URL, key or Firebase.
2. Call it first in every background entry point from step 1.
3. Replace every environment choice from step 1 with `FlavorGuard`, then delete the old constants and switches. A leftover switch can still send a production app to the staging server.
4. In app tests that need settings, call `FlavorGuard.setForTesting(...)`.
5. Offer `FlavorGuardBanner`, which marks production debug builds.

**Done when** a search for every old URL and switch finds nothing in `lib/`, and `flutter analyze` and the app's tests pass.

## 6. Check it

1. `dart run flavor_guard run staging debug`. Ask the developer to confirm the app opens and shows staging data.
2. `dart run flavor_guard build staging release --platform android --output apk`. It asks for a version and saves it in `pubspec.yaml`; let the developer choose.
3. iOS needs a Mac. Follow *First time on a Mac* in the README, or list it as not checked.

If a check blocks the build, fix the cause. `skip_checks` is for a check that does not fit the app, and only the developer can choose it.

**Done when** each item is either passed or listed as not checked.

## 7. Report to the developer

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
  - Change old release scripts and CI jobs that call `flutter build` directly, because they skip the checks before and after building. `flavor_guard build` asks questions, so it does not run on CI yet.
- **Daily commands:** the `run` and `build` commands for this app, ready to copy.
