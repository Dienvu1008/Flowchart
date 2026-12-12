import '../ops/operations.dart';

/// `error` is a data integrity problem, `warning` a likely process problem,
/// `info` a hint. Only errors mean the data is wrong.
enum Severity { error, warning, info }

/// A repair the host can offer. [key] names it for the UI; [op], when
/// present, is an operation that performs it.
class SuggestedFix {
  const SuggestedFix(this.key, {this.op});
  final String key;
  final FlowOp? op;
}

/// One finding. [ruleId] is stable (`S` structural, `P` process, `I`
/// informational); [messageKey] and [params] let a UI localize the text;
/// [message] is a plain English rendering for logs and tests.
class Diagnostic {
  const Diagnostic({
    required this.ruleId,
    required this.severity,
    required this.message,
    this.params = const {},
    this.nodeIds = const [],
    this.edgeIds = const [],
    this.groupIds = const [],
    this.laneIds = const [],
    this.fix,
  });

  final String ruleId;
  final Severity severity;
  final String message;
  final Map<String, String> params;
  final List<String> nodeIds;
  final List<String> edgeIds;
  final List<String> groupIds;
  final List<String> laneIds;
  final SuggestedFix? fix;

  /// A stable id for this finding: the rule and what it points at. The same
  /// problem in the same place keeps the same id between runs.
  String get id => '$ruleId:${[...nodeIds, ...edgeIds, ...groupIds, ...laneIds].join(',')}';

  String get messageKey => 'flowchart.diagnostic.$ruleId';

  bool get isError => severity == Severity.error;

  @override
  String toString() => '${severity.name} $ruleId: $message';
}

/// The rules and the level at which each is reported. Structural rules (`S`)
/// are always errors and cannot be changed. For process and informational
/// rules a profile may lower, raise or switch a rule off.
class DiagramProfile {
  const DiagramProfile(this.id, this.levels);

  final String id;

  /// Rule id to level; `null` switches the rule off. Rules not listed keep
  /// their default.
  final Map<String, Severity?> levels;

  /// Level of [ruleId] under this profile, or null when it is off.
  Severity? levelOf(String ruleId, Severity fallback) {
    if (ruleId.startsWith('S')) return Severity.error;
    return levels.containsKey(ruleId) ? levels[ruleId] : fallback;
  }

  /// For free drawing: only integrity errors and the few hints that help
  /// anyone. Loops, many starts or ends and loose parts raise nothing.
  static const basic = DiagramProfile('basic', {
    'P001': null,
    'P002': null,
    'P004': null,
    'P005': null,
    'P006': null,
    'P007': Severity.info,
    'P008': null,
    'P009': null,
  });

  /// For process documentation: the default levels of every rule.
  static const process = DiagramProfile('process', {});

  /// Like [process], with the softer rules raised to warnings.
  static const strict = DiagramProfile('strict', {'P009': Severity.warning, 'P011': Severity.warning});

  static const builtIn = {'basic': basic, 'process': process, 'strict': strict};

  /// The built-in profile named [id], or [basic] when the name is unknown.
  static DiagramProfile byId(String id) => builtIn[id] ?? basic;
}

/// Size limits of a document. Exceeding one is a structural error (S007).
class FlowchartLimits {
  const FlowchartLimits({this.maxNodes = 20000, this.maxEdges = 60000, this.maxGroups = 5000, this.maxLanes = 200, this.maxTextLength = 10000});
  final int maxNodes;
  final int maxEdges;
  final int maxGroups;
  final int maxLanes;
  final int maxTextLength;
}
