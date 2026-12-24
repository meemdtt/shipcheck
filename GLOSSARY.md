# flavor_guard

Keeps each build of a Flutter app tied to one environment, so an app published as production can only use production settings.

## Language

**Environment**:
A named target an app is built for, such as production, staging or dev. Every app has `production`; the others are optional and freely named.
_Avoid_: Stage, tier

**Flavor**:
The native Android or iOS build variant that carries an environment's app ID and name. Each environment has exactly one, with the same name.
_Avoid_: Using it to mean environment

**Mode**:
Debug or release. Independent of the environment.
_Avoid_: Build type

**App ID**:
The identifier an app is installed under: the application ID on Android, the bundle ID on iOS.
_Avoid_: Package name

**Settings**:
Everything reviewable about an environment: its app IDs, names, server URL, images and colors.
_Avoid_: Config, env

**Key**:
A value from an environment's env file, such as an analytics or maps key. Kept out of git, but readable by anyone who takes the app apart.
_Avoid_: Secret

**Native key**:
A key that Android or iOS code needs, not only Dart code.

**Packed settings**:
The one environment's settings and keys that are inside a built app.

**Mix-up**:
A build whose app ID belongs to a different environment than its packed settings.
_Avoid_: Mismatch, wrong flavor

**Finished file**:
The APK, AAB or IPA a build produces.
_Avoid_: Artifact, output
