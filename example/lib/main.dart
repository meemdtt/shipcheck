import 'package:flavor_guard/flavor_guard.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  await FlavorGuard.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => FlavorGuardBanner(
    child: MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: const Text(FlavorGuard.environment),
          backgroundColor: FlavorGuard.color('primary'),
        ),
        body: Column(
          children: [
            Image.asset(FlavorGuard.image('logo')),
            Text(FlavorGuard.baseUrl),
            Text(FlavorGuard.value('ANALYTICS_ID')),
          ],
        ),
      ),
    ),
  );
}
