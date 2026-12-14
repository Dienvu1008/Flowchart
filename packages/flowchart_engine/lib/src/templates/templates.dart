import '../codec/codec.dart';
import '../layout/layered_layout.dart';
import '../model/document.dart';
import '../model/edge.dart';
import '../model/geometry.dart';
import '../model/group_lane.dart';
import '../model/node.dart';
import '../ops/operations.dart';
import '../types/registry.dart';
import '../util/json.dart';

/// Metadata of a template, stored in the template document under
/// `extensions.template`.
class TemplateInfo {
  const TemplateInfo({required this.id, required this.title, this.description = '', this.category = 'general', this.version = 1});

  factory TemplateInfo.fromJson(Object? json) {
    final r = JsonReader.root(json, r'$.extensions.template');
    return TemplateInfo(
      id: r.string('id'),
      title: r.string('title'),
      description: r.optString('description') ?? '',
      category: r.optString('category') ?? 'general',
      version: r.optInteger('version') ?? 1,
    );
  }

  final String id;
  final String title;
  final String description;
  final String category;
  final int version;

  Map<String, Object?> toJson() => {'id': id, 'title': title, if (description.isNotEmpty) 'description': description, 'category': category, 'version': version};
}

/// A starting diagram. A template is an ordinary flowchart document whose
/// `extensions.template` holds its [TemplateInfo], so new templates are JSON
/// files and need no engine code.
class FlowchartTemplate {
  FlowchartTemplate(this.info, this.document);

  /// Reads a template from canonical JSON. Throws [FormatException] when the
  /// text is not a readable flowchart or has no template metadata.
  factory FlowchartTemplate.fromJson(String text) {
    final r = decodeFlowchart(text);
    if (r is! Decoded) throw const FormatException('not a readable flowchart document');
    final meta = r.document.extensions['template'];
    if (meta == null) throw const FormatException('no extensions.template metadata');
    try {
      return FlowchartTemplate(TemplateInfo.fromJson(meta), r.document);
    } on FormatProblem catch (e) {
      throw FormatException('bad template metadata: $e');
    }
  }

  final TemplateInfo info;
  final FlowchartDocument document;

  /// The template as canonical JSON, metadata included.
  String toJson() => encodeFlowchart(document.copyWith(extensions: {...document.extensions, 'template': info.toJson()}));

  /// A new document from this template: new id and time, the template's
  /// title, and the template metadata replaced by a note of its origin.
  FlowchartDocument instantiate({required String documentId, required DateTime now, String? title}) {
    final ext = {...document.extensions}..remove('template');
    ext['fromTemplate'] = {'id': info.id, 'version': info.version};
    return FlowchartDocument(
      id: documentId,
      title: title ?? info.title,
      description: document.description,
      createdAt: now,
      settings: document.settings,
      nodes: document.nodes.values,
      edges: document.edges.values,
      groups: document.groups.values,
      lanes: document.lanes.values,
      extensions: ext,
    );
  }
}

/// The templates a host offers. Immutable; add with [withTemplate].
class TemplateLibrary {
  TemplateLibrary._(this._templates);

  factory TemplateLibrary.builtIn() => TemplateLibrary._({for (final t in builtInTemplates()) t.info.id: t});

  factory TemplateLibrary.empty() => TemplateLibrary._(const {});

  final Map<String, FlowchartTemplate> _templates;

  /// By category, then title.
  List<FlowchartTemplate> get templates => _templates.values.toList()
    ..sort((a, b) => a.info.category != b.info.category ? a.info.category.compareTo(b.info.category) : a.info.title.compareTo(b.info.title));

  FlowchartTemplate? byId(String id) => _templates[id];

  /// Adds or replaces (same id) a template.
  TemplateLibrary withTemplate(FlowchartTemplate t) => TemplateLibrary._({..._templates, t.info.id: t});
}

// ------------------------------------------------------------- built-ins

class _Step {
  const _Step(this.id, this.type, this.text, {this.lane});
  final String id;
  final String type;
  final String text;
  final String? lane;
}

class _Link {
  const _Link(this.from, this.to, [this.label]);
  final String from;
  final String to;
  final String? label;
}

