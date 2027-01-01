# TinyASR for Hex - Windows installer, one command.
# This file is intentionally pure ASCII: Windows PowerShell 5.1 reads the
# pipeline `irm ... | iex` as ANSI and breaks on non-ASCII bytes, so all
# script output is in English.
#   irm https://raw.githubusercontent.com/nerpum/tinyasr-hex/main/install.ps1 | iex
#
# Switches work when the script is run as a file, e.g.
#   powershell -ExecutionPolicy Bypass -File install.ps1 -OverlayOnly
# (with | iex they come from environment variables, see the bottom of this header):
#   -OverlayOnly   update only the live-text card (live-overlay.py, fonts,
#                  Python env); server, models, Hex settings and vocabulary
#                  stay as they are.
#   -SkipHex       do not install or configure Hex (server only).
#   -NoAutostart   do not add the Run key autostart entry.
#   -Force         download the server again even if it is already present.
#   -InstallDir    install folder (default: %LOCALAPPDATA%\TinyASR-Hex).
# The same switches, when the script is piped into iex, are read from the
# environment: $env:TINYASR_OVERLAY_ONLY='1', TINYASR_SKIP_HEX, TINYASR_NO_AUTOSTART.

param(
  [string]$InstallDir = "",
  [switch]$OverlayOnly,
  [switch]$SkipHex,
  [switch]$NoAutostart,
  [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch {}

$Repo = 'nerpum/tinyasr-hex'
$Branch = 'main'
$ServerVersion = 'v1.0.0'
$ServerSha256 = 'EC2221F02DDFD8E5DCCAF41A224E5871D3C64DB9092D5DB8B8D795643641590A'
$ModelSha256 = '958637B6342DEEC87E18C991A19368440772367447C94F438F2D05C27F0515CF'
$VadSha256 = 'F6F4407B41E05E277E7F5CFD9B9AE957B1DFE763C6076A934734C0B448E09B31'
$VenvZipSha256 = '41859375912377f164d1d1275faf87e93f59761643e1b66bcc67d1c270c652b2'

# ---------- helpers ----------
function ConvertTo-ArgString([string[]]$arguments) {
  $parts = foreach ($a in $arguments) {
    $t = [string]$a
    if ($t -match '[\s"]') { '"' + ($t -replace '"', '\"') + '"' } else { $t }
  }
  return ($parts -join ' ')
}

# Runs a native command and returns its output and exit code. Output goes through
# a temp file: `& exe @args *> $null` breaks `irm | iex` on PowerShell 5.1.
function Invoke-Capture([string]$exe, [string[]]$arguments, [switch]$Quiet) {
  $outFile = Join-Path $env:TEMP ("tinyasr-run-" + [Guid]::NewGuid().ToString('N') + ".out")
  $errFile = "$outFile.err"
  try {
    $p = Start-Process -FilePath $exe -ArgumentList (ConvertTo-ArgString $arguments) -NoNewWindow -PassThru -Wait -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $text = ''
    if (Test-Path $outFile) { $text += (Get-Content -Path $outFile -Raw -Encoding UTF8 -ErrorAction SilentlyContinue) }
    if (Test-Path $errFile) {
      $err = Get-Content -Path $errFile -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
      if ($err) { $text += $err }
    }
    if (-not $Quiet -and $text) { Write-Host $text.TrimEnd() }
    return [pscustomobject]@{ Code = $p.ExitCode; Output = ("$text").Trim() }
  } catch {
    return [pscustomobject]@{ Code = 1; Output = $_.Exception.Message }
  } finally {
    Remove-Item -Path $outFile, $errFile -Force -ErrorAction SilentlyContinue
  }
}

function Invoke-Quiet([string]$exe, [string[]]$arguments) {
  return (Invoke-Capture $exe $arguments -Quiet).Code
}

function Invoke-Visible([string]$exe, [string[]]$arguments) {
  return (Invoke-Capture $exe $arguments).Code
}

function Test-PythonCommand([string]$exe, [string]$code) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & $exe -c $code 2>$null | Out-Null
    return ($LASTEXITCODE -eq 0)
  } catch {
    return $false
  } finally {
    $ErrorActionPreference = $old
  }
}

