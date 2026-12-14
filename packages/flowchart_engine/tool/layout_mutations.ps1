$ErrorActionPreference = 'Continue'
$file = 'D:\Workspace\Flowchart\packages\flowchart_engine\lib\src\layout\layered_layout.dart'
$cases = @(
  @('averaging pulls apart', '    layer[i].pos = (fwd[i] + bwd[i]) / 2;', '    layer[i].pos = desired[i];'),
  @('no crossing reduction', '  for (var s = 0; s < options.sweeps && bestCross > 0; s++) {', '  for (var s = 0; s < 0; s++) {'),
  @('no cycle removal', '          reversed.add((u, v));', '          state[u] = state[u]!;'),
  @('lanes not sized', '        if (counts[k] > 0) need[k] = math.max(need[k], sums[k] + gap * (counts[k] - 1));', '        if (counts[k] < 0) need[k] = 0;'),
  @('no anchoring', '    final dx = before.left - after.left, dy = before.top - after.top;', '    final dx = 0.0 * before.left, dy = 0.0 * after.top;')
)
foreach ($c in $cases) {
  $orig = [IO.File]::ReadAllText($file)
  if (-not $orig.Contains($c[1])) { Write-Output "$($c[0]) : PATTERN NOT FOUND"; continue }
  [IO.File]::WriteAllText($file, $orig.Replace($c[1], $c[2]))
  try { $o = (cmd /c "dart test test/layout_test.dart -r compact 2>&1" | Out-String) } finally { [IO.File]::WriteAllText($file, $orig) }
  Write-Output "$($c[0]) : detected=$($o -match 'Some tests failed')"
}
cmd /c "dart test test/layout_test.dart -r compact 2>&1" | Select-Object -Last 1
