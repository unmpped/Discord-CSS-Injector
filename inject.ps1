param(
  [Parameter(Mandatory=$true)]
  [string]$CssPath
)

$ErrorActionPreference = 'Stop'

Write-Host "Reading CSS file..."
if (-not (Test-Path -LiteralPath $CssPath)) {
  Write-Host "[ERROR] File not found: $CssPath"
  exit 1
}

$css = Get-Content -LiteralPath $CssPath -Raw -Encoding UTF8
if ([string]::IsNullOrWhiteSpace($css)) {
  Write-Host "[ERROR] CSS file is empty."
  exit 1
}
Write-Host ("CSS loaded: " + $css.Length + " characters.")
$cssJson = $css | ConvertTo-Json -Compress

Write-Host "[1/5] Automatically finding Discord..."
$discordExe = $null

try {
  $running = Get-Process -Name "Discord" -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($running -and $running.Path -and (Test-Path -LiteralPath $running.Path)) {
    $discordExe = $running.Path
  }
} catch {}

if (-not $discordExe) {
  try {
    $found = Get-ChildItem -Path "$env:LOCALAPPDATA\Discord\app-*\Discord.exe" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($found) { $discordExe = $found.FullName }
  } catch {}
}

if (-not $discordExe) {
  try {
    $shell = New-Object -ComObject WScript.Shell
    $links = @("$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Discord Inc\Discord.lnk", "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Discord Inc\Discord.lnk", "$env:USERPROFILE\Desktop\Discord.lnk", "$env:PUBLIC\Desktop\Discord.lnk")
    foreach ($link in $links) {
      if (Test-Path -LiteralPath $link) {
        $sc = $shell.CreateShortcut($link)
        $t = $sc.TargetPath
        if ($t -and (Test-Path -LiteralPath $t)) {
          if ($t -like "*Update.exe") {
            $dir = Split-Path $t -Parent
            $found2 = Get-ChildItem -Path (Join-Path $dir "app-*\Discord.exe") -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if ($found2) { $discordExe = $found2.FullName; break }
          } elseif ($t -like "*Discord*.exe") {
            $discordExe = $t
            break
          }
        }
      }
    }
  } catch {}
}

if (-not $discordExe) {
  $paths = @("$env:LOCALAPPDATA\Discord\Discord.exe", "$env:ProgramFiles\Discord\Discord.exe", "${env:ProgramFiles(x86)}\Discord\Discord.exe")
  foreach ($cand in $paths) {
    if ($cand -and (Test-Path -LiteralPath $cand)) { $discordExe = $cand; break }
  }
}

if (-not $discordExe) {
  try {
    $keys = @("HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Discord", "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Discord", "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Discord")
    foreach ($k in $keys) {
      if (Test-Path $k) {
        $props = Get-ItemProperty -Path $k -ErrorAction SilentlyContinue
        $loc = $props.InstallLocation
        if ($loc) {
          $cand = Join-Path $loc "Discord.exe"
          if (Test-Path -LiteralPath $cand) { $discordExe = $cand; break }
          $found3 = Get-ChildItem -Path (Join-Path $loc "app-*\Discord.exe") -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
          if ($found3) { $discordExe = $found3.FullName; break }
        }
      }
    }
  } catch {}
}

if (-not $discordExe) {
  Write-Host "[ERROR] Discord.exe not found automatically."
  Write-Host "Make sure Discord Stable is installed, then run the .bat again."
  exit 1
}
Write-Host ("Discord found: " + $discordExe)

Write-Host "[2/5] Fully closing Discord..."
try { Get-Process -Name "Discord","DiscordPTB","DiscordCanary" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue } catch {}
try { & taskkill /F /IM Discord.exe 2>$null | Out-Null } catch {}
for ($i = 1; $i -le 10; $i++) {
  $still = Get-Process -Name "Discord" -ErrorAction SilentlyContinue
  if (-not $still) { break }
  Start-Sleep -Seconds 1
}
Write-Host "Discord closed."

Write-Host "[3/5] Launching Discord with port 9222..."
Start-Process -FilePath $discordExe -ArgumentList "--remote-debugging-port=9222"

Write-Host "[4/5] Waiting for Discord (port 9222)..."
$target = $null
for ($i = 1; $i -le 60; $i++) {
  try {
    $list = Invoke-RestMethod -Uri "http://127.0.0.1:9222/json/list" -TimeoutSec 2 -ErrorAction Stop
    $candidates = @($list) | Where-Object { $_.type -eq "page" -and $_.webSocketDebuggerUrl }
    if ($candidates.Count -gt 0) {
      $preferred = $candidates | Where-Object { $_.title -match "Discord" -or $_.url -match "discord" } | Select-Object -First 1
      if ($preferred) { $target = $preferred } else { $target = $candidates[0] }
      break
    }
  } catch {}
  if ($i % 5 -eq 0) { Write-Host ("  waiting for Discord... " + $i + "/60") }
  Start-Sleep -Seconds 1
}

if (-not $target) {
  Write-Host "[ERROR] Could not connect to Discord on port 9222."
  Write-Host "Discord may need more time to start. Run the .bat again."
  exit 1
}
Write-Host ("Target found: " + $target.title)

Write-Host "[5/5] Injecting CSS..."
$ws = New-Object System.Net.WebSockets.ClientWebSocket
try {
  $ws.ConnectAsync([uri]$target.webSocketDebuggerUrl, [System.Threading.CancellationToken]::None).Wait()
  Write-Host "WebSocket connected, injecting..."

  $js = "(()=>{let s=document.getElementById('custom-css-injector');if(!s){s=document.createElement('style');s.id='custom-css-injector';document.head.appendChild(s);}s.textContent=" + $cssJson + ";return 'OK:'+s.textContent.length;})()"

  $msgObj = @{
    id     = 1
    method = "Runtime.evaluate"
    params = @{
      expression      = $js
      returnByValue   = $true
    }
  }
  $message = $msgObj | ConvertTo-Json -Depth 10 -Compress
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($message)
  $ws.SendAsync([ArraySegment[byte]]::new($bytes), [System.Net.WebSockets.WebSocketMessageType]::Text, $true, [System.Threading.CancellationToken]::None).Wait()

  $buffer = New-Object byte[] 65536
  $result = $ws.ReceiveAsync([ArraySegment[byte]]::new($buffer), [System.Threading.CancellationToken]::None).Result
  $response = [System.Text.Encoding]::UTF8.GetString($buffer, 0, $result.Count)
  Write-Host ("Discord response: " + $response)

  if ($response -match "OK:") {
    Write-Host "Injection successful!"
    exit 0
  } else {
    Write-Host "[ERROR] Unexpected response from Discord."
    exit 1
  }
} catch {
  Write-Host ("[ERROR] " + $_.Exception.Message)
  exit 1
} finally {
  if ($ws.State -eq 'Open') {
    $ws.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, "done", [System.Threading.CancellationToken]::None).Wait()
  }
  $ws.Dispose()
}
