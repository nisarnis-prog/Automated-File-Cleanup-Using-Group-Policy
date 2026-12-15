# Validation - Public Edition 2.0

Prepared by Nisar Muhammad - IT Administrator Tricks

## Local results

| Check | Result |
| --- | --- |
| Windows PowerShell 5.1 parser and runtime | Pass. AST parsed without errors. Native session interop compiled without invoking session operations. |
| Automated assertions | 58 passed. Tested all five modes with configuration disabled, including both forms of Disabled. Invalid mode and invalid configuration were refused. |
| Configuration and scope | Tested exact allowlist rejection, UNC and traversal inputs, protected folders, reserved paths, long paths, mocked reparse points, invalid window order and minimum warning time. |
| Session and warning gates | Tested sufficient warning, missing warning, reused session ID with a later logon instance, administrator exclusion, disconnected and active session safety, enumeration failure and loaded profiles. |
| Cleanup and filesystem | Disposable files exercised nested verified copies, conflict handling, changed and newly arriving source files, protected nested shortcuts and removal only after verification. Workflow tests mocked success, failure, skip and deadline overrun. |
| Protected state and concurrency | Checked the restricted ACL descriptor, exercised exclusive lock contention and release, checked prior marker invalidation and tested boot, cycle, date, SID and configuration binding. |
| Conditional shutdown | Tested valid eligibility, missing, stale, previous-boot, wrong-configuration and failed cleanup records, outside-window and disabled shutdown, active or unknown sessions and loaded profile. The request was mocked and authorization could not replay. |
| PDF and package | 27 pages rendered and inspected. Verified selectable task arguments, example schedules and configuration names against the script. Reviewed contents links, public attribution and staged files. |
| PSScriptAnalyzer | Unavailable in the validation environment. |

The tests used workspace fixtures and mocks for session state, shutdown and workflow decisions. Validation did not deploy Group Policy, sign out a user or shut down a Windows computer.

## Pilot requirements

Run a separate authorized Windows lab pilot with the exact domain and Windows builds you intend to support. Verify the signed script runs as SYSTEM from the read-only computer-account share. Check real console and RDP logon identity, warning appearance, notification timeout and the outcome for already disconnected sessions. Check NTFS ACLs on the actual directories and verify shared-user access is denied. Test the cutoff and interrupted cleanup, restore a sample file with appropriate permissions, and test application behavior independently.

The script requires one protected maintenance root and one authoritative task set per PC. Coordinate unrelated administrative jobs separately. A new logon or background file activity can race with the last eligibility check. Keep access restricted throughout maintenance. Cleanup fails closed on unsupported path or stream operations and retains its incomplete batch. Independently back up data before use.

Before enabling shutdown, test both success and skip cases on a disposable pilot with an approved recovery path. Keep shutdown and forced sign-out disabled until approved, then widen scope incrementally.

## Platform references

- [Group Policy preferences in Windows](https://learn.microsoft.com/en-us/windows-server/identity/ad-ds/manage/group-policy/group-policy-preferences)
- [Remote Desktop Services API functions](https://learn.microsoft.com/en-us/windows/win32/termserv/wtsapi32-functions)
- [Windows shutdown command](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/shutdown)
