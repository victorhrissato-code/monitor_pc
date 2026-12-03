# Janela sem borda do painel (WebView2, o motor do Edge que vem no Windows).
# Arrastar: clicar em qualquer area do painel. Tamanho: puxar o canto de baixo a direita.
# Posicao e tamanho ficam guardados em %LOCALAPPDATA%\MonitorPC\janela.json ("sempreNaFrente": true deixa por cima das outras).
param([string]$Url = 'http://localhost:8787/', [string]$Instancia = 'Janela')
$ErrorActionPreference = 'Stop'
$novo = $false
$trava = New-Object System.Threading.Mutex($true, "MonitorDoPC.$Instancia", [ref]$novo)
if (-not $novo) { return }   # ja existe uma janela aberta

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$wv2 = Join-Path $PSScriptRoot 'vendor\webview2'
Add-Type -Path (Join-Path $wv2 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $wv2 'Microsoft.Web.WebView2.WinForms.dll')
Add-Type -Namespace MonitorPC -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool ReleaseCapture();
[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
'@

$pasta = Join-Path $env:LOCALAPPDATA 'MonitorPC'
New-Item -ItemType Directory -Force $pasta | Out-Null
$arqCfg = Join-Path $pasta 'janela.json'
$cfg = @{ x = $null; y = $null; largura = 1293; altura = 750; sempreNaFrente = $false }
if (Test-Path $arqCfg) {
  try { $lido = Get-Content $arqCfg -Raw | ConvertFrom-Json; foreach ($k in @($cfg.Keys)) { if ($null -ne $lido.$k) { $cfg[$k] = $lido.$k } } } catch {}
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Monitor do PC'
$form.FormBorderStyle = 'None'
$form.ShowInTaskbar = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(4, 11, 28)
$form.MinimumSize = New-Object System.Drawing.Size(300, 300)
$form.Size = New-Object System.Drawing.Size([int]$cfg.largura, [int]$cfg.altura)
$form.TopMost = [bool]$cfg.sempreNaFrente
$form.StartPosition = 'CenterScreen'

# ---- posicao: guardada sempre que a janela para de mexer, e restaurada no monitor onde estava ----
$script:pronto = $false   # so guarda depois de restaurar (para nao gravar o "meio da tela" por cima)
function Guardar {
  if (-not $script:pronto -or $form.WindowState -ne 'Normal') { return }
  try {
    @{ x = $form.Left; y = $form.Top; largura = $form.Width; altura = $form.Height; sempreNaFrente = [bool]$cfg.sempreNaFrente } |
      ConvertTo-Json | Set-Content $arqCfg -Encoding utf8
  } catch {}
}
# Poe a janela onde estava: no monitor com que ela mais se sobrepoe, puxada para dentro dele se passou da borda.
function Posicionar {
  if ($null -eq $cfg.x -or $null -eq $cfg.y) { return $true }
  $ret = New-Object System.Drawing.Rectangle([int]$cfg.x, [int]$cfg.y, [int]$cfg.largura, [int]$cfg.altura)
  $melhor = $null; $area = 0
  foreach ($t in [System.Windows.Forms.Screen]::AllScreens) {
    $i = [System.Drawing.Rectangle]::Intersect($t.Bounds, $ret)
    if ($i.Width * $i.Height -gt $area) { $area = $i.Width * $i.Height; $melhor = $t }
  }
  if (-not $melhor) { return $false }   # o monitor ainda nao apareceu (logo depois de ligar o PC)
  $b = $melhor.Bounds
  $w = [math]::Min($ret.Width, $b.Width); $h = [math]::Min($ret.Height, $b.Height)
  $x = [math]::Max($b.Left, [math]::Min($ret.X, $b.Right - $w)); $y = [math]::Max($b.Top, [math]::Min($ret.Y, $b.Bottom - $h))
  $form.StartPosition = 'Manual'
  $form.Bounds = New-Object System.Drawing.Rectangle($x, $y, $w, $h)
  $true
}
$script:posOk = Posicionar
$espera = New-Object System.Windows.Forms.Timer; $espera.Interval = 1000; $script:tentativas = 0
$espera.add_Tick({
    $script:tentativas++
    if ((Posicionar) -or $script:tentativas -ge 45) { $espera.Stop(); $script:pronto = $true }
  })
$grava = New-Object System.Windows.Forms.Timer; $grava.Interval = 800
$grava.add_Tick({ $grava.Stop(); Guardar })
$form.add_LocationChanged({ $grava.Stop(); $grava.Start() })
$form.add_SizeChanged({ $grava.Stop(); $grava.Start() })
# Windows desligando ou reiniciando: grava antes de a janela ser fechada a forca
[Microsoft.Win32.SystemEvents]::add_SessionEnding({ Guardar })

# ocupa o monitor onde a janela esta; de novo, volta ao tamanho de antes
function Encher {
  $tela = [System.Windows.Forms.Screen]::FromControl($form).Bounds
  if ($form.Bounds -eq $tela -and $script:antes) { $form.Bounds = $script:antes }
  else { $script:antes = $form.Bounds; $form.Bounds = $tela }
}
# deixa a janela no formato exato do painel (deitado 1724x1000, em pe 1000x1760), sem faixas sobrando
function Ajustar-Formato {
  if ($form.Bounds -eq [System.Windows.Forms.Screen]::FromControl($form).Bounds) { return }
  if ($form.Height -gt $form.Width) { $form.Height = [int][math]::Round($form.Width * 1.76) }
  else { $form.Height = [int][math]::Round($form.Width * 1000 / 1724) }
}
$form.add_ResizeBegin({ $script:tamAntes = $form.Size })
$form.add_ResizeEnd({ if ($form.Size -ne $script:tamAntes) { Ajustar-Formato } })

# icone na bandeja (ao lado do relogio do Windows) no lugar do botao na barra de tarefas
$bmp = New-Object System.Drawing.Bitmap(32, 32)
$g = [System.Drawing.Graphics]::FromImage($bmp); $g.SmoothingMode = 'AntiAlias'
$g.FillEllipse((New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(7, 23, 58))), 1, 1, 30, 30)
$g.DrawEllipse((New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(34, 212, 245), 3)), 3, 3, 26, 26)
$g.DrawArc((New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(30, 143, 255), 4)), 8, 8, 16, 16, 135, 200)
$g.FillEllipse((New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 45, 138))), 13, 13, 6, 6)
$g.Dispose()
$bandeja = New-Object System.Windows.Forms.NotifyIcon
$bandeja.Icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
$bandeja.Text = 'Monitor do PC'
function Mostrar-Janela { $form.Show(); $form.WindowState = 'Normal'; $form.Activate() }
$menu = New-Object System.Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Mostrar', $null, { Mostrar-Janela })
[void]$menu.Items.Add('Tela cheia', $null, { Mostrar-Janela; Encher })
$itemFrente = $menu.Items.Add('Sempre na frente', $null, { $form.TopMost = -not $form.TopMost; $cfg.sempreNaFrente = $form.TopMost; $itemFrente.Checked = $form.TopMost; Guardar })
$itemFrente.Checked = $form.TopMost
[void]$menu.Items.Add('-')
[void]$menu.Items.Add('Encerrar', $null, {
    try { $null = Invoke-WebRequest ($Url + 'api/sair') -Method Post -Headers @{ 'X-Monitor' = '1' } -UseBasicParsing -TimeoutSec 4 } catch {}
    $form.Close()
  })
