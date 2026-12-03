# Monitor do PC — coletor de dados.
# Lê os sensores com o LibreHardwareMonitorLib e o que mais precisa com o próprio Windows,
# e entrega tudo em http://localhost:8787/ (painel) e /api/dados (JSON). Só responde ao próprio PC.
param([int]$Porta = 8787)
$ErrorActionPreference = 'Stop'
$raiz = $PSScriptRoot
$lhm = Join-Path $raiz 'vendor\lhm'
[System.Environment]::CurrentDirectory = $lhm
Add-Type -Path (Join-Path $lhm 'LibreHardwareMonitorLib.dll')

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$pawnio = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO') -or (Test-Path 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO')

$pc = New-Object LibreHardwareMonitor.Hardware.Computer
$pc.IsCpuEnabled = $true; $pc.IsGpuEnabled = $true; $pc.IsMemoryEnabled = $true
$pc.IsMotherboardEnabled = $true; $pc.IsStorageEnabled = $true
$pc.Open()

# ---- dados que não mudam (lidos uma vez) ----
$cpuInfo = Get-CimInstance Win32_Processor | Select-Object -First 1
$mods = @(Get-CimInstance Win32_PhysicalMemory)
$ramGB = [math]::Round((($mods | Measure-Object Capacity -Sum).Sum) / 1GB)
$tiposRam = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 34 = 'DDR5' }
$ramTipo = $tiposRam[[int]$mods[0].SMBIOSMemoryType]; if (-not $ramTipo) { $ramTipo = 'RAM' }
$boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
$midia = @{}
try { Get-PhysicalDisk | ForEach-Object { $midia[$_.FriendlyName.Trim()] = "$($_.MediaType)" } } catch {}
$hz = $null
function Ler-Hz { try { (Get-CimInstance Win32_VideoController | Where-Object CurrentRefreshRate | Sort-Object CurrentRefreshRate -Descending | Select-Object -First 1).CurrentRefreshRate } catch { $null } }

# ---- sensores ----
function Todos-Sensores {
  $lista = New-Object System.Collections.ArrayList
  $fila = New-Object System.Collections.Queue
  foreach ($h in $pc.Hardware) { $fila.Enqueue($h) }
  while ($fila.Count) {
    $h = $fila.Dequeue()
    try { $h.Update() } catch {}
    foreach ($s in $h.Sensors) {
      [void]$lista.Add([pscustomobject]@{ hw = "$($h.HardwareType)"; hwNome = $h.Name; tipo = "$($s.SensorType)"; nome = $s.Name; valor = $s.Value })
    }
    foreach ($sub in $h.SubHardware) { $fila.Enqueue($sub) }
  }
  , $lista
}
function Achar($lista, $hw, $tipo, $nome) {
  foreach ($s in $lista) {
    if ($s.hw -match $hw -and $s.tipo -eq $tipo -and $s.nome -match $nome -and $null -ne $s.valor) { return [double]$s.valor }
  }
  $null
}
function Arred($v, $casas = 0) { if ($null -eq $v) { $null } else { [math]::Round([double]$v, $casas) } }

$redeAntes = $null; $redeQuando = $null
function Ler-Rede {
  $agora = Get-Date
  $atual = @{}
  foreach ($n in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
    if ($n.OperationalStatus -ne 'Up' -or $n.NetworkInterfaceType -in 'Loopback', 'Tunnel') { continue }
    $e = $n.GetIPStatistics()
    $atual[$n.Id] = @($e.BytesSent, $e.BytesReceived)
  }
  $ul = 0.0; $dl = 0.0
  if ($script:redeAntes) {
    $seg = ($agora - $script:redeQuando).TotalSeconds
    if ($seg -gt 0) {
      # Usa a placa com mais tráfego (somar todas contaria duas vezes as placas virtuais).
      foreach ($id in $atual.Keys) {
        if (-not $script:redeAntes.ContainsKey($id)) { continue }
        $u = ($atual[$id][0] - $script:redeAntes[$id][0]) / $seg
        $d = ($atual[$id][1] - $script:redeAntes[$id][1]) / $seg
        if (($u + $d) -gt ($ul + $dl)) { $ul = $u; $dl = $d }
      }
    }
  }
  $script:redeAntes = $atual; $script:redeQuando = $agora
  @{ ulKBs = Arred ($ul / 1024) 1; dlKBs = Arred ($dl / 1024) 1 }
}

