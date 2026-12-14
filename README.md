# Automated File Cleanup Using Group Policy

![Windows Server](https://img.shields.io/badge/Windows_Server-Active_Directory-0078D4)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391FE)
![Guide](https://img.shields.io/badge/Guide-Beginner_Friendly-brightgreen)
![License](https://img.shields.io/badge/License-MIT-blue)

## Free Step-by-Step Implementation Guide

Automate file cleanup across shared computers using Active Directory,
Group Policy and Windows PowerShell.

Designed for IT administrators managing computer labs, training
centres and public-access computers.

### Download

| Resource | Link |
|---|---|
| Read PDF online | [Open Guide](Automated_File_Cleanup_Guide.pdf) |
| Download PDF | [Download Free PDF](https://raw.githubusercontent.com/nisarnis-prog/Automated-File-Cleanup-Using-Group-Policy/main/Automated_File_Cleanup_Guide.pdf) |
| PowerShell script | [View Script](SharedFileCleanup.ps1) |

## How It Works

```mermaid
flowchart TD
    A[Active Directory Group Policy] --> B[Approved Shared Computers]
    B --> C[Optional User Warning]
    C --> D[Manual or Authorized Automatic Sign-Out]
    D --> E[Cleanup Safety Checks]
    E --> F[Secure Local Quarantine]
    F --> G[Administrator Recovery]
    F --> H[Automatic Expiry After 14 Days]
```

## Key Features

- Centralized deployment using Group Policy
- Configurable computer allowlist
- Shared user account and profile verification
- Optional maintenance warning
- Optional scheduled user sign-out
- Configurable file and folder cleanup
- Nested folder cleanup
- Secure local quarantine
- Configurable 14-day retention
- Administrator file recovery
- Application exclusions
- Desktop shortcut protection
- Detailed activity logs

## Example Maintenance Schedule

| Time | Action |
|---|---|
| 7:50 PM | Optional user warning |
| 8:00 PM | Optional authorized sign-out |
| 8:05 PM | Automated cleanup |
| After 14 days | Expired quarantine removal during cleanup |

## What You Will Learn

The 15-page guide covers:

1. Creating a pilot Active Directory OU
2. Identifying the shared user profile
3. Customizing the PowerShell script
4. Selecting cleanup folders
5. Configuring secure quarantine storage
6. Creating a central SMB share
7. Creating and linking Group Policy
8. Configuring scheduled task triggers
9. Configuring task actions and conditions
10. Configuring task settings
11. Optional warning and sign-out tasks
12. Applying and verifying Group Policy
13. Recovering quarantined files
14. Deployment and troubleshooting

## Important Safety Information

This solution is intended for approved shared computer environments,
not regular employee computers.

- The script is disabled until explicitly configured.
- Automatic sign-out is disabled by default.
- There is no audit-only mode.
- Cleanup moves real files.
- Forced sign-out can discard unsaved work.
- Quarantine is not a replacement for backups.
- Application exclusions do not guarantee protection of every application.
- Expired quarantine contents are permanently deleted.

The generalized public edition requires validation in your own
disposable Windows lab before production deployment.

## Author

**Nisar Muhammad**

IT Administrator Tricks - Free IT Learning Resources

- [Instagram](https://www.instagram.com/nisarmohammed/)
- [GitHub](https://github.com/nisarnis-prog)

## License

Released under the MIT License.
