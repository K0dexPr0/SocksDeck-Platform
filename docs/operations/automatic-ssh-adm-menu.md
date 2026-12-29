# Automatic SocksDeck ADM menu on SSH login

The standalone VPS installer enables the interactive ADM menu for root SSH
login shells. This is an opt-out convenience feature; it does not replace the
normal shell or change the account's configured login shell.

## Scope and safety

The profile hook runs the menu only when all of these conditions are true:

- the shell is interactive;
- the session has an SSH connection;
- the login account is root;
- the administrator has not disabled automatic menu launch for this session;
- the persistent enable marker exists; and
- the installed ADM executable is present.

Non-interactive SSH commands, SCP, SFTP, RSYNC, local console logins and
non-root users are not intercepted. The profile hook does not set
`ForceCommand`, modify `sshd_config`, or replace the user's shell.

When the ADM menu exits, the normal root shell prompt is returned.

## Control

Run as root:

```bash
socksdeck-ssh-menu status
socksdeck-ssh-menu disable
socksdeck-ssh-menu enable
```

- `status` reports whether automatic launch is enabled.
- `disable` removes the enable marker. The next SSH login opens a normal shell.
- `enable` restores automatic launch on the next interactive root SSH login.

To bypass the menu for one login shell, set `SOCKSDECK_NO_AUTO_MENU=1`
in that shell's environment. The persistent setting is not changed.

## Installation and removal

The standalone installer installs the profile hook at
`/etc/profile.d/socksdeck-adm.sh`, the control command at
`/usr/local/sbin/socksdeck-ssh-menu`, and the root-owned enable marker at
`/etc/socksdeck/ssh-menu.enabled`. The standalone uninstaller removes the
hook and control command as part of the SocksDeck-owned files it manages.
