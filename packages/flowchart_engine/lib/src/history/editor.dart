import '../model/document.dart';
import '../ops/operations.dart';
import '../types/registry.dart';

class _Step {
  _Step(this.label, this.undo, this.redo);
  final String label;
  final FlowOp undo;
  final FlowOp redo;
}

/// Holds the current document and its undo/redo history.
///
/// Every change goes through [apply]. Several applications can be grouped
/// into one undo step with [beginTransaction] and [endTransaction] (for
/// example, all the moves of one drag).
class FlowchartEditor {
  FlowchartEditor(FlowchartDocument document, {OpContext? context, this.historyLimit = 200})
      : _document = document,
        context = context ?? OpContext(NodeTypeRegistry.builtIn());

  final OpContext context;
  final int historyLimit;
  FlowchartDocument _document;
  final List<_Step> _undo = [];
  final List<_Step> _redo = [];

  int _depth = 0;
  final List<FlowOp> _txUndo = [];
  final List<FlowOp> _txRedo = [];
  String _txLabel = '';
  FlowchartDocument? _txStart;

  FlowchartDocument get document => _document;
  bool get canUndo => _undo.isNotEmpty && _depth == 0;
  bool get canRedo => _redo.isNotEmpty && _depth == 0;
  bool get inTransaction => _depth > 0;
  String? get undoLabel => _undo.isEmpty ? null : _undo.last.label;
  String? get redoLabel => _redo.isEmpty ? null : _redo.last.label;

  /// Applies [op]. Returns false when it changed nothing. Throws
  /// [OperationRejected] when it cannot be applied; the document is then
  /// unchanged, and an open transaction stays open.
  bool apply(FlowOp op) {
    final o = op.apply(_document, context);
    if (identical(o.document, _document)) return false;
    _document = o.document;
    if (_depth > 0) {
      _txUndo.add(o.inverse);
      _txRedo.add(op);
    } else {
      _push(_Step(op.label, o.inverse, op));
    }
    return true;
  }

  void _push(_Step s) {
    _undo.add(s);
    if (_undo.length > historyLimit) _undo.removeAt(0);
    _redo.clear();
  }

  void beginTransaction(String label) {
    if (_depth == 0) {
      _txUndo.clear();
      _txRedo.clear();
      _txLabel = label;
      _txStart = _document;
    }
    _depth++;
  }

  /// Closes a transaction. The outermost one becomes a single undo step (or
  /// nothing, if it changed nothing).
  void endTransaction() {
    if (_depth == 0) throw StateError('no transaction is open');
    _depth--;
    if (_depth == 0 && _txRedo.isNotEmpty) {
      _push(_Step(_txLabel, Batch(_txLabel, _txUndo.reversed.toList()), Batch(_txLabel, List.of(_txRedo))));
    }
  }

  /// Abandons every open transaction: the document returns to what it was
  /// when the outermost one began, and no history entry is made. Used to
  /// cancel a drag. Does nothing when no transaction is open.
  void rollbackTransaction() {
    if (_depth == 0) return;
    _document = _txStart ?? _document;
    _depth = 0;
    _txUndo.clear();
    _txRedo.clear();
    _txStart = null;
  }
  /// Runs [body] as one undo step. If it throws, everything it applied is
  /// rolled back and the error is rethrown.
  T transaction<T>(String label, T Function() body) {
    final before = _document;
    final undoLen = _txUndo.length;
    final redoLen = _txRedo.length;
    beginTransaction(label);
    try {
      final r = body();
      endTransaction();
      return r;
    } catch (_) {
      _document = before;
      _txUndo.length = undoLen < _txUndo.length ? undoLen : _txUndo.length;
      _txRedo.length = redoLen < _txRedo.length ? redoLen : _txRedo.length;
      _depth--;
      rethrow;
    }
  }

  bool undo() {
    if (!canUndo) return false;
    final s = _undo.removeLast();
    _document = s.undo.apply(_document, context).document;
    _redo.add(s);
    return true;
  }

  bool redo() {
    if (!canRedo) return false;
    final s = _redo.removeLast();
    _document = s.redo.apply(_document, context).document;
    _undo.add(s);
    return true;
  }

  void clearHistory() {
    _undo.clear();
    _redo.clear();
  }

  /// Replaces the document (for example after loading) and clears history.
  void reset(FlowchartDocument document) {
    _document = document;
    clearHistory();
    _depth = 0;
    _txUndo.clear();
    _txRedo.clear();
  }
}
