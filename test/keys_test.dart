import 'dart:convert';
import 'dart:io';

import 'package:flavor_guard/src/env_file.dart';
import 'package:flavor_guard/src/packed.dart';
import 'package:flavor_guard/src/project.dart';
import 'package:flavor_guard/src/settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test('reads env files as people write them', () {
    expect(
      parseEnv(
        '\uFEFF# comment\r\nA=1\r\n\r\nB = x=y \nC="two words" # note\nD=\'q\'\nE=v # note\nF=a#b\nG=\n',
        path: 'x',
      ),
      {'A': '1', 'B': 'x=y', 'C': 'two words', 'D': 'q', 'E': 'v', 'F': 'a#b', 'G': ''},
    );
  });

  test('a broken line is reported without its content', () {
    expect(
      () => parseEnv('A=1\nsecret-value', path: 'env/x.env'),
      throwsA(
        isA<SettingsError>().having((e) => '$e', 'text', 'env/x.env line 2 is not KEY=value'),
      ),
    );
  });

  test('missing, empty and unknown keys are reported without values', () {
    final problems = checkKeys(
      expected: {'A', 'B'},
      actual: {'B': '', 'C': 'secret-value'},
      nativeKeys: ['D'],
      path: 'env/x.env',
    );
    expect(problems, hasLength(4));
    expect(problems.join(), isNot(contains('secret-value')));
  });

  group('project', () {
    late Directory root;
    late Project project;
    late Settings settings;
    setUp(() {
      root = createApp();
      project = Project(root);
      settings = project.loadSettings();
    });

    test('a missing env file is blocked', () {
      project.file('env/staging.env').deleteSync();
      expect(
        () => project.loadKeys(settings, settings.environments['staging']!),
        throwsProblem('env/staging.env was not found'),
      );
    });

    test('an app without keys needs no env files', () {
      project.directory('env').deleteSync(recursive: true);
      final noKeys = Settings.parse(validYaml.replaceFirst('native_keys: [MAPS_KEY]', ''));
      expect(project.loadKeys(noKeys, noKeys.environments['staging']!), isEmpty);
    });

    test('missing and undeclared images are blocked', () {
      final staging = settings.environments['staging']!;
      expect(project.checkImages(staging), isEmpty);
      project.file('assets/staging.png').deleteSync();
      expect(project.checkImages(staging).single, contains('was not found'));
      project.file('assets/staging.png').createSync();
      final pubspec = project.file('pubspec.yaml');
      pubspec.writeAsStringSync(pubspec.readAsStringSync().replaceFirst('- assets/', '- other/'));
      expect(project.checkImages(staging).single, contains('not under assets'));
    });

    test('prepare writes an enum with the environments from the YAML', () {
      final yaml = validYaml.replaceFirst('  staging:', '''
  pilot:
    app_name: { default: Pilot, ar: Pilot, ar-EG: Pilot }
    base_url: https://pilot.example.com
    images: { logo: assets/staging.png }
    colors: { primary: "#C77700" }
  staging:''');
      final three = Settings.parse(yaml);
      project.prepare(three, three.environments['pilot']!, {'MAPS_KEY': 'x'});
      final dart = project.file('lib/app_environment.g.dart').readAsStringSync();
      expect(dart, contains('  production,\n  pilot,\n  staging;'));
      // An unknown environment must never count as production.
      expect(dart, contains("== 'pilot'\n      ? pilot\n      : staging;"));
    });

    test('prepare writes the same key for Dart, Android and iOS', () {
      final packed = project.prepare(
        settings,
        settings.environments['staging']!,
        {'MAPS_KEY': 'a///b', 'CLARITY_ID': 'c'},
      );
      final defines = jsonDecode(
        project.file('.dart_tool/flavor_guard/staging.json').readAsStringSync(),
      );
      expect(defines, {'FLAVOR_GUARD': packed, 'FLAVOR_GUARD_ENVIRONMENT': 'staging'});
      expect(
        jsonDecode(project.file('.dart_tool/flavor_guard/staging.native.json').readAsStringSync()),
        {'MAPS_KEY': 'a///b'},
      );
      final xcconfig =
          project.file('ios/Flutter/flavor_guard/staging.xcconfig').readAsStringSync();
      expect(xcconfig, contains(r'MAPS_KEY=a/$()/$()/b'));
      expect(xcconfig, isNot(contains('CLARITY_ID')));
    });
  });

  test('packed settings survive a round trip, and hold one environment', () {
    final settings = Settings.parse(validYaml);
    final packed = Packed.encode(settings.environments['staging']!, {'K': 'a,b "c" عربي'});
    final opened = Packed.open(
      packed,
      environment: 'staging',
      installedId: 'com.example.app.staging',
      platform: AppPlatform.ios,
    );
    expect(opened.baseUrl, 'https://staging.example.com');
    expect(opened.values, {'K': 'a,b "c" عربي'});
    expect(utf8.decode(base64Decode(packed)), isNot(contains('api.example.com')));
  });
}
