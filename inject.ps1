[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateNotNullOrEmpty()]
    [string]$CssFile
)

$ErrorActionPreference = 'Stop'

function Test-IsInsideRoot {
    param(
        [string]$CandidatePath,
        [string]$RootPath
    )

    if ([string]::IsNullOrWhiteSpace($CandidatePath) -or [string]::IsNullOrWhiteSpace($RootPath)) {
        return $false
    }

    try {
        $fullCandidate = [System.IO.Path]::GetFullPath($CandidatePath)
        $fullRoot = [System.IO.Path]::GetFullPath($RootPath).TrimEnd([char]'\') + [System.IO.Path]::DirectorySeparatorChar

        return $fullCandidate.StartsWith($fullRoot, [System.StringComparison]::OrdinalIgnoreCase)
    }
    catch {
        return $false
    }
}

function Get-StableInstall {
    $roots = @()

    if ($env:LOCALAPPDATA) {
        $roots += Join-Path $env:LOCALAPPDATA 'Discord'
    }

    if ($env:ProgramFiles) {
        $roots += Join-Path $env:ProgramFiles 'Discord'
    }

    if (${env:ProgramFiles(x86)}) {
        $roots += Join-Path ${env:ProgramFiles(x86)} 'Discord'
    }

    foreach ($root in ($roots | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) {
            continue
        }

        $running = Get-CimInstance Win32_Process -Filter "Name = 'Discord.exe'" -ErrorAction SilentlyContinue |
            Where-Object {
                $_.ExecutablePath -and
                (Test-IsInsideRoot -CandidatePath $_.ExecutablePath -RootPath $root)
            } |
            Select-Object -First 1

        if ($running) {
            return [pscustomobject]@{
                Root = $root
                Exe  = $running.ExecutablePath
            }
        }

        $appFolders = Get-ChildItem -LiteralPath $root -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
            Sort-Object {
                try {
                    [version]$_.Name.Substring(4)
                }
                catch {
                    [version]'0.0'
                }
            } -Descending

        foreach ($folder in $appFolders) {
            $candidate = Join-Path $folder.FullName 'Discord.exe'

            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                return [pscustomobject]@{
                    Root = $root
                    Exe  = $candidate
                }
            }
        }
    }

    throw 'Discord Stable installation was not found.'
}

function Get-StableProcesses {
    param([string]$RootPath)

    return @(Get-CimInstance Win32_Process -Filter "Name = 'Discord.exe'" -ErrorAction SilentlyContinue |
        Where-Object {
            $_.ExecutablePath -and
            (Test-IsInsideRoot -CandidatePath $_.ExecutablePath -RootPath $RootPath)
        })
}

function Stop-StableDiscord {
    param([string]$RootPath)

    foreach ($item in (Get-StableProcesses -RootPath $RootPath)) {
        try {
            $process = Get-Process -Id ([int]$item.ProcessId) -ErrorAction Stop
            [void]$process.CloseMainWindow()
        }
        catch {
        }
    }

    for ($attempt = 0; $attempt -lt 16; $attempt++) {
        if (@(Get-StableProcesses -RootPath $RootPath).Count -eq 0) {
            return
        }

        Start-Sleep -Milliseconds 500
    }

    foreach ($item in (Get-StableProcesses -RootPath $RootPath)) {
        Stop-Process -Id ([int]$item.ProcessId) -Force -ErrorAction SilentlyContinue
    }

    Start-Sleep -Milliseconds 700
}

function Test-LocalDebugPort {
    $client = New-Object System.Net.Sockets.TcpClient

    try {
        $pending = $client.BeginConnect([System.Net.IPAddress]::Loopback, 9222, $null, $null)

        if (-not $pending.AsyncWaitHandle.WaitOne(300, $false)) {
            return $false
        }

        $client.EndConnect($pending)
        return $client.Connected
    }
    catch {
        return $false
    }
    finally {
        $client.Close()
    }
}

function Get-DiscordDebugTarget {
    try {
        $targets = @(Invoke-RestMethod -Uri 'http://127.0.0.1:9222/json/list' -TimeoutSec 2 -UseBasicParsing)

        return ($targets | Where-Object {
            $_.type -eq 'page' -and
            $_.webSocketDebuggerUrl -and
            $_.url -match '(?i)discord\.com'
        } | Select-Object -First 1)
    }
    catch {
        return $null
    }
}

