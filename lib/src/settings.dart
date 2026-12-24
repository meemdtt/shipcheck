import 'package:yaml/yaml.dart';

/// Everything wrong with the setup, listed at once.
class SettingsError implements Exception {
  SettingsError(this.problems);

  final List<String> problems;

  @override
  String toString() => problems.join('\n');
}

enum AppPlatform { android, ios }

/// Checks an app may turn off with `skip_checks`.
const skippableChecks = {'firebase', 'other_urls', 'production_url'};

class Environment {
  Environment({
    required this.name,
    required this.appNames,
    required this.androidId,
    required this.iosId,
    required this.baseUrl,
    required this.images,
    required this.colors,
    required this.firebaseProject,
  });

  final String name;

  /// Keyed by locale; always has `default`.
  final Map<String, String> appNames;
  final String androidId;
  final String iosId;
  final String baseUrl;
  final Map<String, String> images;
  final Map<String, String> colors;
  final String? firebaseProject;

  bool get isProduction => name == 'production';

  String appId(AppPlatform platform) =>
      platform == AppPlatform.android ? androidId : iosId;
}

class Settings {
  Settings._({
    required this.environments,
    required this.productionBranch,
    required this.nativeKeys,
    required this.skipChecks,
    required this.flavorizr,
  });

  final Map<String, Environment> environments;
  final String? productionBranch;
  final List<String> nativeKeys;
  final Set<String> skipChecks;

  /// Options passed on to flutter_flavorizr unchanged.
  final Map<String, Object?> flavorizr;

  static Settings parse(String source) => _Parser().parse(source);
}

final _environmentName = RegExp(r'^[a-z][a-z0-9]*$');
final _androidId = RegExp(r'^[a-zA-Z]\w*(\.[a-zA-Z]\w*)+$');
final _iosId = RegExp(r'^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$');
final _locale = RegExp(r'^[a-z]{2,3}(-[A-Z]{2})?$');
final _color = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');
final keyName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

// Gradle rejects these as flavor names, or they clash with build types.
const _reservedNames = {'main', 'debug', 'release', 'profile'};

// Environment names become the values of a Dart enum.
const _dartWords = {
  'assert', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue', //
  'current', 'default', 'do', 'else', 'enum', 'extends', 'false', 'final',
  'finally', 'for', 'if', 'in', 'index', 'is', 'new', 'null', 'rethrow',
  'return', 'super', 'switch', 'this', 'throw', 'true', 'try', 'values', 'var',
  'void', 'while', 'with', 'yield',
};

// These end up unescaped in Gradle, XML and Xcode files.
final _unsafeInAppName = RegExp(r'''["'\\$\n]|//''');

const _idOptions = {
  'applicationId',
  'applicationIdSuffix',
  'bundleId',
  'PRODUCT_BUNDLE_IDENTIFIER',
};

class _Parser {
  final problems = <String>[];

