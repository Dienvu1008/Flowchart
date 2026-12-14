import '../model/document.dart';
import '../model/geometry.dart';
import '../model/group_lane.dart';

/// Where a swimlane lies. Lanes are stacked from 0 in band order on the axis
/// across them: horizontal lanes are rows (the band is a y range), vertical
/// lanes are columns (an x range). Along the lane they span the content.
class LaneBand {
  const LaneBand(this.lane, this.start, this.end);
  final FlowLane lane;
  final double start;
  final double end;

  bool get horizontal => lane.orientation == LaneOrientation.horizontal;

  /// Whether [p] falls in this band.
  bool contains(Point p) {
    final v = horizontal ? p.y : p.x;
    return v >= start && v < end;
  }

  /// The band as a rectangle spanning [extent] along the lane.
  Rect rect(double extentStart, double extentEnd) =>
      horizontal ? Rect.fromLTRB(extentStart, start, extentEnd, end) : Rect.fromLTRB(start, extentStart, end, extentEnd);
}

/// The bands of [doc]'s lanes in order. Empty when there are no lanes.
List<LaneBand> laneBands(FlowchartDocument doc) {
  final out = <LaneBand>[];
  var at = 0.0;
  for (final l in doc.lanesSorted) {
    final size = l.size.isFinite && l.size > 0 ? l.size : 0.0;
    out.add(LaneBand(l, at, at + size));
    at += size;
  }
  return out;
}

/// The lane whose band contains [p], or null.
String? laneAt(FlowchartDocument doc, Point p) {
  for (final b in laneBands(doc)) {
    if (b.contains(p)) return b.lane.id;
  }
  return null;
}

/// The range along the lanes to draw them over: the content (nodes and
/// groups) plus [padding], or a default when the diagram is empty.
(double, double) laneExtent(FlowchartDocument doc, {double padding = 60, double header = 40}) {
  final r = Rect.union([for (final n in doc.nodes.values) n.bounds, for (final g in doc.groups.values) g.bounds]);
  final horizontal = doc.lanes.values.isEmpty || doc.lanesSorted.first.orientation == LaneOrientation.horizontal;
  if (r == null) return (-header, 600);
  return horizontal ? (r.left - padding - header, r.right + padding) : (r.top - padding - header, r.bottom + padding);
}
