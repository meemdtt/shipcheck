import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flavor_guard/src/finished_file.dart';
import 'package:flavor_guard/src/project.dart';
import 'package:flavor_guard/src/settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

/// An AAB manifest attribute, as aapt2 stores it.
List<int> attribute(String name, String value) => [
  0x12, name.length, ...utf8.encode(name), //
  0x1a, value.length, ...utf8.encode(value),
];

void writeZip(File file, Map<String, List<int>> entries) {
  final archive = Archive();
  entries.forEach((name, bytes) => archive.addFile(ArchiveFile.bytes(name, bytes)));
  file
    ..createSync(recursive: true)
    ..writeAsBytesSync(ZipEncoder().encodeBytes(archive));
}

Map<String, List<int>> aab({
  String id = 'com.example.app',
  String version = '1.0.13',
  String build = '27',
  String code = 'xx PACKED xx',
}) => {
  'base/manifest/AndroidManifest.xml': [
    0x0a, 0x05, ...attribute('versionCode', build), //
    ...attribute('versionName', version), ...attribute('package', id),
  ],
  'base/lib/arm64-v8a/libapp.so': latin1.encode(code),
};

void main() {
  late Project project;
  setUp(() => project = Project(createApp()));

  Future<List<String>> check(
    File file, {
    String? firebase,
    Map<String, String> plist = const {},
  }) => checkFinishedFile(
    file,
    Expected(
      appId: 'com.example.app',
      version: '1.0.13',
      buildNumber: '27',
      packed: 'PACKED',
      firebaseProject: firebase,
      forbidden: {'staging.example.com': 'the staging URL'},
    ),
    project: project,
    capture: (executable, arguments) async {
      if (executable.contains('aapt2')) {
        return ProcessResult(0, 0, "package: name='com.example.app' versionCode='27' versionName='1.0.13' x", '');
      }
      final value = plist[arguments[1].replaceFirst('Print :', '')];
      return ProcessResult(0, value == null ? 1 : 0, '$value\n', '');
    },
  );

  File write(Map<String, List<int>> entries, [String name = 'app.aab']) {
    final file = project.file('build/$name');
    writeZip(file, entries);
    return file;
  }

  test('a right AAB passes', () async => expect(await check(write(aab())), isEmpty));

  test('long values are read whole', () async {
    final id = 'com.example.${'a' * 200}';
    final entries = aab();
    entries['base/manifest/AndroidManifest.xml'] = [
      ...attribute('versionCode', '27'), ...attribute('versionName', '1.0.13'), //
      0x12, 7, ...utf8.encode('package'), 0x1a, 0xd4, 0x01, ...utf8.encode(id),
    ];
    expect((await check(write(entries))).single, contains(id));
  });

  for (final (name, entries, problem) in [
    ('ID', aab(id: 'com.example.app.staging'), 'App ID is com.example.app.staging, expected com.example.app'),
    ('version', aab(version: '1.0.12'), 'Version is 1.0.12'),
    ('build number', aab(build: '26'), 'Build number is 26'),
    ('settings', aab(code: 'OTHER'), 'settings in the file are not'),
    ('hard-coded URL', aab(code: 'PACKED https://staging.example.com/v1'), 'contains the staging URL'),
    ('no Dart code', aab()..remove('base/lib/arm64-v8a/libapp.so'), 'No compiled Dart code'),
  ]) {
    test('a wrong $name fails', () async {
      expect((await check(write(entries))).single, contains(problem));
    });
  }

  test('one bad CPU type is enough to fail', () async {
    final entries = aab()..['base/lib/x86_64/libapp.so'] = latin1.encode('OTHER');
    expect(await check(write(entries)), hasLength(1));
  });

  test('broken and missing files fail', () async {
    final file = project.file('build/x.aab')
      ..createSync(recursive: true)
      ..writeAsStringSync('not a zip');
    expect(await check(file), hasLength(1));
    expect((await check(project.file('build/none.aab'))).single, contains('was not created'));
  });

  test('an APK is read with aapt2, and fails without it', () async {
    final file = write({'lib/arm64-v8a/libapp.so': latin1.encode('PACKED')}, 'app.apk');
    final sdk = project.directory('sdk/build-tools/36.0.0')..createSync(recursive: true);
    File('${sdk.path}/${Platform.isWindows ? 'aapt2.exe' : 'aapt2'}').createSync();
    final escaped = '${project.root.path}/sdk'.replaceAll(r'\', r'\\').replaceAll(':', r'\:');
    project.file('android/local.properties').writeAsStringSync('sdk.dir=$escaped\r\n');
    expect(await check(file), isEmpty);
    project.file('android/local.properties').writeAsStringSync('sdk.dir=nowhere');
    expect((await check(file)).single, contains('aapt2 was not found'));
  });

  test('an IPA is checked, with its Firebase project', () async {
    final file = write({
      'Payload/Runner.app/Info.plist': [1],
      'Payload/Runner.app/PlugIns/Ext.appex/Info.plist': [2],
      'Payload/Runner.app/GoogleService-Info.plist': [3],
      'Payload/Runner.app/Frameworks/App.framework/App': latin1.encode('PACKED'),
    }, 'app.ipa');
    final plist = {
      'CFBundleIdentifier': 'com.example.app',
      'CFBundleShortVersionString': '1.0.13',
      'CFBundleVersion': '27',
      'PROJECT_ID': 'my-staging',
    };
    expect(await check(file, plist: plist), isEmpty);
    expect(
      await check(file, plist: plist, firebase: 'my-prod'),
      ['Firebase project is my-staging, expected my-prod'],
    );
  });

  group('text not allowed in the Dart code', () {
    Map<String, String> forbidden(String name, [String Function(String)? change]) {
      final settings = Settings.parse((change ?? (y) => y)(validYaml));
      return forbiddenText(settings, settings.environments[name]!);
    }

    String firebase(String yaml, String production, String staging) => yaml
        .replaceFirst('    base_url: https://api', '    firebase_project: $production\n    base_url: https://api')
        .replaceFirst('    base_url: https://st', '    firebase_project: $staging\n    base_url: https://st');

    test('is for production only', () {
      expect(forbidden('production').keys, ['staging.example.com']);
      expect(forbidden('staging'), isEmpty);
    });
    test('leaves out localhost and text that is part of our own', () {
      expect(forbidden('production', (y) => y.replaceFirst('https://staging.example.com', 'http://localhost')), isEmpty);
      expect(forbidden('production', (y) => y.replaceFirst('https://staging.example.com', 'https://example.com')), isEmpty);
      expect(forbidden('production', (y) => firebase(y, 'app-prod', 'app')).keys, ['staging.example.com']);
    });
    test('includes other Firebase projects, but not a shared one', () {
      expect(forbidden('production', (y) => firebase(y, 'prod', 'stg')).keys, contains('stg'));
      expect(forbidden('production', (y) => firebase(y, 'one', 'one')).keys, ['staging.example.com']);
    });
    test('can be skipped', () {
      expect(forbidden('production', (y) => 'skip_checks: [other_urls, firebase]\n${firebase(y, 'prod', 'stg')}'), isEmpty);
    });
  });
}
