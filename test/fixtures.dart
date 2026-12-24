import 'dart:io';

import 'package:flavor_guard/src/settings.dart';
import 'package:flutter_test/flutter_test.dart';

const validYaml = '''
native_keys: [MAPS_KEY]
environments:
  production:
    app_name: { default: My App, ar: تطبيقي, ar-EG: تطبيقي مصر }
    android_id: com.example.app
    ios_id: com.example.app
    base_url: https://api.example.com
    images: { logo: assets/production.png }
    colors: { primary: "#0A7D5A" }
  staging:
    app_name: { default: My App Staging, ar: تجريبي, ar-EG: تجريبي مصر }
    base_url: https://staging.example.com
    images: { logo: assets/staging.png }
    colors: { primary: "#C77700" }
''';

Matcher throwsProblem(Object text) => throwsA(
  isA<SettingsError>().having((e) => e.problems, 'problems', contains(contains(text))),
);

/// A minimal app folder that passes every check.
Directory createApp({String yaml = validYaml}) {
  final root = Directory.systemTemp.createTempSync('flavor_guard_test');
  addTearDown(() async {
    // Windows can hold on to a file for a moment after it is closed.
    for (var tries = 1; ; tries++) {
      try {
        return root.deleteSync(recursive: true);
      } on FileSystemException {
        if (tries == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });
  final files = {
    'flavor_guard.yaml': yaml,
    'pubspec.yaml': '''
name: my_app
# keep this comment
version: 1.0.12+26
dev_dependencies:
  flutter_flavorizr: any
flutter:
  assets:
    - assets/
''',
    'env/.env.example': 'MAPS_KEY=\nCLARITY_ID=\n',
    'env/production.env': 'MAPS_KEY=prod-maps\nCLARITY_ID=prod-clarity\n',
    'env/staging.env': 'MAPS_KEY=stg-maps\nCLARITY_ID=stg-clarity\n',
    'assets/production.png': '',
    'assets/staging.png': '',
    'android/local.properties': '',
    'ios/Flutter/Release.xcconfig': '',
  };
  files.forEach(
    (path, content) => File('${root.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content),
  );
  return root;
}
