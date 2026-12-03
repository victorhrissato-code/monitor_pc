# Lista todos os sensores que o LibreHardwareMonitorLib enxerga neste PC.
$ErrorActionPreference = 'Stop'
$lhm = Join-Path $PSScriptRoot '..\vendor\lhm'
[System.Environment]::CurrentDirectory = (Resolve-Path $lhm).Path
Add-Type -Path (Join-Path $lhm 'LibreHardwareMonitorLib.dll')
$c = New-Object LibreHardwareMonitor.Hardware.Computer
$c.IsCpuEnabled = $true; $c.IsGpuEnabled = $true; $c.IsMemoryEnabled = $true
$c.IsMotherboardEnabled = $true; $c.IsStorageEnabled = $true; $c.IsControllerEnabled = $true
$c.Open()
function Dump($h, $pad) {
  $h.Update()
  "$pad[$($h.HardwareType)] $($h.Name)  ($($h.Identifier))"
  foreach ($s in $h.Sensors) { "$pad   $($s.SensorType) | $($s.Name) | $($s.Value) | $($s.Identifier)" }
  foreach ($sub in $h.SubHardware) { Dump $sub "$pad   " }
}
foreach ($h in $c.Hardware) { Dump $h '' }
$c.Close()
