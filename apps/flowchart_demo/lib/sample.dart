import 'package:flowchart_engine/flowchart_engine.dart' as fe;

/// A small order-handling process with a decision, a retry loop, a group and
/// an annotation. Used for the first start and as the "New sample" content.
fe.FlowchartDocument sampleDocument({String id = 'sample-order', DateTime? now}) {
  final t = (now ?? DateTime.now()).toUtc();
  fe.FlowNode n(String id, String type, double x, double y, String text, {double? w, double? h, String? group}) {
    final reg = fe.NodeTypeRegistry.builtIn();
    final s = reg.defaultSizeOf(type);
    return fe.FlowNode(id: id, type: type, position: fe.Point(x, y), size: fe.Size(w ?? s.width, h ?? s.height), text: text, groupId: group);
  }

  fe.FlowEdge e(String id, String from, String to, {String? label, String? fromPort, String? toPort}) =>
      fe.FlowEdge(id: id, sourceId: from, targetId: to, label: label, sourcePortId: fromPort, targetPortId: toPort);

  return fe.FlowchartDocument(
    id: id,
    title: 'Order handling',
    description: 'A sample process: check stock, pay, ship.',
    createdAt: t,
    nodes: [
      n('start', 'start', 280, 0, 'Order received'),
      n('stock', 'decision', 260, 120, 'In stock?'),
      n('pay', 'process', 40, 280, 'Take payment', group: 'g1'),
      n('back', 'process', 500, 280, 'Order from supplier'),
      n('ship', 'process', 40, 420, 'Ship order', group: 'g1'),
      n('db', 'database', 300, 400, 'Orders'),
      n('done', 'end', 60, 560, 'Done', group: 'g1'),
      n('note', 'annotation', 540, 60, 'Stock is checked against the warehouse system.', w: 200, h: 90),
    ],
    edges: [
      e('e1', 'start', 'stock'),
      e('e2', 'stock', 'pay', label: 'yes', fromPort: 'left', toPort: 'top'),
      e('e3', 'stock', 'back', label: 'no', fromPort: 'right', toPort: 'top'),
      e('e4', 'pay', 'ship'),
      e('e5', 'back', 'stock', label: 'arrived', fromPort: 'right', toPort: 'right'),
      e('e6', 'ship', 'done'),
      e('e7', 'ship', 'db', label: 'record'),
    ],
    groups: [
      fe.FlowGroup(id: 'g1', title: 'Fulfilment', bounds: const fe.Rect(10, 240, 250, 400)),
    ],
  );
}

/// An empty diagram.
fe.FlowchartDocument blankDocument(String id, {DateTime? now}) => fe.FlowchartDocument(id: id, title: 'Untitled', createdAt: (now ?? DateTime.now()).toUtc());
