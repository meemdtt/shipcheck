import 'package:flavor_guard/src/settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test('other environments get the production ID plus their name', () {
    final settings = Settings.parse(
      '$validYaml  dev:\n'
      '    app_name: { default: Dev, ar: د, ar-EG: د }\n'
      '    ios_id: com.other.app\n'
      '    base_url: http://localhost:8000\n'
      '    images: { logo: a.png }\n'
      '    colors: { primary: "#80112233" }\n',
    );
    expect(settings.environments['staging']!.androidId, 'com.example.app.staging');
    expect(settings.environments['dev']!.androidId, 'com.example.app.dev');
    expect(settings.environments['dev']!.iosId, 'com.other.app');
    expect(settings.nativeKeys, ['MAPS_KEY']);
  });

  // Each case changes one thing in a valid file.
  final cases = <String, (String, String, String)>{
    'unknown setting': ('native_keys:', 'native_key:', 'native_key is not a known'),
    'unknown environment setting': ('base_url: https://s', 'base_uri: https://s', 'staging.base_uri is not a known'),
    'no production': ('  production:', '  live:', 'environments.production is required'),
    'bad environment name': ('  staging:', '  Staging:', '"Staging" cannot be used'),
    'reserved environment name': ('  staging:', '  release:', '"release" cannot be used'),
    'bad ID': ('android_id: com.example.app', 'android_id: my-app', 'production.android_id is not a valid'),
    'missing URL': ('base_url: https://staging.example.com', 'base_url:', 'staging.base_url is missing'),
    'bad URL': ('https://staging.example.com', 'staging.example.com', 'staging.base_url is not a valid URL'),
    'production http': ('https://api', 'http://api', 'must use https'),
    'production staging URL': ('https://api', 'https://api-staging', 'contains "staging"'),
    'production localhost': ('https://api.example.com', 'https://localhost', 'contains "localhost"'),
    'production IP': ('https://api.example.com', 'https://10.0.0.5', 'is an IP address'),
    'same URL': ('https://staging.example.com', 'https://API.example.com/', 'the same base_url'),
    'same ID in another case': (
      '    base_url: https://staging',
      '    ios_id: com.Example.App\n    base_url: https://staging',
      'the same ios_id',
    ),
    'missing image name': ('{ logo: assets/staging.png }', '{}', 'staging.images is missing "logo"'),
    'missing color name': ('{ primary: "#C77700" }', '{}', 'staging.colors is missing "primary"'),
    'bad color': ('"#C77700"', '"C77700"', 'staging.colors.primary must look like'),
    'missing locale': (', ar-EG: تجريبي مصر', '', 'staging.app_name is missing "ar-EG"'),
    'bad locale': ('ar-EG: تطبيقي مصر', 'ar_EG: x', 'not "ar_EG"'),
    'missing default name': ('default: My App Staging, ', '', 'staging.app_name.default is required'),
    'unsafe name': ('default: My App,', 'default: "Sam\'s App",', 'cannot contain quotes'),
    'firebase in one only': (
      '    base_url: https://staging',
      '    firebase_project: x\n    base_url: https://staging',
      'for every environment, or for none',
    ),
    'unknown skipped check': ('native_keys:', 'skip_checks: [app_id]\nnative_keys:', '"app_id" cannot be skipped'),
    'reserved Dart word': ('  staging:', '  default:', 'Dart reserves it'),
    'bad YAML': ('environments:', 'environments: [', 'not valid YAML'),
  };
  cases.forEach((name, change) {
    test('blocks: $name', () {
      final (from, to, problem) = change;
      expect(validYaml, contains(from));
      expect(
        () => Settings.parse(validYaml.replaceFirst(from, to)),
        throwsProblem(problem),
      );
    });
  });

  test('lists every problem at once', () {
    final yaml = validYaml
        .replaceFirst('https://api', 'http://api')
        .replaceFirst('"#C77700"', '"orange"');
    expect(
      () => Settings.parse(yaml),
      throwsA(isA<SettingsError>().having((e) => e.problems.length, 'count', 2)),
    );
  });

  test('production URL rules can be skipped', () {
    final yaml = 'skip_checks: [production_url]\n$validYaml'
        .replaceFirst('https://api', 'http://api');
    expect(Settings.parse(yaml).skipChecks, {'production_url'});
  });

  group('flavorizr options', () {
    for (final (name, options, problem) in [
      ('Android ID', 'flavors: { staging: { android: { applicationId: x } } }', 'applicationId'),
      ('iOS ID', 'flavors: { staging: { ios: { bundleId: x } } }', 'bundleId'),
      ('Xcode ID', 'app: { ios: { buildSettings: { PRODUCT_BUNDLE_IDENTIFIER: x } } }', 'PRODUCT_BUNDLE_IDENTIFIER'),
      ('custom config ID', 'flavors: { staging: { android: { customConfig: { applicationIdSuffix: x } } } }', 'applicationIdSuffix'),
      ('app name', 'flavors: { staging: { app: { name: x } } }', 'app.name'),
      ('unknown flavor', 'flavors: { qa: { app: { icon: x } } }', 'qa is not an environment'),
    ]) {
      test('blocks: $name', () {
        expect(
          () => Settings.parse('${validYaml}flavorizr: { $options }\n'),
          throwsProblem(problem),
        );
      });
    }

    test('passes everything else on', () {
      final settings = Settings.parse(
        '${validYaml}flavorizr: { flavors: { staging: { app: { icon: a.png } } } }\n',
      );
      expect(settings.flavorizr, {
        'flavors': {
          'staging': {
            'app': {'icon': 'a.png'},
          },
        },
      });
    });
  });
}
