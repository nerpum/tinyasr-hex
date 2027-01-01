# Starts the local TinyASR server (hidden) and the live-text overlay.
# Safe to run twice: an already running server / overlay is reused.
$ErrorActionPreference = 'SilentlyContinue'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$exe = Join-Path $dir 'tinyasr-server.exe'
$models = Join-Path $dir 'models'
$healthUrl = 'http://127.0.0.1:8765/health'

function Test-Server {
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Uri $healthUrl -TimeoutSec 1
    return $r.StatusCode -eq 200
  } catch {
    return $false
  }
}

if (-not (Test-Server) -and (Test-Path $exe)) {
  $threads = [Math]::Min(8, [Math]::Max(1, [Environment]::ProcessorCount))
  $serverArgs = @(
    '--model', (Join-Path $models 'en-ru-uk.tzf.gz'),
    '--vad', (Join-Path $models 'silero_vad.onnx'),
    '--threads', "$threads",
    '--log', (Join-Path $dir 'server.log')
  )
  $p = Start-Process -FilePath $exe -ArgumentList $serverArgs -WorkingDirectory $dir -WindowStyle Hidden -PassThru
  Start-Sleep -Milliseconds 300
  # High priority avoids Windows background (EcoQoS) throttling, without it decoding is ~7x slower.
  try { (Get-Process -Id $p.Id).PriorityClass = 'High' } catch {}

  for ($i = 0; $i -lt 30; $i++) {
    if (Test-Server) { break }
    Start-Sleep -Milliseconds 120
  }
}

if (Test-Server) {
  $script = Join-Path $dir 'live-overlay.py'
  if (Test-Path $script) {
    $pythonw = Join-Path $dir '.venv\Scripts\pythonw.exe'
    if (-not (Test-Path $pythonw)) {
      $pythonw = (Get-Command pythonw.exe -ErrorAction SilentlyContinue).Source
    }
    if ($pythonw -and (Test-Path $pythonw)) {
      Start-Process -FilePath $pythonw -ArgumentList @($script) -WorkingDirectory $dir -WindowStyle Hidden
    }
  }
}
