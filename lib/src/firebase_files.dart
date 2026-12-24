import 'dart:convert';

import 'project.dart';
import 'settings.dart';

/// The Firebase files an app can keep in `firebase/<environment>/`, with
/// where flutter_flavorizr copies each one.
Map<AppPlatform, (String, String)> firebaseFiles(String environment) => {
  AppPlatform.android: (
    'firebase/$environment/google-services.json',
    'android/app/src/$environment/google-services.json',
  ),
  AppPlatform.ios: (
    'firebase/$environment/GoogleService-Info.plist',
    'ios/Runner/$environment/GoogleService-Info.plist',
  ),
};

/// Environments that lack a Firebase file another environment has.
List<String> checkFirebaseFolder(Project project, Settings settings) {
  final problems = <String>[];
  for (final platform in AppPlatform.values) {
    final paths = [
      for (final name in settings.environments.keys)
        firebaseFiles(name)[platform]!.$1,
    ];
    final missing = paths.where((p) => !project.file(p).existsSync());
    if (missing.length < paths.length) {
      problems.addAll(missing.map((p) => '$p was not found'));
    }
  }
  return problems;
}

/// What is wrong with the Firebase files a build is about to use.
List<String> checkFirebase(
  Project project,
  Settings settings,
  Environment environment,
  AppPlatform platform,
) {
  if (settings.skipChecks.contains('firebase')) return [];
  final problems = checkFirebaseFolder(project, settings);
  final (source, copy) = firebaseFiles(environment.name)[platform]!;
  if (project.file(source).existsSync() &&
      (!project.file(copy).existsSync() ||
          project.file(source).readAsStringSync() !=
              project.file(copy).readAsStringSync())) {
    problems.add('$source has changed. Run: dart run flavor_guard setup');
  }

  final expected = environment.firebaseProject;
  if (platform == AppPlatform.android && expected != null) {
    // The Google services plugin uses the first of these that exists.
    final used = [copy, 'android/app/google-services.json']
        .map(project.file)
        .where((f) => f.existsSync())
        .firstOrNull;
    if (used != null) {
      String? found;
      try {
        final json = jsonDecode(used.readAsStringSync());
        found = (json as Map)['project_info']['project_id'] as String?;
      } catch (_) {
        // Reported below as no project.
      }
      if (found != expected) {
        problems.add('Firebase project is $found, expected $expected');
      }
    }
  }
  return problems;
}
