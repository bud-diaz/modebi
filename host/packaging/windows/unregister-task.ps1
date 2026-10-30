$ErrorActionPreference = 'Stop'
# Unregistering alone leaves a currently-running gnomadd.exe alive: Windows
# lets a running process keep its file handle open even after the file is
# deleted out from under it (confirmed live during an uninstall/reinstall
# test -- the old process kept serving /v1/health under its original PID
# until explicitly killed). Stop the task's running instance first so
# uninstall actually stops the daemon, not just its scheduling.
Stop-ScheduledTask -TaskName 'GNOMAD' -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName 'GNOMAD' -Confirm:$false -ErrorAction SilentlyContinue
