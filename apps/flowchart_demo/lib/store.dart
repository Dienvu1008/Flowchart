import 'dart:io';
import 'dart:typed_data';

import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:path_provider/path_provider.dart';

/// A flowchart file found on disk.
class StoredFlowchart {
  const StoredFlowchart(this.file, this.title, this.modified, {this.readable = true, this.problem});
  final File file;
  final String title;
  final DateTime modified;

  /// False for files written by a newer format version or damaged files.
  /// They are listed but never opened for editing or overwritten.
  final bool readable;
  final String? problem;
}

/// Saves flowcharts as canonical JSON files in the app's documents folder.
/// This is the demo's persistence; LifeFlow uses its own database instead.
class FlowchartStore {
  FlowchartStore(this.directory);

  final Directory directory;

  static Future<FlowchartStore> open() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}flowcharts');
    await dir.create(recursive: true);
    return FlowchartStore(dir);
  }

  File fileFor(String documentId) => File('${directory.path}${Platform.pathSeparator}$documentId.flowchart.json');

  /// Writes to a temporary file and renames it, so a crash cannot leave a
  /// half-written document.
  Future<File> save(fe.FlowchartDocument doc) async {
    final target = fileFor(doc.id);
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(fe.encodeFlowchart(doc), flush: true);
    return tmp.rename(target.path);
  }

  Future<fe.DecodeResult> read(File f) async => fe.decodeFlowchart(await f.readAsString());

  Future<List<StoredFlowchart>> list() async {
    final out = <StoredFlowchart>[];
    await for (final e in directory.list()) {
      if (e is! File || !e.path.endsWith('.flowchart.json')) continue;
      final modified = (await e.stat()).modified;
      final r = await read(e);
      switch (r) {
        case fe.Decoded(:final document):
          out.add(StoredFlowchart(e, document.title.isEmpty ? 'Untitled' : document.title, modified));
        case fe.Unsupported(:final formatVersion):
          out.add(StoredFlowchart(e, e.uri.pathSegments.last, modified, readable: false, problem: 'Written by a newer version (format $formatVersion)'));
        case fe.Malformed(:final problems):
          out.add(StoredFlowchart(e, e.uri.pathSegments.last, modified, readable: false, problem: problems.first.message));
      }
    }
    out.sort((a, b) => b.modified.compareTo(a.modified));
    return out;
  }

  /// Saves exported image bytes next to the documents and returns the file.
  Future<File> saveExport(Uint8List bytes, String title) async {
    final dir = Directory('${directory.path}${Platform.pathSeparator}exports');
    await dir.create(recursive: true);
    final safe = title.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim();
    final f = File('${dir.path}${Platform.pathSeparator}${safe.isEmpty ? 'flowchart' : safe}.png');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }
}
