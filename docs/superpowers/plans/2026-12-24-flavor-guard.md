# flavor_guard plan

> **For agentic workers:** use superpowers:executing-plans, task by task. Write each task's tests first and see them fail. Do not commit unless the user asks.

**Goal:** an app published as production can only use production settings.

**How:** the CLI reads one environment's settings and keys, packs them into the build, and checks the finished file. At launch the app compares its installed ID with the packed ID and refuses to start on a mix-up.

**Terms:** `GLOSSARY.md`. **Reasons:** `docs/adr/`.

## Decisions

| # | Decision |
|---|---|
| 1 | Build our own safety layer. flavorizr does native setup, Flutter does builds. |
| 2 | Environments are freely named. `production` is required and has the strict rules. |
| 3 | Other environments default to the production ID plus `.<name>`. A full ID can be set per platform. |
| 4 | Settings are in git. Keys are in env files outside git. No dotenv package. |
| 5 | An app contains one environment only, and refuses to start on a mix-up. |
| 6 | Native keys are listed by name in the YAML; the values come from the env file. |
| 7 | flavorizr options go in a `flavorizr:` block and are passed on unchanged, except IDs and names. |
| 8 | App names per language: `default` plus any locale, such as `ar` and `ar-EG`. |
| 9 | `run` starts on a device, `build` makes a file. Android builds ask APK, AAB or both. |
| 10 | `production_branch` is optional. If set, production release needs that branch. |
| 11 | VS Code buttons are created if the app has none; otherwise the docs show what to add. |
| 12 | `firebase_project` is optional per environment. If set, a build with another Firebase project is blocked. |
| 13 | A small test helper lets app tests use `FlavorGuard` without a real build. |
| 14 | Firebase files go in `firebase/<environment>/`. `setup` connects them through flavorizr. |
| 15 | `skip_checks` can turn off `firebase`, `other_urls` and `production_url`. App ID, version and matching settings can't be turned off, because they stop the original mistake. |
| 16 | Not included: CI mode, store upload, icons, Android Studio buttons, web and desktop. |

## Files in an app

```
flavor_guard.yaml                 in git
env/.env.example                  in git, key names only
env/production.env                not in git
env/staging.env                   not in git
firebase/production/              optional, google-services.json and GoogleService-Info.plist
firebase/staging/                 optional, same files
.dart_tool/flavor_guard/          generated, packed settings
ios/Flutter/flavor_guard/         generated, native keys, not in git
```

```yaml
# flavor_guard.yaml
production_branch: main           # optional
native_keys: [MAPS_KEY]           # optional, names only

environments:
  production:
    app_name:
      default: My App
      ar: تطبيقي
      ar-EG: تطبيقي مصر
    android_id: com.example.app
    ios_id: com.example.app
    base_url: https://api.example.com
    images: { logo: assets/logos/production.png }
    colors: { primary: "#0A7D5A" }
  staging:                        # com.example.app.staging
    app_name:
      default: My App Staging
      ar: تطبيقي تجريبي
      ar-EG: تطبيقي تجريبي مصر
    base_url: https://staging.example.com
    images: { logo: assets/logos/staging.png }
    colors: { primary: "#C77700" }

flavorizr:                        # optional, flavorizr's own options
  app:
    android: { flavorDimensions: environment }
```

```
# env/staging.env
CLARITY_ID=abc123
MAPS_KEY=xyz789
```

In the app:

```dart
Future<void> main() async {
  await FlavorGuard.init();
  runApp(const MyApp());
}

FlavorGuard.environment;           // 'staging'
FlavorGuard.isProduction;          // false
FlavorGuard.baseUrl;               // 'https://staging.example.com'
FlavorGuard.image('logo');         // 'assets/logos/staging.png'
FlavorGuard.color('primary');      // Color(0xFFC77700)
FlavorGuard.value('CLARITY_ID');   // 'abc123'
```

Native files use `${MAPS_KEY}` in `AndroidManifest.xml` and `$(MAPS_KEY)` in `Info.plist`.

## Commands and expected output