  Settings parse(String source) {
    final Object? yaml;
    try {
      yaml = _plain(loadYaml(source));
    } on YamlException catch (e) {
      throw SettingsError(['flavor_guard.yaml is not valid YAML: ${e.message}']);
    }
    if (yaml is! Map<String, Object?>) {
      throw SettingsError(['flavor_guard.yaml is empty or not a list of settings']);
    }
    _onlyKeys('', yaml, {
      'production_branch',
      'native_keys',
      'skip_checks',
      'environments',
      'flavorizr',
    });

    final raw = _map('environments', yaml['environments']);
    final environments = <String, Environment>{};
    if (!raw.containsKey('production')) {
      problems.add('environments.production is required');
    }
    final production = _map('production', raw['production']);
    raw.forEach((name, value) {
      if (!_environmentName.hasMatch(name) ||
          name.startsWith('test') ||
          _reservedNames.contains(name)) {
        problems.add(
          'environment name "$name" cannot be used: use lowercase letters and '
          'digits, not starting with "test", and not ${_reservedNames.join(', ')}',
        );
        return;
      }
      if (_dartWords.contains(name)) {
        problems.add('environment name "$name" cannot be used: Dart reserves it');
        return;
      }
      environments[name] = _environment(name, _map(name, value), production);
    });

    final nativeKeys = _strings('native_keys', yaml['native_keys']);
    for (final key in nativeKeys.where((k) => !keyName.hasMatch(k))) {
      problems.add('native_keys: "$key" is not a valid key name');
    }
    final skipChecks = _strings('skip_checks', yaml['skip_checks']).toSet();
    for (final check in skipChecks.difference(skippableChecks)) {
      problems.add(
        'skip_checks: "$check" cannot be skipped, only '
        '${skippableChecks.join(', ')}',
      );
    }
    final flavorizr = _map('flavorizr', yaml['flavorizr']);
    _checkFlavorizr(flavorizr, environments.keys.toSet());
    if (environments.isNotEmpty) {
      _compare(environments.values.toList());
      if (!skipChecks.contains('production_url')) {
        _checkProductionUrl(environments['production']);
      }
    }
    final branch = _optional('production_branch', yaml['production_branch']);

    if (problems.isNotEmpty) throw SettingsError(problems);
    return Settings._(
      environments: environments,
      productionBranch: branch,
      nativeKeys: nativeKeys,
      skipChecks: skipChecks,
      flavorizr: flavorizr,
    );
  }

  Environment _environment(
    String name,
    Map<String, Object?> yaml,
    Map<String, Object?> production,
  ) {
    _onlyKeys('$name.', yaml, {
      'app_name',
      'android_id',
      'ios_id',
      'base_url',
      'firebase_project',
      'images',
      'colors',
    });

    String id(String key, RegExp valid) {
      final base = production[key];
      final value =
          yaml[key] ??
          (name != 'production' && base is String ? '$base.$name' : null);
      final id = _required('$name.$key', value);
      if (id.isNotEmpty && !valid.hasMatch(id)) {
        problems.add('$name.$key is not a valid app ID: $id');
      }
      return id;
    }

    final appNames = _stringMap('$name.app_name', yaml['app_name']);
    if (!appNames.containsKey('default')) {
      problems.add('$name.app_name.default is required');
    }
    appNames.forEach((locale, value) {
      if (locale != 'default' && !_locale.hasMatch(locale)) {
        problems.add('$name.app_name: use a locale like ar or ar-EG, not "$locale"');
      }
      if (_unsafeInAppName.hasMatch(value)) {
        problems.add(
          '$name.app_name.$locale cannot contain quotes, \\, \$ or //. '
          'For an apostrophe use ’',
        );
      }
    });

    final colors = _stringMap('$name.colors', yaml['colors']);
    colors.forEach((key, value) {
      if (value.isNotEmpty && !_color.hasMatch(value)) {
        problems.add('$name.colors.$key must look like "#0A7D5A", not $value');
      }
    });

    final url = _required('$name.base_url', yaml['base_url']);
    final uri = Uri.tryParse(url);
    if (url.isNotEmpty &&
        (uri == null ||
            !{'http', 'https'}.contains(uri.scheme) ||
            uri.host.isEmpty)) {
      problems.add('$name.base_url is not a valid URL: $url');
    }

    return Environment(
      name: name,
      appNames: appNames,
      androidId: id('android_id', _androidId),
      iosId: id('ios_id', _iosId),
      baseUrl: url,
      images: _stringMap('$name.images', yaml['images']),
      colors: colors,
      firebaseProject: _optional(
        '$name.firebase_project',
        yaml['firebase_project'],
      ),
    );
  }

