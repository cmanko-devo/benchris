<#
.SYNOPSIS
  benchris - benchmark de Windows (PowerShell 5.1+, sin dependencias).

.DESCRIPTION
  Mide lo mismo que linux/bench_linux.py y escribe el mismo formato de salida:
   * Discos: escritura/lectura secuencial sin cache (FILE_FLAG_NO_BUFFERING), lectura aleatoria 4K (IOPS),
     archivos chicos (crear+flush / leer / borrar) y guardado simulado (temp + flush + rename).
   * Apps: tiempo hasta ventana visible y hasta "lista" (CPU estabilizada), cierre y guardado opcional (Ctrl+S).
  Salida: results\windows_<host>_<fecha>\results.json + samples.csv

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File windows\bench_windows.ps1
  powershell -ExecutionPolicy Bypass -File windows\bench_windows.ps1 -Quick -Only disk -Yes
#>
[CmdletBinding()]
param(
  [string]$Config = '',
  [string]$OutputDir = '',
  [int]$Iterations = 0,
  [ValidateSet('', 'disk', 'apps')][string]$Only = '',
  [switch]$Quick,
  [switch]$Yes
)
$ErrorActionPreference = 'Stop'
# En PowerShell 5.1 $PSScriptRoot esta vacio dentro de param(): se resuelve aca
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $Config) { $Config = Join-Path $ScriptDir 'config.json' }
if (-not $OutputDir) { $OutputDir = Join-Path (Split-Path $ScriptDir -Parent) 'results' }
$Inv = [Globalization.CultureInfo]::InvariantCulture
$SchemaVersion = 1

