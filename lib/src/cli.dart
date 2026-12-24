import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:yaml_edit/yaml_edit.dart';

import 'finished_file.dart';
import 'firebase_files.dart';
import 'project.dart';
import 'settings.dart';
import 'setup.dart';

/// Runs a program with the user's terminal, and returns its exit code.
typedef Run = Future<int> Function(String executable, List<String> arguments);

const usage = '''
Usage: dart run flavor_guard <command>

  setup                                Prepare Android, iOS and VS Code
  run <environment> <debug|release>    Start the app on a device
  build <environment> <debug|release>  Create an APK, AAB or IPA and check it
  prepare <environment>                Only write the generated files

Options:
  --platform android|ios    build: what to build for
  --output apk|aab|both     build: which Android file
  --device <id>             run: which device

Anything after -- is passed on to Flutter.''';

/// The user stopped, so nothing is wrong.
class Cancelled implements Exception {}

class Cli {
  Cli({
    required this.project,
    required this.ask,
    required this.say,
    required this.run,
    required this.capture,
    required this.isMac,
  });

  final Project project;

  /// Shows a question and returns the answer, or null when input is closed.
  final String? Function(String question) ask;
  final void Function(String line) say;
  final Run run;
  final Capture capture;
  final bool isMac;

  Future<int> main(List<String> arguments) async {
    final split = arguments.indexOf('--');
    final own = split < 0 ? arguments : arguments.sublist(0, split);
    final extra = split < 0 ? <String>[] : arguments.sublist(split + 1);
    final parser = ArgParser()
      ..addFlag('help', abbr: 'h', negatable: false)
      ..addOption('platform', allowed: ['android', 'ios'])
      ..addOption('output', allowed: ['apk', 'aab', 'both'])
      ..addOption('device');
    try {
      final options = parser.parse(own);
      if (options.flag('help') || options.rest.isEmpty) {
        say(usage);
        return options.flag('help') ? 0 : 64;
      }
      _checkExtra(extra);
      return await _command(options, extra);
    } on FormatException catch (e) {
      say('${e.message}\n\n$usage');
      return 64;
    } on SettingsError catch (e) {
      e.problems.forEach(_bad);
      say('  Nothing was built.');
      return 1;
    } on Cancelled {
      say('  Stopped. Nothing was built.');
      return 1;
    }
  }

  Future<int> _command(ArgResults options, List<String> extra) async {
    void only(String command, List<String> allowed, int arguments) {
      for (final name in options.options.where(
        (o) => options.wasParsed(o) && !allowed.contains(o),
      )) {
        throw FormatException('--$name cannot be used with $command');
      }
      if (options.rest.length != arguments + 1) {
        throw FormatException('$command has the wrong number of words');
      }
    }

    switch (options.rest.first) {
      case 'setup':
        only('setup', [], 0);
        return Setup(this).start();
      case 'prepare':
        only('prepare', [], 1);
        final settings = project.loadSettings();
        final environment = _environment(settings, options.rest[1]);
        project.prepare(
          settings,
          environment,
          _loadKeys(settings, environment, null),
        );
        _good('${environment.name} is ready');
        return 0;
      case 'run':
        only('run', ['device'], 2);
        return _run(options, extra);
      case 'build':
        only('build', ['platform', 'output'], 2);
        return _build(options, extra);
      case final other:
        throw FormatException('Unknown command: $other');
    }
  }

  Future<int> _run(ArgResults options, List<String> extra) async {
    final settings = project.loadSettings();
    final environment = _environment(settings, options.rest[1]);
    final mode = _mode(options.rest[2]);
    final device = await _device(options.option('device'));
    final platform = device.platform;
    final keys = _loadKeys(settings, environment, platform);

    _summary(settings, environment, mode, platform, keys);
    _line('Device', device.name);
    project.prepare(settings, environment, keys);
    return _flutter([
      'run',
      '-d',
      device.id,
      ..._flavorArguments(environment, mode),
      ...extra,
    ]);
  }

