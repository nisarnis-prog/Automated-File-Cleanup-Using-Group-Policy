# Automated File Cleanup - Public Edition 1.0 (derived from V1.3)
param([ValidateSet("Warning","SignOut","Cleanup","Disabled")][string]$Mode = "Disabled")
if ($Mode -eq "Disabled") { exit 0 }
# Windows PowerShell 5.1; scheduled tasks must run as SYSTEM.
# ================= EDIT THESE SETTINGS BEFORE DEPLOYMENT =================
$Configured = $false # CHANGE to $true only after reviewing every setting below.
$AllowedComputers = @('LAB-PC01','LAB-PC02') # CHANGE: exact approved PC names only.
$SharedDomain = 'CONTOSO' # CHANGE: domain NetBIOS name, not DNS name.
$SharedUser = 'SharedUser' # CHANGE: shared account username, without domain.
$ProfilePath = 'C:\Users\SharedUser' # CHANGE: actual local profile path.
$RetentionDays = 14 # CHANGE only if your approved retention policy differs.
$SignOutStart = '20:00:00' # CHANGE: local authorized sign-out start time.
$SignOutEnd = '20:05:00' # CHANGE: local authorized sign-out end (same day).
$EnableSignOut = $false # CHANGE to true only with approval; unsaved work can be lost.
$Targets = @('Desktop','Documents','Downloads','Pictures','Videos','PyCharmProjects','PyCharmMiscProject') # CHANGE: direct child folder names only.
$BasePath = 'C:\ProgramData\SharedFileCleanup' # Dedicated local folder; do not reuse unrelated storage.
# ================= END CONFIGURATION =================
$ErrorActionPreference = 'Stop'
if (-not $Configured) { Write-Error 'Configure the script before enabling it.'; exit 2 }
if ($env:COMPUTERNAME -notin $AllowedComputers) { exit 0 }
if ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne 'S-1-5-18') { throw 'Run as SYSTEM.' }
if ($RetentionDays -lt 1) { throw 'Retention must be at least one day.' }
if ($Mode -eq 'SignOut' -and -not $EnableSignOut) { exit 0 }
if ($ProfilePath -notmatch '^C:\\Users\\[^\\]+$') { throw 'Use a direct local profile under C:\Users.' }
if ($Targets | Where-Object { $_ -notmatch '^[a-zA-Z0-9 _-]+$' -or $_ -in @('AppData','Public','Windows','Program Files') }) { throw 'Unsafe target name.' }
$QuarantineRoot = Join-Path $BasePath 'Quarantine'
$Timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$Quarantine = Join-Path $QuarantineRoot $Timestamp
$Moved = 0; $Preserved = 0; $Failed = 0; $ExpiredRemoved = 0
function Assert-SafePath([string]$Path) {
    $Current = [IO.Path]::GetFullPath($Path)
    while ($Current) {
        if (Test-Path -LiteralPath $Current) {
            if ((Get-Item -LiteralPath $Current -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unsafe redirected path: $Current" }
        }
        $Parent = Split-Path -Path $Current -Parent
        if (-not $Parent -or $Parent -eq $Current) { break }
        $Current = $Parent
    }
}
function Protect-Folder([string]$Path) {
    $Acl = New-Object System.Security.AccessControl.DirectorySecurity
    $Acl.SetAccessRuleProtection($true,$false)
    foreach ($Value in @('S-1-5-18','S-1-5-32-544')) {
        $Sid = New-Object System.Security.Principal.SecurityIdentifier($Value)
        $Rule = New-Object System.Security.AccessControl.FileSystemAccessRule($Sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow')
        $Acl.AddAccessRule($Rule)
    }
    $Acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')))
    Set-Acl -LiteralPath $Path -AclObject $Acl
}
function Test-SafeTree([string]$Path,[bool]$ProtectApps = $true) {
    $Item = Get-Item -LiteralPath $Path -Force
    if ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false }
    if ($ProtectApps) {
        if ($Item.Name -match '^(AppData|anaconda\d*|miniconda\d*|miniforge\d*|mambaforge|Python\d*|PyCharm(?:[ -].*)?|WinPython.*)$') { return $false }
        if (-not $Item.PSIsContainer -and $Item.Name -match '^(pythonw?\.exe|python\d+\.dll|conda\.exe|pycharm64\.exe)$') { return $false }
    }
    if ($Item.PSIsContainer) {
        foreach ($Child in Get-ChildItem -LiteralPath $Path -Force) {
            if (-not (Test-SafeTree -Path $Child.FullName -ProtectApps $ProtectApps)) { return $false }
        }
    }
    return $true
}
Assert-SafePath $BasePath
New-Item -Path $BasePath -ItemType Directory -Force | Out-Null
Protect-Folder $BasePath
Assert-SafePath $QuarantineRoot
New-Item -Path $QuarantineRoot -ItemType Directory -Force | Out-Null
Protect-Folder $QuarantineRoot
$LogFile = Join-Path $BasePath "${Mode}_$Timestamp.log"
Assert-SafePath $LogFile
function Write-Log([string]$Message) {
    Add-Content -LiteralPath $LogFile -Encoding UTF8 -Value ('{0} | {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Message)
}
Write-Log "========== $Mode STARTED =========="
Write-Log "Version: Public 1.0 | Computer: $env:COMPUTERNAME | Retention: $RetentionDays days"
# Native Windows session enumeration; no localized text parsing.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;
public static class LabSessions {
 [StructLayout(LayoutKind.Sequential)] struct Entry { public int Id; public IntPtr Name; public int State; }
 public class Session { public int Id; public string User; public string Domain; }
 [DllImport("wtsapi32.dll", SetLastError=true)] static extern bool WTSEnumerateSessions(IntPtr h,int r,int v,out IntPtr p,out int n);
 [DllImport("wtsapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool WTSQuerySessionInformation(IntPtr h,int id,int cls,out IntPtr p,out int n);
 [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr p);
 [DllImport("wtsapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)] public static extern bool WTSSendMessage(IntPtr h,int id,string title,int tl,string msg,int ml,int style,int timeout,out int response,bool wait);
 [DllImport("wtsapi32.dll", SetLastError=true)] public static extern bool WTSLogoffSession(IntPtr h,int id,bool wait);
 static string Query(int id,int cls) { IntPtr p; int n; if(!WTSQuerySessionInformation(IntPtr.Zero,id,cls,out p,out n)) throw new System.ComponentModel.Win32Exception(); try { return Marshal.PtrToStringUni(p) ?? ""; } finally { WTSFreeMemory(p); } }
 public static Session[] List() { IntPtr p; int n; if(!WTSEnumerateSessions(IntPtr.Zero,0,1,out p,out n)) throw new System.ComponentModel.Win32Exception(); try { var list=new List<Session>(); int size=Marshal.SizeOf(typeof(Entry)); for(int i=0;i<n;i++){ var e=(Entry)Marshal.PtrToStructure(IntPtr.Add(p,i*size),typeof(Entry)); if(e.Id==0 || e.State==6 || e.State==8) continue; string u=Query(e.Id,5); if(u.Length>0) list.Add(new Session{Id=e.Id,User=u,Domain=Query(e.Id,7)}); } return list.ToArray(); } finally { WTSFreeMemory(p); } }
}
'@
try {
    $Sessions = @([LabSessions]::List())
    if ($Mode -eq 'Warning') {
        $Title = 'IT - Scheduled Shared PC Maintenance'
        $Message = "Scheduled maintenance starts at $SignOutStart. Save your work and transfer important files to approved personal storage before maintenance."
        foreach ($Session in $Sessions | Where-Object { $_.Domain -eq $SharedDomain -and $_.User -eq $SharedUser }) {
            $Response = 0
            if (-not [LabSessions]::WTSSendMessage([IntPtr]::Zero,$Session.Id,$Title,($Title.Length*2),$Message,($Message.Length*2),48,600,[ref]$Response,$false)) { throw "Warning failed for session $($Session.Id)" }
            Write-Log "WARNING SENT: session $($Session.Id)"
        }
        Write-Log "$Mode COMPLETED"
        exit 0
    }
    if ($Mode -eq 'SignOut') {
        # Refuse accidental daytime execution.
        $Now = (Get-Date).TimeOfDay
        if ($Now -lt [TimeSpan]$SignOutStart -or $Now -ge [TimeSpan]$SignOutEnd) { throw 'Outside authorized sign-out window' }
        foreach ($Session in $Sessions | Where-Object { $_.Domain -eq $SharedDomain -and $_.User -eq $SharedUser }) {
            $Current = @([LabSessions]::List() | Where-Object { $_.Id -eq $Session.Id -and $_.Domain -eq $SharedDomain -and $_.User -eq $SharedUser })
            if ($Current.Count -ne 1) { continue }
            if (-not [LabSessions]::WTSLogoffSession([IntPtr]::Zero,$Session.Id,$true)) { throw "Sign-out failed for session $($Session.Id)" }
            Write-Log "SIGNED OUT: session $($Session.Id)"
        }
        Write-Log "$Mode COMPLETED"
        exit 0
    }
    $Account = New-Object Security.Principal.NTAccount($SharedDomain,$SharedUser)
    $ExpectedSid = $Account.Translate([Security.Principal.SecurityIdentifier]).Value
    $Profile = @(Get-CimInstance Win32_UserProfile | Where-Object { $_.SID -eq $ExpectedSid })
    if ($Profile.Count -ne 1 -or $Profile[0].LocalPath -ne $ProfilePath -or $Profile[0].Special -or $Profile[0].Loaded) { throw 'Shared profile missing, mismatched or loaded.' }
    if ($Sessions.Count -gt 0) { Write-Log 'SKIPPED: interactive user session exists.'; exit 2 }
} catch { Write-Log "SESSION ACTION FAILED: $_"; exit 2 }
$Cutoff = (Get-Date).AddDays(-$RetentionDays)
foreach ($OldFolder in Get-ChildItem -LiteralPath $QuarantineRoot -Directory -Force) {
    if ($OldFolder.Name -notmatch '^\d{8}_\d{6}$') { continue }
    try {
        $FolderDate = [datetime]::ParseExact($OldFolder.Name,'yyyyMMdd_HHmmss',[Globalization.CultureInfo]::InvariantCulture)
        if ($FolderDate -ge $Cutoff) { continue }
        if (-not (Test-SafeTree -Path $OldFolder.FullName -ProtectApps $false)) { throw 'Unsafe quarantine tree' }
        if (Test-Path -LiteralPath (Join-Path $OldFolder.FullName '.retain')) { Write-Log 'SKIPPED: batch requires administrator review'; continue }
        Remove-Item -LiteralPath $OldFolder.FullName -Recurse -Force
        Write-Log "EXPIRED QUARANTINE DELETED: $($OldFolder.FullName)"
        $ExpiredRemoved++
    } catch { Write-Log "RETENTION FAILED: $($OldFolder.FullName) | $_"; $Failed++ }
}
foreach ($Name in $Targets) {
    $Target = Join-Path $ProfilePath $Name
    try {
        Assert-SafePath $Target
        if (-not (Test-Path -LiteralPath $Target -PathType Container)) { Write-Log "NOT FOUND: $Target"; continue }
        foreach ($Item in Get-ChildItem -LiteralPath $Target -Force) {
            if (-not $Item.PSIsContainer -and ($Item.Extension -in @('.lnk','.url','.website') -or $Item.Name -eq 'desktop.ini')) { Write-Log "PRESERVED: $($Item.FullName)"; $Preserved++; continue }
            try {
                if (-not (Test-SafeTree -Path $Item.FullName)) { Write-Log "SKIPPED PROTECTED OR UNSAFE: $($Item.FullName)"; $Preserved++; continue }
                $Destination = Join-Path $Quarantine $Name
                Assert-SafePath $Destination
                New-Item -Path $Destination -ItemType Directory -Force | Out-Null
                $NewPath = Join-Path $Destination $Item.Name
                if (Test-Path -LiteralPath $NewPath) { throw 'Destination already exists' }
                Move-Item -LiteralPath $Item.FullName -Destination $NewPath -ErrorAction Stop
                Write-Log "MOVED: $($Item.FullName) -> $NewPath"
                $Moved++
                & icacls.exe $NewPath /setowner '*S-1-5-18' /T /L /Q | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "Ownership update failed after move: $NewPath" }
                & icacls.exe $NewPath /reset /T /L /Q | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "Permission reset failed after move: $NewPath" }
            } catch { if (Test-Path -LiteralPath $Quarantine) { New-Item -Path (Join-Path $Quarantine ".retain") -ItemType File -Force | Out-Null }; Write-Log "FAILED: $($Item.FullName) | $_"; $Failed++ }
        }
    } catch { Write-Log "TARGET FAILED: $Target | $_"; $Failed++ }
}
Write-Log '========== SUMMARY =========='
Write-Log "Items moved: $Moved"
Write-Log "Items preserved or skipped: $Preserved"
Write-Log "Expired quarantine folders deleted: $ExpiredRemoved"
Write-Log "Failures: $Failed"
Write-Log '========== CLEANUP COMPLETED =========='
if ($Failed -gt 0) { exit 1 }
exit 0
