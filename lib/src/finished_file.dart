import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import 'project.dart';
import 'settings.dart';

/// Runs a program and returns what it printed.
typedef Capture =
    Future<ProcessResult> Function(String executable, List<String> arguments);

/// What a finished file must contain.
class Expected {
  Expected({
    required this.appId,
    required this.version,
    required this.buildNumber,
    this.packed,
    this.firebaseProject,
    this.forbidden = const {},
  });

  final String appId;
  final String version;

  /// Null when `pubspec.yaml` has none and Flutter picks one.
  final String? buildNumber;

  /// Null for debug files, which hold Dart code in another form.
  final String? packed;

  /// Only checked in an IPA; Android's file is checked before building.
  final String? firebaseProject;

  /// Text that may not be in the Dart code, with what it is.
  final Map<String, String> forbidden;
}

/// Opens a finished APK, AAB or IPA and lists what is wrong with it.
Future<List<String>> checkFinishedFile(
  File file,
  Expected expected, {
  required Project project,
  required Capture capture,
}) async {
  if (!file.existsSync()) return ['${file.path} was not created'];
  final input = InputFileStream(file.path);
  try {
    final archive = ZipDecoder().decodeStream(input);
    if (archive.isEmpty) return ['${file.path} cannot be opened'];
    final problems = <String>[];

    final _Info info;
    if (file.path.endsWith('.apk')) {
      info = await _readApk(file, project, capture);
    } else if (file.path.endsWith('.aab')) {
      info = _readAab(archive);
    } else {
      info = await _readIpa(archive, capture);
    }
    void same(String what, String? found, String wanted) {
      if (found != wanted) problems.add('$what is $found, expected $wanted');
    }

    same('App ID', info.id, expected.appId);
    same('Version', info.version, expected.version);
    if (expected.buildNumber case final number?) {
      same('Build number', info.buildNumber, number);
    }
    if (expected.firebaseProject case final project?
        when info.firebaseProject != null) {
      same('Firebase project', info.firebaseProject, project);
    }
    if (expected.packed case final packed?) {
      problems.addAll(_checkDartCode(archive, packed, expected.forbidden));
    }
    return problems;
  } on _Unreadable catch (e) {
    return [e.message];
  } catch (e) {
    // Never let a file through that could not be checked.
    return ['${file.path} could not be checked: $e'];
  } finally {
    input.closeSync();
  }
}

class _Info {
  _Info(this.id, this.version, this.buildNumber, [this.firebaseProject]);

  final String? id;
  final String? version;
  final String? buildNumber;
  final String? firebaseProject;
}

class _Unreadable implements Exception {
  _Unreadable(this.message);
  final String message;
}

final _dartCode = RegExp(
  r'^((base/)?lib/[^/]+/libapp\.so|Payload/[^/]+\.app/Frameworks/App\.framework/App)$',
);

List<String> _checkDartCode(
  Archive archive,
  String packed,
  Map<String, String> forbidden,
) {
  final files = archive.files.where((f) => _dartCode.hasMatch(f.name));
  if (files.isEmpty) return ['No compiled Dart code was found in the file'];
  final problems = <String>{};
  for (final file in files) {
    final code = latin1.decode(file.readBytes()!);
    if (!code.contains(packed)) {
      problems.add('The settings in the file are not the ones shown above');
    }
    forbidden.forEach((text, what) {
      if (code.contains(text)) problems.add('The Dart code contains $what: $text');
    });
  }
  return problems.toList();
}

Future<_Info> _readApk(File file, Project project, Capture capture) async {
  final result = await capture(_findAapt2(project), [
    'dump',
    'badging',
    file.path,
  ]);
  final match = RegExp(
    r"package: name='([^']*)' versionCode='([^']*)' versionName='([^']*)'",
  ).firstMatch('${result.stdout}');
  if (match == null) throw _Unreadable('aapt2 could not read ${file.path}');
  return _Info(match[1], match[3], match[2]);
}

