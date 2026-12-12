$ErrorActionPreference = 'Stop'
function Mut($file, $from, $to, $name) {
  $t = [IO.File]::ReadAllText($file)
  if (-not $t.Contains($from)) { Write-Output "$name : PATTERN NOT FOUND"; return }
  [IO.File]::WriteAllText($file, $t.Replace($from, $to))
  try {
    $o = (dart test -r compact 2>&1 | Out-String)
    $detected = $o -match 'Some tests failed'
  } finally {
    [IO.File]::WriteAllText($file, $t)
  }
  Write-Output "$name : mutation detected by tests = $detected"
}
Mut 'lib\src\ops\operations.dart' '[for (final n in removedNodes) PutNode(n), for (final e in removedEdges) PutEdge(e)]' '[for (final n in removedNodes) PutNode(n)]' 'undo forgets removed edges'
Mut 'lib\src\validate\validator.dart' 'if (outs.length < 2) {' 'if (outs.length < 1) {' 'decision needs only one path'
Mut 'lib\src\util\json.dart' '(v * 1000).round() / 1000' '(v * 100).round() / 100' 'rounding to 2 decimals'
Mut 'lib\src\model\document.dart' "n.toJson()]," "n.toJson()].reversed.toList()," 'reversed node list'
Mut 'lib\src\graph\graph.dart' 'case EdgeDirection.backward:
          add(e.targetId, e.sourceId);' 'case EdgeDirection.backward:
          add(e.sourceId, e.targetId);' 'backward edge flows forward'
Write-Output 'final run on restored sources:'
dart test -r compact 2>&1 | Select-Object -Last 1
