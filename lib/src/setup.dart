import 'dart:convert';
import 'dart:io';

import 'cli.dart';
import 'firebase_files.dart';
import 'project.dart';
import 'settings.dart';

const _namesPhase = 'App names (flavor_guard)';
const _namesPhaseId = 'F1A601D00000000000000001';

/// Prepares the native projects with flutter_flavorizr.
class Setup {
  Setup(this.cli);

  final Cli cli;

  Project get project => cli.project;

  Future<int> start() async {
    final settings = project.loadSettings();
    final android = project.directory('android').existsSync();
    final ios = project.directory('ios').existsSync();
    _checkCanStart(settings);

    final locales = settings.environments['production']!.appNames.keys;
    cli.say('');
    cli.say('  Environments   ${settings.environments.keys.join(', ')}');
    cli.say('  Will change    ${[
      if (android) 'android/',
      if (ios) 'ios/',
      '.gitignore',
      Project.environmentsPath,
      if (!_hasVsCode) '.vscode/',
    ].join(', ')}');
    cli.confirm('Continue? [y/N]: ');

    // Written first: it marks the flavors as ours if a later step fails.
    if (ios) _addNamesScript(settings);
    if (android) _addGradleScript();
    if (!await _runFlavorizr(settings, android: android, ios: ios)) return 1;
    if (android) _writeAndroidNames(settings);
    if (ios) {
      _includeNativeKeys(settings);
      _addPodfileFlavors(settings);
    }
    _ignore([
      '.dart_tool/',
      'env/*.env',
      'ios/Flutter/flavor_guard/',
      // Each iOS build replaces this copy.
      if (_hasFirebase(settings, AppPlatform.ios))
        'ios/Runner/GoogleService-Info.plist',
    ]);