function Step([string]$text) { Write-Host ""; Write-Host "==> $text" -ForegroundColor Cyan }
function Ok([string]$text) { Write-Host "    $text" -ForegroundColor Green }
function Note([string]$text) { Write-Host "    $text" -ForegroundColor DarkGray }
function Warn([string]$text) { Write-Host "    ! $text" -ForegroundColor Yellow }
function Fail([string]$text) { Write-Host ""; Write-Host "Error: $text" -ForegroundColor Red; exit 1 }

function Get-Sha256([string]$path) {
  return (Get-FileHash -Algorithm SHA256 -Path $path).Hash.ToUpperInvariant()
}

function Find-Python {
  $candidates = @()
  $cmd = Get-Command python.exe -ErrorAction SilentlyContinue
  if ($cmd) { $candidates += $cmd.Source }
  $cmd = Get-Command python3.exe -ErrorAction SilentlyContinue
  if ($cmd) { $candidates += $cmd.Source }
  $cmd = Get-Command py.exe -ErrorAction SilentlyContinue
  if ($cmd) { $candidates += $cmd.Source }
  foreach ($ver in @('314', '313', '312', '311', '310')) {
    $p = Join-Path $env:LOCALAPPDATA "Programs\Python\Python$ver\python.exe"
    if (Test-Path $p) { $candidates += $p }
  }
  foreach ($root in @((Join-Path $env:LOCALAPPDATA 'Programs\Python'), (Join-Path $env:LOCALAPPDATA 'Python'))) {
    if (Test-Path $root) {
      Get-ChildItem -Path $root -Filter 'python.exe' -Recurse -ErrorAction SilentlyContinue | ForEach-Object { $candidates += $_.FullName }
    }
  }
  foreach ($exe in ($candidates | Select-Object -Unique)) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
      $code = & $exe -c "import sys; print(sys.version_info[0] * 100 + sys.version_info[1])" 2>$null
      if ($LASTEXITCODE -eq 0 -and $code -match '^\d+$' -and [int]$code -ge 310) { return $exe }
    } catch {
    } finally {
      $ErrorActionPreference = $old
    }
  }
  return $null
}

function Find-HexCli {
  $paths = @()
  if ($env:APPDATA) { $paths += (Join-Path $env:APPDATA 'hex\bin\hex.com') }
  $cmd = Get-Command hex.com -ErrorAction SilentlyContinue
  if ($cmd) { $paths += $cmd.Source }
  $cmd = Get-Command hex -ErrorAction SilentlyContinue
  if ($cmd) { $paths += $cmd.Source }
  foreach ($p in $paths) {
    if ($p -and (Test-Path $p)) { return $p }
  }
  return $null
}

function Set-VenvConfig([string]$venvRoot, [string]$homePath, [string]$version) {
  Set-Content -Path (Join-Path $venvRoot 'pyvenv.cfg') -Encoding ASCII -Value @(
    "home = $homePath"
    'include-system-site-packages = false'
    "version = $version"
  )
}

