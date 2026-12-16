# Start or stop Docker Desktop, the daemon the LiteLLM stack needs.
#   .\scripts\docker.ps1 [start|stop|status|restart]   (default: start)
# Env: WAIT (seconds to wait for the daemon to come up or go down, default 120)
param(
  [string]$Action = "start",
  [int]$Wait = $(if ($env:WAIT) { [int]$env:WAIT } else { 120 })
)

$ErrorActionPreference = "Stop"

function Test-DaemonUp {
  if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { return $false }
  docker info *> $null
  return $LASTEXITCODE -eq 0
}
function Test-DesktopRunning { return @(Get-Process -Name "Docker Desktop" -ErrorAction SilentlyContinue).Count -gt 0 }

function Get-DesktopExe {
  $paths = @(
    "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe",
    "${env:ProgramFiles(x86)}\Docker\Docker\Docker Desktop.exe",
    "$env:LOCALAPPDATA\Docker\Docker Desktop.exe"
  )
  return $paths | Where-Object { Test-Path $_ } | Select-Object -First 1
}

function Wait-For([string]$Want) {
  for ($i = 0; $i -lt $Wait; $i++) {
    $up = Test-DaemonUp
    if ($Want -eq "up" -and $up) { return $true }
    if ($Want -eq "down" -and -not $up -and -not (Test-DesktopRunning)) { return $true }
    Start-Sleep -Seconds 1
  }
  return $false
}

function Start-Docker {
  if (Test-DaemonUp) { Write-Host "Docker is already running."; return }
  $exe = Get-DesktopExe
  if (-not $exe) {
    Write-Host "Docker Desktop is not installed. Get it from https://www.docker.com/products/docker-desktop/" -ForegroundColor Red
    exit 1
  }
  Write-Host "Starting Docker Desktop (this can take a minute)..."
  Start-Process -FilePath $exe
  if (Wait-For "up") { Write-Host "Docker is up." }
  else {
    Write-Host "Docker did not answer within ${Wait}s. Open the Docker Desktop window and check for errors." -ForegroundColor Red
    exit 1
  }
}

function Stop-Docker {
  if (-not (Test-DaemonUp) -and -not (Test-DesktopRunning)) { Write-Host "Docker is not running."; return }
  if (Test-DaemonUp) {
    $running = (docker ps --format "{{.Names}}" 2>$null) -join " "
    if ($running) { Write-Host "Containers that will stop: $running" }
  }
  Write-Host "Stopping Docker Desktop..."
  $proc = Get-Process -Name "Docker Desktop" -ErrorAction SilentlyContinue
  if ($proc) { $proc | Stop-Process -Force }
  if (Wait-For "down") { Write-Host "Docker stopped." }
  else {
    Write-Host "Docker is still running after ${Wait}s. Quit it from the tray icon." -ForegroundColor Red
    exit 1
  }
}

function Show-Status {
  if (Test-DaemonUp) {
    Write-Host "Docker is running."
    Write-Host ("  Server   : " + (docker info --format "{{.ServerVersion}}" 2>$null))
    Write-Host ("  Containers running: " + @(docker ps -q 2>$null).Count)
  }
  else {
    Write-Host "Docker is not running."
    if (Test-DesktopRunning) { Write-Host "  (Docker Desktop is open, but its engine is not running yet.)" }
    exit 1
  }
}

switch ($Action) {
  "start" { Start-Docker }
  "stop" { Stop-Docker }
  "status" { Show-Status }
  "restart" { Stop-Docker; Start-Docker }
  default {
    Write-Host "Usage: .\scripts\docker.ps1 [start|stop|status|restart]" -ForegroundColor Red
    exit 1
  }
}