String _findAapt2(Project project) {
  final properties = project.file('android/local.properties');
  final text = properties.existsSync() ? properties.readAsStringSync() : '';
  final line = RegExp(
    r'^sdk\.dir=(.*)$',
    multiLine: true,
  ).firstMatch(text)?.group(1)?.trim();
  // The file escapes backslashes and colons.
  final sdk =
      line?.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!) ??
      Platform.environment['ANDROID_HOME'];
  final tools = Directory('$sdk/build-tools');
  final name = Platform.isWindows ? 'aapt2.exe' : 'aapt2';
  if (sdk != null && tools.existsSync()) {
    final found =
        tools
            .listSync()
            .map((d) => File('${d.path}/$name'))
            .where((f) => f.existsSync())
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    if (found.isNotEmpty) return found.last.path;
  }
  throw _Unreadable(
    'aapt2 was not found in the Android SDK, so the APK cannot be checked. '
    'Install Android SDK Build-Tools',
  );
}

_Info _readAab(Archive archive) {
  final manifest = archive.find('base/manifest/AndroidManifest.xml');
  if (manifest == null) throw _Unreadable('The AAB has no manifest');
  final bytes = manifest.readBytes()!;
  return _Info(
    _protoAttribute(bytes, 'package'),
    _protoAttribute(bytes, 'versionName'),
    _protoAttribute(bytes, 'versionCode'),
  );
}

/// Reads the first attribute called [name] from a compiled AAB manifest.
///
/// Each one is stored as: tag 0x12, length, name, tag 0x1a, length, value.
/// The manifest element's own attributes come before those of its children.
String? _protoAttribute(Uint8List bytes, String name) {
  final start = '\x12${String.fromCharCode(name.length)}$name\x1a';
  var at = latin1.decode(bytes).indexOf(start);
  if (at < 0) return null;
  at += start.length;
  var length = 0;
  for (var shift = 0; ; shift += 7) {
    final byte = bytes[at++];
    length |= (byte & 0x7f) << shift;
    if (byte < 0x80) break;
  }
  return utf8.decode(bytes.sublist(at, at + length));
}

Future<_Info> _readIpa(Archive archive, Capture capture) async {
  Future<String?> read(RegExp path, String key) async {
    final entry = archive.files.where((f) => path.hasMatch(f.name)).firstOrNull;
    if (entry == null) return null;
    final temp = Directory.systemTemp.createTempSync('flavor_guard');
    try {
      final plist = File('${temp.path}/file.plist')
        ..writeAsBytesSync(entry.readBytes()!);
      final result = await capture('/usr/libexec/PlistBuddy', [
        '-c',
        'Print :$key',
        plist.path,
      ]);
      return result.exitCode == 0 ? '${result.stdout}'.trim() : null;
    } finally {
      temp.deleteSync(recursive: true);
    }
  }

  final info = RegExp(r'^Payload/[^/]+\.app/Info\.plist$');
  return _Info(
    await read(info, 'CFBundleIdentifier'),
    await read(info, 'CFBundleShortVersionString'),
    await read(info, 'CFBundleVersion'),
    await read(
      RegExp(r'^Payload/[^/]+\.app/GoogleService-Info\.plist$'),
      'PROJECT_ID',
    ),
  );
}

/// Text that would show another environment is used in a production app.
///
/// shortcut: another environment's URL that is part of production's own URL
/// cannot be told apart, so it is not searched for.
Map<String, String> forbiddenText(Settings settings, Environment own) {
  if (!own.isProduction) return {};
  final result = <String, String>{};
  for (final other in settings.environments.values) {
    if (other.name == own.name) continue;
    final uri = Uri.parse(other.baseUrl);
    final url = other.baseUrl
        .replaceFirst(RegExp('^https?://'), '')
        .replaceFirst(RegExp(r'/+$'), '');
    // Dart's own libraries contain these.
    final local = uri.host == 'localhost' || uri.host.startsWith('127.');
    if (!settings.skipChecks.contains('other_urls') &&
        !local &&
        !own.baseUrl.contains(url)) {
      result[url] = "the ${other.name} server's URL";
    }
    final project = other.firebaseProject;
    if (project != null &&
        !settings.skipChecks.contains('firebase') &&
        !own.firebaseProject!.contains(project)) {
      result[project] = "the ${other.name} Firebase project";
    }
  }
  return result;
}
