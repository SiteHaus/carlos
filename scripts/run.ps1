# Runs the bot, restarting it whenever it exits, and appends output to logs\carlos.log.
# The "Carlos bot" scheduled task launches this at logon (see README).
# scripts\stop.ps1 stops both this loop and the bot.
$ErrorActionPreference = 'Stop'

$env:Path = "C:\Program Files\Erlang OTP\bin;C:\Program Files\Elixir\bin;$env:Path"
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root
New-Item -ItemType Directory -Force (Join-Path $root 'logs') | Out-Null
$log = Join-Path $root 'logs\carlos.log'

# Task Scheduler's own restart-on-failure doesn't fire reliably for a crash
# after startup, so the restart loop lives here instead.
while ($true) {
  Add-Content $log "`n==== starting $(Get-Date -Format s) ====" -Encoding ascii
  # cmd's redirect keeps the log plain UTF-8 (PowerShell 5.1's would write UTF-16).
  cmd /c "mix run --no-halt >> `"$log`" 2>&1"
  Add-Content $log "==== exited $(Get-Date -Format s), restarting in 10s ====" -Encoding ascii
  Start-Sleep -Seconds 10
}
