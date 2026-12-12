<#
Compara dos corridas del MISMO SO (antes/despues de un cambio) y genera una tabla markdown.
Sin dependencias (PowerShell 5.1+). Misma logica de agregacion que tools/compare.py.

  powershell -ExecutionPolicy Bypass -File tools\compare_before_after.ps1 -Before A\results.json -After B\results.json -Md results\x.md [-Changes "texto"]

Criterio: "significativo" si p (Welch, 2 colas) < 0.05 Y |Δ% medianas| > max(CV antes, CV despues); si no, "ruido".
El primer arranque (n=1) no tiene p: "n=1 (orientativo)". Corridas con timeout se excluyen y quedan contadas en n.
#>
param([Parameter(Mandatory)][string]$Before, [Parameter(Mandatory)][string]$After, [Parameter(Mandatory)][string]$Md,
      [string]$Title = 'Windows: antes vs despues de la optimizacion', [string]$Changes = '')

function Get-Betacf([double]$a, [double]$b, [double]$x) {
  $qab = $a + $b; $qap = $a + 1; $qam = $a - 1; $c = 1.0; $d = 1 - $qab * $x / $qap
  if ([math]::Abs($d) -lt 1e-30) { $d = 1e-30 }; $d = 1 / $d; $h = $d
  for ($m = 1; $m -lt 200; $m++) {
    $m2 = 2 * $m
    $aa = $m * ($b - $m) * $x / (($qam + $m2) * ($a + $m2))
    $d = 1 + $aa * $d; if ([math]::Abs($d) -lt 1e-30) { $d = 1e-30 }; $d = 1 / $d
    $c = 1 + $aa / $c; if ([math]::Abs($c) -lt 1e-30) { $c = 1e-30 }; $h *= $d * $c
    $aa = -($a + $m) * ($qab + $m) * $x / (($a + $m2) * ($qap + $m2))
    $d = 1 + $aa * $d; if ([math]::Abs($d) -lt 1e-30) { $d = 1e-30 }; $d = 1 / $d
    $c = 1 + $aa / $c; if ([math]::Abs($c) -lt 1e-30) { $c = 1e-30 }
    $de = $d * $c; $h *= $de; if ([math]::Abs($de - 1) -lt 3e-12) { break }
  }
  $h
}
function Get-LnGamma([double]$z) {  # Lanczos
  $g = 7; $co = 0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313, -176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7
  if ($z -lt 0.5) { return [math]::Log([math]::PI / [math]::Abs([math]::Sin([math]::PI * $z))) - (Get-LnGamma (1 - $z)) }
  $z -= 1; $x = $co[0]; for ($i = 1; $i -lt $g + 2; $i++) { $x += $co[$i] / ($z + $i) }
  $t = $z + $g + 0.5
  0.5 * [math]::Log(2 * [math]::PI) + ($z + 0.5) * [math]::Log($t) - $t + [math]::Log($x)
}
function Get-Betai([double]$a, [double]$b, [double]$x) {
  if ($x -le 0) { return 0.0 }; if ($x -ge 1) { return 1.0 }
  $bt = [math]::Exp((Get-LnGamma ($a + $b)) - (Get-LnGamma $a) - (Get-LnGamma $b) + $a * [math]::Log($x) + $b * [math]::Log(1 - $x))
  if ($x -lt ($a + 1) / ($a + $b + 2)) { return $bt * (Get-Betacf $a $b $x) / $a }
  1 - $bt * (Get-Betacf $b $a (1 - $x)) / $b
}
function Get-Stats([double[]]$v) {
  $n = $v.Count; if ($n -eq 0) { return $null }
  $s = $v | Sort-Object; $mean = ($v | Measure-Object -Average).Average
  $med = if ($n % 2) { $s[[int][math]::Floor($n / 2)] } else { ($s[$n / 2 - 1] + $s[$n / 2]) / 2 }
  $var = if ($n -gt 1) { (($v | ForEach-Object { ($_ - $mean) * ($_ - $mean) }) | Measure-Object -Sum).Sum / ($n - 1) } else { 0.0 }
  $sd = [math]::Sqrt($var)
  [pscustomobject]@{ n = $n; median = $med; mean = $mean; var = $var; cv = $(if ($mean) { 100 * $sd / $mean } else { 0 }) }
}
function Get-WelchP($A, $B) {
  if ($A.n -lt 2 -or $B.n -lt 2) { return $null }
  $va = $A.var / $A.n; $vb = $B.var / $B.n; if ($va + $vb -eq 0) { return $null }
  $t = ($B.mean - $A.mean) / [math]::Sqrt($va + $vb)
  $df = [math]::Pow($va + $vb, 2) / (($va * $va) / ($A.n - 1) + ($vb * $vb) / ($B.n - 1))
  Get-Betai ($df / 2) 0.5 ($df / ($df + $t * $t))
}
function Get-Collected($run) {
  $vals = @{}; $meta = @{}; $tmo = @{}
  foreach ($s in $run.samples) {
    if ($s.category -notin 'disk', 'app') { continue }
    $grp = if ($s.group) { $s.group } else { $s.target }
    if ($s.warmup) {
      if ($s.category -eq 'app' -and $s.test -eq 'launch_ready' -and $null -ne $s.value) {
        $k = "app|launch_first|$grp"; $vals[$k] = [System.Collections.Generic.List[double]]::new(); $vals[$k].Add([double]$s.value); $meta[$k] = @('s', $false, $s.target)
      }
      continue
    }
    $k = "$($s.category)|$($s.test)|$grp"
    if ($null -eq $s.value) { $tmo[$k] = 1 + [int]$tmo[$k]; continue }
    if (-not $vals.ContainsKey($k)) { $vals[$k] = [System.Collections.Generic.List[double]]::new() }
    $vals[$k].Add([double]$s.value); $meta[$k] = @($s.unit, [bool]$s.higher_is_better, $s.target)
  }
  @{ vals = $vals; meta = $meta; tmo = $tmo }
}