# ---------- 0. options ----------
# Both launch styles have to work:
#   powershell -File install.ps1 -OverlayOnly   -> switches arrive as arguments
#   irm .../install.ps1 | iex                   -> a param() block cannot follow
#                                                   the pipe, so options are
#                                                   read from caller variables
#                                                   (`$OverlayOnly = $true`)
# and from the environment (`$env:TINYASR_OVERLAY_ONLY = '1'`).
$opts = @{}
if ($InstallDir) { $opts.InstallDir = $InstallDir }
if ($OverlayOnly) { $opts.OverlayOnly = $true }
if ($SkipHex) { $opts.SkipHex = $true }
if ($NoAutostart) { $opts.NoAutostart = $true }
if ($Force) { $opts.Force = $true }
try {
  $caller = Get-Variable -Name InstallDir -Scope 1 -ErrorAction SilentlyContinue
  if ($caller) { $opts.InstallDir = [string]$caller.Value }
  if (Get-Variable -Name OverlayOnly -Scope 1 -ErrorAction SilentlyContinue) { $opts.OverlayOnly = $true }
  if (Get-Variable -Name SkipHex -Scope 1 -ErrorAction SilentlyContinue) { $opts.SkipHex = $true }
  if (Get-Variable -Name NoAutostart -Scope 1 -ErrorAction SilentlyContinue) { $opts.NoAutostart = $true }
  if (Get-Variable -Name Force -Scope 1 -ErrorAction SilentlyContinue) { $opts.Force = $true }
} catch {}
try {
  $allArgs = @($MyInvocation.Line -split '\s+')
  $script:opts.OverlayOnly = $script:opts.OverlayOnly -or ($allArgs -contains '-OverlayOnly')
  $script:opts.SkipHex = $script:opts.SkipHex -or ($allArgs -contains '-SkipHex')
  $script:opts.NoAutostart = $script:opts.NoAutostart -or ($allArgs -contains '-NoAutostart')
  $script:opts.Force = $script:opts.Force -or ($allArgs -contains '-Force')
  $idx = [Array]::IndexOf($allArgs, '-InstallDir')
  if ($idx -ge 0 -and $idx + 1 -lt $allArgs.Count -and -not $script:opts.InstallDir) {
    $script:opts.InstallDir = $allArgs[$idx + 1].Trim('"').Trim("'")
  }
} catch {}
if ($env:TINYASR_OVERLAY_ONLY -eq '1') { $opts.OverlayOnly = $true }
if ($env:TINYASR_SKIP_HEX -eq '1') { $opts.SkipHex = $true }
if ($env:TINYASR_NO_AUTOSTART -eq '1') { $opts.NoAutostart = $true }

# ---------- 1. install directory & project files ----------
$InstallDir = if ($opts.InstallDir) { $opts.InstallDir } elseif ($env:TINYASR_INSTALL_DIR) { $env:TINYASR_INSTALL_DIR } else { '' }
$scriptDir = ''
try { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path } catch {}
if (-not $InstallDir) {
  if ($scriptDir -and (Test-Path (Join-Path $scriptDir 'live-overlay.py'))) { $InstallDir = $scriptDir }
  else { $InstallDir = Join-Path $env:LOCALAPPDATA 'TinyASR-Hex' }
}
$InstallDir = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null

$inRepo = $false
# Installing from the folder itself (cloned repo or the install folder):
# the project files are already here, no download needed. When piped through
# iex, $PWD is where the user ran the command, so check it as well.
$candidates = @()
if ($scriptDir) { $candidates += $scriptDir }
if ($PSScriptRoot) { $candidates += $PSScriptRoot }
if ((Get-Location).Provider.Name -eq 'FileSystem') { $candidates += (Get-Location).Path }
$candidates += $InstallDir
foreach ($dir in ($candidates | Where-Object { $_ } | Select-Object -Unique)) {
  try {
    $full = [IO.Path]::GetFullPath($dir).TrimEnd([IO.Path]::DirectorySeparatorChar)
    if ($full -ieq $InstallDir -and (Test-Path (Join-Path $InstallDir 'live-overlay.py')) -and (Test-Path (Join-Path $InstallDir 'install.ps1'))) {
      $inRepo = $true
      break
    }
  } catch {}
}

if ($opts.OverlayOnly) {
  Write-Host "TinyASR for Hex - updating the live text overlay" -ForegroundColor White
} else {
  Write-Host "TinyASR for Hex - local speech recognition" -ForegroundColor White
}
Note "Install folder: $InstallDir"

if (-not $inRepo) {
  Step "Downloading project files"
  $zip = Join-Path $env:TEMP ("tinyasr-hex-" + [Guid]::NewGuid().ToString('N') + ".zip")
  $extract = Join-Path $env:TEMP ("tinyasr-hex-" + [Guid]::NewGuid().ToString('N'))
  try {
    Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/$Repo/archive/refs/heads/$Branch.zip" -OutFile $zip
    Expand-Archive -Path $zip -DestinationPath $extract -Force
    $src = Get-ChildItem -Path $extract -Directory | Select-Object -First 1
    if (-not $src) { Fail "Could not unpack the project archive." }
    Copy-Item -Path (Join-Path $src.FullName '*') -Destination $InstallDir -Recurse -Force
  } catch {
    Fail "Could not download the project from GitHub: $($_.Exception.Message)"
  } finally {
    Remove-Item -Path $zip -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $extract -Recurse -Force -ErrorAction SilentlyContinue
  }
  Ok "Project files are ready"
} else {
  Ok "Installing from the project folder"
}

