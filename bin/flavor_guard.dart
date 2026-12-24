import 'dart:convert';
import 'dart:io';

import 'package:flavor_guard/src/cli.dart';
import 'package:flavor_guard/src/project.dart';

Future<void> main(List<String> arguments) async {
  final root = Directory.current;
  exitCode = await Cli(
    project: Project(root),
    ask: (question) {
      stdout.write(question);
      return stdin.readLineSync(encoding: utf8);
    },
    say: stdout.writeln,
    run: (executable, arguments) async {
      final process = await Process.start(
        executable,
        arguments,
        workingDirectory: root.path,
        mode: ProcessStartMode.inheritStdio,
        // Flutter is a .bat file on Windows.
        runInShell: Platform.isWindows,
      );
      return process.exitCode;
    },
    capture: (executable, arguments) => Process.run(
      executable,
      arguments,
      workingDirectory: root.path,
      runInShell: Platform.isWindows,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ),
    isMac: Platform.isMacOS,
  ).main(arguments);
}
