# Security Policy

## Supported version

Security fixes are applied to the latest release.

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting feature instead of opening a public issue. Include the affected macOS version, reproduction steps, and expected impact.

## Privilege boundary

Clamshell Toggle installs a `sudoers.d` entry that grants the current user passwordless access to exactly these commands:

```text
/usr/bin/pmset -b disablesleep 0
/usr/bin/pmset -b disablesleep 1
```

The installer validates the entry with `visudo` before activation. The uninstall script removes the entry with macOS administrator approval.
