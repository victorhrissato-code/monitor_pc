# Mostra, para cada porta HID++ longa da Logitech, o que cada indice de dispositivo responde sobre bateria.
. (Join-Path $PSScriptRoot '..\mouse.ps1')
foreach ($d in [HidSharp.DeviceList]::Local.GetHidDevices(0x046D)) {
  try { if ($d.GetMaxOutputReportLength() -ne 20) { continue } } catch { continue }
  $nome = try { $d.GetProductName() } catch { '?' }
  "== PID {0:X4}  {1}" -f $d.ProductID, $nome
  $fluxo = $null
  if (-not $d.TryOpen([ref]$fluxo)) { '   nao abriu'; continue }
  $fluxo.ReadTimeout = 250; $fluxo.WriteTimeout = 500
  foreach ($disp in 1, 2, 255) {
    foreach ($rec in 0x1000, 0x1001, 0x1004) {
      $r = Pedir-Hidpp $fluxo $disp 0 0 @([byte]($rec -shr 8), [byte]($rec -band 0xFF))
      if ($r -and $r[0]) {
        $func = if ($rec -eq 0x1004) { 1 } else { 0 }
        $b = Pedir-Hidpp $fluxo $disp $r[0] $func @()
        "   disp {0,3}  recurso {1:X4} (indice {2})  resposta: {3}" -f $disp, $rec, $r[0], $(if ($b) { ($b[0..5] | ForEach-Object { $_.ToString('X2') }) -join ' ' } else { 'nada' })
      }
    }
  }
  $fluxo.Dispose()
}