FlowchartTemplate _build(TemplateInfo info, List<_Step> steps, List<_Link> links, {List<String> lanes = const [], LayoutDirection direction = LayoutDirection.topToBottom}) {
  final reg = NodeTypeRegistry.builtIn();
  final ctx = OpContext(reg);
  var doc = FlowchartDocument(
    id: 'template-${info.id}',
    title: info.title,
    description: info.description,
    createdAt: DateTime.utc(2026),
    settings: FlowchartSettings(profile: 'process', direction: direction),
  );
  final laneIds = <String, String>{};
  for (var i = 0; i < lanes.length; i++) {
    final id = 'lane${i + 1}';
    laneIds[lanes[i]] = id;
    doc = PutLane(FlowLane(id: id, title: lanes[i], order: i, size: 160)).apply(doc, ctx).document;
  }
  for (final s in steps) {
    doc = PutNode(FlowNode(id: s.id, type: s.type, text: s.text, position: Point.zero, size: reg.defaultSizeOf(s.type), laneId: s.lane == null ? null : laneIds[s.lane])).apply(doc, ctx).document;
  }
  var k = 0;
  for (final l in links) {
    doc = PutEdge(FlowEdge(id: 'e${++k}', sourceId: l.from, targetId: l.to, label: l.label)).apply(doc, ctx).document;
  }
  final layout = layeredLayout(doc, registry: reg, options: LayoutOptions(direction: direction));
  doc = layout.operation(doc).apply(doc, ctx).document;
  return FlowchartTemplate(info, doc);
}

