import 'package:flavor_guard/flavor_guard.dart';
import 'package:flavor_guard/src/packed.dart';
import 'package:flavor_guard/src/settings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'fixtures.dart';

void install(String id) => PackageInfo.setMockInitialValues(
  appName: 'x',
  packageName: id,
  version: '1',
  buildNumber: '1',
  buildSignature: '',
);

void main() {
  final staging =
      Settings.parse(
        validYaml.replaceFirst(
          '    base_url: https://staging',
          '    ios_id: com.other.staging\n    base_url: https://staging',
        ),
      ).environments['staging']!;
  final packed = Packed.encode(staging, {'KEY': 'v'});

  Future<Object?> start(String packed, {String environment = 'staging'}) async {
    try {
      await FlavorGuard.initWith(packed, environment: environment);
      return null;
    } catch (e) {
      return e;
    }
  }

  test('AppMode follows the build', () => expect(AppMode.current, AppMode.debug));

  testWidgets('a matching app starts and reads its settings', (_) async {
    install('com.example.app.staging');
    expect(await start(packed), isNull);
    expect(FlavorGuard.baseUrl, 'https://staging.example.com');
    expect(FlavorGuard.image('logo'), 'assets/staging.png');
    expect(FlavorGuard.color('primary'), const Color(0xFFC77700));
    expect(FlavorGuard.value('KEY'), 'v');
    expect(() => FlavorGuard.value('NOPE'), throwsA(isArgumentError.having((e) => '$e', 'text', contains('NOPE'))));
  });

  testWidgets('iOS uses the iOS ID', (_) async {
    install('com.other.staging');
    expect(await start(packed), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  for (final (name, id, environment) in [
    ('the production ID', 'com.example.app', 'staging'),
    ('another letter case', 'com.example.App.staging', 'staging'),
    ('another environment name', 'com.example.app.staging', 'production'),
  ]) {
    testWidgets('a mix-up does not start: $name', (tester) async {
      install(id);
      expect(await start(packed, environment: environment), isA<FlavorGuardError>());
      await tester.pump();
      expect(find.textContaining('mixed up and cannot start'), findsOneWidget);
      expect(find.textContaining(id), findsOneWidget);
      expect(() => FlavorGuard.baseUrl, throwsStateError);
    });
  }

  testWidgets('a build without settings does not start', (tester) async {
    install('com.example.app');
    expect(await start('', environment: ''), isA<FlavorGuardError>());
    await tester.pump();
    expect(find.textContaining('has no settings'), findsOneWidget);
  });

  test('app tests can provide settings', () {
    FlavorGuard.setForTesting(baseUrl: 'https://test', colors: {'c': '#80112233'});
    expect(FlavorGuard.baseUrl, 'https://test');
    expect(FlavorGuard.color('c'), const Color(0x80112233));
  });

  testWidgets('the banner shows only when asked to', (tester) async {
    await tester.pumpWidget(const FlavorGuardBanner(child: SizedBox()));
    expect(find.byType(Banner), findsNothing);
    await tester.pumpWidget(const FlavorGuardBanner(show: true, child: SizedBox()));
    expect(find.byType(Banner), findsOneWidget);
  });
}
