# Liga o coletor (como administrador, para ler todos os sensores) e abre o painel numa janela sem borda.
$porta = 8787
$url = "http://localhost:$porta/"
function Estado { try { Invoke-RestMethod "$($url)api/dados" -TimeoutSec 4 } catch { $null } }

$e = Estado
if ($e -and -not $e.admin) {
  # Ha um coletor ligado sem administrador (sensores incompletos): desliga para subir outro com administrador.
  try { $null = Invoke-WebRequest "$($url)api/sair" -Method Post -Headers @{ 'X-Monitor' = '1' } -UseBasicParsing -TimeoutSec 4 } catch {}
  foreach ($i in 1..20) { if (-not (Estado)) { break }; Start-Sleep -Milliseconds 300 }
  $e = $null
}
if (-not $e) {
  $parametros = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSScriptRoot\coletor.ps1`"")
  $tarefa = Get-ScheduledTask -TaskName 'Monitor do PC - coletor' -ErrorAction SilentlyContinue
  if ($tarefa) { Start-ScheduledTask -TaskName 'Monitor do PC - coletor' }   # criada pelo 'Iniciar com o Windows': sobe com administrador sem perguntar
  else {
    try { Start-Process powershell -Verb RunAs -WindowStyle Hidden -ArgumentList $parametros }
    catch { Start-Process powershell -WindowStyle Hidden -ArgumentList $parametros }   # pedido do Windows recusado: abre sem administrador
  }
  foreach ($i in 1..40) { if (Estado) { break }; Start-Sleep -Milliseconds 500 }
}
& "$PSScriptRoot\janela.ps1" -Url $url
