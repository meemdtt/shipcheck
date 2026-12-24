/// Keeps an app tied to the one environment it was built for.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'src/packed.dart';
import 'src/settings.dart';

export 'src/packed.dart' show FlavorGuardError;

/// How the app was built: the `debug` or `release` in `flavor_guard run` and
/// `flavor_guard build`.
enum AppMode {
  debug,
  release;

  /// A constant set by the build, so there is nothing to switch by hand.
  static const current = kDebugMode ? debug : release;
}

/// The settings of the environment this app was built for.
abstract final class FlavorGuard {
  /// The environment's name, such as `staging`.
  ///
  /// A constant, so release builds leave out code for other environments.
  static const environment = String.fromEnvironment(environmentDefine);

  static const isProduction = environment == 'production';

  static Packed? _settings;

  /// Checks that the settings belong to the installed app.
  ///
  /// Call this first in `main`, and in every background entry point. If they
  /// do not belong together it shows why, and throws a [FlavorGuardError].
  static Future<void> init() => initWith(
    const String.fromEnvironment(packedDefine),
    environment: environment,
  );

  @visibleForTesting
  static Future<void> initWith(
    String packed, {
    required String environment,
  }) async {
    WidgetsFlutterBinding.ensureInitialized();
    _settings = null;
    try {
      final platform = switch (defaultTargetPlatform) {
        TargetPlatform.android when !kIsWeb => AppPlatform.android,
        TargetPlatform.iOS when !kIsWeb => AppPlatform.ios,
        _ => throw FlavorGuardError(
          'flavor_guard only supports Android and iOS.',
        ),
      };
      final installed = await PackageInfo.fromPlatform();
      _settings = Packed.open(
        packed,
        environment: environment,
        installedId: installed.packageName,
        platform: platform,
      );
    } on FlavorGuardError catch (e) {
      // Background code has no view to show this in.
      if (WidgetsBinding.instance.platformDispatcher.implicitView != null) {
        runApp(_ErrorScreen(e.message));
      }
      rethrow;
    }
  }

  /// Gives tests settings to use, since they have none built in.
  @visibleForTesting
  static void setForTesting({
    required String baseUrl,
    Map<String, String> images = const {},
    Map<String, String> colors = const {},
    Map<String, String> values = const {},
  }) => _settings = Packed(
    baseUrl: baseUrl,
    images: images,
    colors: colors,
    values: values,
  );

  static String get baseUrl => _loaded.baseUrl;

  /// The path of the image called [name] in `flavor_guard.yaml`.
  static String image(String name) => _find('images', _loaded.images, name);

  /// The color called [name] in `flavor_guard.yaml`.
  static Color color(String name) {
    final hex = _find('colors', _loaded.colors, name).substring(1);
    return Color(int.parse(hex.length == 6 ? 'FF$hex' : hex, radix: 16));
  }

  /// The key called [name] in the environment's env file.
  static String value(String name) => _find('keys', _loaded.values, name);

  static Packed get _loaded =>
      _settings ??
      (throw StateError(
        'Call "await FlavorGuard.init()" first. '
        'Background code needs its own call.',
      ));

  static String _find(String kind, Map<String, String> from, String name) =>
      from[name] ??
      (throw ArgumentError('flavor_guard has no "$name" in its $kind.'));
}

/// Marks production debug builds with a red PRODUCTION banner.
class FlavorGuardBanner extends StatelessWidget {
  const FlavorGuardBanner({
    super.key,
    required this.child,
    @visibleForTesting this.show = kDebugMode && FlavorGuard.isProduction,
  });

  final Widget child;
  final bool show;

  @override
  Widget build(BuildContext context) =>
      show
          ? Banner(
            message: 'PRODUCTION',
            location: BannerLocation.topStart,
            color: const Color(0xFFB00020),
            textDirection: TextDirection.ltr,
            layoutDirection: TextDirection.ltr,
            child: child,
          )
          : child;
}

class _ErrorScreen extends StatelessWidget {
  const _ErrorScreen(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFB00020),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textDirection: TextDirection.ltr,
          style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 18),
        ),
      ),
    ),
  );
}
