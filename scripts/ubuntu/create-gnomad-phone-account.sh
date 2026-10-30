#!/usr/bin/env bash
# One-time dedicated GNOME Remote Login account for GNOMAD's independent desktop.
# Run interactively; sudo/passwd prompt in the terminal. Never put a password here.
set -euo pipefail
account=gnomad-phone
printf 'GNOMAD phone desktop setup\n'
printf 'Creates a standard local account named %s; does not log out or stop any session.\n' "$account"
printf 'The account has its own home directory and password, not bud\047s files or login.\n\n'
if getent passwd "$account" >/dev/null; then
  printf 'Account %s already exists; not changing groups, shell, or home.\n' "$account"
else
  sudo -v
  sudo adduser --disabled-password --gecos 'GNOMAD Phone,,,' --shell /bin/bash "$account"
fi
printf '\nSet a new password for %s (input will not be displayed):\n' "$account"
sudo passwd "$account"
printf '\nAccount identity: '
id "$account"
printf 'Password status (P means usable, L means locked): '
sudo passwd -S "$account" | cut -d ' ' -f 1-2
printf '\nDone. On the phone, connect to port 3389 with GNOME Remote Login credentials; at the Ubuntu login screen, select %s and enter the new account password. Do NOT choose Force Stop for bud.\n' "$account"
if [[ -t 0 ]]; then
  read -r -p 'Press Enter to close this window... ' _
fi
