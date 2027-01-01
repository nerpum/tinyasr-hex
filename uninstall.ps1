# Removes TinyASR for Hex: stops processes, removes autostart and shortcuts.
# Add -RemoveFiles to also delete the installation folder (models, venv, logs).
[CmdletBinding()]
param(
    [switch]$RemoveFiles,
    [string]$InstallDir = ""
)

$ErrorActionPreference = 'SilentlyContinue'

if (-not $InstallDir) {
    if ($env:TINYASR_INSTALL_DIR) {
        $InstallDir = $env:TINYASR_INSTALL_DIR
    } elseif ($PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot 'live-overlay.py'))) {
        $InstallDir = $PSScriptRoot
    } else {
        $InstallDir = Join-Path $env:LOCALAPPDATA 'TinyASR-Hex'
    }
}
$InstallDir = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')

Write-Host "Останавливаю сервер и оверлей..."
$stop = Join-Path $InstallDir 'stop-server.cmd'
if (Test-Path $stop) { & cmd.exe /c "`"$stop`"" | Out-Null }

Write-Host "Убираю автозапуск и ярлыки..."
Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'TinyASR-Hex' -ErrorAction SilentlyContinue
$programs = [Environment]::GetFolderPath('Programs')
Remove-Item -Path (Join-Path $programs 'TinyASR for Hex.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item -Path (Join-Path $programs 'TinyASR for Hex - Stop.lnk') -Force -ErrorAction SilentlyContinue

if ($RemoveFiles) {
    if (Test-Path $InstallDir) {
        # A running script cannot delete its own folder reliably; schedule cleanup for the next second.
        $cmd = "ping 127.0.0.1 -n 2 >nul & rmdir /s /q `"$InstallDir`""
        Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $cmd) -WindowStyle Hidden
        Write-Host "Папка установки будет удалена: $InstallDir"
    }
} else {
    Write-Host "Файлы оставлены в $InstallDir (запустите с -RemoveFiles, чтобы удалить их)."
}

Write-Host "Настройки Hex не тронуты: при желании переключите Hex обратно на локальную модель в Settings -> Labs -> Remote dictation."
Write-Host "Готово."