# ---------- 2. Python & overlay environment ----------
Step "Checking Python"
$py = Find-Python
if (-not $py -and -not $opts.OverlayOnly) {
  Note "Python 3.10+ not found, trying to install Python 3.12 via winget..."
  $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
  if ($winget) {
    $null = Invoke-Quiet $winget.Source @('install', '--id', 'Python.Python.3.12', '-e', '--scope', 'user', '--silent', '--accept-package-agreements', '--accept-source-agreements')
  }
  $py = Find-Python
}
$pyVer = ''
if (-not $py) {
  Warn "Python 3.10+ not found."
  Warn "Install Python from https://www.python.org/downloads/windows/ (tick 'Add python.exe to PATH') and run the installer again."
  Note "Without Python the server still runs, but the overlay will not."
} else {
  Ok "Python: $py"
  $pyHome = Split-Path -Parent $py
  $pyVer = (Invoke-Capture $py @('-c', "import sys; print('%d.%d.%d' % sys.version_info[:3])")).Output.Trim()
}

$venvDir = Join-Path $InstallDir '.venv'
$venvPy = Join-Path $venvDir 'Scripts\python.exe'

function Test-Venv {
  return ($py -and (Test-Path $venvPy) -and (Test-PythonCommand $venvPy "import numpy, PIL, sounddevice, websocket"))
}

function Install-VenvZip {
  # overlay-venv.zip is built with the same Python version its pyvenv.cfg points
  # to; install.ps1 rewrites the home path for the user's interpreter.
  $url = "https://github.com/$Repo/releases/download/$ServerVersion/overlay-venv.zip"
  $zip = Join-Path $env:TEMP ("overlay-venv-" + [Guid]::NewGuid().ToString('N') + ".zip")
  $stage = Join-Path $env:TEMP ("overlay-venv-" + [Guid]::NewGuid().ToString('N'))
  try {
    Note "Downloading the ready overlay environment (22 MB, no pip, no PyPI)..."
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
    if ((Get-Sha256 $zip) -ne $VenvZipSha256) { throw "checksum mismatch" }
    Expand-Archive -Path $zip -DestinationPath $stage -Force
    if (-not (Test-Path (Join-Path $stage 'Scripts\pythonw.exe'))) { throw "archive does not look like a Python environment" }
    Get-ChildItem -Path (Join-Path $stage 'Scripts') -File | Where-Object {
      $_.Name -notin @('python.exe', 'pythonw.exe')
    } | Remove-Item -Force -ErrorAction SilentlyContinue
    Set-VenvConfig $stage $pyHome $pyVer
    if (Test-Path $venvDir) { Remove-Item -Path $venvDir -Recurse -Force -ErrorAction SilentlyContinue }
    # Extract-Archive creates a folder that could carry the read-only bit; the
    # overlay only needs the .venv\Scripts\pythonw.exe launcher, not Move-Item.
    New-Item -ItemType Directory -Force -Path $venvDir | Out-Null
    Copy-Item -Path (Join-Path $stage '*') -Destination $venvDir -Recurse -Force
    return $true
  } catch {
    Note "ready-made environment did not fit: $($_.Exception.Message)"
    return $false
  } finally {
    Remove-Item -Path $zip -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $stage -Recurse -Force -ErrorAction SilentlyContinue
  }
}

