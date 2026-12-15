# Automated Computer Lab Maintenance Using Group Policy

![Public Edition 2.0](https://img.shields.io/badge/Public_Edition-2.0.0-087E83)
![Windows PowerShell](https://img.shields.io/badge/Windows_PowerShell-5.1-1763A6)
![License](https://img.shields.io/badge/License-MIT-296A47)

Prepared by Nisar Muhammad · IT Administrator Tricks

Schedule a lab warning, shared-account sign-out, file quarantine and conditional shutdown with computer-side Group Policy Preferences and Windows Task Scheduler. Use a dedicated pilot OU and an explicitly approved list of Windows lab PCs.

| Resource | View | Download |
| --- | --- | --- |
| Free implementation guide | [Read PDF](Automated_File_Cleanup_Guide.pdf) | [Download PDF](https://raw.githubusercontent.com/nisarnis-prog/Automated-File-Cleanup-Using-Group-Policy/main/Automated_File_Cleanup_Guide.pdf) |
| Windows PowerShell script | [View script](SharedFileCleanup.ps1) | [Download script](https://raw.githubusercontent.com/nisarnis-prog/Automated-File-Cleanup-Using-Group-Policy/main/SharedFileCleanup.ps1) |

## Example local schedule

| Daily trigger | Mode | Authorized window (end excluded) |
| --- | --- | --- |
| 7:50 PM | Warning | 19:50:00–19:51:00 |
| 8:00 PM | SignOut | 20:00:00–20:03:00 |
| 8:05 PM | Cleanup | 20:05:00–20:14:00 |
| 8:15 PM | Shutdown | 20:15:00–20:17:00 |

Default quarantine retention is 14 days. A subsequent eligible cleanup removes expired, sealed batches. The four tasks invoke the same script with different mode arguments.

```mermaid
flowchart LR
    AD["Active Directory pilot computer OU"] --> GPO["Computer-side GPO"]
    SMB["Read-only SMB script share"] --> PC["Allowlisted lab PCs"]
    GPO --> PC
    PC --> TS["Four SYSTEM scheduled tasks"]
    TS --> W["Warning"]
    TS --> L["SignOut"]
    TS --> C["Cleanup and local quarantine"]
    TS --> S["Conditional Shutdown"]
    C --> R["Restricted state and logs"]
    R --> S
```

```mermaid
flowchart TD
    A["Shutdown task starts"] --> B{"Enabled, authorized, SYSTEM, in window?"}
    B -- No --> X["Skip and log"]
    B -- Yes --> C{"Exclusive maintenance lock acquired?"}
    C -- No --> X
    C -- Yes --> D{"Valid current-cycle zero-failure cleanup record?"}
    D -- No --> X
    D -- Yes --> E{"No interactive sessions and profile unloaded?"}
    E -- No or unknown --> X
    E -- Yes --> F["Consume authorization and recheck"]
    F --> G{"All final checks pass?"}
    G -- No --> X
    G -- Yes --> H["Request non-forced shutdown"]
```

## Pilot setup

1. Use a disposable, domain-joined Windows 11 pilot with Windows PowerShell 5.1, local NTFS, Active Directory, GPMC/RSAT, SMB and an approved backup. Keep the shared user out of local Administrators.
2. Obtain the account SID and verify its actual Win32_UserProfile LocalPath on the pilot. Back up and classify any redirected or cloud-synced folders before selecting targets.
3. Review the configuration below and the guide. Keep both disruptive modes off while testing cleanup and recovery on disposable files. Set Configured only when the pilot is ready.
4. Limit the script share to selected computer accounts for read access and a dedicated administrator group for write access. Prefer a trusted script signature. Link the GPO to the pilot computer OU only.
5. Create four computer-side Scheduled Task (At least Windows 7) preferences, each running as SYSTEM with a daily local-time trigger. Use Replace and Ignore new instance. Start with all triggers disabled.
6. Validate warning dispatch, cleanup logs and file recovery. Enable sign-out and shutdown separately after their authorized pilot cases pass.

Example task action, shown for Cleanup. Use Warning, SignOut or Shutdown for the other corresponding task modes.

```powershell
# Program/script
C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe
# Add arguments (one line)
-NoProfile -NonInteractive -File "\\FILESERVER\LabCleanup\SharedFileCleanup.ps1" -Mode Cleanup
```

## Configuration reference

| Settings | Defaults or purpose |
| --- | --- |
| $Configured | $false. Keeps the example inert before review. |
| $AllowedComputers | LAB-PC01, LAB-PC02. Exact names. |
| $SharedDomain, $SharedUser | CONTOSO, SharedUser. Dedicated domain account. |
| $ProfilePath | C:\Users\SharedUser. Verify by SID and actual local profile path. |
| $Targets | Desktop, Downloads, Documents, Pictures. Direct children only. |
| $BasePath, $QuarantinePath | C:\ProgramData\SharedFileCleanup and its Quarantine child. Dedicated local NTFS only. |
| $RetentionDays | 14. Expiry applies to sealed Edition 2.0 batches. |
| $WarningStart, $WarningEnd, $RequiredWarningMinutes | 19:50:00, 19:51:00, 9. The nominal schedule gives ten minutes and the minimum tolerates up to a minute of dispatch delay. |
| $SignOutStart, $SignOutEnd, $EnableSignOut | 20:00:00, 20:03:00, $false. |
| $CleanupStart, $CleanupEnd | 20:05:00, 20:14:00. Cleanup must start and complete in the window to authorize shutdown. |
| $ShutdownStart, $ShutdownEnd, $EnableShutdown | 20:15:00, 20:17:00, $false. |

Omitting Mode selects Disabled. Exit 0 means Disabled or a completed/requested action. Exit 3 means skipped or cleanup completed without shutdown authorization. Exit 1 means failure. Read the per-mode log under BasePath\Logs for the outcome.

## Safety and operation

- Sign-out requires a successful notification dispatch for the same active, non-administrative domain logon instance. A dispatch does not prove the user read it. Forced sign-out can discard unsaved work.
- Cleanup checks sessions, SID, local profile and unloaded state. It copies and verifies a quarantine item before removing its source. Inaccessible, unsupported or changed items can cause a retained batch and block shutdown. Existing Edition 1.0 batches require administrator review.
- AppData, Public Desktop and known application directories and shortcuts are excluded by scope or preservation checks. These checks are not a compatibility guarantee. Validate actual Python, Anaconda and PyCharm behavior in the next pilot session.
- Shut down only after a current-cycle zero-failure cleanup, while holding the shared lock, with no interactive session and the profile unloaded. The non-forced request may be blocked by Windows or an application. A new logon can occur between the last check and shutdown. Close or restrict lab access throughout maintenance.
- Quarantine is not a backup. Use an independent backup and an approved retention policy. Do not grant shared users access to quarantine or state. Avoid applying this policy to employee computers.

Use one protected maintenance root and one authoritative maintenance task set per PC.

## Guide and troubleshooting

The guide covers the pilot OU, account identification, ACL and SMB setup, all six Task Scheduler tabs for each of the four tasks, remote audit and pilot runs, recovery, retention, emergency disablement and rollout.

Check the task's effective principal and arguments, the PC allowlist, share access as the computer account, local time and the mode log. A successful remote trigger acknowledges a request only. A Group Policy refresh applies task configuration and does not itself prove a task ran. See [validation](VALIDATION.md) and [release history](CHANGELOG.md).

## Author and license

Nisar Muhammad · [Instagram @nisarmohammed](https://www.instagram.com/nisarmohammed/) · [GitHub](https://github.com/nisarnis-prog)

Released under the [MIT License](LICENSE).