    cli.say('');
    cli.say('  ✓ Native flavors (flutter_flavorizr)');
    project.writeEnvironments(settings);
    cli.say('  ✓ App names: ${locales.join(', ')}');
    if (settings.nativeKeys.isNotEmpty) {
      cli.say('  ✓ Native keys: ${settings.nativeKeys.join(', ')}');
    }
    if (AppPlatform.values.any((p) => _hasFirebase(settings, p))) {
      cli.say('  ✓ Firebase files');
    }
    if (_hasVsCode) {
      cli.say('  - VS Code files already exist. The README shows what to add');
    } else {
      _writeVsCode(settings);
      cli.say('  ✓ VS Code buttons');
    }
    cli.say('  Review the changes in git before committing.');
    return 0;
  }

  File? _firstFile(List<String> paths) =>
      paths.map(project.file).where((f) => f.existsSync()).firstOrNull;

  File? get _gradle => _firstFile([
    'android/app/build.gradle.kts',
    'android/app/build.gradle',
  ]);

  void _checkCanStart(Settings settings) {
    final problems = checkFirebaseFolder(project, settings);
    if (_firstFile(['flavorizr.yaml', 'flavorizr.yml']) != null) {
      problems.add(
        'This app has its own flavorizr.yaml, so setup leaves it alone. '
        'See "Apps that already have flavors" in the README',
      );
    }
    if (project.directory('android').existsSync() && _gradle == null) {
      problems.add('android/app has no build.gradle');
    }
    final ours = _firstFile([
      'android/app/flavor_guard.gradle.kts',
      'android/app/flavor_guard.gradle',
      'ios/Flutter/flavor_guard_names.sh',
    ]);
    final xcode = project.file('ios/Runner.xcodeproj/project.pbxproj');
    final hasFlavors =
        (_gradle?.readAsStringSync().contains('productFlavors') ?? false) ||
        _firstFile([
              'android/app/flavorizr.gradle.kts',
              'android/app/flavorizr.gradle',
            ]) !=
            null ||
        (xcode.existsSync() &&
            xcode.readAsStringSync().contains(RegExp('name = "?Release-')));
    if (ours == null && hasFlavors) {
      problems.add(
        'This app already has flavors, so setup leaves them alone. '
        'See "Apps that already have flavors" in the README',
      );
    }
    final dev = project.loadPubspec()['dev_dependencies'];
    if (dev is! Map || !dev.containsKey('flutter_flavorizr')) {
      problems.add(
        'setup needs flutter_flavorizr. '
        'Run: flutter pub add --dev flutter_flavorizr',
      );
    }
    if (settings.flavorizr['flavors'] case final Map flavors) {
      final hasFolder = AppPlatform.values.any((p) => _hasFirebase(settings, p));
      final sets = flavors.values.any(
        (f) =>
            f is Map &&
            [f['android'], f['ios']].any((p) => p is Map && p['firebase'] != null),
      );
      if (hasFolder && sets) {
        problems.add('Use the firebase/ folder or flavorizr options, not both');
      }
    }
    if (problems.isNotEmpty) throw SettingsError(problems);
  }

  bool _hasFirebase(Settings settings, AppPlatform platform) => project
      .file(firebaseFiles(settings.environments.keys.first)[platform]!.$1)
      .existsSync();

  void _addGradleScript() {
    final gradle = _gradle!;
    final kotlin = gradle.path.endsWith('.kts');
    final name = 'flavor_guard.gradle${kotlin ? '.kts' : ''}';
    project
        .file('android/app/$name')
        .writeAsStringSync(kotlin ? _kotlinScript : _groovyScript);
    final apply = kotlin ? 'apply { from("$name") }' : 'apply from: "$name"';
    _edit(
      gradle,
      (text) =>
          text.contains(apply) ? text : '${text.trimRight()}\n\n$apply\n',
    );
  }

  Future<bool> _runFlavorizr(
    Settings settings, {
    required bool android,
    required bool ios,
  }) async {
    final androidFirebase = _hasFirebase(settings, AppPlatform.android);
    final iosFirebase = _hasFirebase(settings, AppPlatform.ios);
    final config = <String, Object?>{
      'app': {
        'android': {'flavorDimensions': 'environment'},
      },
      'instructions': [
        if (android) ...[
          'android:androidManifest',
          'android:flavorizrGradle',
          'android:buildGradle',
        ],
        if (ios) ...[
          'ios:xcconfig',
          'ios:buildTargets',
          'ios:schema',
          'ios:plist',
        ],
        if (androidFirebase || iosFirebase) 'google:firebase',
      ],
      'flavors': {
        for (final e in settings.environments.values)
          e.name: {
            'app': {'name': e.appNames['default']},
            if (android)
              'android': {
                'applicationId': e.androidId,
                if (androidFirebase)
                  'firebase': {
                    'config': firebaseFiles(e.name)[AppPlatform.android]!.$1,
                  },
              },
            if (ios)
              'ios': {
                'bundleId': e.iosId,
                if (iosFirebase)
                  'firebase': {
                    'config': firebaseFiles(e.name)[AppPlatform.ios]!.$1,
                  },
              },
          },
      },
    };
    // flavorizr reads no other file name. JSON is valid YAML.
    final file = project.file('flavorizr.yaml')
      ..writeAsStringSync(jsonEncode(_merge(config, settings.flavorizr)));
    try {
      final [executable, ...arguments] = [
        ...cli.toolPrefix,
        'dart',
        'run',
        'flutter_flavorizr',
        '-f',
      ];
      final code = await cli.run(executable, arguments);
      if (code != 0) {
        cli.say('  ✗ flutter_flavorizr failed. Fix the problem above and run setup again.');
      }
      return code == 0;
    } finally {
      file.deleteSync();
    }
  }

  void _writeAndroidNames(Settings settings) {
    for (final e in settings.environments.values) {
      final res = project.directory('android/app/src/${e.name}/res');
      if (res.existsSync()) {
        // Languages that were removed from the settings.
        for (final folder in res.listSync().whereType<Directory>()) {
          final old = File('${folder.path}/flavor_guard.xml');
          if (old.existsSync()) old.deleteSync();
        }
      }
      e.appNames.forEach((locale, name) {
        if (locale == 'default') return;
        final folder = 'values-${locale.replaceFirst('-', '-r')}';
        File('${res.path}/$folder/flavor_guard.xml')
          ..createSync(recursive: true)
          ..writeAsStringSync('''
<?xml version="1.0" encoding="utf-8"?>
<!-- Written by flavor_guard setup. -->
<resources xmlns:tools="http://schemas.android.com/tools">
    <!-- The default name is in flavorizr's Gradle file, where lint cannot see it. -->
    <string name="app_name" tools:ignore="ExtraTranslation">${const HtmlEscape(HtmlEscapeMode.element).convert(name)}</string>
</resources>
''');
      });
    }
  }

  void _addNamesScript(Settings settings) {
    _edit(
      project.file('ios/Runner.xcodeproj/project.pbxproj'),
      _addXcodePhase,
    );
    final cases = StringBuffer();
    for (final e in settings.environments.values) {
      cases.writeln('  *-${e.name})');
      cases.writeln("    DEFAULT_NAME='${e.appNames['default']}'");
      cases.writeln("    LOCALES='${e.appNames.keys.where((l) => l != 'default').join(' ')}'");
      cases.writeln('    ;;');
    }
    final names = StringBuffer();
    for (final e in settings.environments.values) {
      e.appNames.forEach((locale, name) {
        if (locale != 'default') {
          names.writeln("    *-${e.name}:$locale) echo '$name' ;;");
        }
      });
    }
    project.file('ios/Flutter/flavor_guard_names.sh')
      ..createSync(recursive: true)
      ..writeAsStringSync('''
#!/bin/sh
# Written by flavor_guard setup. Sets the app name for each language.
set -e

case "\$CONFIGURATION" in
$cases  *) exit 0 ;;
esac

name_for() {
  case "\$CONFIGURATION:\$1" in
$names    *) echo "\$DEFAULT_NAME" ;;
  esac
}

# Changes only the name, and keeps other translated texts in the file.
set_name() {
  /usr/bin/plutil -convert binary1 "\$1"
  /usr/bin/plutil -replace CFBundleDisplayName -string "\$2" "\$1"
  /usr/bin/plutil -replace CFBundleName -string "\$2" "\$1"
}

APP="\$TARGET_BUILD_DIR/\$UNLOCALIZED_RESOURCES_FOLDER_PATH"
for locale in \$LOCALES; do
  file="\$APP/\$locale.lproj/InfoPlist.strings"
  mkdir -p "\$APP/\$locale.lproj"
  [ -f "\$file" ] || echo '{}' > "\$file"
done
for file in "\$APP"/*.lproj/InfoPlist.strings; do
  [ -f "\$file" ] || continue
  set_name "\$file" "\$(name_for "\$(basename "\$(dirname "\$file")" .lproj)")"
done
''');
  }

  static String _addXcodePhase(String source) {
    if (source.contains(_namesPhaseId)) return source;
    const section = '/* Begin PBXShellScriptBuildPhase section */\n';
    final target = RegExp(r'isa = PBXNativeTarget;[\s\S]*?\n\t\t\};')
        .allMatches(source)
        .map((m) => m[0]!)
        .where((t) => t.contains('com.apple.product-type.application"'))
        .firstOrNull;
    final phases = RegExp(
      r'buildPhases = \([\s\S]*?(?=\n\t\t\t\);)',
    ).firstMatch(target ?? '')?[0];
    if (!source.contains(section) || phases == null) {
      throw SettingsError([
        'ios/Runner.xcodeproj has a layout setup cannot change',
      ]);
    }
    return source
        .replaceFirst(
          target!,
          target.replaceFirst(
            phases,
            '$phases\n\t\t\t\t$_namesPhaseId /* $_namesPhase */,',
          ),
        )
        .replaceFirst(section, '$section$_xcodePhase');
  }

  void _includeNativeKeys(Settings settings) {
    for (final name in settings.environments.keys) {
      for (final mode in ['Debug', 'Profile', 'Release']) {
        final file = project.file('ios/Flutter/$name$mode.xcconfig');
        if (!file.existsSync()) continue;
        final include = '#include? "flavor_guard/$name.xcconfig"';
        _edit(
          file,
          (text) =>
              text.contains(include)
                  ? text
                  : '${text.trimRight()}\n$include\n',
        );
      }
    }
  }

  /// Without this, CocoaPods compiles plugins as release in debug builds.
  void _addPodfileFlavors(Settings settings) {
    final podfile = project.file('ios/Podfile');
    // Flutter creates it on a Mac, and only if a plugin needs CocoaPods.
    if (!podfile.existsSync()) return;
    const start = "project 'Runner', {\n";
    _edit(podfile, (text) {
      if (!text.contains(start)) {
        cli.say('  ! ios/Podfile: add the flavors yourself, see the README');
        return text;
      }
      final lines = [
        for (final name in settings.environments.keys)
          for (final mode in ['Debug', 'Profile', 'Release'])
            if (!text.contains("'$mode-$name'"))
              "  '$mode-$name' => :${mode == 'Debug' ? 'debug' : 'release'},\n",
      ];
      return text.replaceFirst(start, '$start${lines.join()}');
    });
  }

  void _ignore(List<String> entries) {
    final file = project.file('.gitignore');
    if (!file.existsSync()) file.createSync();
    _edit(file, (text) {
      final lines = text.split('\n').map((l) => l.trim()).toSet();
      final missing = entries.where((e) => !lines.contains(e));
      if (missing.isEmpty) return text;
      return '${text.isEmpty ? '' : '${text.trimRight()}\n\n'}'
          '# flavor_guard\n${missing.join('\n')}\n';
    });
  }

  /// Changes a file, keeping Windows line endings if it has them.
  static void _edit(File file, String Function(String text) change) {
    final source = file.readAsStringSync();
    final text = source.replaceAll('\r\n', '\n');
    final changed = change(text);
    if (changed == text) return;
    file.writeAsStringSync(
      source.contains('\r\n') ? changed.replaceAll('\n', '\r\n') : changed,
    );
  }

  bool get _hasVsCode =>
      _firstFile(['.vscode/launch.json', '.vscode/tasks.json']) != null;

  void _writeVsCode(Settings settings) {
    void write(String name, Object json) => project.file('.vscode/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(json)}\n');
    final names = settings.environments.keys;
    write('launch.json', {
      'version': '0.2.0',
      'configurations': [
        for (final name in names)
          {
            'name': '$name debug',
            'type': 'dart',
            'request': 'launch',
            'flutterMode': 'debug',
            'preLaunchTask': 'flavor_guard: $name',
            'args': [
              '--flavor',
              name,
              '--dart-define-from-file=${Project.definesPath(name)}',
            ],
          },
      ],
    });
    write('tasks.json', {
      'version': '2.0.0',
      'tasks': [
        for (final name in names)
          {
            'label': 'flavor_guard: $name',
            'type': 'shell',
            'command': [
              ...cli.toolPrefix,
              'dart run flavor_guard prepare $name',
            ].join(' '),
            'problemMatcher': <String>[],
          },
      ],
    });
  }
}

