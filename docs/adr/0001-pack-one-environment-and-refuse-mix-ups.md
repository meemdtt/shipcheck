# Pack one environment per app and refuse mix-ups

An app contains only its own environment's settings and keys. At launch it compares the installed app ID with the ID in its packed settings and refuses to start if they differ.

## Considered Options

- **Pack every environment and let the installed ID choose.** Mix-ups become impossible, but every production app would carry the staging and dev URLs and keys. Rejected for that reason.
- **Pack one environment without a launch check.** Rejected: a build made directly in Xcode can reuse values from an earlier run and ship unnoticed.

## Consequences

A mixed-up build made outside the CLI fails for everyone who opens it, so such a build must be opened once before it is uploaded.
