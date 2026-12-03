# Liga (ou desliga, com -Remover) o inicio do Monitor do PC junto com o Windows. Duas tarefas agendadas:
#  1) "Monitor do PC - coletor": sobe o coletor como administrador SEM o pedido do Windows a cada vez.
#  2) "Monitor do PC - painel": abre o painel quando voce entra no Windows (seu usuario, sem administrador).
# Sem atalhos (.lnk): o Kaspersky acusou como trojan o atalho que abria o PowerShell escondido (26/11/2026).
# Criar a tarefa do coletor exige administrador uma unica vez (o proprio script pede).
param([switch]$Remover, [string]$Usuario = "$env:USERDOMAIN\$env:USERNAME")
$ErrorActionPreference = 'Stop'
$coletor = 'Monitor do PC - coletor'
$painel = 'Monitor do PC - painel'
$atalhoAntigo = Join-Path ([Environment]::GetFolderPath('Startup')) 'Monitor do PC.lnk'
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
  $p = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Usuario', "`"$Usuario`"")
  if ($Remover) { $p += '-Remover' }
  Start-Process powershell -Verb RunAs -ArgumentList $p
  return
}
try {
  Remove-Item $atalhoAntigo -ErrorAction SilentlyContinue
  if ($Remover) {
    Unregister-ScheduledTask -TaskName $coletor -Confirm:$false -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $painel -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host 'Pronto: o Monitor do PC nao inicia mais com o Windows.' -ForegroundColor Green
  } else {
    $ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $regras = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew

    $acao = New-ScheduledTaskAction -Execute $ps -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSScriptRoot\coletor.ps1`""
    $quem = New-ScheduledTaskPrincipal -UserId $Usuario -LogonType Interactive -RunLevel Highest
    Register-ScheduledTask -TaskName $coletor -Action $acao -Principal $quem -Settings $regras -Force | Out-Null

    # conhost --headless: sem ele, o Windows Terminal abre uma janela para o PowerShell (ignora o -WindowStyle Hidden).
    # A tarefa do coletor nao precisa: com administrador o Windows nao entrega o console ao Terminal.
    $acao = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument "--headless `"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\abrir.ps1`"" -WorkingDirectory $PSScriptRoot
    $quem = New-ScheduledTaskPrincipal -UserId $Usuario -LogonType Interactive -RunLevel Limited
    $gatilho = New-ScheduledTaskTrigger -AtLogOn -User $Usuario
    Register-ScheduledTask -TaskName $painel -Action $acao -Trigger $gatilho -Principal $quem -Settings $regras -Description 'Abre o painel do Monitor do PC ao entrar no Windows' -Force | Out-Null
    Write-Host 'Pronto: o Monitor do PC vai abrir sozinho quando voce entrar no Windows.' -ForegroundColor Green
  }
} catch { Write-Host "Nao deu certo: $_" -ForegroundColor Red }
Write-Host 'Pode fechar esta janela.'; Start-Sleep 6
