import 'dart:convert';

import 'settings.dart';

/// Name of the build value that holds the packed settings.
const packedDefine = 'FLAVOR_GUARD';

/// Name of the build value that holds the environment's name.
const environmentDefine = 'FLAVOR_GUARD_ENVIRONMENT';

/// The app cannot start safely.
class FlavorGuardError extends Error {
  FlavorGuardError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One environment's settings and keys, as packed into a build.
class Packed {
  Packed({
    required this.baseUrl,
    this.images = const {},
    this.colors = const {},
    this.values = const {},
  });

  final String baseUrl;
  final Map<String, String> images;
  final Map<String, String> colors;
  final Map<String, String> values;

  static String encode(Environment environment, Map<String, String> keys) =>
      base64Encode(
        utf8.encode(
          jsonEncode({
            'environment': environment.name,
            'android_id': environment.androidId,
            'ios_id': environment.iosId,
            'base_url': environment.baseUrl,
            'images': environment.images,
            'colors': environment.colors,
            'values': keys,
          }),
        ),
      );

  /// Reads [packed], and throws unless it belongs to the installed app.
  static Packed open(
    String packed, {
    required String environment,
    required String installedId,
    required AppPlatform platform,
  }) {
    if (packed.isEmpty) {
      throw FlavorGuardError(
        'This build has no settings and cannot start.\n'
        'Start it with: dart run flavor_guard run <environment> debug',
      );
    }
    final json =
        jsonDecode(utf8.decode(base64Decode(packed))) as Map<String, dynamic>;
    final packedName = json['environment'] as String;
    final packedId = json['${platform.name}_id'] as String;
    if (packedId != installedId || packedName != environment) {
      throw FlavorGuardError(
        'This build is mixed up and cannot start.\n'
        'Installed app: $installedId\n'
        'Settings for:  $packedName ($packedId)',
      );
    }
    Map<String, String> strings(String key) =>
        (json[key] as Map<String, dynamic>).cast<String, String>();
    return Packed(
      baseUrl: json['base_url'] as String,
      images: strings('images'),
      colors: strings('colors'),
      values: strings('values'),
    );
  }
}
