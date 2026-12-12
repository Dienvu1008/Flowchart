import 'dart:convert';

import '../model/document.dart';
import '../model/edge.dart';
import '../model/group_lane.dart';
import '../model/node.dart';
import '../util/json.dart';
import '../validate/diagnostics.dart';

/// Upgrades a decoded document of version N to version N+1.
typedef Migration = Map<String, Object?> Function(Map<String, Object?> json);

/// Reader settings. [migrations] maps a source version to the function that
/// produces the next version; the chain must reach [currentVersion].
class CodecOptions {
  const CodecOptions({this.migrations = const {}, this.currentVersion = flowchartFormatVersion, this.maxChars = 20 * 1000 * 1000});
  final Map<int, Migration> migrations;
  final int currentVersion;

  /// Longest text accepted, to bound memory on hostile input.
  final int maxChars;
}

/// The outcome of reading a stored document.
sealed class DecodeResult {
  const DecodeResult();
}

/// A readable document.
class Decoded extends DecodeResult {
  const Decoded(this.document, {this.migratedFrom});
  final FlowchartDocument document;

  /// The stored version when a migration ran, else null. The host should
  /// save the migrated form only when the user next edits.
  final int? migratedFrom;
}

/// Written by a newer version of the format. It must be shown read-only or as
/// unreadable and must never be re-encoded: [raw] is the untouched text.
class Unsupported extends DecodeResult {
  const Unsupported(this.formatVersion, this.raw);
  final int formatVersion;
  final String raw;
}

/// Not a flowchart, or damaged. [problems] say where. The host keeps the
/// original text; nothing is repaired or dropped silently.
class Malformed extends DecodeResult {
  const Malformed(this.problems);
  final List<Diagnostic> problems;
}

Diagnostic _problem(String rule, String message, {List<String> nodes = const [], List<String> edges = const [], List<String> groups = const [], List<String> lanes = const []}) =>
    Diagnostic(ruleId: rule, severity: Severity.error, message: message, nodeIds: nodes, edgeIds: edges, groupIds: groups, laneIds: lanes);

/// Writes the canonical form: keys sorted, no whitespace, numbers rounded to
/// three decimals, defaults omitted. The same content always gives the same
/// text.
String encodeFlowchart(FlowchartDocument doc) => canonicalJson(doc.toJson());

/// The same content with indentation, for people and diffs. Key order is
/// canonical; the compact form remains the one to store and compare.
String encodeFlowchartPretty(FlowchartDocument doc) =>
    const JsonEncoder.withIndent('  ').convert(jsonDecode(encodeFlowchart(doc)));

/// The canonical text of the content without timestamps. Equal text means
/// "nothing changed"; use it to skip saves that would write nothing.
String contentFingerprint(FlowchartDocument doc) => canonicalJson(doc.toJson(includeTimes: false));

/// Reads [text]. Never throws for bad input.
DecodeResult decodeFlowchart(String text, {CodecOptions options = const CodecOptions()}) {
  if (text.length > options.maxChars) {
    return Malformed([_problem('S007', 'The document is larger than ${options.maxChars} characters.')]);
  }
  final Object? parsed;
  try {
    parsed = jsonDecode(text);
  } on FormatException catch (e) {
    return Malformed([_problem('S006', 'Not valid JSON: ${e.message}')]);
  }
  if (parsed is! Map<String, Object?>) return Malformed([_problem('S006', 'The document is not a JSON object.')]);
  if (parsed['format'] != flowchartFormat) {
    return Malformed([_problem('S006', 'Not a flowchart document (format is "${parsed['format']}").')]);
  }
  final v = parsed['formatVersion'];
  if (v is! int || v < 0) return Malformed([_problem('S006', 'formatVersion must be a whole number.')]);
  if (v > options.currentVersion) return Unsupported(v, text);

  var json = parsed;
  var version = v;
  while (version < options.currentVersion) {
    final step = options.migrations[version];
    if (step == null) return Malformed([_problem('S006', 'No migration from format version $version.')]);
    try {
      json = step(deepCopyJson(json)! as Map<String, Object?>);
    } on Object catch (e) {
      return Malformed([_problem('S006', 'Migration from format version $version failed: $e')]);
    }
    version++;
    json['formatVersion'] = version;
  }

  try {
    final doc = _parse(json);
    if (doc is List<Diagnostic>) return Malformed(doc);
    return Decoded(doc as FlowchartDocument, migratedFrom: v == options.currentVersion ? null : v);
  } on FormatProblem catch (e) {
    return Malformed([_problem('S006', 'Malformed field ${e.path}: ${e.message}')]);
  }
}

/// Returns a document, or the duplicate-id problems (a map cannot hold two
/// items with one id, so duplicates are reported rather than merged).
Object _parse(Map<String, Object?> json) {
  final r = JsonReader.root(json);
  final nodes = r.objects('nodes').map(FlowNode.fromJson).toList();
  final edges = r.objects('edges').map(FlowEdge.fromJson).toList();
  final groups = r.objects('groups').map(FlowGroup.fromJson).toList();
  final lanes = r.objects('lanes').map(FlowLane.fromJson).toList();

  final problems = <Diagnostic>[];
  void dups(String kind, List<String> ids) {
    final seen = <String>{};
    final dup = <String>{};
    for (final id in ids) {
      if (!seen.add(id)) dup.add(id);
    }
    for (final id in dup.toList()..sort()) {
      problems.add(_problem('S001', 'Two ${kind}s have the id $id.',
          nodes: kind == 'node' ? [id] : const [], edges: kind == 'edge' ? [id] : const [], groups: kind == 'group' ? [id] : const [], lanes: kind == 'lane' ? [id] : const []));
    }
  }

  dups('node', [for (final n in nodes) n.id]);
  dups('edge', [for (final e in edges) e.id]);
  dups('group', [for (final g in groups) g.id]);
  dups('lane', [for (final l in lanes) l.id]);
  if (problems.isNotEmpty) return problems;

  DateTime time(String key, DateTime fallback) {
    final s = r.optString(key);
    if (s == null) return fallback;
    final t = DateTime.tryParse(s);
    if (t == null) throw FormatProblem('${r.path}.$key', 'not an ISO-8601 time');
    return t.toUtc();
  }

  final created = time('createdAt', DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
  return FlowchartDocument(
    id: r.string('id'),
    title: r.optString('title') ?? '',
    description: r.optString('description') ?? '',
    createdAt: created,
    updatedAt: time('updatedAt', created),
    settings: r.optObject('settings') == null ? const FlowchartSettings() : FlowchartSettings.fromJson(r.optObject('settings')!),
    nodes: nodes,
    edges: edges,
    groups: groups,
    lanes: lanes,
    extensions: r.rawObject('extensions'),
    unknown: r.unknown(const {'format', 'formatVersion', 'id', 'title', 'description', 'createdAt', 'updatedAt', 'settings', 'nodes', 'edges', 'groups', 'lanes', 'extensions'}),
  );
}
