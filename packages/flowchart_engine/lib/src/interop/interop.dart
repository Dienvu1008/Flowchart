import '../codec/codec.dart';
import '../model/document.dart';
import '../util/ids.dart';
import '../validate/diagnostics.dart';

/// How a conversion treated a piece of information.
enum LossKind {
  /// Not represented in the target; the information is gone.
  dropped,

  /// Represented approximately (for example a shape mapped to a close one).
  approximated,

  /// Not understood, but kept as extension data so it can be written back.
  preserved,
}

/// One entry of a conversion report. A conversion that changes or discards
/// anything must say so; it never does so silently.
class LossItem {
  const LossItem(this.kind, this.code, this.message, {this.location});
  final LossKind kind;

  /// A stable short code such as `mermaid.style.ignored`.
  final String code;
  final String message;

  /// Where in the source (line, key path, cell id), when known.
  final String? location;

  @override
  String toString() => '${kind.name} $code: $message${location == null ? '' : ' ($location)'}';
}

/// The outcome of an import. [document] is null when nothing usable could be
/// read; [errors] then say why. [losses] lists everything that did not
/// survive or was approximated.
class ImportResult {
  const ImportResult({this.document, this.losses = const [], this.errors = const []});
  final FlowchartDocument? document;
  final List<LossItem> losses;
  final List<Diagnostic> errors;

  bool get ok => document != null && errors.isEmpty;
}

/// Reads one external format into a flowchart. Implementations live in their
/// own libraries; none of them is the model.
abstract interface class FlowchartImporter {
  /// A short id such as `native`, `mermaid`, `drawio`.
  String get formatId;

  /// Reads [source]. New items get ids from [ids]; the document gets [documentId]
  /// and [now] as its creation time. Must not throw for bad input.
  ImportResult import(String source, {required IdGenerator ids, required String documentId, required DateTime now});
}

/// The outcome of an export. Exactly one of [text] and [bytes] is set when
/// the export succeeded.
class ExportResult {
  const ExportResult({this.text, this.bytes, this.losses = const []});
  final String? text;
  final List<int>? bytes;
  final List<LossItem> losses;
}

/// Writes a flowchart in one external format.
abstract interface class FlowchartExporter {
  String get formatId;

  /// File extension without the dot, for example `json`.
  String get fileExtension;

  ExportResult export(FlowchartDocument doc);
}

/// The canonical format as an importer. A newer-version or damaged document
/// is reported as an error and never converted.
class NativeJsonImporter implements FlowchartImporter {
  const NativeJsonImporter();

  @override
  String get formatId => 'native';

  @override
  ImportResult import(String source, {required IdGenerator ids, required String documentId, required DateTime now}) {
    final r = decodeFlowchart(source);
    return switch (r) {
      Decoded(:final document) => ImportResult(document: document),
      Unsupported(:final formatVersion) => ImportResult(errors: [
          Diagnostic(ruleId: 'S006', severity: Severity.error, message: 'This document was written by a newer format version ($formatVersion) and cannot be imported.')
        ]),
      Malformed(:final problems) => ImportResult(errors: problems),
    };
  }
}

/// The canonical format as an exporter.
class NativeJsonExporter implements FlowchartExporter {
  const NativeJsonExporter({this.pretty = false});
  final bool pretty;

  @override
  String get formatId => 'native';

  @override
  String get fileExtension => 'json';

  @override
  ExportResult export(FlowchartDocument doc) => ExportResult(text: pretty ? encodeFlowchartPretty(doc) : encodeFlowchart(doc));
}