  void _compare(List<Environment> all) {
    final first = all.first;
    void same(String what, Iterable<String> Function(Environment) names) {
      for (final other in all.skip(1)) {
        final a = names(first).toSet(), b = names(other).toSet();
        for (final missing in a.difference(b)) {
          problems.add('${other.name}.$what is missing "$missing"');
        }
        for (final missing in b.difference(a)) {
          problems.add('${first.name}.$what is missing "$missing"');
        }
      }
    }

    same('app_name', (e) => e.appNames.keys);
    same('images', (e) => e.images.keys);
    same('colors', (e) => e.colors.keys);

    final withFirebase = all.where((e) => e.firebaseProject != null).length;
    if (withFirebase != 0 && withFirebase != all.length) {
      problems.add('set firebase_project for every environment, or for none');
    }

    void unique(String what, String Function(Environment) value) {
      final seen = <String, String>{};
      for (final e in all) {
        final v = value(e).toLowerCase();
        if (v.isEmpty) continue;
        final other = seen[v];
        if (other != null) {
          problems.add('$other and ${e.name} have the same $what: ${value(e)}');
        }
        seen[v] = e.name;
      }
    }

    unique('android_id', (e) => e.androidId);
    unique('ios_id', (e) => e.iosId);
    unique('base_url', (e) => e.baseUrl.replaceFirst(RegExp(r'/+$'), ''));
  }

  void _checkProductionUrl(Environment? production) {
    final url = production?.baseUrl ?? '';
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return;
    if (uri.scheme != 'https') {
      problems.add('production.base_url must use https: $url');
    }
    for (final word in ['staging', 'localhost']) {
      if (url.toLowerCase().contains(word)) {
        problems.add('production.base_url contains "$word": $url');
      }
    }
    if (RegExp(r'^[\d.]+$').hasMatch(uri.host) || uri.host.contains(':')) {
      problems.add('production.base_url is an IP address: $url');
    }
  }

  void _checkFlavorizr(Map<String, Object?> options, Set<String> names) {
    void walk(Object? value, String path) {
      if (value is List) {
        for (final item in value) {
          walk(item, path);
        }
      }
      if (value is! Map<String, Object?>) return;
      value.forEach((key, child) {
        if (_idOptions.contains(key)) {
          problems.add('$path.$key: set app IDs under environments instead');
        }
        walk(child, '$path.$key');
      });
    }

    walk(options, 'flavorizr');
    final flavors = _map('flavorizr.flavors', options['flavors']);
    flavors.forEach((name, value) {
      if (!names.contains(name)) {
        problems.add('flavorizr.flavors.$name is not an environment');
      }
      final app = _map('flavorizr.flavors.$name', value)['app'];
      if (app is Map && app.containsKey('name')) {
        problems.add(
          'flavorizr.flavors.$name.app.name: set app_name under environments instead',
        );
      }
    });
  }

  void _onlyKeys(String prefix, Map<String, Object?> map, Set<String> allowed) {
    for (final key in map.keys.where((k) => !allowed.contains(k))) {
      problems.add('$prefix$key is not a known setting');
    }
  }

  Map<String, Object?> _map(String path, Object? value) {
    if (value == null) return {};
    if (value is Map<String, Object?>) return value;
    problems.add('$path must be a group of settings');
    return {};
  }

  Map<String, String> _stringMap(String path, Object? value) => {
    for (final e in _map(path, value).entries)
      e.key: _required('$path.${e.key}', e.value),
  };

  List<String> _strings(String path, Object? value) {
    if (value == null) return [];
    if (value is List && value.every((v) => v is String)) {
      return value.cast<String>();
    }
    problems.add('$path must be a list, like [ONE, TWO]');
    return [];
  }

  String _required(String path, Object? value) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    problems.add(
      value == null || value is String
          ? '$path is missing'
          : '$path must be text, in quotes',
    );
    return '';
  }

  String? _optional(String path, Object? value) =>
      value == null ? null : _required(path, value);
}

Object? _plain(Object? value) => switch (value) {
  final Map map => <String, Object?>{
    for (final e in map.entries) '${e.key}': _plain(e.value),
  },
  final List list => [for (final v in list) _plain(v)],
  _ => value,
};
