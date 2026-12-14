import 'package:flowchart_engine/flowchart_engine.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final lib = TemplateLibrary.builtIn();

  test('the nine required templates exist', () {
    expect(lib.templates.map((t) => t.info.title).toSet(), {
      'Basic Process',
      'Decision Flow',
      'Software Development Lifecycle',
      'Bug Report and Resolution',
      'Approval Workflow',
      'Customer Support Workflow',
      'Onboarding Process',
      'Project Delivery',
      'Data Processing Pipeline',
    });
  });

  test('every template is a sound process: no errors and no process warnings, nodes do not overlap', () {
    for (final t in lib.templates) {
      final findings = validateFlowchart(t.document, profile: DiagramProfile.process);
      expect(findings.where((d) => d.severity != Severity.info), isEmpty, reason: '${t.info.id}: $findings');
      final ns = t.document.nodesSorted;
      for (var i = 0; i < ns.length; i++) {
        for (var j = i + 1; j < ns.length; j++) {
          expect(ns[i].bounds.overlaps(ns[j].bounds), isFalse, reason: '${t.info.id}: ${ns[i].id}/${ns[j].id}');
        }
      }
    }
  });

  test('swimlane templates keep each step in its lane', () {
    for (final id in ['approval', 'customer-support']) {
      final d = lib.byId(id)!.document;
      expect(d.lanes, isNotEmpty);
      for (final n in d.nodesSorted) {
        expect(laneAt(d, n.bounds.center), n.laneId, reason: '$id ${n.id}');
      }
    }
  });

  test('templates are deterministic: building twice gives the same JSON', () {
    final a = builtInTemplates().map((t) => t.toJson()).toList();
    final b = builtInTemplates().map((t) => t.toJson()).toList();
    expect(a, b);
  });

  test('instantiating gives a new document with its own id and time and no template metadata', () {
    final t = lib.byId('decision-flow')!;
    final d = t.instantiate(documentId: 'mine', now: t0);
    expect(d.id, 'mine');
    expect(d.createdAt, t0);
    expect(d.title, 'Decision Flow');
    expect(d.extensions.containsKey('template'), isFalse);
    expect(d.extensions['fromTemplate'], {'id': 'decision-flow', 'version': 1});
    expect(d.nodes.length, t.document.nodes.length);
    expect(decodeFlowchart(encodeFlowchart(d)), isA<Decoded>());
  });

  test('a template can be added from JSON without engine changes, and round-trips', () {
    final json = lib.byId('basic-process')!.toJson().replaceAll('"basic-process"', '"my-template"').replaceAll('"Basic Process"', '"My Template"');
    final mine = FlowchartTemplate.fromJson(json);
    expect(mine.info.id, 'my-template');
    expect(mine.info.title, 'My Template');
    final bigger = lib.withTemplate(mine);
    expect(bigger.byId('my-template'), isNotNull);
    expect(lib.byId('my-template'), isNull, reason: 'libraries are immutable');
    expect(FlowchartTemplate.fromJson(mine.toJson()).toJson(), mine.toJson());
  });

  test('bad template JSON is refused with a clear error', () {
    expect(() => FlowchartTemplate.fromJson('{'), throwsFormatException);
    expect(() => FlowchartTemplate.fromJson(encodeFlowchart(loopDoc())), throwsFormatException);
    final noTitle = encodeFlowchart(loopDoc().copyWith(extensions: {
      'template': {'id': 'x'}
    }));
    expect(() => FlowchartTemplate.fromJson(noTitle), throwsFormatException);
  });
}