/// The nine built-in templates, laid out by [layeredLayout] (deterministic).
List<FlowchartTemplate> builtInTemplates() => [
      _build(
        const TemplateInfo(id: 'basic-process', title: 'Basic Process', description: 'Start, three steps and an end.', category: 'basics'),
        const [
          _Step('start', 'start', 'Start'),
          _Step('s1', 'process', 'Step 1'),
          _Step('s2', 'process', 'Step 2'),
          _Step('s3', 'process', 'Step 3'),
          _Step('end', 'end', 'End'),
        ],
        const [_Link('start', 's1'), _Link('s1', 's2'), _Link('s2', 's3'), _Link('s3', 'end')],
      ),
      _build(
        const TemplateInfo(id: 'decision-flow', title: 'Decision Flow', description: 'A question with two outcomes and a retry loop.', category: 'basics'),
        const [
          _Step('start', 'start', 'Start'),
          _Step('input', 'input', 'Collect information'),
          _Step('check', 'decision', 'Condition met?'),
          _Step('yes', 'process', 'Continue'),
          _Step('fix', 'process', 'Fix and retry'),
          _Step('end', 'end', 'End'),
        ],
        const [_Link('start', 'input'), _Link('input', 'check'), _Link('check', 'yes', 'Yes'), _Link('check', 'fix', 'No'), _Link('fix', 'check'), _Link('yes', 'end')],
      ),
      _build(
        const TemplateInfo(id: 'sdlc', title: 'Software Development Lifecycle', description: 'Plan, design, build, test, release, with a return path when tests fail.', category: 'software'),
        const [
          _Step('start', 'start', 'Idea'),
          _Step('plan', 'process', 'Plan'),
          _Step('design', 'process', 'Design'),
          _Step('build', 'process', 'Build'),
          _Step('test', 'process', 'Test'),
          _Step('pass', 'decision', 'Tests pass?'),
          _Step('release', 'process', 'Release'),
          _Step('monitor', 'process', 'Monitor'),
          _Step('end', 'end', 'Done'),
        ],
        const [
          _Link('start', 'plan'),
          _Link('plan', 'design'),
          _Link('design', 'build'),
          _Link('build', 'test'),
          _Link('test', 'pass'),
          _Link('pass', 'release', 'Yes'),
          _Link('pass', 'build', 'No'),
          _Link('release', 'monitor'),
          _Link('monitor', 'end'),
        ],
      ),
      _build(
        const TemplateInfo(id: 'bug-report', title: 'Bug Report and Resolution', description: 'From a report to a verified fix.', category: 'software'),
        const [
          _Step('start', 'start', 'Bug reported'),
          _Step('triage', 'process', 'Triage'),
          _Step('repro', 'decision', 'Reproducible?'),
          _Step('info', 'process', 'Ask for more information'),
          _Step('fix', 'process', 'Fix'),
          _Step('review', 'process', 'Code review'),
          _Step('verify', 'decision', 'Verified?'),
          _Step('close', 'end', 'Closed'),
        ],
        const [
          _Link('start', 'triage'),
          _Link('triage', 'repro'),
          _Link('repro', 'fix', 'Yes'),
          _Link('repro', 'info', 'No'),
          _Link('info', 'triage'),
          _Link('fix', 'review'),
          _Link('review', 'verify'),
          _Link('verify', 'close', 'Yes'),
          _Link('verify', 'fix', 'No'),
        ],
      ),
      _build(
        const TemplateInfo(id: 'approval', title: 'Approval Workflow', description: 'A request approved by a manager, with swimlanes.', category: 'business'),
        const [
          _Step('start', 'start', 'Need identified', lane: 'Requester'),
          _Step('submit', 'process', 'Submit request', lane: 'Requester'),
          _Step('review', 'process', 'Review request', lane: 'Manager'),
          _Step('ok', 'decision', 'Approved?', lane: 'Manager'),
          _Step('revise', 'process', 'Revise request', lane: 'Requester'),
          _Step('record', 'process', 'Record decision', lane: 'Manager'),
          _Step('end', 'end', 'Done', lane: 'Requester'),
        ],
        const [
          _Link('start', 'submit'),
          _Link('submit', 'review'),
          _Link('review', 'ok'),
          _Link('ok', 'record', 'Yes'),
          _Link('ok', 'revise', 'No'),
          _Link('revise', 'submit'),
          _Link('record', 'end'),
        ],
        lanes: const ['Requester', 'Manager'],
        direction: LayoutDirection.leftToRight,
      ),
      _build(
        const TemplateInfo(id: 'customer-support', title: 'Customer Support Workflow', description: 'A ticket handled by first and second level support.', category: 'business'),
        const [
          _Step('start', 'start', 'Customer contacts us', lane: 'Customer'),
          _Step('ticket', 'process', 'Create ticket', lane: 'Support'),
          _Step('known', 'decision', 'Known issue?', lane: 'Support'),
          _Step('answer', 'process', 'Send solution', lane: 'Support'),
          _Step('escalate', 'process', 'Investigate', lane: 'Engineering'),
          _Step('solved', 'decision', 'Solved?', lane: 'Customer'),
          _Step('end', 'end', 'Ticket closed', lane: 'Support'),
        ],
        const [
          _Link('start', 'ticket'),
          _Link('ticket', 'known'),
          _Link('known', 'answer', 'Yes'),
          _Link('known', 'escalate', 'No'),
          _Link('escalate', 'answer'),
          _Link('answer', 'solved'),
          _Link('solved', 'end', 'Yes'),
          _Link('solved', 'ticket', 'No'),
        ],
        lanes: const ['Customer', 'Support', 'Engineering'],
        direction: LayoutDirection.leftToRight,
      ),
      _build(
        const TemplateInfo(id: 'onboarding', title: 'Onboarding Process', description: 'Preparing and welcoming a new team member.', category: 'business'),
        const [
          _Step('start', 'start', 'Offer accepted'),
          _Step('accounts', 'process', 'Create accounts'),
          _Step('equipment', 'process', 'Prepare equipment'),
          _Step('welcome', 'process', 'First-day welcome'),
          _Step('docs', 'document', 'Handbook'),
          _Step('buddy', 'process', 'Assign a buddy'),
          _Step('review', 'decision', '30-day review OK?'),
          _Step('plan', 'process', 'Agree on support plan'),
          _Step('end', 'end', 'Onboarded'),
        ],
        const [
          _Link('start', 'accounts'),
          _Link('start', 'equipment'),
          _Link('accounts', 'welcome'),
          _Link('equipment', 'welcome'),
          _Link('welcome', 'docs'),
          _Link('docs', 'buddy'),
          _Link('buddy', 'review'),
          _Link('review', 'end', 'Yes'),
          _Link('review', 'plan', 'No'),
          _Link('plan', 'review'),
        ],
      ),
      _build(
        const TemplateInfo(id: 'project-delivery', title: 'Project Delivery', description: 'From kickoff to handover, with change requests.', category: 'business'),
        const [
          _Step('start', 'start', 'Kickoff'),
          _Step('scope', 'process', 'Agree on scope'),
          _Step('plan', 'process', 'Plan milestones'),
          _Step('execute', 'process', 'Execute'),
          _Step('change', 'decision', 'Change request?'),
          _Step('assess', 'process', 'Assess impact'),
          _Step('accept', 'decision', 'Accepted by client?'),
          _Step('handover', 'process', 'Handover'),
          _Step('end', 'end', 'Closed'),
        ],
        const [
          _Link('start', 'scope'),
          _Link('scope', 'plan'),
          _Link('plan', 'execute'),
          _Link('execute', 'change'),
          _Link('change', 'assess', 'Yes'),
          _Link('assess', 'plan'),
          _Link('change', 'accept', 'No'),
          _Link('accept', 'handover', 'Yes'),
          _Link('accept', 'execute', 'No'),
          _Link('handover', 'end'),
        ],
      ),
      _build(
        const TemplateInfo(id: 'data-pipeline', title: 'Data Processing Pipeline', description: 'Ingest, validate, transform and publish data.', category: 'software'),
        const [
          _Step('start', 'start', 'New data'),
          _Step('ingest', 'input', 'Ingest'),
          _Step('valid', 'decision', 'Valid?'),
          _Step('quarantine', 'database', 'Quarantine'),
          _Step('transform', 'process', 'Transform'),
          _Step('store', 'database', 'Warehouse'),
          _Step('report', 'output', 'Publish report'),
          _Step('notify', 'output', 'Notify data owner'),
          _Step('end', 'end', 'Done'),
        ],
        const [
          _Link('start', 'ingest'),
          _Link('ingest', 'valid'),
          _Link('valid', 'transform', 'Yes'),
          _Link('valid', 'quarantine', 'No'),
          _Link('quarantine', 'notify'),
          _Link('notify', 'end'),
          _Link('transform', 'store'),
          _Link('store', 'report'),
          _Link('report', 'end'),
        ],
      ),
    ];
