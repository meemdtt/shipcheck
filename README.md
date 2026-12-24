# flavor_guard

> **iOS is not tested yet.** The iOS parts are written, but have not been run on a Mac.

Stops a Flutter app from being released with the wrong environment's settings.

You describe production, staging and any other environment in one file. `flavor_guard` builds the one you ask for, checks the finished file, and makes the app refuse to start if its app ID and its settings don't belong together.

```
dart run flavor_guard run   staging debug
dart run flavor_guard build production release
```

- [Install](#install)
- [Install with an AI assistant](#install-with-an-ai-assistant)
- [Quick start](#quick-start)
- [Settings](#settings)
- [Keys](#keys)
- [Firebase](#firebase)
- [Use it in your app](#use-it-in-your-app)
- [Commands](#commands)
- [What gets blocked](#what-gets-blocked)
- [VS Code and Android Studio](#vs-code-and-android-studio)
- [Apps that already have flavors](#apps-that-already-have-flavors)
- [Limits](#limits)

## Install

Needs Flutter 3.29 or newer. Works on Android and iOS; iOS builds need a Mac.

```yaml
# pubspec.yaml
dependencies:
  flavor_guard:
    git:
      url: https://github.com/meemdtt/flavor_guard.git
      ref: v0.2.0   # stay on a version you have tested

dev_dependencies:
  flutter_flavorizr: ^2.4.2   # used by `setup`
```

On Flutter older than 3.35:

- `setup` also needs Ruby and `gem install xcodeproj` to prepare iOS.
- If the Android build asks for a newer Kotlin version, either update Kotlin or add `package_info_plus: ^8.3.0` to your dependencies.

On Windows, if the Android build fails with `Could not close incremental caches`, your app and your pub cache are on different drives. Add `kotlin.incremental=false` to `android/gradle.properties`.

## Install with an AI assistant

Open your app in Claude Code, Cursor or a similar tool, and paste this:

```
Read https://raw.githubusercontent.com/meemdtt/flavor_guard/main/docs/install-with-ai.md
and install flavor_guard in this app with me, step by step.
```

It looks at your app, asks you to confirm the IDs and URLs, makes the changes, and ends with recommendations for your app. You can also [read the guide](docs/install-with-ai.md) yourself.

## Quick start

**1. Create `flavor_guard.yaml`** next to `pubspec.yaml`, and commit it:

```yaml
environments:
  production:
    app_name: { default: My App }
    android_id: com.example.app
    ios_id: com.example.app
    base_url: https://api.example.com
  staging:
    app_name: { default: My App Staging }
    base_url: https://staging.example.com
```

**2. Set up Android and iOS.** Commit your work first, so you can review the changes:

```
dart run flavor_guard setup
```

**3. Start it in your app:**

```dart
import 'package:flavor_guard/flavor_guard.dart';

Future<void> main() async {
  await FlavorGuard.init();
  runApp(const MyApp());
}
```

**4. Run it:**

```
dart run flavor_guard run staging debug
```

### First time on a Mac

`setup` prepares the iOS project, but signing needs your Apple account:

1. Register each `ios_id` in your Apple developer account.
2. Open `ios/Runner.xcworkspace`, select **Runner**, then **Signing & Capabilities**, and choose your team for every configuration.
3. Run `dart run flavor_guard run staging debug`.
4. If this created `ios/Podfile`, run `setup` again so CocoaPods knows your flavors.

If `setup` says it can't change your `Podfile`, add these lines for each environment inside `project 'Runner', { … }`:

```ruby
'Debug-staging' => :debug,
'Profile-staging' => :release,
'Release-staging' => :release,
```

## Settings

```yaml
production_branch: main           # optional
native_keys: [MAPS_KEY]           # optional, see Keys
skip_checks: [firebase]           # optional, see Turn off a check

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
  staging:
    app_name:
      default: My App Staging
      ar: تطبيقي تجريبي
      ar-EG: تطبيقي تجريبي مصر
    base_url: https://staging.example.com
    images: { logo: assets/logos/staging.png }
    colors: { primary: "#C77700" }
```

| Setting | Required | Meaning |
|---|---|---|
| `app_name` | yes | `default`, plus any language (`ar`) or region (`ar-EG`). |
| `android_id`, `ios_id` | production only | Other environments get the production ID plus `.<name>`, such as `com.example.app.staging`. Set them to use a different ID. |
| `base_url` | yes | The server. Production must use `https`. |
| `firebase_project` | no | The Firebase project ID. A build that contains another project is blocked. Set it for every environment or none. |
| `images`, `colors` | no | Any names you like. Every environment needs the same names. |
| `production_branch` | no | If set, production releases are only allowed from this branch. |
| `native_keys` | no | Names of keys that Android or iOS files need. |
| `skip_checks` | no | Checks to [turn off](#turn-off-a-check). |
| `flavorizr` | no | Extra [flutter_flavorizr options](https://pub.dev/packages/flutter_flavorizr), passed on unchanged. IDs and app names can't be set here. |

`production` is required. Name the others as you like, for example `staging`, `dev` or `demo`.

Run `setup` again after adding an environment or changing an ID, an app name, a Firebase file, `native_keys` or `flavorizr`. Other changes need no setup.

## Keys

Skip this if your app has no keys.

Keys such as analytics or maps keys go in one env file per environment. Don't commit these files; `setup` adds them to `.gitignore`.

```
# env/staging.env
CLARITY_ID=abc123
MAPS_KEY=xyz789
```

Commit only the names, so your team knows what is needed:

```
# env/.env.example
CLARITY_ID=
MAPS_KEY=
```

You don't need a dotenv package.

> **Env files keep keys out of git, not out of your app.** Anyone can take an app apart and read them. Restrict each key to your app ID at the provider, and keep real secrets on your server.

### Keys in Android and iOS files

List the names under `native_keys` in `flavor_guard.yaml`, run `setup`, then use them:

```xml
<!-- android/app/src/main/AndroidManifest.xml -->
<meta-data android:name="com.google.android.geo.API_KEY" android:value="${MAPS_KEY}"/>
```

```xml
<!-- ios/Runner/Info.plist -->
<key>MapsKey</key>
<string>$(MAPS_KEY)</string>
```

These values can't contain `$`.

If Android and iOS need different keys, use two names, such as `MAPS_KEY_ANDROID` and `MAPS_KEY_IOS`.

## Firebase

Skip this if your app doesn't use Firebase.

Use one Firebase project per environment, so test users and notifications never mix with real ones.

**1. Create the projects** in the Firebase console, and register each environment's app ID in its own project.

**2. Download the files** into one folder per environment:

```
firebase/production/google-services.json
firebase/production/GoogleService-Info.plist
firebase/staging/google-services.json
firebase/staging/GoogleService-Info.plist
```

**3. Add the project IDs** to `flavor_guard.yaml`. This is optional; with them, a build with the wrong project is blocked:

```yaml
environments:
  production:
    firebase_project: my-app-prod
  staging:
    firebase_project: my-app-staging
```

**4. Run `setup`**, and run it again whenever you replace a file. On Android, also add the [Google services plugin](https://firebase.google.com/docs/android/setup) once.

**5. Start Firebase** the same way for every environment:

```dart
await FlavorGuard.init();
await Firebase.initializeApp();
```

On iOS, the right file is chosen for debug and release builds, but not for profile builds.

### If you use Dart options files

If you already have a `firebase_options` file per environment, you can keep them:

```dart
await Firebase.initializeApp(
  options: switch (AppEnvironment.current) {
    AppEnvironment.production => production.DefaultFirebaseOptions.currentPlatform,
    AppEnvironment.staging => staging.DefaultFirebaseOptions.currentPlatform,
  },
);
```

`AppEnvironment` is explained [below](#use-it-in-your-app).

## Use it in your app

Two enums say what the app was built as:

```dart
import 'package:flavor_guard/flavor_guard.dart';
import 'package:my_app/app_environment.g.dart';

AppEnvironment.current; // production, staging, and any others in your YAML
AppMode.current;        // debug or release

if (AppEnvironment.current == AppEnvironment.production &&
    AppMode.current == AppMode.release) {
  startAnalytics();
}
```

- `AppEnvironment` is generated in `lib/app_environment.g.dart` from the environments in `flavor_guard.yaml`. `setup`, `prepare`, `run` and `build` update it. Commit it.
- `AppMode` is the `debug` or `release` you type in `run` and `build`. Profile builds count as release.
- Both are constants set by the build, so there is nothing to switch by hand.
- With a `switch`, Dart shows you every place to update when you add an environment.

The settings of the current environment:

```dart
FlavorGuard.baseUrl;               // 'https://staging.example.com'
FlavorGuard.image('logo');         // 'assets/logos/staging.png'
FlavorGuard.color('primary');      // Color(0xFFC77700)
FlavorGuard.value('CLARITY_ID');   // 'abc123'
```

**Background code.** Push handlers and background services run separately from your app, so call `init()` there too:

```dart
@pragma('vm:entry-point')
Future<void> onBackgroundMessage(RemoteMessage message) async {
  await FlavorGuard.init();
  // FlavorGuard.baseUrl works from here
}
```

**Production banner.** Shows a red PRODUCTION label when you debug against the real server:

```dart
MaterialApp(
  builder: (context, child) => FlavorGuardBanner(child: child!),
);
```

**Tests.** Tests have no built-in settings, so provide them:

```dart
FlavorGuard.setForTesting(baseUrl: 'https://test.example.com');
```

## Commands

| Command | What it does |
|---|---|
| `setup` | Prepares Android, iOS, Firebase, `.gitignore` and VS Code. Safe to run again. |
| `run <environment> <debug\|release>` | Starts the app on a device. |
| `build <environment> <debug\|release>` | Creates an APK, AAB or IPA and checks it. |
| `prepare <environment>` | Only writes the generated files. Used by VS Code. |

Start each with `dart run flavor_guard`. It uses `fvm` if your project has `.fvmrc`.

| Option | For | Values |
|---|---|---|
| `--platform` | `build` | `android`, `ios` |
| `--output` | Android `build` | `apk`, `aab`, `both` |
| `--device` | `run` | a device ID |

If you leave one out and there is a choice, you are asked. Anything after `--` goes to Flutter:

```
dart run flavor_guard build production release --platform ios -- --export-options-plist=ios/ExportOptions.plist
```

### A production release

```
> dart run flavor_guard build production release --platform android --output aab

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

`pubspec.yaml` changes only if everything passes. Use the same build number again when you build the other platform.

## What gets blocked

**Before building**
- A missing or misspelled setting, a missing image, or a missing key.
- Two environments with the same app ID or URL.
- A production URL that isn't `https`, contains `staging` or `localhost`, or is an IP address.
- The wrong Firebase project, if `firebase_project` is set. For iOS this is checked after building.
- A build number lower than the current one.
- A production release from the wrong branch, if `production_branch` is set.

**After building.** The finished file is opened and checked. Production releases are also searched for another environment's URL or Firebase project anywhere in your Dart code. A file that fails is renamed to `*.DO_NOT_SHIP`.

**When the app starts.** If the installed app ID and the settings don't match, the app shows this instead of starting:

```
This build is mixed up and cannot start.
Installed app: com.example.app
Settings for:  staging (com.example.app.staging)
```

> **Building directly in Xcode?** That skips the first two checks. Open the app once before you upload it. Building with `flavor_guard` is safer.

### Turn off a check

If one of these checks doesn't fit your app, list it in `flavor_guard.yaml`:

```yaml
skip_checks: [firebase, other_urls, production_url]
```

| Name | What is no longer checked |
|---|---|
| `firebase` | The Firebase project, and whether files in `firebase/` changed since `setup`. |
| `other_urls` | Another environment's URL in a production app's Dart code. |
| `production_url` | That the production URL uses `https` and isn't a staging, local or IP address. |

Every build shows what is turned off. The app ID, version and matching settings are always checked, because they stop the mix-up itself.

## VS Code and Android Studio

**VS Code.** `setup` creates a Run button for each environment if your project has no `launch.json` or `tasks.json`. If it has either, add this yourself for each environment:

```json
// .vscode/launch.json, inside "configurations"
{
  "name": "staging debug",
  "type": "dart",
  "request": "launch",
  "flutterMode": "debug",
  "preLaunchTask": "flavor_guard: staging",
  "args": ["--flavor", "staging", "--dart-define-from-file=.dart_tool/flavor_guard/staging.json"]
}
```

```json
// .vscode/tasks.json, inside "tasks"
{
  "label": "flavor_guard: staging",
  "type": "shell",
  "command": "dart run flavor_guard prepare staging"
}
```

**Android Studio.** In the run configuration, set *Build flavor* to `staging` and add this to *Additional run args*:

```
--dart-define-from-file=.dart_tool/flavor_guard/staging.json
```

Run `dart run flavor_guard prepare staging` first, and again whenever settings or keys change.

## Apps that already have flavors

`setup` stops if it finds flavors it didn't create, so it can't overwrite IDs that already work. `run` and `build` still work if:

1. Your flavor names match the environment names.
2. The IDs in `flavor_guard.yaml` match the ones in your Android and Xcode projects. If a staging ID isn't the production ID plus `.staging`, set it:

   ```yaml
   staging:
     ios_id: com.example.other.staging
   ```
3. `env/*.env` and `ios/Flutter/flavor_guard/` are in `.gitignore`.

App names per language, native keys and Firebase files stay as you set them up today.

## Limits

- It can't know which build numbers the App Store or Google Play already used.
- Images from other environments are still in the app if your assets folder includes them. Use Flutter's [assets per flavor](https://docs.flutter.dev/deployment/flavors) to leave them out.
- It doesn't upload to stores or create icons and splash screens. The [AI guide](docs/install-with-ai.md#5-icons-and-splash-screens) shows which tools to use for each environment.
- It asks questions while building, so it doesn't run on CI yet.
- Debug files are checked for app ID and version only.

## License

MIT
