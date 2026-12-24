import 'settings.dart';

/// Reads `KEY=value` lines. Problems never include a value.
Map<String, String> parseEnv(String text, {required String path}) {
  final result = <String, String>{};
  final problems = <String>[];
  final lines = text.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'));
  for (final (index, raw) in lines.indexed) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final equals = line.indexOf('=');
    final name = equals < 0 ? '' : line.substring(0, equals).trim();
    if (!keyName.hasMatch(name)) {
      problems.add('$path line ${index + 1} is not KEY=value');
      continue;
    }
    if (result.containsKey(name)) problems.add('$path has $name twice');
    result[name] = _value(line.substring(equals + 1).trim());
  }
  if (problems.isNotEmpty) throw SettingsError(problems);
  return result;
}

String _value(String text) {
  for (final quote in ['"', "'"]) {
    if (text.length >= 2 && text.startsWith(quote)) {
      final end = text.indexOf(quote, 1);
      final rest = end < 0 ? '' : text.substring(end + 1).trim();
      if (end > 0 && (rest.isEmpty || rest.startsWith('#'))) {
        return text.substring(1, end);
      }
    }
  }
  if (text.startsWith('#')) return '';
  return text.split(RegExp(r'\s#')).first.trim();
}

/// Compares an environment's [actual] keys with the names in `.env.example`.
List<String> checkKeys({
  required Set<String> expected,
  required Map<String, String> actual,
  required List<String> nativeKeys,
  required String path,
}) => [
  for (final name in expected)
    if ((actual[name] ?? '').isEmpty) '$path is missing a value for $name',
  for (final name in actual.keys)
    if (!expected.contains(name)) '$path has $name, which is not in env/.env.example',
  for (final name in nativeKeys)
    if (!expected.contains(name))
      'native_keys has $name, which is not in env/.env.example'
    // Xcode would replace it with another setting, and it cannot be escaped.
    else if ((actual[name] ?? '').contains(r'$'))
      '$path: $name cannot contain \$, because Android and iOS files use it',
];
