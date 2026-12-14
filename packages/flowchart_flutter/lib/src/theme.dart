import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/material.dart';

/// Colors and metrics used to draw a flowchart. A node's own style (fill,
/// stroke, text color) overrides these.
@immutable
class FlowchartThemeData {
  const FlowchartThemeData({
    required this.background,
    required this.grid,
    required this.nodeFill,
    required this.nodeStroke,
    required this.nodeText,
    required this.edge,
    required this.edgeLabelBackground,
    required this.selection,
    required this.groupStroke,
    required this.groupFill,
    required this.handleFill,
    required this.startFill,
    required this.endFill,
    required this.decisionFill,
    required this.annotationFill,
    this.laneFill = const Color(0x0A607D8B),
    this.laneFillAlt = const Color(0x14607D8B),
    this.laneHeaderFill = const Color(0x24607D8B),
    this.fontFamily,
    this.fontSize = 14,
    this.strokeWidth = 1.5,
    this.edgeWidth = 1.5,
  });

  factory FlowchartThemeData.light() => const FlowchartThemeData(
        background: Color(0xFFFAFAFA),
        grid: Color(0xFFE3E6E8),
        nodeFill: Color(0xFFFFFFFF),
        nodeStroke: Color(0xFF455A64),
        nodeText: Color(0xFF212121),
        edge: Color(0xFF546E7A),
        edgeLabelBackground: Color(0xFFFAFAFA),
        selection: Color(0xFF1976D2),
        groupStroke: Color(0xFF90A4AE),
        groupFill: Color(0x14607D8B),
        handleFill: Color(0xFFFFFFFF),
        startFill: Color(0xFFE8F5E9),
        endFill: Color(0xFFFFEBEE),
        decisionFill: Color(0xFFFFF8E1),
        annotationFill: Color(0xFFFFFDE7),
      );

  factory FlowchartThemeData.dark() => const FlowchartThemeData(
        background: Color(0xFF14181B),
        grid: Color(0xFF242A2E),
        nodeFill: Color(0xFF232B30),
        nodeStroke: Color(0xFF90A4AE),
        nodeText: Color(0xFFECEFF1),
        edge: Color(0xFF90A4AE),
        edgeLabelBackground: Color(0xFF14181B),
        selection: Color(0xFF64B5F6),
        groupStroke: Color(0xFF607D8B),
        groupFill: Color(0x1490A4AE),
        handleFill: Color(0xFF14181B),
        startFill: Color(0xFF1B3A24),
        endFill: Color(0xFF442424),
        decisionFill: Color(0xFF3D3516),
        annotationFill: Color(0xFF3A3820),
      );

  /// Light or dark depending on the surrounding [Theme].
  factory FlowchartThemeData.of(BuildContext context) {
    final t = Theme.of(context);
    final base = t.brightness == Brightness.dark ? FlowchartThemeData.dark() : FlowchartThemeData.light();
    return base.copyWith(selection: t.colorScheme.primary, fontFamily: t.textTheme.bodyMedium?.fontFamily);
  }

  final Color background;
  final Color grid;
  final Color nodeFill;
  final Color nodeStroke;
  final Color nodeText;
  final Color edge;
  final Color edgeLabelBackground;
  final Color selection;
  final Color groupStroke;
  final Color groupFill;
  final Color handleFill;
  final Color startFill;
  final Color endFill;
  final Color decisionFill;
  final Color annotationFill;

  /// Swimlane bands alternate between [laneFill] and [laneFillAlt].
  final Color laneFill;
  final Color laneFillAlt;
  final Color laneHeaderFill;
  final String? fontFamily;
  final double fontSize;
  final double strokeWidth;
  final double edgeWidth;

  /// Default fill of a node with the given [role].
  Color fillFor(fe.NodeRole role) => switch (role) {
        fe.NodeRole.start => startFill,
        fe.NodeRole.end => endFill,
        fe.NodeRole.decision => decisionFill,
        fe.NodeRole.annotation => annotationFill,
        _ => nodeFill,
      };

  FlowchartThemeData copyWith({Color? background, Color? selection, String? fontFamily, double? fontSize}) => FlowchartThemeData(
        background: background ?? this.background,
        grid: grid,
        nodeFill: nodeFill,
        nodeStroke: nodeStroke,
        nodeText: nodeText,
        edge: edge,
        edgeLabelBackground: background ?? edgeLabelBackground,
        selection: selection ?? this.selection,
        groupStroke: groupStroke,
        groupFill: groupFill,
        handleFill: handleFill,
        startFill: startFill,
        endFill: endFill,
        decisionFill: decisionFill,
        annotationFill: annotationFill,
        laneFill: laneFill,
        laneFillAlt: laneFillAlt,
        laneHeaderFill: laneHeaderFill,
        fontFamily: fontFamily ?? this.fontFamily,
        fontSize: fontSize ?? this.fontSize,
        strokeWidth: strokeWidth,
        edgeWidth: edgeWidth,
      );

  List<Object?> get _values => [
        background, grid, nodeFill, nodeStroke, nodeText, edge, edgeLabelBackground, selection, groupStroke, groupFill, handleFill, //
        startFill, endFill, decisionFill, annotationFill, laneFill, laneFillAlt, laneHeaderFill, fontFamily, fontSize, strokeWidth, edgeWidth,
      ];

  /// Value equality: [FlowchartThemeData.of] builds a new object on every
  /// build, and caches (the overview picture) must see equal themes as equal.
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FlowchartThemeData) return false;
    final a = _values, b = other._values;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_values);
}