function Install-VenvPip {
  $code = Invoke-Visible $py @('-m', 'venv', $venvDir)
  if ($code -ne 0 -or -not (Test-Path $venvPy)) { Fail "Could not create the Python virtual environment." }
  $reqPath = Join-Path $InstallDir 'requirements.txt'
  $r = Invoke-Capture $venvPy @('-m', 'pip', 'install', '--disable-pip-version-check', '--quiet', '-r', $reqPath)
  if ($r.Code -ne 0) { $r = Invoke-Capture $venvPy @('-m', 'pip', 'install', '--disable-pip-version-check', '-r', $reqPath) }
  if ($r.Code -ne 0 -or -not (Test-Venv)) {
    Warn "pip output: $($r.Output)"
    Fail "Could not install Python dependencies (no ready-made environment and no PyPI access)."
  }
}

if ($py) {
  if (Test-Venv) {
    Set-VenvConfig $venvDir $pyHome $pyVer
  } else {
    if (Test-Path $venvDir) {
      Remove-Item -Path $venvDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    $venvBuilt = $false
    if (Install-VenvZip) {
      if (Test-Venv) {
        $venvBuilt = $true
        Ok "Ready-made overlay environment unpacked"
      } else {
        Note "Python $pyVer does not match the ready-made environment, rebuilding via pip..."
        Remove-Item -Path $venvDir -Recurse -Force -ErrorAction SilentlyContinue
      }
    }
    if (-not $venvBuilt) { Install-VenvPip }
  }
  Ok "Overlay is ready"
}

if ($opts.OverlayOnly) {
  Step "Restarting the overlay"
  # Restart only the card: the server and Hex keep running.
  $old = Get-CimInstance Win32_Process | Where-Object {
    $_.Name -eq 'pythonw.exe' -and $_.CommandLine -like "*$InstallDir*live-overlay.py*"
  }
  foreach ($proc in $old) { Stop-Process -Id $proc.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 300
  $healthy = $false
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:8765/health' -TimeoutSec 1
    $healthy = ($r.StatusCode -eq 200)
  } catch {}
  if (-not $healthy) {
    Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\wscript.exe') -ArgumentList "`"$(Join-Path $InstallDir 'launch-hidden.vbs')`"" -WorkingDirectory $InstallDir -WindowStyle Hidden
  } else {
    $pythonw = Join-Path $venvDir 'Scripts\pythonw.exe'
    if ($py -and (Test-Path $pythonw)) {
      Start-Process -FilePath $pythonw -ArgumentList @((Join-Path $InstallDir 'live-overlay.py')) -WorkingDirectory $InstallDir -WindowStyle Hidden
    }
  }
  Write-Host ""
  Write-Host "Done! The overlay is updated; the server and Hex settings are untouched." -ForegroundColor Green
  Write-Host "  Hold the Hex dictation key and speak to check."
  exit 0
}

# ---------- 3. Hex ----------
$hex = Find-HexCli
if (-not $hex -and -not $opts.SkipHex) {
  Step "Hex not found - installing the official Hex"
  $hexInstall = Join-Path $env:TEMP 'hex-install-windows.ps1'
  try {
    Invoke-WebRequest -UseBasicParsing -Uri 'https://anoma.ly/hex/install-windows.ps1' -OutFile $hexInstall
    # Remote dictation lives in Hex developer builds; HEX_INSTALL_CHANNEL=dev
    # makes the official installer fetch the newest dev build.
    $env:HEX_INSTALL_CHANNEL = 'dev'
    $code = Invoke-Visible 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $hexInstall)
    Remove-Item Env:HEX_INSTALL_CHANNEL -ErrorAction SilentlyContinue
    if ($code -ne 0) { throw "Hex installer exited with code $code" }
  } catch {
    Warn "Could not install Hex automatically: $($_.Exception.Message)"
    Warn "Download Hex manually: https://github.com/anomalyco/hex/releases/latest"
  } finally {
    Remove-Item -Path $hexInstall -Force -ErrorAction SilentlyContinue
    Remove-Item Env:HEX_INSTALL_CHANNEL -ErrorAction SilentlyContinue
  }
  $hex = Find-HexCli
}
if ($hex) {
  Ok "Hex found: $hex"
} else {
  Warn "Hex not found. The server and overlay will work, but dictation needs Hex: https://github.com/anomalyco/hex/releases/latest"
}