  Future<int> _build(ArgResults options, List<String> extra) async {
    final settings = project.loadSettings();
    final environment = _environment(settings, options.rest[1]);
    final mode = _mode(options.rest[2]);
    final release = mode == 'release';
    if (release && environment.isProduction) await _checkBranch(settings);

    final platform = AppPlatform.values.byName(
      options.option('platform') ?? _choose('Platform', ['android', 'ios']),
    );
    final ios = platform == AppPlatform.ios;
    if (ios && options.option('output') != null) {
      throw const FormatException('--output is only for Android');
    }
    if (ios && !isMac) throw SettingsError(['iOS can only be built on a Mac']);
    final output = ios
        ? 'ipa'
        : options.option('output') ?? _choose('Output', ['apk', 'aab', 'both']);

    final keys = _loadKeys(settings, environment, platform);
    _summary(settings, environment, mode, platform, keys);

    final pubspec = project.file('pubspec.yaml');
    final current = _Version.parse('${project.loadPubspec()['version']}');
    _line('Current', '$current');
    say('');
    final version = release ? _askVersion(current) : current;
    _confirm(release && environment.isProduction);

    final packed = project.prepare(settings, environment, keys);
    final expected = Expected(
      appId: environment.appId(platform),
      version: version.name,
      buildNumber: version.build?.toString(),
      packed: release ? packed : null,
      firebaseProject: settings.skipChecks.contains('firebase')
          ? null
          : environment.firebaseProject,
      forbidden: forbiddenText(settings, environment),
    );

    final ready = <String>[];
    for (final kind in output == 'both' ? ['apk', 'aab'] : [output]) {
      final started = DateTime.now();
      final code = await _flutter([
        'build',
        kind == 'aab' ? 'appbundle' : kind,
        ..._flavorArguments(environment, mode),
        if (release) ...[
          '--build-name=${version.name}',
          '--build-number=${version.build}',
        ],
        ...extra,
      ]);
      if (code != 0) {
        _bad('Flutter could not build the $kind. pubspec.yaml was not changed.');
        return code;
      }
      final files = _outputs(kind, environment.name, mode, started);
      say('');
      if (files.isEmpty) {
        _bad('Flutter finished, but no new $kind was found');
        return 1;
      }
      final problems = await checkFinishedFile(
        files.first as File,
        expected,
        project: project,
        capture: capture,
      );
      if (problems.isNotEmpty) {
        problems.forEach(_bad);
        for (final file in files) {
          _reject(file);
        }
        return 1;
      }
      ready.add(_relative(files.first));
    }

    _good('App ID     ${expected.appId}');
    _good('Version    $version');
    if (release) _good('Settings   ${environment.name} only');
    if (release && version != current) {
      final editor = YamlEditor(pubspec.readAsStringSync())
        ..update(['version'], version.pubspec);
      pubspec.writeAsStringSync('$editor');
      _good('pubspec.yaml is now ${version.pubspec}');
    }
    for (final path in ready) {
      say('  Ready: $path');
    }
    return 0;
  }

  /// Loads the keys after checking everything else, to list all problems.
  Map<String, String> _loadKeys(
    Settings settings,
    Environment environment,
    AppPlatform? platform,
  ) {
    final problems = [
      ...project.checkImages(environment),
      if (platform != null)
        ...checkFirebase(project, settings, environment, platform),
    ];
    var keys = <String, String>{};
    try {
      keys = project.loadKeys(settings, environment);
    } on SettingsError catch (e) {
      problems.addAll(e.problems);
    }
    if (problems.isNotEmpty) throw SettingsError(problems);
    return keys;
  }

  Future<void> _checkBranch(Settings settings) async {
    final wanted = settings.productionBranch;
    if (wanted == null) return;
    final result = await capture('git', ['branch', '--show-current']);
    final branch = '${result.stdout}'.trim();
    if (result.exitCode != 0 || branch != wanted) {
      throw SettingsError([
        'Production releases need the branch $wanted. '
            'You are on ${branch.isEmpty ? 'no branch' : branch}',
      ]);
    }
  }

