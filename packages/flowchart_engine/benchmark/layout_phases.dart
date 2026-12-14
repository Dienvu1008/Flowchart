import 'dart:io';

import 'package:flowchart_engine/flowchart_engine.dart';

import 'generator.dart';

void main() {
  for (final (n, extra) in [(1000, 2.0), (5000, 0.0)]) {
    final doc = generate(n, 42, extra: extra);
    final r = layeredLayout(doc);
    stdout.writeln('$n nodes extra=$extra edges=${doc.edges.length}: ${r.timings}');
  }
}