# --------------------------------------------------------------------------- IO nativa (sin cache)
Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class BenchIO {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  static extern SafeFileHandle CreateFileW(string n, uint a, uint s, IntPtr sec, uint d, uint f, IntPtr t);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool WriteFile(SafeFileHandle h, IntPtr b, uint n, out uint w, IntPtr o);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool ReadFile(SafeFileHandle h, IntPtr b, uint n, out uint r, IntPtr o);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetFilePointerEx(SafeFileHandle h, long d, out long p, uint m);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool FlushFileBuffers(SafeFileHandle h);
  [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr VirtualAlloc(IntPtr a, UIntPtr s, uint t, uint p);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool VirtualFree(IntPtr a, UIntPtr s, uint t);
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern bool MoveFileExW(string a, string b, uint f);
  const uint GR=0x80000000, GW=0x40000000, CREATE_ALWAYS=2, OPEN_EXISTING=3;
  const uint NO_BUF=0x20000000, SEQ=0x08000000, RND=0x10000000;

  static SafeFileHandle Open(string p, uint acc, uint disp, uint flags) {
    var h = CreateFileW(p, acc, 1, IntPtr.Zero, disp, flags, IntPtr.Zero);
    if (h.IsInvalid) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), p);
    return h;
  }
  static IntPtr Alloc(int size, bool fill) {
    IntPtr b = VirtualAlloc(IntPtr.Zero, (UIntPtr)size, 0x3000, 0x04);
    if (fill) { var r = new byte[size]; new Random(42).NextBytes(r); Marshal.Copy(r, 0, b, size); }
    return b;
  }
  // devuelve segundos
  public static double SeqWrite(string path, long totalBytes, int block) {
    IntPtr b = Alloc(block, true);
    try {
      var sw = Stopwatch.StartNew();
      using (var h = Open(path, GW, CREATE_ALWAYS, NO_BUF | SEQ)) {
        uint w; for (long o = 0; o < totalBytes; o += block)
          if (!WriteFile(h, b, (uint)block, out w, IntPtr.Zero)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        FlushFileBuffers(h);
      }
      return sw.Elapsed.TotalSeconds;
    } finally { VirtualFree(b, UIntPtr.Zero, 0x8000); }
  }
  public static double SeqRead(string path, int block, out long total) {
    IntPtr b = Alloc(block, false); total = 0;
    try {
      var sw = Stopwatch.StartNew();
      using (var h = Open(path, GR, OPEN_EXISTING, NO_BUF | SEQ)) {
        uint r; while (ReadFile(h, b, (uint)block, out r, IntPtr.Zero) && r > 0) total += r;
      }
      return sw.Elapsed.TotalSeconds;
    } finally { VirtualFree(b, UIntPtr.Zero, 0x8000); }
  }
  // devuelve ops; segundos en 'secs'
  public static long RandRead(string path, long fileBytes, double durationS, int seed, out double secs) {
    const int bs = 4096; IntPtr b = Alloc(bs, false); long ops = 0; var rnd = new Random(seed); long nblk = fileBytes / bs;
    try {
      using (var h = Open(path, GR, OPEN_EXISTING, NO_BUF | RND)) {
        var sw = Stopwatch.StartNew(); uint r; long p;
        while (true) {
          long off = (long)(rnd.NextDouble() * nblk) * bs;
          SetFilePointerEx(h, off, out p, 0);
          if (!ReadFile(h, b, bs, out r, IntPtr.Zero)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
          ops++;
          if ((ops & 63) == 0 && sw.Elapsed.TotalSeconds >= durationS) break;
        }
        secs = sw.Elapsed.TotalSeconds;
      }
      return ops;
    } finally { VirtualFree(b, UIntPtr.Zero, 0x8000); }
  }
  // archivos chicos: [create_s, read_s, delete_s]
  public static double[] SmallFiles(string dir, int count, int sizeKb) {
    var data = new byte[sizeKb * 1024]; new Random(7).NextBytes(data);
    var names = new string[count];
    for (int i = 0; i < count; i++) names[i] = System.IO.Path.Combine(dir, "f" + i.ToString("00000") + ".bin");
    var res = new double[3]; var sw = Stopwatch.StartNew();
    foreach (var n in names) using (var fs = new System.IO.FileStream(n, System.IO.FileMode.Create, System.IO.FileAccess.Write, System.IO.FileShare.None, 4096)) { fs.Write(data, 0, data.Length); fs.Flush(true); }
    res[0] = sw.Elapsed.TotalSeconds; sw.Restart();
    foreach (var n in names) System.IO.File.ReadAllBytes(n);
    res[1] = sw.Elapsed.TotalSeconds; sw.Restart();
    foreach (var n in names) System.IO.File.Delete(n);
    res[2] = sw.Elapsed.TotalSeconds;
    return res;
  }
  // guardado tipo DAW: temp + flush + rename
  public static double SaveSim(string target, int sizeMb) {
    var chunk = new byte[1024 * 1024]; new Random(3).NextBytes(chunk);
    string tmp = target + ".tmp";
    if (!System.IO.File.Exists(target)) System.IO.File.WriteAllBytes(target, new byte[1]);
    var sw = Stopwatch.StartNew();
    using (var fs = new System.IO.FileStream(tmp, System.IO.FileMode.Create, System.IO.FileAccess.Write, System.IO.FileShare.None, 1 << 16)) {
      for (int i = 0; i < sizeMb; i++) fs.Write(chunk, 0, chunk.Length);
      fs.Flush(true);
    }
    if (!MoveFileExW(tmp, target, 0x1 | 0x8)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    return sw.Elapsed.TotalSeconds;
  }
}
'@

# --------------------------------------------------------------------------- utilidades
function Fmt-Dur([double]$s) {
  $s = [math]::Max(0, [math]::Round($s)); $ts = [TimeSpan]::FromSeconds($s)
  if ($ts.TotalHours -ge 1) { '{0}:{1:00}:{2:00}' -f [int][math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds } else { '{0:00}:{1:00}' -f $ts.Minutes, $ts.Seconds }
}
function Expand([string]$s) { [Environment]::ExpandEnvironmentVariables($s.Replace('{TEMP}', $env:TEMP)) }
function Get-Stats($vals) {
  $v = @($vals | Where-Object { $_ -ne $null } | ForEach-Object { [double]$_ } | Sort-Object)
  $n = $v.Count; if ($n -eq 0) { return $null }
  $mean = ($v | Measure-Object -Average).Average
  $med = if ($n % 2) { $v[($n - 1) / 2] } else { ($v[$n / 2 - 1] + $v[$n / 2]) / 2 }
  $sd = 0.0; if ($n -gt 1) { $sd = [math]::Sqrt((($v | ForEach-Object { ($_ - $mean) * ($_ - $mean) } | Measure-Object -Sum).Sum) / ($n - 1)) }
  $p95 = $v[[math]::Min($n - 1, [int][math]::Round(0.95 * ($n - 1)))]
  [ordered]@{ n = $n; mean = $mean; median = $med; stdev = $sd; min = $v[0]; max = $v[$n - 1]; p95 = $p95; cv_pct = $(if ($mean) { 100 * $sd / $mean } else { 0 }) }
}

function Get-Cols { $c = 0; try { $c = [Console]::WindowWidth - 1 } catch {}; if ($c -lt 40) { $c = 150 }; $c }

# --------------------------------------------------------------------------- progreso / ETA
$script:P = @{ steps = @(); i = 0; t0 = [Diagnostics.Stopwatch]::StartNew(); curStart = 0.0; ratios = @{}; doneEst = 0.0; doneAct = 0.0; msg = '' }
function Get-Ratio($kind) {
  if ($script:P.ratios.ContainsKey($kind)) { return ($script:P.ratios[$kind] | Measure-Object -Average).Average }
  if ($script:P.doneEst -gt 0) { return $script:P.doneAct / $script:P.doneEst } return 1.0
}
function Get-Eta {
  $now = $script:P.t0.Elapsed.TotalSeconds; $rem = 0.0; $st = $script:P.steps
  if ($script:P.i -lt $st.Count) {
    $c = $st[$script:P.i]; $rem += [math]::Max(0, $c.est * (Get-Ratio $c.kind) - ($now - $script:P.curStart))
    for ($k = $script:P.i + 1; $k -lt $st.Count; $k++) { $rem += $st[$k].est * (Get-Ratio $st[$k].kind) }
  }
  $rem
}
function Show-Progress([string]$msg) {
  if ($msg) { $script:P.msg = $msg }
  $eta = Get-Eta; $el = $script:P.t0.Elapsed.TotalSeconds; $tot = $el + $eta
  $pct = if ($tot -gt 0) { [math]::Min(100, 100 * $el / $tot) } else { 100 }
  $n = $script:P.steps.Count; $fin = (Get-Date).AddSeconds($eta).ToString('HH:mm')
  $status = 'paso {0}/{1} | {2} transcurrido | ETA {3} (fin ~{4})' -f [math]::Min($script:P.i + 1, $n), $n, (Fmt-Dur $el), (Fmt-Dur $eta), $fin
  Write-Progress -Activity 'benchris - benchmark Windows' -Status $status -CurrentOperation $script:P.msg -PercentComplete ([int]$pct) -SecondsRemaining ([int]$eta)
  $w = 28; $f = [int]($w * $pct / 100)
  $line = '[{0}{1}] {2,5:N1}% | {3} | {4}' -f ('#' * $f), ('-' * ($w - $f)), $pct, $status, $script:P.msg
  $cols = Get-Cols
  if ($line.Length -gt $cols) { $line = $line.Substring(0, $cols) }
  Write-Host ("`r" + $line.PadRight($cols)) -NoNewline
}
function Begin-Step { $script:P.curStart = $script:P.t0.Elapsed.TotalSeconds; Show-Progress $script:P.steps[$script:P.i].label }
function End-Step {
  $s = $script:P.steps[$script:P.i]; $act = $script:P.t0.Elapsed.TotalSeconds - $script:P.curStart
  if ($s.est -gt 0) {
    if (-not $script:P.ratios.ContainsKey($s.kind)) { $script:P.ratios[$s.kind] = New-Object System.Collections.ArrayList }
    [void]$script:P.ratios[$s.kind].Add($act / $s.est); $script:P.doneEst += $s.est; $script:P.doneAct += $act
  }
  $script:P.i++
}
function Log([string]$m) { $cols = Get-Cols; Write-Host ("`r" + (' ' * $cols) + "`r" + $m) }

# --------------------------------------------------------------------------- metadata
function Get-DiskInfo([string]$path, [string]$label) {
  $info = [ordered]@{ label = $label; path = $path }
  try {
    $dl = (Split-Path -Qualifier $path).TrimEnd(':')
    $vol = Get-Volume -DriveLetter $dl
    $info.fs = $vol.FileSystem; $info.total_gb = [math]::Round($vol.Size / 1e9, 1); $info.free_gb = [math]::Round($vol.SizeRemaining / 1e9, 1)
    $part = Get-Partition -DriveLetter $dl; $disk = Get-Disk -Number $part.DiskNumber
    $info.model = $disk.FriendlyName; $info.bus = [string]$disk.BusType
    $pd = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq [string]$part.DiskNumber } | Select-Object -First 1
    if ($pd) { $info.media = [string]$pd.MediaType }
  } catch { $info.error = $_.Exception.Message }
  $info
}
function Get-SystemInfo($cfg) {
  $os = Get-CimInstance Win32_OperatingSystem; $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
  $cs = Get-CimInstance Win32_ComputerSystem
  $plan = ''; try { $plan = (powercfg /getactivescheme) -join ' ' } catch {}
  $def = $null; try { $def = (Get-MpComputerStatus).RealTimeProtectionEnabled } catch {}
  $disks = @(); foreach ($d in $cfg.disks) { $p = Expand $d.path; New-Item -ItemType Directory -Force -Path $p | Out-Null; $disks += (Get-DiskInfo $p $d.label) }
  [ordered]@{
    hostname = $env:COMPUTERNAME; os_family = 'windows'; os_name = $os.Caption; kernel = $os.Version + ' build ' + $os.BuildNumber
    cpu_model = $cpu.Name.Trim(); cpu_logical = [int]$cs.NumberOfLogicalProcessors; ram_gb = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
    power_profile = $plan; defender_realtime = $def; powershell = $PSVersionTable.PSVersion.ToString()
    uptime_s = [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalSeconds); disks = $disks
  }
}

# --------------------------------------------------------------------------- apps
function Resolve-App($app) {
  foreach ($c in $app.candidates) {
    $e = Expand $c
    $hit = Get-Item -Path $e -ErrorAction SilentlyContinue | Sort-Object FullName | Select-Object -Last 1
    if ($hit) { return $hit.FullName }
    $cmd = Get-Command $e -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
  }
  $null
}
function Get-AppProcs($app, [datetime]$since) {
  @(Get-Process -Name $app.process_names -ErrorAction SilentlyContinue | Where-Object { try { $_.StartTime -ge $since } catch { $false } })
}
function Invoke-AppRun($app, [string]$exe) {
  $argv = @($app.args | ForEach-Object { Expand $_ })
  $thr = if ($app.cpu_idle_pct) { [double]$app.cpu_idle_pct } else { 10.0 }
  $settle = if ($app.settle_s) { [double]$app.settle_s } else { 3.0 }
  $timeout = if ($app.timeout_s) { [double]$app.timeout_s } else { 180.0 }
  $since = (Get-Date).AddSeconds(-1)
  $sw = [Diagnostics.Stopwatch]::StartNew()
  if ($argv.Count) { $root = Start-Process -FilePath $exe -ArgumentList $argv -PassThru } else { $root = Start-Process -FilePath $exe -PassThru }
  $tWin = $null; $tReady = $null; $lowSince = $null; $lastCpu = $null; $lastT = $null; $hwnd = 0; $winProc = $null; $procs = @()
  while ($sw.Elapsed.TotalSeconds -lt $timeout) {
    Start-Sleep -Milliseconds 250
    $now = $sw.Elapsed.TotalSeconds
    $procs = Get-AppProcs $app $since
    if ($null -eq $tWin) {
      foreach ($p in $procs) {
        if ($p.MainWindowHandle -ne 0 -and $p.MainWindowTitle -and (-not $app.window_title_regex -or $p.MainWindowTitle -match $app.window_title_regex)) { $tWin = $now; $hwnd = $p.MainWindowHandle; $winProc = $p; break }
      }
    }
    $cpu = 0.0; foreach ($p in $procs) { try { $cpu += $p.TotalProcessorTime.TotalSeconds } catch {} }
    if ($null -ne $lastCpu) {
      $pct = 100.0 * [math]::Max(0, $cpu - $lastCpu) / ($now - $lastT)
      Show-Progress ('{0}: {1,5:N1}s CPU {2,4:N0}% ventana={3}' -f $app.label, $now, $pct, $(if ($tWin) { 'si' } else { 'no' }))
      if ($null -ne $tWin -and $procs.Count) {
        if ($pct -lt $thr) { if ($null -eq $lowSince) { $lowSince = [math]::Max($lastT, $tWin) }; if ($now - $lowSince -ge $settle) { $tReady = $lowSince; break } } else { $lowSince = $null }
      }
    }
    $lastCpu = $cpu; $lastT = $now
  }
  $res = [ordered]@{ window_s = $tWin; ready_s = $tReady; timed_out = ($null -eq $tReady); window_detection = 'MainWindowHandle'; pids = $procs.Count }

  if ($app.save -and $app.save.enabled -and $null -ne $tReady -and $winProc) {
    $f = Expand $app.save.file
    $m0 = if (Test-Path $f) { (Get-Item $f).LastWriteTimeUtc } else { [datetime]::MinValue }
    $ws = New-Object -ComObject WScript.Shell
    [void]$ws.AppActivate($winProc.Id); Start-Sleep -Milliseconds 500
    $ts = [Diagnostics.Stopwatch]::StartNew(); $ws.SendKeys('^s'); $lastChange = $null; $to = if ($app.save.timeout_s) { $app.save.timeout_s } else { 60 }
    while ($ts.Elapsed.TotalSeconds -lt $to) {
      Start-Sleep -Milliseconds 50
      if (Test-Path $f) { $m = (Get-Item $f).LastWriteTimeUtc; if ($m -ne $m0) { $lastChange = $ts.Elapsed.TotalSeconds; $m0 = $m } }
      if ($null -ne $lastChange -and $ts.Elapsed.TotalSeconds - $lastChange -gt 1.0) { break }
    }
    $res.save_s = $lastChange
  }

  $tc = [Diagnostics.Stopwatch]::StartNew(); $method = 'graceful'
  foreach ($p in (Get-AppProcs $app $since)) { try { [void]$p.CloseMainWindow() } catch {} }
  $ct = if ($app.close_timeout_s) { $app.close_timeout_s } else { 20 }
  while ((Get-AppProcs $app $since).Count -gt 0) {
    if ($tc.Elapsed.TotalSeconds -gt $ct) { $method = 'kill'; Get-AppProcs $app $since | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 1; break }
    Start-Sleep -Milliseconds 200
  }
  $res.close_s = $tc.Elapsed.TotalSeconds; $res.close_method = $method
  $res
}

# --------------------------------------------------------------------------- plan
$cfg = Get-Content -Raw -Encoding UTF8 $Config | ConvertFrom-Json
$it = if ($Iterations -gt 0) { $Iterations } elseif ($cfg.iterations) { [int]$cfg.iterations } else { 5 }
$dk = $cfg.disk
if ($Quick) { $dk = [pscustomobject]@{ seq_size_mb = 64; block_kb = $cfg.disk.block_kb; random_duration_s = 2; small_count = 100; small_size_kb = $cfg.disk.small_size_kb; save_sizes_mb = @(5) }; $it = [math]::Min($it, 2) }
$mbps = 150.0
$steps = New-Object System.Collections.ArrayList
if ($Only -ne 'apps') {
  foreach ($d in $cfg.disks) { for ($i = 1; $i -le $it; $i++) {
    $l = $d.label
    [void]$steps.Add(@{ kind = 'seq_write'; est = $dk.seq_size_mb / $mbps; label = "$l escritura secuencial #$i"; fn = 'seq'; d = $d; i = $i })
    [void]$steps.Add(@{ kind = 'seq_read'; est = $dk.seq_size_mb / $mbps; label = "$l lectura secuencial #$i"; fn = 'seqr'; d = $d; i = $i })
    [void]$steps.Add(@{ kind = 'rand_read'; est = $dk.random_duration_s + 0.5; label = "$l lectura aleatoria 4K #$i"; fn = 'rand'; d = $d; i = $i })
    [void]$steps.Add(@{ kind = 'small'; est = $dk.small_count * 0.01; label = "$l archivos chicos #$i"; fn = 'small'; d = $d; i = $i })
    foreach ($s in $dk.save_sizes_mb) { [void]$steps.Add(@{ kind = "save$s"; est = $s / $mbps + 0.3; label = "$l guardado simulado ${s}MB #$i"; fn = 'save'; d = $d; i = $i; size = [int]$s }) }
  } }
}
$exes = @{}
if ($Only -ne 'disk') {
  foreach ($a in $cfg.apps) {
    if ($a.enabled -eq $false) { continue }
    $exe = Resolve-App $a
    if (-not $exe) { Write-Warning "No se encontro '$($a.label)' (candidates). Se omite."; continue }
    $exes[$a.label] = $exe
    $running = @(Get-Process -Name $a.process_names -ErrorAction SilentlyContinue)
    if ($running.Count -and $a.require_closed -ne $false) { Write-Warning "'$($a.label)' ya esta abierta ($($running.Count) procesos). Cerrala antes de medir; se omite."; continue }
    $n = if ($Quick) { [math]::Min($it, 2) } else { $it }
    $est = if ($a.est_s) { [double]$a.est_s } else { 30 }
    for ($i = 0; $i -le $n; $i++) { [void]$steps.Add(@{ kind = "app_$($a.label)"; est = $est; label = "$($a.label) arranque #$i$(if ($i -eq 0) { ' (warmup)' })"; fn = 'app'; app = $a; i = $i }) }
  }
}
if ($steps.Count -eq 0) { Write-Warning 'Nada que ejecutar.'; exit 1 }
$script:P.steps = $steps

Log 'Recolectando informacion del sistema...'
$sys = Get-SystemInfo $cfg
Log ("Sistema: {0} | {1} | {2} | {3} GB | Defender tiempo real: {4}" -f $sys.os_name, $sys.kernel, $sys.cpu_model, $sys.ram_gb, $sys.defender_realtime)
foreach ($d in $sys.disks) { Log ("  Disco '{0}': {1} -> {2} {3} {4} {5}" -f $d.label, $d.path, $d.model, $d.fs, $d.media, $d.bus) }
Log ("Plan: {0} pasos, {1} iteraciones. Estimacion inicial: {2} (se recalibra en vivo)." -f $steps.Count, $it, (Fmt-Dur (($steps | ForEach-Object { $_.est } | Measure-Object -Sum).Sum)))
if (-not $Yes) { Read-Host 'Cerra Chrome/Rekordbox/Ableton y otras apps pesadas. Enter para empezar (Ctrl+C cancela)' | Out-Null }

$runStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$outdir = Join-Path $OutputDir ("windows_{0}_{1}" -f $sys.hostname, $runStamp)
New-Item -ItemType Directory -Force -Path $outdir | Out-Null
$started = (Get-Date).ToString('o')
$samples = New-Object System.Collections.ArrayList
function Add-Sample($cat, $test, $target, $iter, $value, $unit, $hib, $extra, $warm = $false, $group = $null) {
  [void]$samples.Add([ordered]@{ category = $cat; test = $test; target = $target; group = $(if ($group) { $group } else { $target }); iteration = $iter; warmup = [bool]$warm; value = $value; unit = $unit; higher_is_better = $hib; extra = $(if ($extra) { $extra } else { @{} }) })
}

$seed = 1234
$t0 = [Diagnostics.Stopwatch]::StartNew()
try {
  foreach ($st in $steps) {
    Begin-Step
    try {
      if ($st.fn -ne 'app') {
        $d = $st.d; $folder = Expand $d.path; $big = Join-Path $folder 'bench_seq.bin'; $l = $d.label
        New-Item -ItemType Directory -Force -Path $folder | Out-Null
        switch ($st.fn) {
          'seq' { $bytes = [long]$dk.seq_size_mb * 1MB; $s = [BenchIO]::SeqWrite($big, $bytes, [int]$dk.block_kb * 1024); Add-Sample 'disk' 'seq_write' $l $st.i ($bytes / 1e6 / $s) 'MB/s' $true @{ seconds = $s; io_mode = 'direct'; size_mb = $dk.seq_size_mb } }
          'seqr' { $tot = [long]0; $s = [BenchIO]::SeqRead($big, [int]$dk.block_kb * 1024, [ref]$tot); Add-Sample 'disk' 'seq_read' $l $st.i ($tot / 1e6 / $s) 'MB/s' $true @{ seconds = $s; io_mode = 'direct' } }
          'rand' { $seed++; $secs = 0.0; $ops = [BenchIO]::RandRead($big, (Get-Item $big).Length, [double]$dk.random_duration_s, $seed, [ref]$secs); Add-Sample 'disk' 'rand_read_4k' $l $st.i ($ops / $secs) 'IOPS' $true @{ avg_latency_ms = 1000 * $secs / $ops; io_mode = 'direct' } }
          'small' {
            $sd = Join-Path $folder 'small'; Remove-Item -Recurse -Force $sd -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Path $sd | Out-Null
            $r = [BenchIO]::SmallFiles($sd, [int]$dk.small_count, [int]$dk.small_size_kb); Remove-Item -Recurse -Force $sd
            $ex = @{ count = $dk.small_count; size_kb = $dk.small_size_kb }
            Add-Sample 'disk' 'small_create_fsync' $l $st.i ($dk.small_count / $r[0]) 'files/s' $true $ex
            Add-Sample 'disk' 'small_read_cached' $l $st.i ($dk.small_count / $r[1]) 'files/s' $true $ex
            Add-Sample 'disk' 'small_delete' $l $st.i ($dk.small_count / $r[2]) 'files/s' $true $ex
          }
          'save' { $s = [BenchIO]::SaveSim((Join-Path $folder ("project_{0}MB.sav" -f $st.size)), $st.size); Add-Sample 'disk' ("save_sim_{0}MB" -f $st.size) $l $st.i $s 's' $false $null }
        }
      } else {
        $a = $st.app; $r = Invoke-AppRun $a $exes[$a.label]; $grp = if ($a.group) { $a.group } else { $a.label }; $w = ($st.i -eq 0)
        if ($r.timed_out) { Log "AVISO: $($a.label) #$($st.i) no se estabilizo antes del timeout" }
        Add-Sample 'app' 'launch_ready' $a.label $st.i $r.ready_s 's' $false @{ timed_out = $r.timed_out; window_detection = $r.window_detection; pids = $r.pids } $w $grp
        if ($null -ne $r.window_s) { Add-Sample 'app' 'launch_window' $a.label $st.i $r.window_s 's' $false $null $w $grp }
        Add-Sample 'app' 'close' $a.label $st.i $r.close_s 's' $false @{ method = $r.close_method } $w $grp
        if ($r.Contains('save_s')) { Add-Sample 'app' 'save_ctrl_s' $a.label $st.i $r.save_s 's' $false $null $w $grp }
        Start-Sleep -Seconds $(if ($a.cooldown_s -ne $null) { $a.cooldown_s } else { 3 })
      }
    } catch {
      Log "ERROR en '$($st.label)': $($_.Exception.Message)"
      [void]$samples.Add([ordered]@{ category = 'error'; test = $st.label; target = ''; group = ''; iteration = 0; warmup = $false; value = $null; unit = ''; higher_is_better = $null; extra = @{ error = $_.Exception.Message } })
    }
    End-Step
  }
} finally {
  Write-Progress -Activity 'benchris - benchmark Windows' -Completed
  Write-Host ''
  foreach ($d in $cfg.disks) {
    $folder = Expand $d.path
    Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $folder 'bench_seq.bin'), (Join-Path $folder 'project_*.sav'), (Join-Path $folder 'project_*.tmp')
  }

  # resumen y salida (tambien si se interrumpe con Ctrl+C)
  $summary = New-Object System.Collections.ArrayList
  $samples | Where-Object { $_.category -in 'disk', 'app' -and -not $_.warmup } | Group-Object { '{0}|{1}|{2}|{3}' -f $_.category, $_.test, $_.target, $_.unit } | ForEach-Object {
    $k = $_.Name.Split('|'); $s = Get-Stats ($_.Group | ForEach-Object { $_.value })
    if ($s) { $row = [ordered]@{ category = $k[0]; test = $k[1]; target = $k[2]; unit = $k[3] }; foreach ($kk in $s.Keys) { $row[$kk] = $s[$kk] }; [void]$summary.Add($row) }
  }
  $cfgOut = $cfg | Select-Object *; $cfgOut | Add-Member -Force NoteProperty disk $dk; $cfgOut | Add-Member -Force NoteProperty iterations $it; $cfgOut | Add-Member -Force NoteProperty quick ([bool]$Quick)
  $result = [ordered]@{ schema_version = $SchemaVersion; run_id = [guid]::NewGuid().ToString(); os = 'windows'; started_at = $started; finished_at = (Get-Date).ToString('o')
    system = $sys; config = $cfgOut; samples = $samples; summary = $summary }
  $utf8 = New-Object System.Text.UTF8Encoding($false)
  [IO.File]::WriteAllText((Join-Path $outdir 'results.json'), ($result | ConvertTo-Json -Depth 10), $utf8)
  $csv = New-Object System.Text.StringBuilder
  [void]$csv.AppendLine('os,category,test,target,group,iteration,warmup,value,unit,higher_is_better,extra')
  foreach ($s in $samples) {
    $val = if ($null -eq $s.value) { '' } else { ([double]$s.value).ToString('G6', $Inv) }
    $ex = ($s.extra | ConvertTo-Json -Compress -Depth 4).Replace('"', '""')
    [void]$csv.AppendLine(('windows,{0},"{1}",{2},{3},{4},{5},{6},{7},{8},"{9}"' -f $s.category, $s.test, $s.target, $s.group, $s.iteration, $s.warmup, $val, $s.unit, $s.higher_is_better, $ex))
  }
  [IO.File]::WriteAllText((Join-Path $outdir 'samples.csv'), $csv.ToString(), $utf8)

  $summary | ForEach-Object { [pscustomobject]$_ } | Format-Table category, test, target, unit, n,
    @{ n = 'media'; e = { $_.mean.ToString('N3', $Inv) }; a = 'right' }, @{ n = 'mediana'; e = { $_.median.ToString('N3', $Inv) }; a = 'right' },
    @{ n = 'desvio'; e = { $_.stdev.ToString('N3', $Inv) }; a = 'right' }, @{ n = 'CV%'; e = { $_.cv_pct.ToString('N1', $Inv) }; a = 'right' } -AutoSize | Out-Host
  Write-Host "Resultados: $outdir"
  Write-Host "Comparar:   python tools\compare.py $outdir\results.json results\linux_*\results.json"
}