/// Adds [extra] to [base]; where both have a plain value, [extra] wins.
Map<String, Object?> _merge(Map<String, Object?> base, Map<String, Object?> extra) => {
  ...base,
  for (final MapEntry(:key, :value) in extra.entries)
    key: switch ((base[key], value)) {
      (final Map a, final Map b) => _merge(a.cast(), b.cast()),
      _ => value,
    },
};

const _kotlinScript = r'''
// Written by flavor_guard setup. Makes native keys available as ${NAME} in
// AndroidManifest.xml. `flavor_guard` writes the files this reads.
import com.android.build.gradle.AppExtension

project.extensions.getByType(AppExtension::class.java).productFlavors.all {
    val keys = rootProject.file("../.dart_tool/flavor_guard/$name.native.json")
    if (keys.exists()) {
        (groovy.json.JsonSlurper().parse(keys, "UTF-8") as Map<*, *>).forEach { (key, value) ->
            manifestPlaceholders[key.toString()] = value.toString()
        }
    }
}
''';

const _groovyScript = r'''
// Written by flavor_guard setup. Makes native keys available as ${NAME} in
// AndroidManifest.xml. `flavor_guard` writes the files this reads.
android.productFlavors.all { flavor ->
    def keys = rootProject.file("../.dart_tool/flavor_guard/${flavor.name}.native.json")
    if (keys.exists()) {
        new groovy.json.JsonSlurper().parse(keys, "UTF-8").each { key, value ->
            flavor.manifestPlaceholders[key] = value
        }
    }
}
''';

const _xcodePhase = '''
\t\t$_namesPhaseId /* $_namesPhase */ = {
\t\t\tisa = PBXShellScriptBuildPhase;
\t\t\talwaysOutOfDate = 1;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\tinputPaths = (
\t\t\t);
\t\t\tname = "$_namesPhase";
\t\t\toutputPaths = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t\tshellPath = /bin/sh;
\t\t\tshellScript = "/bin/sh \\"\$SRCROOT/Flutter/flavor_guard_names.sh\\"\\n";
\t\t};
''';
