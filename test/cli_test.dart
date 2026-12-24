import 'dart:convert';
import 'dart:io';

import 'package:flavor_guard/src/cli.dart';
import 'package:flavor_guard/src/project.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'finished_file_test.dart' show aab, writeZip;

void main() {
  late Project project;
  late List<String> said;
  late List<String> ran;
  late List<String?> answers;
  late String devices;
  late String branch;
  late bool isMac;

  /// What Flutter does when asked to build.
  late int Function(List<String> arguments) flutter;

  setUp(() {
    project = Project(createApp());
    said = [];
    ran = [];
    answers = [];
    branch = 'main';
    isMac = false;
    devices = 'notice [{"id":"p8","name":"Pixel 8","targetPlatform":"android-arm64"},'
        '{"id":"chrome","name":"Chrome","targetPlatform":"web-javascript"}]';
    flutter = (_) => 0;
  });

  String packed(String name) =>
      (jsonDecode(project.file('.dart_tool/flavor_guard/$name.json').readAsStringSync())
          as Map)['FLAVOR_GUARD'] as String;

  /// Makes Flutter write an AAB, with [change] applied to a right one.
  void buildsAab(
    String name, {
    String? id,
    String version = '1.0.13',
    String build = '27',
    String mode = 'release',
    String extraCode = '',
  }) {
    final title = '${mode[0].toUpperCase()}${mode.substring(1)}';
    flutter = (_) {
      writeZip(
        project.file('build/app/outputs/bundle/$name$title/app-$name-$mode.aab'),
        aab(
          id: id ?? 'com.example.app${name == 'production' ? '' : '.$name'}',
          version: version,
          build: build,
          code: '${packed(name)} $extraCode',
        ),
      );
      return 0;
    };
  }

  Future<int> cli(String command, [List<String?> replies = const []]) {
    answers = [...replies];
    return Cli(
      project: project,
      ask: (question) {
        said.add(question);
        return answers.isEmpty ? null : answers.removeAt(0);
      },
      say: said.add,
      run: (executable, arguments) async {
        ran.add('$executable ${arguments.join(' ')}');
        return flutter(arguments);
      },
      capture: (executable, arguments) async => ProcessResult(
        0, 0, executable == 'git' ? '$branch\n' : devices, '',
      ),
      isMac: isMac,
    ).main(command.split(' '));
  }

  String output() => said.join('\n');
  String pubspec() => project.file('pubspec.yaml').readAsStringSync();
  void edit(String path, String from, String to) {
    final file = project.file(path);
    final source = file.readAsStringSync();
    expect(source, contains(from));
    file.writeAsStringSync(source.replaceFirst(from, to));
  }

  group('run', () {
    for (final environment in ['production', 'staging']) {
      for (final mode in ['debug', 'release']) {
        test('$environment $mode', () async {
          expect(await cli('run $environment $mode'), 0);
          expect(ran, [
            'flutter run -d p8 --$mode --flavor $environment '
                '--dart-define-from-file=.dart_tool/flavor_guard/$environment.json',
          ]);
          expect(output(), contains('$environment ($mode)'));
          expect(output(), isNot(contains('stg-maps')));
          expect(output(), isNot(contains('prod-maps')));
        });
      }
    }

    test('asks when there are several devices, or uses --device', () async {
      devices = '[{"id":"a","name":"A","targetPlatform":"android-arm64"},'
          '{"id":"b","name":"B","targetPlatform":"ios"}]';
      expect(await cli('run staging debug', ['3', '2']), 0);
      expect(await cli('run staging debug --device a'), 0);
      expect(ran.first, contains('-d b '));
      expect(ran.last, contains('-d a '));
      expect(await cli('run staging debug --device z'), 1);
    });

    test('needs a phone', () async {
      devices = '[]';
      expect(await cli('run staging debug'), 1);
      expect(output(), contains('No Android or iOS device'));
      expect(ran, isEmpty);
    });

    test('uses fvm when the app pins Flutter', () async {
      project.file('.fvmrc').createSync();
      await cli('run staging debug');
      expect(ran.single, startsWith('fvm flutter run'));
    });

    test('passes arguments on, except ones it sets itself', () async {
      expect(await cli('run staging debug -- --verbose'), 0);
      expect(ran.single, endsWith('--verbose'));
      for (final argument in [
        '--flavor=x', '--release', '--build-name=1', '--dart-define-from-file=x',
        '-dx', '--split-per-abi', '--dart-define=FLAVOR_GUARD=x', '-DFLAVOR_GUARD_ENVIRONMENT=x',
      ]) {
        expect(await cli('run staging debug -- $argument'), 64, reason: argument);
      }
      expect(ran, hasLength(1));
    });
  });

  group('build', () {
    const production = 'build production release --platform android --output aab';

    test('a right production release', () async {
      buildsAab('production');
      expect(await cli(production, ['', '', 'PRODUCTION']), 0, reason: output());
      expect(
        ran.single,
        'flutter build appbundle --release --flavor production '
        '--dart-define-from-file=.dart_tool/flavor_guard/production.json '
        '--build-name=1.0.13 --build-number=27',
      );
      expect(pubspec(), contains('version: 1.0.13+27'));
      expect(pubspec(), contains('# keep this comment'));
      expect(output(), contains('Ready: build/app/outputs/bundle/productionRelease/app-production-release.aab'));
    });

    test('asks for what was left out', () async {
      buildsAab('staging', version: '2.0.0', build: '26');
      expect(
        await cli('build staging release', ['windows', 'android', 'aab', '2', '2.0.0', '25', '26', 'y']),
        0,
        reason: output(),
      );
      expect(output(), contains('cannot be lower than 26'));
      expect(pubspec(), contains('version: 2.0.0+26'));
    });

    test('debug keeps the version and asks only to continue', () async {
      buildsAab('staging', version: '1.0.12', build: '26', mode: 'debug');
      expect(await cli('build staging debug --platform android --output aab', ['y']), 0, reason: output());
      expect(ran.single, isNot(contains('--build-name')));
    });

    for (final (name, replies) in [
      ('a wrong confirmation', ['', '', 'production']),
      ('an empty confirmation', ['', '', '']),
      ('closed input', ['', '']),
    ]) {
      test('stops on $name', () async {
        expect(await cli(production, replies), 1);
        expect(ran, isEmpty);
        expect(pubspec(), contains('1.0.12+26'));
      });
    }

    final blocked = <String, (void Function(), String)>{
      'bad settings': (
        () => edit('flavor_guard.yaml', 'https://api', 'http://api'),
        'must use https',
      ),
      'a missing key': (
        () => edit('env/production.env', 'prod-maps', ''),
        'missing a value for MAPS_KEY',
      ),
      'a missing image': (
        () => project.file('assets/production.png').deleteSync(),
        'production.images.logo was not found',
      ),
      'the wrong branch': (
        () {
          edit('flavor_guard.yaml', 'native_keys', 'production_branch: main\nnative_keys');
          branch = 'dev';
        },
        'You are on dev',
      ),
      'a version it cannot read': (
        () => edit('pubspec.yaml', '1.0.12+26', '1.0'),
        'must look like 1.2.3+4',
      ),
    };
    blocked.forEach((name, setup) {
      test('is blocked by $name', () async {
        setup.$1();
        expect(await cli(production, ['', '', 'PRODUCTION']), 1);
        expect(output(), contains(setup.$2));
        expect(ran, isEmpty);
      });
    });

    test('the branch rule is for production releases only', () async {
      edit('flavor_guard.yaml', 'native_keys', 'production_branch: main\nnative_keys');
      branch = 'dev';
      buildsAab('staging');
      expect(await cli('build staging release --platform android --output aab', ['', '', 'y']), 0);
    });

    test('a failed Flutter build changes nothing', () async {
      flutter = (_) => 7;
      expect(await cli(production, ['', '', 'PRODUCTION']), 7);
      expect(pubspec(), contains('1.0.12+26'));
    });

    test('a mixed-up file is renamed and the version is kept', () async {
      buildsAab('production', id: 'com.example.app.staging');
      expect(await cli(production, ['', '', 'PRODUCTION']), 1);
      expect(output(), contains('App ID is com.example.app.staging'));
      const path = 'build/app/outputs/bundle/productionRelease/app-production-release.aab';
      expect(project.file(path).existsSync(), isFalse);
      expect(project.file('$path.DO_NOT_SHIP').existsSync(), isTrue);
      expect(pubspec(), contains('1.0.12+26'));
    });

    test('a hard-coded staging URL is rejected, unless skipped', () async {
      buildsAab('production', extraCode: 'https://staging.example.com');
      expect(await cli(production, ['', '', 'PRODUCTION']), 1);
      edit('flavor_guard.yaml', 'native_keys', 'skip_checks: [other_urls]\nnative_keys');
      expect(await cli(production, ['', '', 'PRODUCTION']), 0);
      expect(output(), contains(RegExp('NOT CHECKED +other_urls')));
    });

    test('"both" checks both files, and rejects every copy of a bad APK', () async {
      const apks = [
        'build/app/outputs/flutter-apk/app-production-release.apk',
        'build/app/outputs/apk/production/release/app-production-release.apk',
      ];
      flutter = (_) {
        // Cannot be read, because the test app has no Android SDK.
        for (final path in apks) {
          writeZip(project.file(path), {'lib/x/libapp.so': utf8.encode(packed('production'))});
        }
        return 0;
      };
      expect(
        await cli('build production release --platform android --output both', ['', '', 'PRODUCTION']),
        1,
      );
      for (final path in apks) {
        expect(project.file(path).existsSync(), isFalse);
        expect(project.file('$path.DO_NOT_SHIP').existsSync(), isTrue);
      }
    });

    test('iOS needs a Mac', () async {
      expect(await cli('build staging release --platform ios'), 1);
      expect(output(), contains('only be built on a Mac'));
    });

    test('a rejected IPA takes its Xcode archive with it', () async {
      isMac = true;
      flutter = (_) {
        writeZip(project.file('build/ios/ipa/My App.ipa'), {'x': [1]});
        project.directory('build/ios/archive/Runner.xcarchive').createSync(recursive: true);
        return 0;
      };
      expect(await cli('build production release --platform ios', ['', '', 'PRODUCTION']), 1);
      expect(project.file('build/ios/ipa/My App.ipa.DO_NOT_SHIP').existsSync(), isTrue);
      expect(project.directory('build/ios/archive/Runner.xcarchive.DO_NOT_SHIP').existsSync(), isTrue);
    });

    group('Firebase', () {
      const json = 'android/app/src/production/google-services.json';
      void firebase(String project_) {
        edit('flavor_guard.yaml', '    base_url: https://api', '    firebase_project: my-prod\n    base_url: https://api');
        edit('flavor_guard.yaml', '    base_url: https://st', '    firebase_project: my-stg\n    base_url: https://st');
        project.file(json)
          ..createSync(recursive: true)
          ..writeAsStringSync('{"project_info":{"project_id":"$project_"}}');
        buildsAab('production');
      }

      test('the right project passes', () async {
        firebase('my-prod');
        expect(await cli(production, ['', '', 'PRODUCTION']), 0, reason: output());
      });
      test('another project is blocked, unless skipped', () async {
        firebase('my-stg');
        expect(await cli(production, ['', '', 'PRODUCTION']), 1);
        expect(output(), contains('Firebase project is my-stg, expected my-prod'));
        expect(ran, isEmpty);
        edit('flavor_guard.yaml', 'native_keys', 'skip_checks: [firebase]\nnative_keys');
        expect(await cli(production, ['', '', 'PRODUCTION']), 0);
      });
      test('is not checked when the app does not ask for it', () async {
        project.file(json)
          ..createSync(recursive: true)
          ..writeAsStringSync('{"project_info":{"project_id":"any"}}');
        buildsAab('production');
        expect(await cli(production, ['', '', 'PRODUCTION']), 0);
      });
      test('a replaced file needs setup again', () async {
        firebase('my-prod');
        for (final name in ['production', 'staging']) {
          project.file('firebase/$name/google-services.json')
            ..createSync(recursive: true)
            ..writeAsStringSync('new');
        }
        expect(await cli(production, ['', '', 'PRODUCTION']), 1);
        expect(output(), contains('has changed. Run: dart run flavor_guard setup'));
      });
    });
  });

  test('wrong commands explain themselves', () async {
    for (final command in [
      'biuld staging debug', 'run staging', 'run qa debug', 'run staging fast',
      'run staging debug --output apk', 'build staging debug --platform web', '',
    ]) {
      said.clear();
      expect(await cli(command), 64, reason: command);
      expect(output(), contains('Usage:'));
    }
  });
}