function Wait-ForDiscordDebugTarget {
    param([int]$Attempts)

    for ($attempt = 0; $attempt -lt $Attempts; $attempt++) {
        $target = Get-DiscordDebugTarget

        if ($target) {
            return $target
        }

        Start-Sleep -Milliseconds 600
    }

    return $null
}

function Invoke-CdpEvaluation {
    param(
        [System.Net.WebSockets.ClientWebSocket]$Socket,
        [int]$CommandId,
        [string]$Expression
    )

    $command = @{
        id     = $CommandId
        method = 'Runtime.evaluate'
        params = @{
            expression    = $Expression
            returnByValue = $true
            awaitPromise  = $true
        }
    } | ConvertTo-Json -Depth 10 -Compress

    $bytes = [System.Text.Encoding]::UTF8.GetBytes($command)
    $segment = [ArraySegment[byte]]::new($bytes)

    $Socket.SendAsync(
        $segment,
        [System.Net.WebSockets.WebSocketMessageType]::Text,
        $true,
        [System.Threading.CancellationToken]::None
    ).GetAwaiter().GetResult()

    $buffer = New-Object byte[] 65536
    $response = New-Object System.IO.MemoryStream

    try {
        do {
            $received = $Socket.ReceiveAsync(
                [ArraySegment[byte]]::new($buffer),
                [System.Threading.CancellationToken]::None
            ).GetAwaiter().GetResult()

            if ($received.MessageType -eq [System.Net.WebSockets.WebSocketMessageType]::Close) {
                throw 'The Discord debugging connection was closed.'
            }

            $response.Write($buffer, 0, $received.Count)
        } while (-not $received.EndOfMessage)

        $result = [System.Text.Encoding]::UTF8.GetString($response.ToArray()) | ConvertFrom-Json

        if ($result.id -ne $CommandId) {
            throw 'Unexpected response from Discord.'
        }

        if ($result.error) {
            throw $result.error.message
        }

        return $result.result
    }
    finally {
        $response.Dispose()
    }
}

try {
    if (-not (Test-Path -LiteralPath $CssFile -PathType Leaf)) {
        throw 'The CSS file was not found.'
    }

    if ([System.IO.Path]::GetExtension($CssFile) -ne '.css') {
        throw 'The selected file must have a .css extension.'
    }

    $css = [System.IO.File]::ReadAllText($CssFile)

    if ([string]::IsNullOrWhiteSpace($css)) {
        throw 'The CSS file is empty.'
    }

    $install = Get-StableInstall

    if (Test-LocalDebugPort) {
        throw 'Port 9222 is already in use. Close the application using it before continuing.'
    }

    Write-Host 'Closing Discord Stable...'

    Stop-StableDiscord -RootPath $install.Root

    Write-Host 'Starting Discord Stable...'

    Start-Process -FilePath $install.Exe -ArgumentList '--remote-debugging-port=9222'

    Write-Host 'Waiting for Discord...'

    $target = Wait-ForDiscordDebugTarget -Attempts 40

    if (-not $target) {
        throw 'Could not find the Discord debugging target.'
    }

    $webSocket = New-Object System.Net.WebSockets.ClientWebSocket
    $webSocket.Options.KeepAliveInterval = [TimeSpan]::FromSeconds(20)

    $webSocket.ConnectAsync(
        [Uri]$target.webSocketDebuggerUrl,
        [System.Threading.CancellationToken]::None
    ).GetAwaiter().GetResult()

    $cssJson = ConvertTo-Json -InputObject $css -Compress

    $expression = @"
(() => {
    const css = $cssJson;
    let style = document.getElementById('custom-discord-css');

    if (!style) {
        style = document.createElement('style');
        style.id = 'custom-discord-css';
        document.head.appendChild(style);
    }

    style.textContent = css;

    return style.textContent === css;
})()
"@

    $result = Invoke-CdpEvaluation -Socket $webSocket -CommandId 1 -Expression $expression

    if (-not $result.result.value) {
        throw 'Discord did not confirm the CSS injection.'
    }

    Write-Host ''
    Write-Host 'CSS successfully injected into Discord Stable.' -ForegroundColor Green
}
catch {
    Write-Host ''
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    if ($webSocket) {
        $webSocket.Dispose()
    }
}
