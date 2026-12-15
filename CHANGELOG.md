# Changelog

## Public Edition 2.0.0

- Expanded lab maintenance to configurable warning, sign-out, cleanup and conditional shutdown windows.
- Bound warning dispatch to the exact active shared account and logon instance.
- Added a protected, single-use cleanup success record bound to computer, boot, date, configuration and cycle.
- Serialized maintenance actions. Shutdown uses a non-forced request and rechecks sessions immediately before dispatch.
- Strengthened quarantine verification, protection of nested shortcuts, retention tracking and per-mode logging.
- Expanded the implementation and recovery guide, README, safety documentation and validation record.

## Public Edition 1.0

- Initial shared-computer file quarantine, recovery and Group Policy implementation guide.
