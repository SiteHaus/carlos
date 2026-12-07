# Stops the bot. Stopping the scheduled task alone leaves the Erlang VM
# running (it's a child process), so also kill the VM started by `mix run --no-halt`.
Stop-ScheduledTask -TaskName 'Carlos bot' -ErrorAction SilentlyContinue

Get-CimInstance Win32_Process -Filter "Name = 'erl.exe'" |
  Where-Object { $_.CommandLine -like '*mix* run --no-halt*' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force; "stopped erl.exe pid $($_.ProcessId)" }
