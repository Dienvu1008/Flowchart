import 'package:flutter/material.dart';

import 'home.dart';
import 'store.dart';

void main() => runApp(const FlowchartDemoApp());

/// Standalone demo of the flowchart engine and editor widgets.
class FlowchartDemoApp extends StatefulWidget {
  const FlowchartDemoApp({super.key, this.openStore = FlowchartStore.open});

  final Future<FlowchartStore> Function() openStore;

  @override
  State<FlowchartDemoApp> createState() => _FlowchartDemoAppState();
}

class _FlowchartDemoAppState extends State<FlowchartDemoApp> {
  ThemeMode _mode = ThemeMode.system;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flowchart demo',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1976D2), useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF1976D2), brightness: Brightness.dark, useMaterial3: true),
      home: DemoHome(openStore: widget.openStore, themeMode: _mode, onThemeMode: (m) => setState(() => _mode = m)),
    );
  }
}
