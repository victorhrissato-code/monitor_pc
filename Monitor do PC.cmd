@echo off
rem Abre o painel pela tarefa agendada "Monitor do PC - painel" (sem janela de terminal; o Windows Terminal
rem ignora o -WindowStyle Hidden quando o PowerShell e aberto direto daqui).
schtasks /run /tn "Monitor do PC - painel" >nul 2>&1
if errorlevel 1 (
  echo A tarefa "Monitor do PC - painel" nao existe. Rode "Iniciar com o Windows.cmd" uma vez.
  pause
)
