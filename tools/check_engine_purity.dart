// Checks that packages/flowchart_engine stays pure (ADR-0002):
//  - lib/ imports only relative files, this package, and an allow-list of
//    platform-independent dart: libraries;
//  - pubspec.yaml declares no runtime dependencies.
// Run from the repository root: dart run tools/check_engine_purity.dart
import 'dart:io';

const allowedDartLibraries = {'dart:core', 'dart:math', 'dart:convert', 'dart:collection', 'dart:typed_data'};

void main() {
  final violations = <String>[];
  final lib = Directory('packages/flowchart_engine/lib');
  if (!lib.existsSync()) {
    stderr.writeln('packages/flowchart_engine/lib not found (run from the repository root)');
    exit(2);
  }
  final importPattern = RegExp(r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''', multiLine: true);
  for (final f in lib.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    final text = f.readAsStringSync();
    for (final m in importPattern.allMatches(text)) {
      final uri = m.group(1)!;
      final ok = uri.startsWith('dart:')
          ? allowedDartLibraries.contains(uri)
          : (!uri.contains(':') || uri.startsWith('package:flowchart_engine/'));
      if (!ok) violations.add('${f.path}: forbidden import $uri');
    }
  }

  final pubspec = File('packages/flowchart_engine/pubspec.yaml').readAsStringSync();
  final lines = pubspec.split('\n');
  var inDeps = false;
  for (final raw in lines) {
    final line = raw.trimRight();
    if (RegExp(r'^dependencies:\s*$').hasMatch(line)) {
      inDeps = true;
      continue;
    }
    if (inDeps) {
      if (line.isEmpty || line.startsWith('#')) continue;
      if (RegExp(r'^\s+\S').hasMatch(line)) {
        violations.add('pubspec.yaml: runtime dependency "${line.trim()}"');
      } else {
        inDeps = false;
      }
    }
  }

  if (violations.isEmpty) {
    stdout.writeln('flowchart_engine purity OK');
    return;
  }
  stderr.writeln('flowchart_engine purity FAILED:');
  for (final v in violations) {
    stderr.writeln('  $v');
  }
  exit(1);
}