```
> dart run flavor_guard setup

  Environments   production, staging
  Will change    android/, ios/, .gitignore, .vscode/
  Continue? [y/N]: y
  ✓ Native flavors (flutter_flavorizr)
  ✓ App names: default, ar, ar-EG
  ✓ Native keys: MAPS_KEY
  ✓ VS Code buttons
  Review the changes in git before committing.
```

```
> dart run flavor_guard run staging debug

  Environment   staging (debug)
  App ID        com.example.app.staging
  Server        https://staging.example.com
  Device        Pixel 8
  > fvm flutter run --flavor staging --debug ...
```

```
> dart run flavor_guard build production release

  Platform [android/ios]: android
  Output [apk/aab/both]: aab

  Environment   production (release)
  App name      My App | ar: تطبيقي | ar-EG: تطبيقي مصر
  App ID        com.example.app
  Server        https://api.example.com
  Images        logo: assets/logos/production.png
  Colors        primary: #0A7D5A
  Keys          CLARITY_ID, MAPS_KEY (values hidden)
  Current       1.0.12 (26)

  New version [1.0.13]:
  New build number [27]:
  Type PRODUCTION to continue: PRODUCTION

  ✓ App ID     com.example.app
  ✓ Version    1.0.13 (27)
  ✓ Settings   production only
  ✓ pubspec.yaml is now 1.0.13+27
  Ready: build/app/outputs/bundle/productionRelease/app-production-release.aab
```

Blocked before building:

```
  ✗ production.base_url must use https: http://api.example.com
  ✗ env/production.env is missing a value for MAPS_KEY
  Nothing was built.
```

Blocked after building (exit code 1):

```
  ✗ App ID is com.example.app.staging, expected com.example.app
  DO NOT SHIP. Renamed to app-production-release.aab.DO_NOT_SHIP
```

A mix-up on the phone, instead of the app:

```
  This build is mixed up and cannot start.
  Installed app: com.example.app
  Settings for:  staging (com.example.app.staging)
```

`prepare <environment>` is a small extra command that only writes the generated files. VS Code buttons run it before starting the app.

## Rules

**Settings.** Unknown keys, missing required keys, invalid IDs and missing image files are errors. Every environment has the same image names, color names and locales. No two environments share an app ID or URL.

**Production URL.** `https` only. It may not contain `staging` or `localhost`, or be an IP address. Other environments may use `http` and `localhost`.

**Keys.** Every name in `.env.example` needs a non-empty value, and an env file may not have names missing from it. An app without `.env.example` needs no env files. Every native key must be in `.env.example`. Values are never printed.

**Firebase.** With `firebase_project` set, the project ID must match in the Firebase file the build uses: `project_id` in `google-services.json`, `PROJECT_ID` in `GoogleService-Info.plist`. A missing file is not an error, because an app can set Firebase up in Dart only. A production release is also searched for the other environments' project IDs in its Dart code. Set it for every environment or none; two environments may share a project.

**Firebase folder.** Optional. If one environment has a file, every environment needs the same one. A build is blocked if a file in `firebase/` differs from the copy `setup` made, with a message to run `setup` again. Firebase paths can't also be set under `flavorizr:`.

**Version.** Only for release builds. A lower build number is rejected; the same one is allowed so Android and iOS can match. `pubspec.yaml` changes only after every check passes.

**Confirmation.** Every `build` asks; production release needs `PRODUCTION` typed. `run` shows the settings and starts.

**Passing arguments to Flutter.** Anything after `--` is passed on, except `--flavor`, the mode flags, `--build-name`, `--build-number`, `--dart-define-from-file`, `--split-per-abi`, `-d` and any `FLAVOR_GUARD` or `FLAVOR_GUARD_ENVIRONMENT` define.

## Technical constraints

- Dart `^3.7.0`, Flutter `>=3.29.0`.
- `args ^2.7.0`, `yaml ^3.1.3`, `yaml_edit ^2.2.2`, `archive ^4.0.0`, `package_info_plus >=8.3.0 <11.0.0`.
- CLI files must not import Flutter libraries.
- Use `fvm flutter` when the app has `.fvmrc`.
- Tests use invented IDs, URLs and keys only.

## Tasks

### 1. Settings: `lib/src/settings.dart`