  void _summary(
    Settings settings,
    Environment environment,
    String mode,
    AppPlatform platform,
    Map<String, String> keys,
  ) {
    String pairs(Map<String, String> map) =>
        map.entries.map((e) => '${e.key}: ${e.value}').join(' | ');
    final names = environment.appNames;
    say('');
    _line('Environment', '${environment.name} ($mode)');
    _line(
      'App name',
      [
        names['default'],
        for (final e in names.entries)
          if (e.key != 'default') '${e.key}: ${e.value}',
      ].join(' | '),
    );
    _line('App ID', environment.appId(platform));
    _line('Server', environment.baseUrl);
    if (environment.images.isNotEmpty) {
      _line('Images', pairs(environment.images));
    }
    if (environment.colors.isNotEmpty) {
      _line('Colors', pairs(environment.colors));
    }
    if (keys.isNotEmpty) _line('Keys', '${keys.keys.join(', ')} (values hidden)');
    if (environment.firebaseProject case final project?) {
      _line('Firebase', project);
    }
    if (settings.skipChecks.isNotEmpty) {
      _line('NOT CHECKED', settings.skipChecks.join(', '));
    }
  }

  _Version _askVersion(_Version current) {
    final next = current.next;
    String name;
    do {
      name = _answer('New version [${next.name}]: ', next.name);
    } while (!_try(_Version.isName(name), 'Use three numbers, like 1.2.3'));
    while (true) {
      final text = _answer('New build number [${next.build}]: ', '${next.build}');
      final build = int.tryParse(text);
      if (_try(build != null && build > 0, 'Use a whole number') &&
          _try(
            build! >= (current.build ?? 0),
            'It cannot be lower than ${current.build}',
          )) {
        return _Version(name, build);
      }
    }
  }

  bool _try(bool ok, String problem) {
    if (!ok) _bad(problem);
    return ok;
  }

  void _confirm(bool production) {
    if (production) {
      if (_answer('Type PRODUCTION to continue: ', '') != 'PRODUCTION') {
        throw Cancelled();
      }
    } else {
      confirm('Continue? [y/N]: ');
    }
  }

  void confirm(String question) {
    if (!{'y', 'yes'}.contains(_answer(question, 'n').toLowerCase())) {
      throw Cancelled();
    }
  }

  String _answer(String question, String fallback) {
    final answer = ask('  $question');
    if (answer == null) throw Cancelled();
    return answer.trim().isEmpty ? fallback : answer.trim();
  }

  String _choose(String what, List<String> choices) {
    while (true) {
      final answer = _answer('$what [${choices.join('/')}]: ', '');
      if (_try(choices.contains(answer), 'Type one of: ${choices.join(', ')}')) {
        return answer;
      }
    }
  }

  Future<_Device> _device(String? id) async {
    final [executable, ...arguments] = [
      ...toolPrefix,
      'flutter',
      'devices',
      '--machine',
    ];
    final result = await capture(executable, arguments);
    final text = '${result.stdout}';
    // Flutter may print notices around the list.
    final start = text.indexOf('['), end = text.lastIndexOf(']');
    final devices = [
      if (start >= 0 && end > start)
        for (final d in jsonDecode(text.substring(start, end + 1)) as List)
          if (_Device.platformOf('${d['targetPlatform']}') case final platform?)
            _Device('${d['id']}', '${d['name']}', platform),
    ];
    if (id != null) {
      return devices.where((d) => d.id == id).firstOrNull ??
          (throw SettingsError(['No Android or iOS device has the ID $id']));
    }
    if (devices.isEmpty) {
      throw SettingsError(['No Android or iOS device is connected']);
    }
    if (devices.length == 1) return devices.first;
    for (final (i, device) in devices.indexed) {
      say('  ${i + 1}. ${device.name} (${device.id})');
    }
    final choices = [for (var i = 1; i <= devices.length; i++) '$i'];
    return devices[int.parse(_choose('Device', choices)) - 1];
  }

  /// Every copy of the file a build made, with the one to use first.
  List<FileSystemEntity> _outputs(
    String kind,
    String name,
    String mode,
    DateTime started,
  ) {
    const outputs = 'build/app/outputs';
    if (kind != 'ipa') {
      final variant = '$name${mode[0].toUpperCase()}${mode.substring(1)}';
      return [
        if (kind == 'apk') ...[
          project.file('$outputs/flutter-apk/app-$name-$mode.apk'),
          project.file('$outputs/apk/$name/$mode/app-$name-$mode.apk'),
        ] else
          project.file('$outputs/bundle/$variant/app-$name-$mode.aab'),
      ].where((f) => f.existsSync()).toList();
    }
    // The IPA is named after the app, so older ones may be next to it.
    List<FileSystemEntity> newest(String folder, String extension) {
      final directory = project.directory(folder);
      if (!directory.existsSync()) return [];
      final since = started.subtract(const Duration(seconds: 2));
      return directory
          .listSync()
          .where((f) => f.path.endsWith(extension))
          .where((f) => f.statSync().modified.isAfter(since))
          .toList();
    }

    final ipas = newest('build/ios/ipa', '.ipa');
    if (ipas.isEmpty) return [];
    return [...ipas, ...newest('build/ios/archive', '.xcarchive')];
  }

