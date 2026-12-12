import '../model/geometry.dart';
import '../model/node.dart';
import '../model/port.dart';

/// What a node type means for the process, independent of how it is drawn.
/// Diagnostics and graph rules use the role, so a custom type such as
/// `acme.review` can say it behaves like a process step.
enum NodeRole { start, end, process, decision, subprocess, connector, annotation }

/// A semantic node type: its meaning, default look and default ports.
class NodeTypeDefinition {
  NodeTypeDefinition({
    required this.id,
    required this.role,
    required this.defaultShape,
    required this.defaultSize,
    List<FlowPort>? defaultPorts,
  }) : defaultPorts = List.unmodifiable(defaultPorts ?? fourSidePorts());

  final String id;
  final NodeRole role;
  final String defaultShape;
  final Size defaultSize;
  final List<FlowPort> defaultPorts;
}

/// Ports `top`, `right`, `bottom`, `left`, each usable in both directions.
List<FlowPort> fourSidePorts({Set<Side> asInput = const {}, Set<Side> asOutput = const {}}) => [
      for (final s in Side.values)
        FlowPort(
          id: s.name,
          direction: asInput.contains(s) ? PortDirection.input : (asOutput.contains(s) ? PortDirection.output : PortDirection.both),
          anchor: PortAnchor.side(s),
        ),
    ];

/// Built-in shape ids. A shape is only a name here; the renderer draws it.
const List<String> builtInShapes = [
  'oval',
  'rectangle',
  'roundedRectangle',
  'diamond',
  'parallelogram',
  'document',
  'cylinder',
  'doubleRectangle',
  'circle',
  'pentagon',
  'trapezoid',
  'hexagon',
  'callout',
];

/// The set of node types and shapes known to a host. Immutable; extend with
/// [withType] and [withShape]. Unknown types and shapes in a document are not
/// errors: they are kept and drawn with a fallback.
class NodeTypeRegistry {
  NodeTypeRegistry._(this._types, this._shapes);

  factory NodeTypeRegistry.builtIn() {
    final types = <String, NodeTypeDefinition>{
      for (final d in [
        NodeTypeDefinition(
            id: 'start',
            role: NodeRole.start,
            defaultShape: 'oval',
            defaultSize: const Size(120, 60),
            defaultPorts: fourSidePorts(asOutput: {Side.right, Side.bottom, Side.left}, asInput: {Side.top})),
        NodeTypeDefinition(
            id: 'end',
            role: NodeRole.end,
            defaultShape: 'oval',
            defaultSize: const Size(120, 60),
            defaultPorts: fourSidePorts(asInput: {Side.top, Side.left, Side.right}, asOutput: {Side.bottom})),
        NodeTypeDefinition(id: 'process', role: NodeRole.process, defaultShape: 'rectangle', defaultSize: const Size(140, 70)),
        NodeTypeDefinition(id: 'decision', role: NodeRole.decision, defaultShape: 'diamond', defaultSize: const Size(140, 90)),
        NodeTypeDefinition(id: 'input', role: NodeRole.process, defaultShape: 'parallelogram', defaultSize: const Size(140, 70)),
        NodeTypeDefinition(id: 'output', role: NodeRole.process, defaultShape: 'parallelogram', defaultSize: const Size(140, 70)),
        NodeTypeDefinition(id: 'document', role: NodeRole.process, defaultShape: 'document', defaultSize: const Size(140, 80)),
        NodeTypeDefinition(id: 'database', role: NodeRole.process, defaultShape: 'cylinder', defaultSize: const Size(110, 90)),
        NodeTypeDefinition(id: 'subprocess', role: NodeRole.subprocess, defaultShape: 'doubleRectangle', defaultSize: const Size(150, 70)),
        NodeTypeDefinition(id: 'connector', role: NodeRole.connector, defaultShape: 'circle', defaultSize: const Size(40, 40)),
        NodeTypeDefinition(id: 'manualOperation', role: NodeRole.process, defaultShape: 'trapezoid', defaultSize: const Size(150, 70)),
        NodeTypeDefinition(
            id: 'annotation',
            role: NodeRole.annotation,
            defaultShape: 'callout',
            defaultSize: const Size(160, 80),
            defaultPorts: fourSidePorts()),
      ])
        d.id: d,
    };
    return NodeTypeRegistry._(types, {...builtInShapes});
  }

  final Map<String, NodeTypeDefinition> _types;
  final Set<String> _shapes;

  /// Fallback for unknown types: an ordinary process step.
  static final NodeTypeDefinition _fallback =
      NodeTypeDefinition(id: '?', role: NodeRole.process, defaultShape: 'rectangle', defaultSize: const Size(140, 70));

  Iterable<NodeTypeDefinition> get types => _types.values;
  Iterable<String> get shapes => _shapes;

  bool isKnownType(String type) => _types.containsKey(type);
  bool isKnownShape(String shape) => _shapes.contains(shape);

  NodeTypeDefinition? definitionOf(String type) => _types[type];

  /// Registers or replaces a type.
  NodeTypeRegistry withType(NodeTypeDefinition d) => NodeTypeRegistry._({..._types, d.id: d}, {..._shapes, d.defaultShape});

  NodeTypeRegistry withShape(String shape) => NodeTypeRegistry._(_types, {..._shapes, shape});

  /// Role of a node; unknown types behave as process steps.
  NodeRole roleOf(FlowNode n) => (_types[n.type] ?? _fallback).role;

  /// The shape drawn for [n]: its own, else the default of its type.
  String shapeOf(FlowNode n) => n.shape ?? (_types[n.type] ?? _fallback).defaultShape;

  Size defaultSizeOf(String type) => (_types[type] ?? _fallback).defaultSize;

  /// The ports of [n]: its own list, else the defaults of its type.
  List<FlowPort> portsOf(FlowNode n) => n.ports ?? (_types[n.type] ?? _fallback).defaultPorts;

  FlowPort? portOf(FlowNode n, String portId) {
    for (final p in portsOf(n)) {
      if (p.id == portId) return p;
    }
    return null;
  }
}