# ---------- 4. tinyasr-server.exe ----------
Step "Checking the TinyASR server"
$exe = Join-Path $InstallDir 'tinyasr-server.exe'
$needExe = -not (Test-Path $exe)
if (-not $needExe) {
  if ($opts.Force -or (Get-Sha256 $exe) -ne $ServerSha256) { $needExe = $true }
}
if ($needExe) {
  Note "Downloading tinyasr-server.exe..."
  $tmp = "$exe.download"
  try {
    Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/$Repo/releases/download/$ServerVersion/tinyasr-server.exe" -OutFile $tmp
  } catch {
    Fail "Could not download the server: $($_.Exception.Message)"
  }
  if ((Get-Sha256 $tmp) -ne $ServerSha256) {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    Fail "Server checksum mismatch - the download is damaged."
  }
  $stop = Join-Path $InstallDir 'stop-server.cmd'
  if (Test-Path $stop) { $null = Invoke-Quiet 'cmd.exe' @('/c', "`"$stop`"") }
  Start-Sleep -Milliseconds 400
  Move-Item -Path $tmp -Destination $exe -Force
  Ok "Server downloaded and verified"
} else {
  Ok "Server is already in place"
}

# ---------- 5. models ----------
Step "Checking models"
$modelsDir = Join-Path $InstallDir 'models'
New-Item -ItemType Directory -Force -Path $modelsDir | Out-Null
$hf = 'https://huggingface.co'
if ($env:HF_ENDPOINT) { $hf = $env:HF_ENDPOINT.TrimEnd('/') }

function Get-ModelFile([string]$url, [string]$dest, [string]$sha, [string]$label) {
  if ((Test-Path $dest) -and (Get-Sha256 $dest) -eq $sha) {
    Ok "$label is already in place"
    return
  }
  Note "Downloading $label..."
  $tmp = "$dest.download"
  Remove-Item -Path $tmp -Force -ErrorAction SilentlyContinue
  Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $tmp
  if ((Get-Sha256 $tmp) -ne $sha) {
    Remove-Item -Path $tmp -Force -ErrorAction SilentlyContinue
    Fail "Checksum mismatch for '$label'."
  }
  Move-Item -Path $tmp -Destination $dest -Force
  Ok "$label downloaded"
}

try {
  Get-ModelFile "$hf/alesha-pro/TinyASR-RU-IT/resolve/main/en-ru-uk.tzf.gz" (Join-Path $modelsDir 'en-ru-uk.tzf.gz') $ModelSha256 "TinyASR model (32 MB)"
} catch {
  Fail "Could not download the model: $($_.Exception.Message)"
}

$vadPath = Join-Path $modelsDir 'silero_vad.onnx'
if ((Test-Path $vadPath) -and (Get-Sha256 $vadPath) -eq $VadSha256) {
  Ok "Silero VAD is already in place"
} else {
  try {
    Note "Downloading Silero VAD (2 MB)..."
    $gz = Join-Path $env:TEMP ("silero_vad-" + [Guid]::NewGuid().ToString('N') + ".gz")
    $tmp = "$vadPath.download"
    Invoke-WebRequest -UseBasicParsing -Uri "$hf/TelegramMessenger/TinyASR/resolve/main/models/silero_vad.onnx.gz" -OutFile $gz
    $in = [IO.File]::OpenRead($gz)
    $out = [IO.File]::Create($tmp)
    try {
      $gzip = New-Object IO.Compression.GZipStream($in, [IO.Compression.CompressionMode]::Decompress)
      try { $gzip.CopyTo($out) } finally { $gzip.Dispose() }
    } finally {
      $out.Dispose()
      $in.Dispose()
      Remove-Item -Path $gz -Force -ErrorAction SilentlyContinue
    }
    if ((Get-Sha256 $tmp) -ne $VadSha256) {
      Remove-Item -Path $tmp -Force -ErrorAction SilentlyContinue
      Fail "Silero VAD checksum mismatch."
    }
    Move-Item -Path $tmp -Destination $vadPath -Force
    Ok "Silero VAD downloaded"
  } catch {
    Fail "Could not download Silero VAD: $($_.Exception.Message)"
  }
}

# ---------- 6. configure Hex ----------
if ($hex) {
  Step "Pointing Hex at the local TinyASR"
  $remoteBase = 'remote_transcription.backend'
  $list = Invoke-Capture $hex @('settings', 'list', '--json') -Quiet
  $keys = @{}
  if ($list.Code -eq 0 -and $list.Output) {
    try {
      $parsed = $list.Output | ConvertFrom-Json
      foreach ($s in $parsed.settings) { if ($s.key) { $keys[$s.key] = $true } }
    } catch {}
  }
  $hasRemote = $keys.ContainsKey($remoteBase)
  if (-not $hasRemote -and $list.Code -ne 0) {
    # Hex is not running: neither settings nor vocabulary can be changed.
    $restarted = $false
    try {
      $startResult = Invoke-Capture $hex @('start') -Quiet
      if ($startResult.Code -eq 0) {
        Start-Sleep -Seconds 3
        $list = Invoke-Capture $hex @('settings', 'list', '--json') -Quiet
        if ($list.Code -eq 0 -and $list.Output) {
          try {
            $parsed = $list.Output | ConvertFrom-Json
            foreach ($s in $parsed.settings) { if ($s.key) { $keys[$s.key] = $true } }
          } catch {}
        }
        $hasRemote = $keys.ContainsKey($remoteBase)
        $restarted = $true
      }
    } catch {}
    if (-not $restarted) {
      Warn "Hex is not running, so its settings and vocabulary cannot be applied now."
      Warn "Start Hex (or unlock it once), then run $InstallDir\install.ps1 again."
    }
  }
  if (-not $hasRemote -and $list.Code -ne 0) {
    # still not reachable - message already shown above
  } elseif (-not $hasRemote) {
    Warn "This Hex build has no Remote dictation (remote_transcription.*). Update to a developer build:"
    Warn "  https://github.com/anomalyco/hex/releases (or the official installer with HEX_INSTALL_CHANNEL=dev)."
    Warn "The server and overlay work; enable Remote dictation in Hex when it is available."
  } else {
    $wanted = [ordered]@{
      'labs.remote_dictation' = $true
      'remote_transcription.backend' = 'custom'
      'remote_transcription.custom.protocol' = 'openai-transcriptions'
      'remote_transcription.custom.provider_id' = 'custom'
      'remote_transcription.custom.base_url' = 'http://127.0.0.1:8765/v1'
      'remote_transcription.custom.model_id' = 'tinyasr-ru-it-32m'
      'remote_transcription.use_for.dictation' = $true
      'vocabulary_boost' = 'strong'
    }
    $settings = [ordered]@{}
    foreach ($k in $wanted.Keys) {
      if ($keys.ContainsKey($k)) { $settings[$k] = $wanted[$k] } else { Note "This Hex build has no $k, skipped" }
    }
    $jsonPath = Join-Path $env:TEMP ("tinyasr-hex-settings-" + [Guid]::NewGuid().ToString('N') + ".json")
    [IO.File]::WriteAllText($jsonPath, ($settings | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
    $apply = Invoke-Capture $hex @('settings', 'apply', $jsonPath) -Quiet
    Remove-Item -Path $jsonPath -Force -ErrorAction SilentlyContinue
    if ($apply.Code -eq 0) {
      Ok "Hex now uses custom API http://127.0.0.1:8765/v1 (model tinyasr-ru-it-32m)"
    } else {
      Warn "Could not apply Hex settings automatically ($($apply.Output))"
      Warn "Open Hex and run install.ps1 again, or enable Remote dictation manually in Hex -> Settings -> Labs."
    }
  }

  if ($list.Code -eq 0 -or $hasRemote -or $keys.Count -gt 0) {
  $lexPath = Join-Path $InstallDir 'vocabulary\lexicon.txt'
  if (Test-Path $lexPath) {
    $list = Invoke-Capture $hex @('vocabulary', 'list', '--json') -Quiet
    $existing = @{}
    if ($list.Code -eq 0 -and $list.Output) {
      try {
        $parsed = $list.Output | ConvertFrom-Json
        foreach ($e in $parsed.entries) {
          if ($e.term) { $existing[$e.term.ToLowerInvariant()] = $true }
        }
      } catch {}
    }
    $added = 0
    $failed = 0
    foreach ($line in (Get-Content -Path $lexPath -Encoding UTF8)) {
      $term = $line.Trim()
      if (-not $term -or $term.StartsWith('#')) { continue }
      if ($existing.ContainsKey($term.ToLowerInvariant())) { continue }
      $code = Invoke-Quiet $hex @('vocabulary', 'add', $term, '--json')
      if ($code -eq 0) {
        $added++
        $existing[$term.ToLowerInvariant()] = $true
      } else {
        $failed++
      }
    }
    if ($added -gt 0) {
      Ok "Vocabulary terms added to Hex: $added"
    } else {
      Ok "Hex vocabulary already contains the terms"
    }
    if ($failed -gt 0) { Warn "Could not add $failed terms (start Hex and run the installer again)" }
    Note "Total terms in Hex: $($existing.Count). Hex sends the first 128, so keep personal terms at the top of the list."
  }
  }
}

# ---------- 7. autostart & shortcuts ----------
Step "Adding autostart and shortcuts"
$vbs = Join-Path $InstallDir 'launch-hidden.vbs'
if (-not $opts.NoAutostart) {
  try {
    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    New-Item -Path $runKey -Force | Out-Null
    $runValue = "wscript.exe `"$vbs`""
    New-ItemProperty -Path $runKey -Name 'TinyASR-Hex' -Value $runValue -PropertyType String -Force | Out-Null
    Ok "Autostart on sign-in enabled"
  } catch {
    Warn "Could not create the autostart entry: $($_.Exception.Message)"
  }
} else {
  Note "Autostart skipped (-NoAutostart)"
}

try {
  $shell = New-Object -ComObject WScript.Shell
  $programs = [Environment]::GetFolderPath('Programs')
  $link = $shell.CreateShortcut((Join-Path $programs 'TinyASR for Hex.lnk'))
  $link.TargetPath = Join-Path $env:SystemRoot 'System32\wscript.exe'
  $link.Arguments = "`"$vbs`""
  $link.WorkingDirectory = $InstallDir
  $link.Description = 'Start local TinyASR for Hex'
  $link.Save()

  $link = $shell.CreateShortcut((Join-Path $programs 'TinyASR for Hex - Stop.lnk'))
  $link.TargetPath = Join-Path $InstallDir 'stop-server.cmd'
  $link.WorkingDirectory = $InstallDir
  $link.WindowStyle = 7
  $link.Description = 'Stop TinyASR and the overlay'
  $link.Save()
  Ok "Start Menu shortcuts added"
} catch {
  Warn "Could not create shortcuts: $($_.Exception.Message)"
}

# ---------- 8. start now ----------
Step "Starting the server and the overlay"
$healthy = $false
try {
  $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:8765/health' -TimeoutSec 1
  $healthy = ($r.StatusCode -eq 200)
} catch {}
if (-not $healthy) {
  Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\wscript.exe') -ArgumentList "`"$vbs`"" -WorkingDirectory $InstallDir -WindowStyle Hidden
  for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 200
    try {
      $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:8765/health' -TimeoutSec 1
      if ($r.StatusCode -eq 200) { $healthy = $true; break }
    } catch {}
  }
}
if ($healthy) {
  Ok "Server answers at http://127.0.0.1:8765"
} else {
  Warn "The server does not answer yet. Check server.log in the install folder."
}

Write-Host ""
Write-Host "Done! Next steps:" -ForegroundColor Green
Write-Host "  1. Hold the Hex dictation key and speak - the live text card appears at the bottom."
Write-Host "  2. Release the key - Hex pastes the recognized text into the focused field."
Write-Host "  3. Test texts are in tests\texts.md."
Write-Host ""
Note "Start manually: start-server.cmd   Stop: stop-server.cmd"
Note "Install folder: $InstallDir"