  void _reject(FileSystemEntity file) {
    final target = '${file.path}.DO_NOT_SHIP';
    if (FileSystemEntity.isDirectorySync(target)) {
      Directory(target).deleteSync(recursive: true);
    }
    file.renameSync(target);
    say('  DO NOT SHIP. Renamed to ${_relative(File(target))}');
  }

  List<String> _flavorArguments(Environment environment, String mode) => [
    '--$mode',
    '--flavor',
    environment.name,
    '--dart-define-from-file=${Project.definesPath(environment.name)}',
  ];

  Future<int> _flutter(List<String> arguments) {
    final [executable, ...rest] = [...toolPrefix, 'flutter', ...arguments];
    say('  > ${[executable, ...rest].join(' ')}');
    return run(executable, rest);
  }

  /// `fvm` for apps that pin their Flutter version.
  List<String> get toolPrefix => [
    if (project.file('.fvmrc').existsSync() ||
        project.file('.fvm/fvm_config.json').existsSync())
      'fvm',
  ];

  Environment _environment(Settings settings, String name) =>
      settings.environments[name] ??
      (throw FormatException(
        'Unknown environment: $name. '
        'Use one of: ${settings.environments.keys.join(', ')}',
      ));

  String _mode(String mode) => {'debug', 'release'}.contains(mode)
      ? mode
      : throw FormatException('Use debug or release, not $mode');

  void _checkExtra(List<String> extra) {
    const taken = {
      '--flavor',
      '--debug',
      '--release',
      '--profile',
      '--build-name',
      '--build-number',
      '--dart-define-from-file',
      '--split-per-abi',
      '--device-id',
    };
    for (final argument in extra) {
      if (taken.contains(argument.split('=').first) ||
          RegExp('^-d').hasMatch(argument) ||
          argument.contains('FLAVOR_GUARD')) {
        throw FormatException(
          '${argument.split('=').first} cannot be passed on, '
          'because flavor_guard sets or checks it',
        );
      }
    }
  }

  String _relative(FileSystemEntity file) =>
      file.path.replaceAll(r'\', '/').replaceFirst(
        '${project.root.path.replaceAll(r'\', '/')}/',
        '',
      );

  void _line(String label, String value) => say('  ${label.padRight(13)} $value');
  void _good(String text) => say('  ✓ $text');
  void _bad(String text) => say('  ✗ $text');
}

class _Device {
  _Device(this.id, this.name, this.platform);

  final String id;
  final String name;
  final AppPlatform platform;

  static AppPlatform? platformOf(String target) => target.startsWith('android')
      ? AppPlatform.android
      : target.startsWith('ios')
      ? AppPlatform.ios
      : null;
}

class _Version {
  _Version(this.name, this.build);

  final String name;
  final int? build;

  static bool isName(String text) => RegExp(r'^\d+\.\d+\.\d+$').hasMatch(text);

  static _Version parse(String text) {
    final match = RegExp(r'^(\d+\.\d+\.\d+)(?:\+(\d+))?$').firstMatch(text);
    if (match == null) {
      throw SettingsError([
        'version in pubspec.yaml must look like 1.2.3+4, not $text',
      ]);
    }
    return _Version(match[1]!, int.tryParse(match[2] ?? ''));
  }

  _Version get next {
    final parts = name.split('.');
    return _Version(
      '${parts[0]}.${parts[1]}.${int.parse(parts[2]) + 1}',
      (build ?? 0) + 1,
    );
  }

  String get pubspec => build == null ? name : '$name+$build';

  @override
  bool operator ==(Object other) =>
      other is _Version && other.pubspec == pubspec;

  @override
  int get hashCode => pubspec.hashCode;

  @override
  String toString() => build == null ? name : '$name ($build)';
}
