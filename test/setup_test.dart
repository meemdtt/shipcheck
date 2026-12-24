import 'dart:convert';
import 'dart:io';

import 'package:flavor_guard/src/cli.dart';
import 'package:flavor_guard/src/project.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

const pbxproj = '''
/* Begin PBXNativeTarget section */
\t\tAAA /* RunnerTests */ = {
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildPhases = (
\t\t\t\tT1 /* Sources */,
\t\t\t);
\t\t\tproductType = "com.apple.product-type.bundle.unit-test";
\t\t};
\t\tBBB /* Runner */ = {
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildPhases = (
\t\t\t\tR1 /* Sources */,
\t\t\t);
\t\t\tproductType = "com.apple.product-type.application";
\t\t};
/* End PBXNativeTarget section */
/* Begin PBXShellScriptBuildPhase section */
/* End PBXShellScriptBuildPhase section */
''';

void main() {
  late Project project;
  late List<String> said;
  late Map<String, Object?>? config;
  late int exitCode;

  setUp(() {
    project = Project(createApp());
    said = [];
    config = null;
    exitCode = 0;
    write(project, 'android/app/build.gradle.kts', 'android {}\n');
    write(project, 'ios/Runner.xcodeproj/project.pbxproj', pbxproj);
  });

  Future<int> setup([String answer = 'y']) => Cli(
    project: project,
    ask: (_) => answer,
    say: said.add,
    run: (executable, arguments) async {
      expect('$executable ${arguments.join(' ')}', 'dart run flutter_flavorizr -f');
      config = jsonDecode(project.file('flavorizr.yaml').readAsStringSync()) as Map<String, Object?>;
      for (final name in ['production', 'staging']) {
        write(project, 'ios/Flutter/${name}Release.xcconfig', 'A=1\n');
      }
      return exitCode;
    },
    capture: (_, _) async => throw UnimplementedError(),
    isMac: false,
  ).main(['setup']);

  Map<String, String> snapshot() => {
    for (final f in project.root.listSync(recursive: true).whereType<File>())
      f.path: f.readAsStringSync(),
  };

  test('prepares an app, and running it again changes nothing', () async {
    expect(await setup(), 0, reason: said.join('\n'));
    final staging = (config!['flavors'] as Map)['staging'] as Map;
    expect(staging['app'], {'name': 'My App Staging'});
    expect(staging['android'], {'applicationId': 'com.example.app.staging'});
    expect(staging['ios'], {'bundleId': 'com.example.app.staging'});
    expect(config!['instructions'], isNot(contains(startsWith('flutter:'))));
    expect(project.file('flavorizr.yaml').existsSync(), isFalse);

    String read(String path) => project.file(path).readAsStringSync();
    expect(read('android/app/build.gradle.kts'), contains('from("flavor_guard.gradle.kts")'));
    expect(read('android/app/src/staging/res/values-ar-rEG/flavor_guard.xml'), contains('تجريبي مصر'));
    expect(read('ios/Flutter/stagingRelease.xcconfig'), contains('flavor_guard/staging.xcconfig'));
    expect(read('.gitignore'), contains('env/*.env'));
    expect(read('.vscode/tasks.json'), contains('prepare staging'));

    final xcode = read('ios/Runner.xcodeproj/project.pbxproj');
    final app = xcode.substring(xcode.indexOf('BBB'), xcode.indexOf('End PBXNativeTarget'));
    expect(app, contains('flavor_guard'));
    expect(xcode.substring(0, xcode.indexOf('BBB')), isNot(contains('flavor_guard')));

    final before = snapshot();
    expect(await setup(), 0);
    expect(snapshot(), before);
  });

  test('keeps Windows line endings', () async {
    write(project, 'ios/Runner.xcodeproj/project.pbxproj', pbxproj.replaceAll('\n', '\r\n'));
    write(project, '.gitignore', 'build/\r\n');
    expect(await setup(), 0, reason: said.join('\n'));
    for (final path in ['ios/Runner.xcodeproj/project.pbxproj', '.gitignore']) {
      final text = project.file(path).readAsStringSync();
      expect(text, contains('flavor_guard'));
      expect(text.replaceAll('\r\n', ''), isNot(contains('\n')), reason: path);
    }
  });

  test('an Xcode project it cannot change leaves the app alone', () async {
    write(project, 'ios/Runner.xcodeproj/project.pbxproj', 'other');
    final before = snapshot();
    expect(await setup(), 1);
    expect(snapshot(), before);
  });

  test('the user can say no', () async {
    final before = snapshot();
    expect(await setup('n'), 1);
    expect(snapshot(), before);
  });

  test('cleans up when flavorizr fails, and can be run again', () async {
    exitCode = 1;
    expect(await setup(), 1);
    expect(project.file('flavorizr.yaml').existsSync(), isFalse);
    write(project, 'android/app/flavorizr.gradle.kts', 'productFlavors');
    exitCode = 0;
    expect(await setup(), 0);
  });

  for (final (name, path, content) in [
    ('its own flavorizr.yaml', 'flavorizr.yaml', 'mine'),
    ('Android flavors', 'android/app/build.gradle.kts', 'productFlavors {}'),
    ('iOS flavors', 'ios/Runner.xcodeproj/project.pbxproj', 'name = "Release-staging";'),
  ]) {
    test('leaves an app with $name alone', () async {
      write(project, path, content);
      final before = snapshot();
      expect(await setup(), 1);
      expect(said.join(), contains('Apps that already have flavors'));
      expect(snapshot(), before);
    });
  }

  test('tells CocoaPods about the flavors, once', () async {
    write(project, 'ios/Podfile', "project 'Runner', {\n  'Debug' => :debug,\n}\n");
    expect(await setup(), 0);
    expect(await setup(), 0);
    expect(
      project.file('ios/Podfile').readAsStringSync(),
      "project 'Runner', {\n"
      "  'Debug-production' => :debug,\n"
      "  'Profile-production' => :release,\n"
      "  'Release-production' => :release,\n"
      "  'Debug-staging' => :debug,\n"
      "  'Profile-staging' => :release,\n"
      "  'Release-staging' => :release,\n"
      "  'Debug' => :debug,\n}\n",
    );
  });

  test('needs flutter_flavorizr', () async {
    final pubspec = project.file('pubspec.yaml');
    pubspec.writeAsStringSync(pubspec.readAsStringSync().replaceFirst('flutter_flavorizr', 'other'));
    expect(await setup(), 1);
    expect(said.join(), contains('flutter pub add --dev flutter_flavorizr'));
  });

  test('adds extra flavorizr options to its own', () async {
    write(project, 'flavor_guard.yaml', '${validYaml}flavorizr: { flavors: { staging: { android: { icon: a.png } } } }\n');
    expect(await setup(), 0);
    expect(((config!['flavors'] as Map)['staging'] as Map)['android'], {
      'applicationId': 'com.example.app.staging',
      'icon': 'a.png',
    });
  });

  test('keeps VS Code files that already exist', () async {
    write(project, '.vscode/launch.json', 'mine');
    expect(await setup(), 0);
    expect(project.file('.vscode/launch.json').readAsStringSync(), 'mine');
    expect(project.file('.vscode/tasks.json').existsSync(), isFalse);
  });

  test('connects Firebase files, which every environment needs', () async {
    write(project, 'firebase/production/google-services.json', '{}');
    expect(await setup(), 1);
    expect(said.join(), contains('firebase/staging/google-services.json was not found'));
    write(project, 'firebase/staging/google-services.json', '{}');
    expect(await setup(), 0);
    expect(config!['instructions'], contains('google:firebase'));
    expect(jsonEncode(config), contains('firebase/staging/google-services.json'));
    expect(jsonEncode(config), isNot(contains('GoogleService-Info')));
  });

  test('removes names of languages that were dropped', () async {
    expect(await setup(), 0);
    write(project, 'flavor_guard.yaml', validYaml.replaceAll(RegExp(', ar-EG: [^}]*'), ' '));
    expect(await setup(), 0, reason: said.join('\n'));
    expect(project.file('android/app/src/staging/res/values-ar-rEG/flavor_guard.xml').existsSync(), isFalse);
    expect(project.file('android/app/src/staging/res/values-ar/flavor_guard.xml').existsSync(), isTrue);
  });
}

void write(Project project, String path, String content) => project.file(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(content);
