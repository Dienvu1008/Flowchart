import 'dart:convert';
import 'dart:math';

import 'package:flowchart_engine/flowchart_engine.dart';
import 'package:test/test.dart';

import 'support.dart';

FlowchartDocument decoded(String s) => (decodeFlowchart(s) as Decoded).document;

void main() {
  group('canonical encoding', () {
    test('golden: an empty document', () {
      expect(encodeFlowchart(FlowchartDocument(id: 'fc1', createdAt: t0)),
          '{"createdAt":"2026-12-01T08:00:00.000Z","format":"flowchart","formatVersion":1,"id":"fc1","updatedAt":"2026-12-01T08:00:00.000Z"}');
    });

    test('golden: one node and one edge with sorted keys, omitted defaults and canonical numbers', () {
      final d = FlowchartDocument(
        id: 'fc1',
        createdAt: t0,
        nodes: [FlowNode(id: 'a', type: 'process', position: const Point(1.23456, -0.0), size: const Size(100.0, 50.0004), text: 'Hi')],
        edges: [edge('e', 'a', 'a')],
      );
      expect(
          encodeFlowchart(d),
          '{"createdAt":"2026-12-01T08:00:00.000Z","edges":[{"from":"a","id":"e","to":"a"}],"format":"flowchart","formatVersion":1,"id":"fc1",'
          '"nodes":[{"h":50,"id":"a","text":"Hi","type":"process","w":100,"x":1.235,"y":0}],"updatedAt":"2026-12-01T08:00:00.000Z"}');
    });

    test('numbers: no trailing zeros, no negative zero, 0.1+0.2 prints 0.3', () {
      expect(canonicalNumber(0.1 + 0.2), 0.3);
      expect(canonicalNumber(-0.0), 0);
      expect(canonicalNumber(1e-9), 0);
      expect(canonicalNumber(12.5), 12.5);
      expect(canonicalNumber(100), 100);
      expect(() => canonicalNumber(double.infinity), throwsArgumentError);
    });

    test('timestamps are normalized to UTC milliseconds', () {
      final d = FlowchartDocument(id: 'x', createdAt: DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 789));
      expect(encodeFlowchart(d), contains('"createdAt":"2026-01-02T03:04:05.006Z"'));
    });

    test('the same content built in a different operation order encodes to the same bytes', () {
      final ctx = OpContext(NodeTypeRegistry.builtIn());
      final ops = <FlowOp>[
        PutNode(node('a', 'start', 0, 0)),
        PutNode(node('b', 'end', 0, 100)),
        PutNode(node('c', 'process', 50, 50)),
        PutEdge(edge('e1', 'a', 'c')),
        PutEdge(edge('e2', 'c', 'b')),
      ];
      FlowchartDocument build(List<FlowOp> order) => order.fold(emptyDoc(), (d, op) => op.apply(d, ctx).document);
      final forward = build(ops);
      final shuffled = build([ops[2], ops[1], ops[0], ops[4], ops[3]]);
      expect(encodeFlowchart(forward), encodeFlowchart(shuffled));
    });

    test('lists are written sorted by id, lanes by order then id, whatever the insertion order', () {
      final d = FlowchartDocument(
        id: 'x',
        createdAt: t0,
        nodes: [node('z', 'process', 0, 0), node('a', 'process', 0, 0), node('m', 'process', 0, 0)],
        edges: [edge('e9', 'a', 'z'), edge('e1', 'a', 'm'), edge('e5', 'm', 'z')],
        groups: [FlowGroup(id: 'g2', title: '', bounds: const Rect(0, 0, 1, 1)), FlowGroup(id: 'g1', title: '', bounds: const Rect(0, 0, 1, 1))],
        lanes: [FlowLane(id: 'lb', title: '', order: 1, size: 10), FlowLane(id: 'lc', title: '', order: 0, size: 10), FlowLane(id: 'la', title: '', order: 1, size: 10)],
      );
      final j = jsonDecode(encodeFlowchart(d)) as Map<String, Object?>;
      List<Object?> ids(String k) => [for (final o in j[k]! as List<Object?>) (o! as Map<String, Object?>)['id']];
      expect(ids('nodes'), ['a', 'm', 'z']);
      expect(ids('edges'), ['e1', 'e5', 'e9']);
      expect(ids('groups'), ['g1', 'g2']);
      expect(ids('lanes'), ['lc', 'la', 'lb']);
    });

    test('pretty form carries the same content', () {
      final d = loopDoc();
      expect(decoded(encodeFlowchartPretty(d)), d);
      expect(encodeFlowchartPretty(d), contains('\n'));
    });

    test('content fingerprint ignores timestamps only', () {
      final d = loopDoc();
      final later = d.copyWith(updatedAt: DateTime.utc(2030));
      expect(contentFingerprint(d), contentFingerprint(later));
      expect(contentFingerprint(d), isNot(contentFingerprint(d.copyWith(title: 'other'))));
    });
  });

  group('decoding', () {
    test('round trip: decode(encode(x)) equals x and encode is idempotent', () {
      final text = encodeFlowchart(loopDoc());
      final d = decoded(text);
      expect(d, loopDoc());
      expect(encodeFlowchart(d), text);
    });

    test('property: random documents round-trip exactly', () {
      for (var seed = 0; seed < 40; seed++) {
        final d = randomDoc(seed, nodes: 25, edges: 40);
        final text = encodeFlowchart(d);
        final back = decoded(text);
        expect(back, d, reason: 'seed $seed');
        expect(encodeFlowchart(back), text, reason: 'seed $seed');
      }
    });

    test('everything the model can hold survives', () {
      final n = FlowNode(
        id: 'a',
        type: 'acme.custom',
        shape: 'star',
        text: 'Line 1\nLine 2 ünï ✓',
        note: 'a note',
        position: const Point(10.5, 20.25),
        size: const Size(120, 60),
        ports: [
          const FlowPort(id: 'p1', direction: PortDirection.input, anchor: PortAnchor.side(Side.top), label: 'in'),
          const FlowPort(id: 'p2', direction: PortDirection.output, anchor: PortAnchor(0.5, 1), kind: 'data'),
        ],
        style: const BoxStyle(fill: '#FFFFFF', stroke: '#000000AA', textColor: '#111111', strokeWidth: 2, fontSize: 14, bold: true, italic: true, icon: 'bolt'),
        tags: ['x', 'y'],
        refs: [const ResourceRef('task', 't1')],
        subflowId: 'fc9',
        extensions: {'acme': {'k': [1, 2]}},
      );
      final e = FlowEdge(
        id: 'e',
        sourceId: 'a',
        targetId: 'a',
        sourcePortId: 'p2',
        targetPortId: 'p1',
        label: 'again',
        condition: 'n < 3',
        route: RouteMode.curved,
        waypoints: [const Point(1, 2), const Point(3.5, 4)],
        direction: EdgeDirection.both,
        style: const EdgeStyle(stroke: '#FF0000', width: 3, dash: LineDash.dashed),
      );
      final d = FlowchartDocument(
        id: 'fc1',
        title: 'Everything',
        description: 'desc',
        createdAt: t0,
        updatedAt: DateTime.utc(2026, 12, 2),
        settings: const FlowchartSettings(profile: 'strict', direction: LayoutDirection.leftToRight, grid: 10),
        nodes: [n],
        edges: [e],
        groups: [FlowGroup(id: 'g', title: 'G', bounds: const Rect(0, 0, 50, 50), collapsed: true, style: const BoxStyle(fill: '#EEEEEE'))],
        lanes: [FlowLane(id: 'l', title: 'L', order: 2, size: 120, orientation: LaneOrientation.vertical)],
        extensions: {'host': 'x'},
      );
      final back = decoded(encodeFlowchart(d));
      expect(back, d);
      expect(back.nodes['a']!.ports!.last.anchor, const PortAnchor(0.5, 1));
      expect(back.updatedAt, DateTime.utc(2026, 12, 2));
    });

    test('unknown fields at every level survive a round trip', () {
      final text = encodeFlowchart(loopDoc());
      final json = jsonDecode(text) as Map<String, Object?>;
      json['futureTop'] = {'a': 1};
      ((json['nodes']! as List<Object?>).first! as Map<String, Object?>)['futureNode'] = [1, 2, 3];
      ((json['edges']! as List<Object?>).first! as Map<String, Object?>)['futureEdge'] = 'x';
      final out = jsonDecode(encodeFlowchart(decoded(jsonEncode(json)))) as Map<String, Object?>;
      expect(out['futureTop'], {'a': 1});
      expect(((out['nodes']! as List<Object?>).first! as Map<String, Object?>)['futureNode'], [1, 2, 3]);
      expect(((out['edges']! as List<Object?>).first! as Map<String, Object?>)['futureEdge'], 'x');
    });

    test('a newer format version is never decoded and the original text is kept', () {
      const raw = '{"format":"flowchart","formatVersion":99,"id":"x","somethingNew":true}';
      final r = decodeFlowchart(raw);
      expect(r, isA<Unsupported>());
      expect((r as Unsupported).raw, raw);
      expect(r.formatVersion, 99);
      final imp = const NativeJsonImporter().import(raw, ids: SequentialIdGenerator(), documentId: 'x', now: t0);
      expect(imp.ok, isFalse);
      expect(imp.document, isNull);
    });

    test('migrations run in order and the result is the current version', () {
      const old = '{"format":"flowchart","formatVersion":0,"id":"x","name":"Old title"}';
      final r = decodeFlowchart(old, options: CodecOptions(migrations: {0: (j) => {...j, 'title': j['name']}..remove('name')}));
      expect(r, isA<Decoded>());
      expect((r as Decoded).document.title, 'Old title');
      expect(r.migratedFrom, 0);
      expect(decodeFlowchart(old), isA<Malformed>()); // no migration registered
    });

    test('a failing migration is reported, not thrown', () {
      final r = decodeFlowchart('{"format":"flowchart","formatVersion":0,"id":"x"}', options: CodecOptions(migrations: {0: (j) => throw StateError('boom')}));
      expect(r, isA<Malformed>());
    });

    test('malformed input is reported with a rule id and never throws', () {
      for (final bad in [
        '',
        'not json',
        '[]',
        '{}',
        '{"format":"other","formatVersion":1}',
        '{"format":"flowchart"}',
        '{"format":"flowchart","formatVersion":"1","id":"x"}',
        '{"format":"flowchart","formatVersion":1}',
        '{"format":"flowchart","formatVersion":1,"id":"x","nodes":{}}',
        '{"format":"flowchart","formatVersion":1,"id":"x","nodes":[{"id":"a","type":"process","x":"1","y":0,"w":1,"h":1}]}',
        '{"format":"flowchart","formatVersion":1,"id":"x","edges":[{"id":"e","from":"a"}]}',
        '{"format":"flowchart","formatVersion":1,"id":"x","nodes":[{"id":"a","type":"process","x":0,"y":0,"w":1,"h":1,"ports":[{"id":"p","dir":"sideways","anchor":"top"}]}]}',
        '{"format":"flowchart","formatVersion":1,"id":"x","createdAt":"yesterday"}',
      ]) {
        final r = decodeFlowchart(bad);
        expect(r, isA<Malformed>(), reason: bad);
        expect((r as Malformed).problems, isNotEmpty);
        expect(r.problems.first.ruleId, matches(RegExp(r'^S\d{3}$')));
      }
    });

    test('S001 duplicate ids are reported, never merged', () {
      const dup = '{"format":"flowchart","formatVersion":1,"id":"x","nodes":['
          '{"id":"a","type":"process","x":0,"y":0,"w":1,"h":1},{"id":"a","type":"end","x":5,"y":5,"w":1,"h":1}]}';
      final r = decodeFlowchart(dup) as Malformed;
      expect(r.problems.single.ruleId, 'S001');
      expect(r.problems.single.nodeIds, ['a']);
    });

    test('oversized input is refused', () {
      expect(decodeFlowchart('x' * 100, options: const CodecOptions(maxChars: 10)), isA<Malformed>());
    });

    test('structurally odd but well-formed data still loads, so it can be repaired', () {
      const odd = '{"format":"flowchart","formatVersion":1,"id":"x","nodes":[{"id":"a","type":"process","x":0,"y":0,"w":0,"h":1}],'
          '"edges":[{"id":"e","from":"a","to":"ghost"}]}';
      final d = decoded(odd);
      final errs = validateFlowchart(d).where((x) => x.isError).map((x) => x.ruleId).toSet();
      expect(errs, {'S002', 'S004'});
    });

    test('fuzz: mutated and truncated text never throws and always yields a result', () {
      final base = encodeFlowchart(randomDoc(5, nodes: 15, edges: 20));
      final r = Random(99);
      for (var i = 0; i < 600; i++) {
        final chars = base.codeUnits.toList();
        switch (r.nextInt(4)) {
          case 0:
            chars.length = r.nextInt(chars.length);
          case 1:
            chars[r.nextInt(chars.length)] = r.nextInt(128);
          case 2:
            chars.removeAt(r.nextInt(chars.length));
          default:
            chars.insert(r.nextInt(chars.length), r.nextInt(128));
        }
        final res = decodeFlowchart(String.fromCharCodes(chars));
        expect(res, anyOf(isA<Decoded>(), isA<Malformed>(), isA<Unsupported>()));
        if (res is Decoded) {
          // Whatever decodes must also encode and validate without throwing.
          encodeFlowchart(res.document);
          validateFlowchart(res.document);
        }
      }
    });

    test('fuzz: structurally valid JSON with random wrong types never throws', () {
      final r = Random(7);
      Object? junk() => [null, 1, 1.5, 'x', true, <Object?>[], <String, Object?>{}][r.nextInt(7)];
      for (var i = 0; i < 300; i++) {
        final j = jsonDecode(encodeFlowchart(randomDoc(i % 5, nodes: 6, edges: 8))) as Map<String, Object?>;
        final keys = ['nodes', 'edges', 'groups', 'lanes', 'settings', 'title', 'id', 'createdAt', 'extensions'];
        j[keys[r.nextInt(keys.length)]] = junk();
        final res = decodeFlowchart(jsonEncode(j));
        expect(res, anyOf(isA<Decoded>(), isA<Malformed>()));
      }
    });
  });

  group('search', () {
    final d = loopDoc().copyWith(nodes: {
      for (final n in loopDoc().nodes.values) n.id: n.id == 'f' ? n.copyWith(note: 'Re-check the fix', tags: ['repair']) : n,
    });

    test('finds text, notes, tags and edge labels with offsets, case-insensitively', () {
      final m = searchFlowchart(d, const SearchQuery('FIX'));
      expect(m.map((x) => '${x.target.name}:${x.id}:${x.field.name}'), ['node:f:text', 'node:f:note']);
      expect(m.first.start, 0);
      expect(m.first.end, 3);
      expect(searchFlowchart(d, const SearchQuery('yes')).single.field, SearchField.edgeLabel);
      expect(searchFlowchart(d, const SearchQuery('repair')).single.field, SearchField.tags);
    });

    test('options: case sensitivity, fields and types', () {
      expect(searchFlowchart(d, const SearchQuery('FIX', caseSensitive: true)), isEmpty);
      expect(searchFlowchart(d, const SearchQuery('fix', fields: {SearchField.note})).single.field, SearchField.note);
      expect(searchFlowchart(d, const SearchQuery('o', types: {'end'})).map((m) => m.id), ['e']);
      expect(nodesOfType(d, {'decision', 'end'}), ['d', 'e']);
    });

    test('empty query finds nothing; special characters are literal; results are ordered', () {
      expect(searchFlowchart(d, const SearchQuery('')), isEmpty);
      expect(searchFlowchart(d, const SearchQuery('.*')), isEmpty);
      final ms = searchFlowchart(randomDoc(1), const SearchQuery('node'));
      final keys = ms.map((m) => '${m.target.index}|${m.id}|${m.field.index}|${m.start}').toList();
      expect(ms, isNotEmpty);
      expect(keys.toSet().length, keys.length);
    });
  });

  group('interop contracts', () {
    test('native exporter and importer round trip', () {
      final d = loopDoc();
      final out = const NativeJsonExporter().export(d);
      expect(out.text, encodeFlowchart(d));
      expect(out.bytes, isNull);
      final back = const NativeJsonImporter().import(out.text!, ids: SequentialIdGenerator(), documentId: 'zz', now: t0);
      expect(back.ok, isTrue);
      expect(back.document, d);
      expect(back.losses, isEmpty);
    });

    test('native importer reports damaged input as errors', () {
      final r = const NativeJsonImporter().import('{', ids: SequentialIdGenerator(), documentId: 'zz', now: t0);
      expect(r.ok, isFalse);
      expect(r.errors, isNotEmpty);
    });
  });
}