- `Settings.parse(String yaml)` returns `Settings` or throws `SettingsError(List<String> problems)` listing every problem at once.
- `Settings`: `environments` (`Map<String, Environment>`), `productionBranch`, `nativeKeys`, `flavorizr`.
- `Environment`: `name`, `appNames`, `androidId`, `iosId`, `baseUrl`, `images`, `colors`, `firebaseProject`.
- **Tests:** `staging` and `dev` default IDs; a per-platform override; one failing case for each rule above; no `production`; IDs differing only by letter case between environments; `flavorizr:` setting `applicationId`, `bundleId`, an app name, `PRODUCT_BUNDLE_IDENTIFIER` or an ID in `customConfig`.

### 2. Keys and packed settings: `lib/src/env_file.dart`, `lib/src/packed.dart`

- `parseEnv(String text) -> Map<String, String>`; handles comments, blank lines, quotes, `=` inside values, CRLF and a BOM.
- `checkKeys(example, actual, nativeKeys) -> List<String>` problems.
- `Packed.encode(Environment, Map<String, String> keys) -> String` and `Packed.decode(String)`; base64 of JSON, passed as the `FLAVOR_GUARD` define, with the environment name in `FLAVOR_GUARD_ENVIRONMENT`.
- `prepare(root, environment)` writes `.dart_tool/flavor_guard/<name>.json`, `.dart_tool/flavor_guard/<name>.native.json` for Gradle, and `ios/Flutter/flavor_guard/<name>.xcconfig`. Only this code reads env files, so Android, iOS and Dart always agree on a value. In the xcconfig, `//` is written as `/$()/` because it would start a comment.
- **Tests:** round trip with Arabic text, commas and quotes; missing, empty and unknown keys; problems name the key and never contain its value.

### 3. In the app: `lib/flavor_guard.dart`

- `FlavorGuard.init()` and the getters shown above. `FlavorGuardBanner(child:)` shows a red PRODUCTION banner in production debug.
- On a mix-up or missing settings, `init` shows the error screen and throws, so the app's own `runApp` is not reached.
- Background code (push handlers, location services) runs separately and must call `init()` too. There it only throws; it must not try to show a screen.
- Getters throw a clear error if `init()` has not run. `environment` and `isProduction` are the exception: they are `const`, read from a second define, `FLAVOR_GUARD_ENVIRONMENT`. With a constant, Flutter leaves the other environment's code out of a release build, such as its Firebase options. With a runtime value it stays in.
- `init()` also fails if the two defines name different environments.
- Unknown names in `image`, `color` and `value` throw with the name.
- `FlavorGuard.setForTesting({baseUrl, images, colors, values})`, marked `@visibleForTesting`.
- **Tests:** matching ID on Android and iOS; mix-up; ID differing only by letter case; no packed settings; getter before `init()`; banner only in production debug.

### 4. Finished-file checks: `lib/src/finished_file.dart`

- `checkFinishedFile(File, {expected ID, version, build number, packed, otherUrls}) -> Future<List<String>>` problems.
- APK: `aapt2 dump badging`, found through `sdk.dir` in `android/local.properties`.
- AAB: read `base/manifest/AndroidManifest.xml` directly. The attributes `package`, `versionCode` and `versionName` are length-prefixed strings.
- IPA: `/usr/libexec/PlistBuddy` on the app's `Info.plist`.
- Release files: the packed settings must be in every compiled `libapp.so` or iOS `App` binary, and in a production file no other environment's URL may be. That also catches a hard-coded staging URL. Other environments skip this, because a staging app may link to a page on the production site. Debug files: ID and version only.
- Firebase: read the Android file the flavor uses (`src/<name>/`, then `app/`) before building, and `GoogleService-Info.plist` inside the finished IPA. Search production Dart code for project IDs used only by other environments.
- **Tests:** small fixture files for a right and a wrong ID, version, packed settings and leftover staging URL; a staging file that links to the production site passes; a wrong Firebase project on each platform; a shared Firebase project passes; a file that is not a zip.

### 5. `run`, `build`, `prepare`: `bin/flavor_guard.dart`, `lib/src/cli.dart`

