# Bateria de mouse Logitech sem fio (G703 e parentes) pelo protocolo HID++ 2.0, direto no receptor USB.
# Usa o HidSharp que ja vem com o LibreHardwareMonitor. So le; nao muda nada no mouse.
Add-Type -Path (Join-Path $PSScriptRoot 'vendor\lhm\HidSharp.dll')

# Tensao da bateria (mV) -> carga (%), tabela usada pelo projeto Solaar para a funcao 0x1001.
$script:curvaMouse = @(@(4186, 100), @(4067, 90), @(3989, 80), @(3922, 70), @(3859, 60), @(3811, 50), @(3778, 40), @(3751, 30), @(3717, 20), @(3671, 10), @(3646, 5), @(3579, 2), @(3500, 0))
function Pct-DaTensao([int]$mV) {
  if ($mV -ge $curvaMouse[0][0]) { return 100 }
  for ($i = 1; $i -lt $curvaMouse.Count; $i++) {
    if ($mV -ge $curvaMouse[$i][0]) {
      $a = $curvaMouse[$i - 1]; $b = $curvaMouse[$i]
      return [math]::Round($b[1] + ($a[1] - $b[1]) * ($mV - $b[0]) / ($a[0] - $b[0]))
    }
  }
  0
}

# Envia um pedido HID++ longo (20 bytes) e espera a resposta do mesmo pedido.
function Pedir-Hidpp($fluxo, [byte]$disp, [byte]$recurso, [byte]$funcao, [byte[]]$dados) {
  $sw = 0x0B
  $pedido = New-Object byte[] 20
  $pedido[0] = 0x11; $pedido[1] = $disp; $pedido[2] = $recurso; $pedido[3] = ($funcao -shl 4) -bor $sw
  for ($i = 0; $i -lt $dados.Length; $i++) { $pedido[4 + $i] = $dados[$i] }
  $fluxo.Write($pedido)
  $fim = (Get-Date).AddMilliseconds(600)
  $buf = New-Object byte[] 64
  while ((Get-Date) -lt $fim) {
    try { $n = $fluxo.Read($buf, 0, $buf.Length) } catch { return $null }
    if ($n -lt 7 -or $buf[0] -ne 0x11 -or $buf[1] -ne $disp) { continue }
    if ($buf[2] -eq 0xFF -and $buf[3] -eq $recurso) { return $null }          # o mouse recusou (recurso inexistente, desligado)
    if ($buf[2] -eq $recurso -and $buf[3] -eq $pedido[3]) { return , $buf[4..19] }
  }
  $null
}

function Ler-BateriaMouse {
  foreach ($d in [HidSharp.DeviceList]::Local.GetHidDevices(0x046D)) {
    try { if ($d.GetMaxOutputReportLength() -ne 20) { continue } } catch { continue }   # so a porta HID++ "longa"
    $fluxo = $null
    if (-not $d.TryOpen([ref]$fluxo)) { continue }
    try {
      $fluxo.ReadTimeout = 250; $fluxo.WriteTimeout = 500
      foreach ($disp in 1, 255) {   # 1 = mouse atras do receptor; 255 = ligado no cabo
        # 0x1004 bateria unificada, 0x1000 nivel, 0x1001 tensao (G703)
        $r = Pedir-Hidpp $fluxo $disp 0 0 @(0x10, 0x04)
        if ($r -and $r[0]) { $b = Pedir-Hidpp $fluxo $disp $r[0] 1 @(); if ($b) { return @{ pct = [int]$b[0]; carregando = ($b[2] -in 1, 2, 3) } } }
        $r = Pedir-Hidpp $fluxo $disp 0 0 @(0x10, 0x00)
        if ($r -and $r[0]) { $b = Pedir-Hidpp $fluxo $disp $r[0] 0 @(); if ($b) { return @{ pct = [int]$b[0]; carregando = ($b[2] -in 1, 2, 3, 4) } } }
        $r = Pedir-Hidpp $fluxo $disp 0 0 @(0x10, 0x01)
        if ($r -and $r[0]) {
          $b = Pedir-Hidpp $fluxo $disp $r[0] 0 @()
          if ($b) { $mV = $b[0] * 256 + $b[1]; if ($mV -gt 2500) { return @{ pct = (Pct-DaTensao $mV); carregando = [bool]($b[2] -band 0x80); mV = $mV } } }
        }
      }
    } catch {} finally { if ($fluxo) { $fluxo.Dispose() } }
  }
  $null
}

# O que o G HUB (programa da Logitech) registrou por ultimo como % do mouse. E a conta da propria Logitech,
# calibrada para o modelo; a tensao lida direto do mouse so vira % por uma curva generica (da diferenca grande).
# O settings.db e SQLite em modo WAL: o que o G HUB grava fica primeiro no settings.db-wal e so vai para o
# settings.db de tempos em tempos. Por isso le os dois e fica com a entrada mais nova (pela hora gravada nela).
function Ler-BateriaGHub {
  $pasta = Join-Path $env:LOCALAPPDATA 'LGHUB'
  if (-not (Get-Process lghub_agent -ErrorAction SilentlyContinue)) { return $null }
  $melhor = $null
  foreach ($nome in 'settings.db', 'settings.db-wal') {
    $arq = Join-Path $pasta $nome
    if (-not (Test-Path $arq)) { continue }
    try {
      $fs = [IO.File]::Open($arq, 'Open', 'Read', 'ReadWrite')
      try { $b = New-Object byte[] $fs.Length; [void]$fs.Read($b, 0, $b.Length) } finally { $fs.Close() }
      $txt = [Text.Encoding]::UTF8.GetString($b)
    } catch { continue }
    # "battery/<modelo>/percentage": { "percentage": 62, "time": "2026-11-13T22:39:57Z" }
    foreach ($x in [regex]::Matches($txt, '"battery/[^/"]+/percentage"\s*:\s*\{\s*"percentage"\s*:\s*(\d+)\s*,\s*"time"\s*:\s*"([^"]+)"')) {
      try { $q = [datetime]::Parse($x.Groups[2].Value).ToUniversalTime() } catch { continue }
      if (-not $melhor -or $q -gt $melhor.quando) { $melhor = @{ pct = [int]$x.Groups[1].Value; quando = $q } }
    }
    # "battery/<modelo>/warning": { ..., "percentage": 100, "time": "1795691861" }  (hora em segundos desde 1970)
    foreach ($x in [regex]::Matches($txt, '"battery/[^/"]+/warning"\s*:\s*\{[^{}]*?"percentage"\s*:\s*(\d+)[^{}]*?"time"\s*:\s*"(\d+)"')) {
      $q = [DateTimeOffset]::FromUnixTimeSeconds([long]$x.Groups[2].Value).UtcDateTime
      if (-not $melhor -or $q -gt $melhor.quando) { $melhor = @{ pct = [int]$x.Groups[1].Value; quando = $q } }
    }
  }
  if ($melhor) { return $melhor.pct }
  $null
}
# Junta as duas fontes: % do G HUB quando ele esta aberto; senao, estimativa pela tensao (marcada como estimada).
function Ler-Mouse {
  $hid = Ler-BateriaMouse
  $gh = Ler-BateriaGHub
  if ($null -eq $hid -and $null -eq $gh) { return $null }
  $r = @{ carregando = [bool]($hid -and $hid.carregando); mV = $(if ($hid) { $hid.mV } else { $null }) }
  if ($null -ne $gh) { $r.pct = $gh; $r.estimado = $false } else { $r.pct = $hid.pct; $r.estimado = $true }
  $r
}