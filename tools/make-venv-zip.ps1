# Maintainer helper: turns an installed .venv into the overlay-venv.zip asset
# published with a release. The archive keeps the standard venv layout
# (Scripts\python.exe, Scripts\pythonw.exe, Lib\site-packages); install.ps1
# unpacks it into <install>\.venv, drops every other launcher stub (they embed
# an absolute path) and rewrites pyvenv.cfg for the local Python, so the same
# archive works in any folder and with any Python 3.11+ (limited API wheels).
#
#   powershell -ExecutionPolicy Bypass -File tools\make-venv-zip.ps1 -Venv .venv -Python "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe" -Out dist\overlay-venv.zip
# -Python is the base interpreter the venv was made with; its home path is written
# into the archive's pyvenv.cfg so the archive runs on Python 3.12 without any
# rewrite (install.ps1 updates it when the local Python lives elsewhere).
[CmdletBinding()]
param(
    [string]$Venv = "",
    [string]$Out = "",
    [string]$Python = ""
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $Venv) { $Venv = Join-Path $root '.venv' }
if (-not $Out) { $Out = Join-Path $root 'dist\overlay-venv.zip' }
$Venv = [IO.Path]::GetFullPath($Venv)

if (-not (Test-Path (Join-Path $Venv 'Scripts\python.exe'))) {
    throw "No virtual environment at $Venv. Run install.ps1 first."
}
if (-not (Test-Path (Join-Path $Venv 'pyvenv.cfg'))) { throw "Missing pyvenv.cfg in $Venv" }

$stage = Join-Path ([IO.Path]::GetTempPath()) ("overlay-venv-" + [Guid]::NewGuid().ToString('N'))
$stageVenv = Join-Path $stage 'venv'
Copy-Item -Path $Venv -Destination $stageVenv -Recurse -Force

# Launcher stubs (pip.exe, activate scripts) embed an absolute path; the
# overlay only needs python.exe / pythonw.exe.
Get-ChildItem -Path (Join-Path $stageVenv 'Scripts') -File | Where-Object {
    $_.Name -notin @('python.exe', 'pythonw.exe')
} | Remove-Item -Force -ErrorAction SilentlyContinue
# pip and setuptools are not needed at runtime and are the largest leftover packages.
foreach ($name in @('pip', 'pip-*', 'setuptools', 'setuptools-*', 'pkg_resources', 'pkg_resources-*', '_distutils_hack', 'distutils-precedence.pth')) {
    Get-ChildItem -Path (Join-Path $stageVenv 'Lib\site-packages') -Filter $name -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}
Get-ChildItem -Path $stageVenv -Directory -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq '__pycache__' } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

# pyvenv.cfg: keep the base interpreter path of the build machine.
if (-not $Python) {
    $cfg = Get-Content -Path (Join-Path $Venv 'pyvenv.cfg') -Raw
    if ($cfg -match '(?m)^home\s*=\s*(.+)$') {
        $homeDir = $Matches[1].Trim()
        $exeName = if (Test-Path (Join-Path $homeDir 'python.exe')) { 'python.exe' } else { 'pythonw.exe' }
        $Python = Join-Path $homeDir $exeName
    }
}
if (-not $Python) { throw 'Pass -Python <path to python.exe the venv was made with>.' }
$Python = [IO.Path]::GetFullPath($Python)
$pyHome = Split-Path -Parent $Python
if (Test-Path $Python) { $ver = (& $Python -c "import sys; print('%d.%d' % sys.version_info[:2])").Trim() } else { $ver = '' }
if (-not $ver) {
    $cfg2 = Get-Content -Path (Join-Path $Venv 'pyvenv.cfg') -Raw
    if ($cfg2 -match '(?m)^version\s*=\s*(\d+\.\d+)') { $ver = $Matches[1] }
}
if (-not $ver) { throw "Cannot determine Python version for $Python" }
Set-Content -Path (Join-Path $stageVenv 'pyvenv.cfg') -Encoding ASCII -Value @(
    "home = $pyHome"
    'include-system-site-packages = false'
    "version = $ver"
)

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Out) | Out-Null
Remove-Item -Path $Out -Force -ErrorAction SilentlyContinue
# Compress the folder root itself so Scripts\python.exe is at the archive root
# (Compress-Archive with a wildcard can flatten empty subfolders).
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($stageVenv, $Out, [System.IO.Compression.CompressionLevel]::Optimal, $false)
Remove-Item -Path $stage -Recurse -Force -ErrorAction SilentlyContinue

$hash = (Get-FileHash -Algorithm SHA256 -Path $Out).Hash.ToLowerInvariant()
$size = [math]::Round((Get-Item $Out).Length / 1MB, 1)
Write-Host "Built $Out ($size MB)"
Write-Host "SHA-256: $hash"