- Prompts and process calls are passed in, so tests can answer prompts and see the Flutter command.
- **Tests:** the Flutter command for all four production/staging and debug/release combinations; each block stops before Flutter is called; wrong branch; anything except `PRODUCTION`; a failed build leaves `pubspec.yaml` unchanged; a failed check renames every copy of the file, including the Xcode archive; `both` checks both files; iOS on Windows; closed input cancels; forbidden arguments after `--`; `--device`, and asking when there are several devices.

### 6. `setup`: `lib/src/setup.dart`

1. Stop if the app has its own `flavorizr.yaml` or existing flavors. The docs explain the manual steps for those apps.
2. Write a temporary `flavorizr.yaml`, run flavorizr, and always remove the file. Default steps: `android:androidManifest`, `android:flavorizrGradle`, `android:buildGradle`, `ios:xcconfig`, `ios:buildTargets`, `ios:schema`, `ios:plist`.
3. Android names: `android/app/src/<environment>/res/values-<locale>/strings.xml` (`ar-EG` becomes `values-ar-rEG`). The string needs `tools:ignore="ExtraTranslation"`, or release builds fail.
4. iOS names: a build script that sets only the two name entries in `<locale>.lproj/InfoPlist.strings`. It must keep other entries, such as translated permission texts.
5. Android native keys: `flavor_guard.gradle.kts` sets manifest placeholders from `<name>.native.json`. iOS: an optional include of the generated xcconfig.
6. Firebase: if `firebase/` exists, pass its paths to flavorizr and add the `google:firebase` step. flavorizr copies the Android files to each flavor, and adds the iOS file and a copy step to the Xcode project. Its copy step skips profile builds.
7. `.gitignore` entries. `.vscode/launch.json` and `tasks.json` only if they don't exist.

- Running `setup` again must work on an app that `setup` itself prepared; only flavors made another way stop it.
- **Tests:** running twice changes nothing, except that flavorizr rewrites internal Xcode IDs when Firebase is on; Firebase files missing for one environment; the temporary file is removed when flavorizr fails; an app with other flavors is untouched; existing VS Code files are untouched.

### 7. Example app and real checks

- `example/` with production, staging and dev, and invented values.
- On Android, on Flutter 3.29.2 and 3.50.3: all production and staging combinations, APK and AAB.
- Deliberate failures: swapped IDs, a hard-coded staging URL, a missing key, and a mixed-up build opened on an emulator.
- flavorizr 2.4.2 on Flutter 3.29.2.

### 8. Docs

- README: quick start, settings, keys, native keys, VS Code, Android Studio, apps with existing flavors, and using Flutter's per-flavor assets to leave other environments' images out.
- MIT license and changelog.

## Checked in a throwaway app (Flutter 3.50.3, Windows)

| Check | Result |
|---|---|
| flavorizr with three environments, run twice | Works; second run changes nothing; no Dart files touched |
| Read ID and version from an APK and an AAB | Works |
| Find packed settings in a compiled release APK | Works |
| Arabic app name per environment in an APK | Works with the `tools:ignore` marker |
| `ar-EG` name on Android | Merged correctly and passes the release check; no full APK built with it |
| Native key from the env file on Android | Reaches the merged manifest; an environment without its env file fails to build |
| flavorizr adds the optional iOS include | Works |
| flavorizr's Firebase step, run twice with made-up files | Works; each environment gets its own files, and the iOS file is added to the Xcode project |
| Leaving staging-only code out of a production APK | Works with a `const` environment; a runtime value leaves it in |

## Checked with the finished package

| Check (Flutter 3.50.3, Windows) | Result |
|---|---|
| Production APK and AAB | Built, checked and accepted; IDs, names, native key and version are right |
| Hard-coded staging URL in a production app | Rejected; both copies of the APK renamed |
| Production ID with staging settings, on an emulator | Refuses to start and shows why |
| `run staging debug` on an emulator | Works |
| `setup` with Firebase files, run twice | Works |
| Flutter 3.29.2: tests, production APK and AAB | Pass, with `package_info_plus` 8.3 and Java 21 |
| iOS name script, with a stand-in for `plutil` | Right name per language, other texts kept |

## Not checked

- Anything on iOS beyond the generated files: native keys, names per language, the build script, reading an IPA and signing. Needs a Mac.
- flavorizr 2.4.2 for iOS on Windows. It needs Ruby and the `xcodeproj` gem.
- VS Code buttons and Android Studio.