$bandeja.ContextMenuStrip = $menu
$bandeja.add_MouseClick({ param($o, $e) if ($e.Button -eq 'Left') { Mostrar-Janela } })
$bandeja.Visible = $true

$web = New-Object Microsoft.Web.WebView2.WinForms.WebView2
$prop = New-Object Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties
$prop.UserDataFolder = Join-Path $pasta 'webview'
$web.CreationProperties = $prop
$web.Dock = 'Fill'
$web.DefaultBackgroundColor = $form.BackColor
$form.Controls.Add($web)

$web.add_CoreWebView2InitializationCompleted({
    param($origem, $e)
    if (-not $e.IsSuccess) { [System.Windows.Forms.MessageBox]::Show("Nao foi possivel abrir o painel: $($e.InitializationException.Message)", 'Monitor do PC') | Out-Null; $form.Close(); return }
    $web.CoreWebView2.Settings.AreDefaultContextMenusEnabled = $false
    $web.CoreWebView2.Settings.IsStatusBarEnabled = $false
    $web.CoreWebView2.Settings.IsZoomControlEnabled = $false
  })
$web.add_WebMessageReceived({
    param($origem, $e)
    $m = $e.TryGetWebMessageAsString()
    # 0xA1 = clique na "borda" da janela: 2 = barra de titulo (arrasta), 17 = canto de baixo a direita (redimensiona)
    if ($m -eq 'mover') { [void][MonitorPC.Win]::ReleaseCapture(); [void][MonitorPC.Win]::SendMessage($form.Handle, 0xA1, [IntPtr]2, [IntPtr]::Zero) }
    elseif ($m -eq 'tamanho') { [void][MonitorPC.Win]::ReleaseCapture(); [void][MonitorPC.Win]::SendMessage($form.Handle, 0xA1, [IntPtr]17, [IntPtr]::Zero) }
    elseif ($m -eq 'encher') { Encher }
    elseif ($m -eq 'fechar') { $form.Close() }
  })
$form.add_FormClosing({ $grava.Stop(); Guardar })
$form.add_Shown({
    Ajustar-Formato; $web.Source = [uri]$Url
    if ($script:posOk) { $script:pronto = $true; Guardar } else { $espera.Start() }
  })
[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::Run($form)
$bandeja.Visible = $false; $bandeja.Dispose()
$trava.ReleaseMutex()