$A = Get-Content $Before -Raw -Encoding UTF8 | ConvertFrom-Json
$B = Get-Content $After -Raw -Encoding UTF8 | ConvertFrom-Json
$ca = Get-Collected $A; $cb = Get-Collected $B
$nice = @{ launch_ready = 'listo (en caliente)'; launch_first = 'primer arranque'; launch_window = 'ventana visible'; close = 'cierre' }
$keys = @($ca.vals.Keys) + @($cb.vals.Keys) | Sort-Object -Unique | Sort-Object { $p = $_ -split '\|'; "{0}|{1}|{2}" -f ($(if ($p[0] -eq 'app') { 0 } else { 1 })), $p[2], $p[1] }
$inv = [Globalization.CultureInfo]::InvariantCulture
function F([double]$x) { if ([math]::Abs($x) -lt 100) { $x.ToString('0.000', $inv) } else { $x.ToString('0.0', $inv) } }

$L = [System.Collections.Generic.List[string]]::new()
$L.Add("# $Title"); $L.Add('')
foreach ($pair in @(@('Antes', $A, $Before), @('Despues', $B, $After))) {
  $sy = $pair[1].system
  $L.Add("- **$($pair[0])** ``$($pair[2])`` - $($pair[1].started_at) | energia: $($sy.power_profile) | Defender RT: $($sy.defender_realtime) | uptime al inicio: $($sy.uptime_s) s")
}
if ($Changes) { $L.Add(''); $L.Add("**Cambios aplicados entre corridas:** $Changes") }
$L.Add(''); $L.Add('Δ% = (despues − antes) / antes sobre medianas. Significativo = p Welch < 0.05 **y** |Δ%| mayor que el CV más alto de ambas corridas; si no, *ruido*. Con n=5 por lado, la potencia es baja: "ruido" no prueba que no haya efecto.'); $L.Add('')
$L.Add('| metrica | target | unidad | antes (mediana) | despues (mediana) | Δ% | CV antes % | CV despues % | n antes/despues | p | veredicto |')
$L.Add('|---|---|---|---|---|---|---|---|---|---|---|')
foreach ($k in $keys) {
  $p = $k -split '\|'; $m = if ($ca.meta[$k]) { $ca.meta[$k] } else { $cb.meta[$k] }
  $sa = Get-Stats $ca.vals[$k]; $sb = Get-Stats $cb.vals[$k]
  if (-not $sa -or -not $sb) { continue }
  $d = if ($sa.median) { 100 * ($sb.median - $sa.median) / $sa.median } else { 0 }
  $better = ($d -gt 0) -eq $m[1]
  $pv = Get-WelchP $sa $sb
  $verdict = if ($sa.n -lt 2 -or $sb.n -lt 2) { 'n=1 (orientativo)' }
             elseif ($null -ne $pv -and $pv -lt 0.05 -and [math]::Abs($d) -gt [math]::Max($sa.cv, $sb.cv)) { $(if ($better) { '**mejora**' } else { '**empeora**' }) + ' significativa' }
             else { 'ruido' }
  $na = "$($sa.n)"; if ($ca.tmo[$k]) { $na += " (+$($ca.tmo[$k]) timeout)" }
  $nb = "$($sb.n)"; if ($cb.tmo[$k]) { $nb += " (+$($cb.tmo[$k]) timeout)"; $verdict += ' ⚠ timeouts' }
  $test = if ($nice[$p[1]]) { $nice[$p[1]] } else { $p[1] }
  $L.Add("| $($p[0])/$test | $($m[2]) | $($m[0]) | $(F $sa.median) | $(F $sb.median) | $($d.ToString('+0.0;-0.0', $inv)) | $($sa.cv.ToString('0.0', $inv)) | $($sb.cv.ToString('0.0', $inv)) | $na / $nb | $(if ($null -ne $pv) { $pv.ToString('0.000', $inv) }) | $verdict |")
}
$text = ($L -join "`n") + "`n"
[IO.File]::WriteAllText((Join-Path (Get-Location) $Md), $text, [Text.UTF8Encoding]::new($false))
$text
