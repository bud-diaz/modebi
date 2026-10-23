$ErrorActionPreference = 'Stop'
Unregister-ScheduledTask -TaskName 'GNOMAD' -Confirm:$false -ErrorAction SilentlyContinue
