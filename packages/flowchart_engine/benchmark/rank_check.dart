import 'dart:io';

import 'package:flowchart_engine/flowchart_engine.dart';

import 'generator.dart';

void main() {
  final doc = generate(1000, 42);
  final r = layeredLayout(doc);
  final ys = r.positions.values.map((p) => p.y).toSet();
  final xs = r.positions.values.map((p) => p.x).toSet();
  stdout.writeln('direction ${r.direction} distinct y ${ys.length} distinct x ${xs.length} notes ${r.notes}');
  final d = r.operation(doc).apply(doc, OpContext(NodeTypeRegistry.builtIn())).document;
  final centersY = {for (final n in d.nodes.values) n.bounds.center.y}.toList()..sort();
  stdout.writeln('distinct centre y ${centersY.length}, first ${centersY.take(5).toList()} last ${centersY.reversed.take(3).toList()}');
}