. (Join-Path $raiz 'mouse.ps1')
$mouse = $null; $mouseQuando = [datetime]::MinValue; $mouseHid = $null; $mouseHidQuando = [datetime]::MinValue
$voltas = 0
function Coletar {
  if (((Get-Date) - $script:mouseQuando).TotalSeconds -gt 10) {
    try { $lido = Ler-Mouse } catch { $lido = $null }
    if ($lido -and $null -eq $lido.mV -and $script:mouseHid -and ((Get-Date) - $script:mouseHidQuando).TotalMinutes -lt 3) {
      # o mouse nao respondeu agora (costuma ser so ele dormindo): mantem o "carregando" da ultima resposta
      $lido.carregando = $script:mouseHid.carregando; $lido.mV = $script:mouseHid.mV
    } elseif ($lido -and $null -ne $lido.mV) { $script:mouseHid = $lido; $script:mouseHidQuando = Get-Date }
    if ($lido -or ((Get-Date) - $script:mouseQuando).TotalMinutes -gt 3) { $script:mouse = $lido }
    $script:mouseQuando = Get-Date
  }
  $s = Todos-Sensores
  $cpuTemp = Achar $s 'Cpu' 'Temperature' 'Tctl|Tdie|Package|Core'
  $driver = ($null -ne $cpuTemp -and $cpuTemp -gt 0)   # sem o driver, a CPU devolve 0 em temperatura/clock/tensão
  $clock = if ($driver) { Achar $s 'Cpu' 'Clock' 'Average\)$' } else { $null }
  if (-not $clock) {
    try {
      $p = (Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'").PercentProcessorPerformance
      $clock = $cpuInfo.MaxClockSpeed * $p / 100
    } catch { $clock = $cpuInfo.MaxClockSpeed }
  }
  $vcore = $null; $cpuW = $null
  if ($driver) {
    $vcore = Achar $s 'SuperIO' 'Voltage' 'Vcore|CPU Core'
    if (-not $vcore) { $vcore = Achar $s 'Cpu' 'Voltage' '^Core \(SVI2' }
    $cpuW = Achar $s 'Cpu' 'Power' 'Package'
  }
  $placa = Achar $s 'SuperIO' 'Temperature' 'System|Motherboard'
  if ($null -eq $placa) { $placa = Achar $s 'SuperIO' 'Temperature' '.' }

  $discosTemp = @()
  foreach ($x in $s) {
    if ($x.hw -eq 'Storage' -and $x.tipo -eq 'Temperature' -and $x.nome -match '^Temperature( 1)?$' -and $x.valor -gt 0) {
      $tipo = $midia[$x.hwNome.Trim()]
      if (-not $tipo) { $tipo = if ($x.hwNome -match '^ST\d|^WDC|HDD') { 'HDD' } else { 'SSD' } }
      $discosTemp += @{ nome = $x.hwNome; tipo = $tipo; temp = Arred $x.valor }
    }
  }
  $ssd = ($discosTemp | Where-Object { $_.tipo -eq 'SSD' } | ForEach-Object { $_.temp } | Measure-Object -Maximum).Maximum
  $hdd = ($discosTemp | Where-Object { $_.tipo -eq 'HDD' } | ForEach-Object { $_.temp } | Measure-Object -Maximum).Maximum

  $unidades = @()
  foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
    $u = @{ letra = $d.Name.Substring(0, 1); pronto = $false }
    try {
      if ($d.IsReady -and $d.TotalSize -gt 0) {
        $u.pronto = $true
        $u.usoPct = Arred (100 * ($d.TotalSize - $d.TotalFreeSpace) / $d.TotalSize)
        $u.livreGB = Arred ($d.TotalFreeSpace / 1GB) 1
        $u.totalGB = Arred ($d.TotalSize / 1GB) 1
      }
    } catch {}
    $unidades += $u
  }

  if ($script:voltas % 30 -eq 0) { $script:hz = Ler-Hz }
  $script:voltas++
  $lig = (Get-Date) - $boot
  $fisica = @($s | Where-Object { $_.hwNome -notmatch 'Virtual' })   # "Virtual Memory" inclui o arquivo de paginação
  $gpuNome = ($s | Where-Object { $_.hw -match '^Gpu' } | Select-Object -First 1).hwNome

  @{
    quando = (Get-Date).ToString('s')
    pc = $env:COMPUTERNAME
    admin = $admin; pawnio = $pawnio; driver = $driver
    cpu = @{
      nome = ($cpuInfo.Name -replace '\s+\d+-Core Processor', '' -replace '\s+', ' ').Trim()
      usoPct = Arred (Achar $s 'Cpu' 'Load' '^CPU Total$')
      tempC = if ($driver) { Arred $cpuTemp } else { $null }
      clockMHz = Arred $clock
      vcore = Arred $vcore 3
      watts = Arred $cpuW
    }
    gpu = @{
      nome = $gpuNome
      usoPct = Arred (Achar $s '^Gpu' 'Load' '^GPU Core$|^D3D 3D$')
      tempC = Arred (Achar $s '^Gpu' 'Temperature' '^GPU Core$')
      clockMHz = Arred (Achar $s '^Gpu' 'Clock' '^GPU Core$')
      vramMB = Arred (Achar $s '^Gpu' 'SmallData' '^GPU Memory Used$|^D3D Dedicated Memory Used$')
      vramTotalMB = Arred (Achar $s '^Gpu' 'SmallData' '^GPU Memory Total$|^D3D Dedicated Memory Total$')
      ventRPM = Arred (Achar $s '^Gpu' 'Fan' '.')
      watts = Arred (Achar $s '^Gpu' 'Power' '.')
      fps = Arred (Achar $s '^Gpu' 'Factor' 'FPS')
    }
    ram = @{
      totalGB = $ramGB; tipo = $ramTipo
      usadaMB = Arred ((Achar $fisica 'Memory' 'Data' '^Memory Used$') * 1024)
      livreMB = Arred ((Achar $fisica 'Memory' 'Data' '^Memory Available$') * 1024)
      usoPct = Arred (Achar $fisica 'Memory' 'Load' '^Memory$')
    }
    placaMae = @{ tempC = Arred $placa }
    mouse = $script:mouse
    discos = @{ ssdC = $ssd; hddC = $hdd; lista = $discosTemp }
    unidades = $unidades
    rede = Ler-Rede
    tela = @{ hz = $hz }
    ligadoHa = @{ dias = $lig.Days; hms = ('{0:00}:{1:00}:{2:00}' -f $lig.Hours, $lig.Minutes, $lig.Seconds) }
  }
}

