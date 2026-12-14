import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('strings', () {
    test('every default string is present and every built-in node type has a display name', () {
      const s = FlowchartStrings();
      final values = [
        s.canvasLabel, s.undo, s.redo, s.delete, s.duplicate, s.copy, s.cut, s.paste, s.selectAll, s.group, s.ungroup, s.editText, //
        s.zoomIn, s.zoomOut, s.fitToScreen, s.actualSize, s.centerOnSelection, s.snapToGrid, s.showGrid, s.panTool, s.selectTool, s.addStep,
        s.palette, s.properties, s.text, s.note, s.type, s.shape, s.fillColor, s.label, s.condition, s.route, s.direction, s.lineStyle,
        s.title, s.nothingSelected, s.manySelected, s.defaultColor,
      ];
      expect(values.every((v) => v.trim().isNotEmpty), isTrue);
      for (final d in fe.NodeTypeRegistry.builtIn().types) {
        expect(s.nodeTypes.containsKey(d.id), isTrue, reason: d.id);
      }
    });

    test('an unknown node type shows its id', () {
      expect(const FlowchartStrings().nodeType('acme.review'), 'acme.review');
    });
  });
}