# ---- servidor (só localhost) ----
$http = New-Object System.Net.HttpListener
$http.Prefixes.Add("http://localhost:$Porta/")
$http.Start()
Write-Host "Monitor do PC em http://localhost:$Porta/  (administrador: $admin, PawnIO: $pawnio)"
$cache = $null; $cacheQuando = [datetime]::MinValue
function Responder($ctx, [int]$codigo, [string]$tipo, [byte[]]$corpo) {
  $ctx.Response.StatusCode = $codigo
  $ctx.Response.ContentType = $tipo
  $ctx.Response.Headers['Cache-Control'] = 'no-store'
  $ctx.Response.ContentLength64 = $corpo.Length
  $ctx.Response.OutputStream.Write($corpo, 0, $corpo.Length)
  $ctx.Response.Close()
}
$rodando = $true
try {
  while ($rodando) {
    $ctx = $http.GetContext()
    try {
      $caminho = $ctx.Request.Url.AbsolutePath
      if ($ctx.Request.Url.Host -ne 'localhost') { Responder $ctx 403 'text/plain' ([byte[]]@()); continue }
      if ($caminho -eq '/api/dados') {
        if (((Get-Date) - $cacheQuando).TotalMilliseconds -gt 800) {
          $cache = [Text.Encoding]::UTF8.GetBytes((Coletar | ConvertTo-Json -Depth 6 -Compress))
          $cacheQuando = Get-Date
        }
        Responder $ctx 200 'application/json; charset=utf-8' $cache
      } elseif ($caminho -eq '/api/sair' -and $ctx.Request.HttpMethod -eq 'POST' -and $ctx.Request.Headers['X-Monitor'] -eq '1') {
        Responder $ctx 200 'text/plain' ([Text.Encoding]::UTF8.GetBytes('ok'))
        $rodando = $false
      } elseif ($caminho -eq '/' -or $caminho -eq '/index.html') {
        Responder $ctx 200 'text/html; charset=utf-8' ([IO.File]::ReadAllBytes((Join-Path $raiz 'painel\index.html')))
      } else {
        Responder $ctx 404 'text/plain' ([byte[]]@())
      }
    } catch {
      try { Responder $ctx 500 'text/plain' ([Text.Encoding]::UTF8.GetBytes("$_")) } catch {}
    }
  }
} finally {
  $http.Stop(); $pc.Close()
}
