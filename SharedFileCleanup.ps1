# Automated Computer Lab Maintenance - Public Edition 2.0
# Prepared by Nisar Muhammad | IT Administrator Tricks | MIT
#requires -Version 5.1
[CmdletBinding()]
param([ValidateSet('Disabled','Warning','SignOut','Cleanup','Shutdown')][string]$Mode='Disabled')

# ======================= EDIT THESE SETTINGS =======================
$Configured = $false
$AllowedComputers = @('LAB-PC01','LAB-PC02')
$SharedDomain = 'CONTOSO'
$SharedUser = 'SharedUser'
$ProfilePath = 'C:\Users\SharedUser'
$Targets = @('Desktop','Downloads','Documents','Pictures')
$BasePath = 'C:\ProgramData\SharedFileCleanup'
$QuarantinePath = 'C:\ProgramData\SharedFileCleanup\Quarantine'
$RetentionDays = 14
$WarningStart = '19:50:00'
$WarningEnd = '19:51:00'
$RequiredWarningMinutes = 9
$SignOutStart = '20:00:00'
$SignOutEnd = '20:03:00'
$CleanupStart = '20:05:00'
$CleanupEnd = '20:14:00'
$ShutdownStart = '20:15:00'
$ShutdownEnd = '20:17:00'
$EnableSignOut = $false
$EnableShutdown = $false
# ==================================================================

function Get-Configuration {
    [ordered]@{
        Configured=$Configured; AllowedComputers=$AllowedComputers; SharedDomain=$SharedDomain
        SharedUser=$SharedUser; ProfilePath=$ProfilePath; Targets=$Targets; BasePath=$BasePath
        QuarantinePath=$QuarantinePath; RetentionDays=$RetentionDays; WarningStart=$WarningStart
        WarningEnd=$WarningEnd; RequiredWarningMinutes=$RequiredWarningMinutes; SignOutStart=$SignOutStart
        SignOutEnd=$SignOutEnd; CleanupStart=$CleanupStart; CleanupEnd=$CleanupEnd
        ShutdownStart=$ShutdownStart; ShutdownEnd=$ShutdownEnd; EnableSignOut=$EnableSignOut
        EnableShutdown=$EnableShutdown
    }
}

function Assert-Component([string]$Name) {
    if ($Name -notmatch '^[A-Za-z0-9_][A-Za-z0-9_. -]{0,72}$' -or $Name -match '[. ]$' -or
        $Name -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)') { throw "Unsafe name: $Name" }
}

function Assert-Configuration($Config) {
    if ($Config.Configured -isnot [bool] -or -not $Config.Configured) { throw 'Configuration is disabled.' }
    if ($Config.EnableSignOut -isnot [bool] -or $Config.EnableShutdown -isnot [bool]) { throw 'Enable switches must be Boolean.' }
    if (-not $Config.AllowedComputers.Count -or @($Config.AllowedComputers | Where-Object { $_ -notmatch '^[A-Z0-9][A-Z0-9-]{0,14}$' }).Count) {
        throw 'Supply an exact computer allowlist.'
    }
    if ($Config.SharedDomain -notmatch '^[A-Z0-9][A-Z0-9-]{0,14}$' -or $Config.SharedUser -notmatch '^[A-Z0-9_.-]{1,40}$') {
        throw 'Supply a domain NetBIOS name and a single account name.'
    }
    if ($Config.SharedDomain -in @($env:COMPUTERNAME,'BUILTIN','WORKGROUP','NT AUTHORITY') -or $Config.SharedUser -match '^(Administrator|Guest|DefaultAccount|WDAGUtilityAccount)$') {
        throw 'A dedicated non-administrator domain account is required.'
    }
    if ($Config.ProfilePath -notmatch '^C:\\Users\\([^\\]+)$') { throw 'Profile must be a direct local C:\Users child.' }
    Assert-Component $Matches[1]
    if ($Config.ProfilePath -match '\\(Public|Default|Default User|All Users|Administrator)$') { throw 'Protected profile path.' }
    if ($Config.BasePath -notmatch '^C:\\ProgramData\\([^\\]+)$') { throw 'Use a dedicated direct child of C:\ProgramData.' }
    Assert-Component $Matches[1]
    if ($Config.QuarantinePath -notmatch ('^' + [regex]::Escape($Config.BasePath) + '\\([^\\]+)$')) { throw 'Quarantine must be a direct maintenance-directory child.' }
    Assert-Component $Matches[1]
    if ($Matches[1] -in @('State','Logs','Operation.lock')) { throw 'Reserved quarantine folder name.' }
    if ($Config.RetentionDays -isnot [int] -or $Config.RetentionDays -lt 1 -or $Config.RetentionDays -gt 3650) { throw 'RetentionDays must be an integer from 1 to 3650.' }
    if ($Config.RequiredWarningMinutes -isnot [int] -or $Config.RequiredWarningMinutes -lt 1 -or $Config.RequiredWarningMinutes -gt 120) { throw 'RequiredWarningMinutes must be 1 to 120.' }
    if (-not $Config.Targets.Count -or @($Config.Targets | Select-Object -Unique).Count -ne $Config.Targets.Count) { throw 'Provide unique cleanup targets.' }
    foreach ($name in $Config.Targets) {
        Assert-Component $name
        if ($name -match '^(AppData|Public|Windows|Program Files|NTUSER|Start Menu|Application Data|Local Settings|OneDrive|Microsoft)') { throw "Protected target: $name" }
    }
    $times=@{}
    foreach ($key in @('WarningStart','WarningEnd','SignOutStart','SignOutEnd','CleanupStart','CleanupEnd','ShutdownStart','ShutdownEnd')) {
        if ($Config[$key] -notmatch '^([01]\d|2[0-3]):[0-5]\d:[0-5]\d$') { throw "Invalid local time: $key" }
        $times[$key]=[TimeSpan]::ParseExact($Config[$key], 'hh\:mm\:ss', [Globalization.CultureInfo]::InvariantCulture)
    }
    if (-not ($times.WarningStart -lt $times.WarningEnd -and $times.WarningEnd -le $times.SignOutStart -and
        $times.SignOutStart -lt $times.SignOutEnd -and $times.SignOutEnd -le $times.CleanupStart -and
        $times.CleanupStart -lt $times.CleanupEnd -and $times.CleanupEnd -le $times.ShutdownStart -and
        $times.ShutdownStart -lt $times.ShutdownEnd) -or
        ($times.SignOutStart-$times.WarningEnd).TotalMinutes -lt $Config.RequiredWarningMinutes) {
        throw 'Maintenance windows must be ordered, disjoint, in one day, and allow the required advance warning.'
    }
    return $times
}

function Get-MaintenanceNow { return [DateTimeOffset]::Now }

function Test-Window($Now,$Times,[string]$Action) {
    return $Now.TimeOfDay -ge $Times[$Action+'Start'] -and $Now.TimeOfDay -lt $Times[$Action+'End']
}

function Assert-SafePath([string]$Path) {
    if ($Path.Length -ge 248 -or $Path -ne [IO.Path]::GetFullPath($Path) -or $Path -notmatch '^C:\\') { throw "Unsupported local path: $Path" }
    for ($cursor=$Path; $cursor; $cursor=[IO.Path]::GetDirectoryName($cursor)) {
        try { $item=Get-Item -LiteralPath $cursor -Force -ErrorAction Stop }
        catch [System.Management.Automation.ItemNotFoundException] { continue }
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point or redirected path: $cursor" }
    }
}

function Get-RestrictedAcl {
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    $acl.SetOwner([Security.Principal.SecurityIdentifier]'S-1-5-18')
    foreach ($sid in @('S-1-5-18','S-1-5-32-544')) {
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
            [Security.Principal.SecurityIdentifier]$sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow')))
    }
    return $acl
}

function Assert-Restricted([string]$Path,[switch]$Root) {
    Assert-SafePath $Path
    $acl=Get-Acl -LiteralPath $Path -ErrorAction Stop
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin @('S-1-5-18','S-1-5-32-544') -or
        ($Root -and -not $acl.AreAccessRulesProtected)) { throw "Untrusted maintenance ACL: $Path" }
    $rules=@($acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
    foreach ($rule in $rules) {
        if ($rule.IdentityReference.Value -notin @('S-1-5-18','S-1-5-32-544') -or $rule.AccessControlType -ne 'Allow') {
            throw "Unexpected maintenance ACL entry: $Path"
        }
    }
    foreach ($sid in @('S-1-5-18','S-1-5-32-544')) {
        if (-not @($rules | Where-Object { $_.IdentityReference.Value -eq $sid -and
             $_.FileSystemRights -eq [Security.AccessControl.FileSystemRights]::FullControl -and
             (-not $Root -or ($_.InheritanceFlags -eq 'ContainerInherit,ObjectInherit' -and $_.PropagationFlags -eq 'None')) }).Count) {
            throw "Incomplete maintenance ACL: $Path"
        }
    }
}

function Open-MaintenanceDirectory([string]$Path,[switch]$Root) {
    Assert-SafePath $Path
    if (-not (Test-Path -LiteralPath $Path)) {
        [IO.Directory]::CreateDirectory($Path,(Get-RestrictedAcl)) | Out-Null
    }
    Assert-Restricted $Path -Root:$Root
}

function Open-MaintenanceLock([string]$Path) {
    Assert-SafePath $Path
    if (Test-Path -LiteralPath $Path) { Assert-Restricted $Path }
    try { return [IO.File]::Open($Path,'OpenOrCreate','ReadWrite','None') }
    catch [IO.IOException] {
        if (($_.Exception.HResult -band 0xffff) -in @(32,33)) { return $null }
        throw
    }
}

function Write-Record([string]$Path,$Content) {
    Assert-SafePath $Path
    $tmp=[IO.Path]::Combine([IO.Path]::GetDirectoryName($Path),[guid]::NewGuid().ToString('N')+'.tmp')
    [IO.File]::WriteAllText($tmp,($Content | ConvertTo-Json -Depth 7 -Compress))
    try {
        Assert-Restricted $tmp
        if (Test-Path -LiteralPath $Path) { Assert-Restricted $Path; [IO.File]::Replace($tmp,$Path,[NullString]::Value) }
        else { [IO.File]::Move($tmp,$Path) }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
}

function Read-Record([string]$Path) {
    Assert-SafePath $Path
    if (-not (Test-Path -LiteralPath $Path -ErrorAction Stop)) { return $null }
    Assert-Restricted $Path
    return (Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json)
}

function Write-Log([string]$Message) {
    $line='{0:o} | {1}' -f [DateTimeOffset]::Now,$Message
    if ($script:LogFile) { Add-Content -LiteralPath $script:LogFile -Encoding UTF8 -Value $line }
    else { Write-Host $line }
}

function Initialize-NativeSessions {
    if ('PublicLabSessions20' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Security.Principal;

public static class PublicLabSessions20 {
 [StructLayout(LayoutKind.Sequential)] struct Entry { public int Id; public IntPtr Name; public int State; }
 [StructLayout(LayoutKind.Sequential)] struct SidAndAttributes { public IntPtr Sid; public uint Attributes; }
 [StructLayout(LayoutKind.Sequential)] struct TokenGroups { public uint Count; public SidAndAttributes First; }
 [StructLayout(LayoutKind.Sequential)] struct Luid { public uint Low; public int High; }
 [StructLayout(LayoutKind.Sequential)] struct Statistics {
   public Luid TokenId, AuthenticationId;
   public long ExpirationTime;
   public int TokenType, ImpersonationLevel;
   public uint DynamicCharged, DynamicAvailable, GroupCount, PrivilegeCount;
   public Luid ModifiedId;
 }
 public class Session {
   public int Id, State;
   public string Domain, User, Sid, LogonId;
   public bool IsAdministrator;
 }
 [DllImport("wtsapi32.dll", EntryPoint="WTSEnumerateSessionsW", SetLastError=true)]
 static extern bool WTSEnumerateSessions(IntPtr server,int reserved,int version,out IntPtr pointer,out int count);
 [DllImport("wtsapi32.dll", EntryPoint="WTSQuerySessionInformationW", SetLastError=true)]
 static extern bool WTSQuerySessionInformation(IntPtr server,int id,int field,out IntPtr pointer,out int bytes);
 [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr pointer);
 [DllImport("wtsapi32.dll", SetLastError=true)] static extern bool WTSQueryUserToken(uint id,out IntPtr token);
 [DllImport("advapi32.dll", SetLastError=true)] static extern bool GetTokenInformation(IntPtr token,int field,out Statistics statistics,int size,out int returned);
 [DllImport("advapi32.dll", EntryPoint="GetTokenInformation", SetLastError=true)]
 static extern bool GetTokenGroups(IntPtr token,int field,IntPtr groups,int bytes,out int needed);
 [DllImport("kernel32.dll", SetLastError=true)] static extern bool CloseHandle(IntPtr handle);
 [DllImport("wtsapi32.dll", EntryPoint="WTSSendMessageW", CharSet=CharSet.Unicode, SetLastError=true)]
 public static extern bool Send(IntPtr server,int id,string title,int titleBytes,string message,int messageBytes,int style,int seconds,out int response,bool wait);
 [DllImport("wtsapi32.dll", SetLastError=true)] public static extern bool WTSLogoffSession(IntPtr server,int id,bool wait);

 static string Query(int id,int field) {
   IntPtr p; int n;
   if(!WTSQuerySessionInformation(IntPtr.Zero,id,field,out p,out n)) throw new Win32Exception();
   try { return n<2 ? "" : (Marshal.PtrToStringUni(p) ?? ""); }
   finally { WTSFreeMemory(p); }
 }
 static bool HasAdministratorsGroup(IntPtr token) {
   int needed;
   GetTokenGroups(token,2,IntPtr.Zero,0,out needed);
   if(needed<=0 || Marshal.GetLastWin32Error()!=122) throw new Win32Exception();
   IntPtr buffer=Marshal.AllocHGlobal(needed);
   try {
     if(!GetTokenGroups(token,2,buffer,needed,out needed)) throw new Win32Exception();
     int count=Marshal.ReadInt32(buffer);
     int offset=Marshal.OffsetOf(typeof(TokenGroups),"First").ToInt32();
     int stride=Marshal.SizeOf(typeof(SidAndAttributes));
     if(count<0 || count>(needed-offset)/stride) throw new InvalidOperationException("Invalid token groups");
     for(int i=0;i<count;i++) {
       IntPtr sid=Marshal.ReadIntPtr(buffer,offset+i*stride);
       if(new SecurityIdentifier(sid).Value=="S-1-5-32-544") return true;
     }
     return false;
   } finally { Marshal.FreeHGlobal(buffer); }
 }
 public static Session[] List(bool identity) {
   IntPtr p;int n;
   if(!WTSEnumerateSessions(IntPtr.Zero,0,1,out p,out n)) throw new Win32Exception();
   try {
     List<Session> list=new List<Session>();
     int size=Marshal.SizeOf(typeof(Entry));
     for(int i=0;i<n;i++) {
       Entry e=(Entry)Marshal.PtrToStructure(IntPtr.Add(p,i*size),typeof(Entry));
       if(e.Id==0 || e.State==6) continue;
       string user=Query(e.Id,5);
       if(user.Length==0 && (e.State==7 || e.State==8)) continue;
       Session session=new Session{Id=e.Id,State=e.State,User=user,Domain=user.Length==0?"":Query(e.Id,7)};
       if(identity && e.State==0 && user.Length>0) {
         IntPtr token;
         if(!WTSQueryUserToken((uint)e.Id,out token)) throw new Win32Exception();
         try {
           Statistics statistics; int returned;
           if(!GetTokenInformation(token,10,out statistics,Marshal.SizeOf(typeof(Statistics)),out returned)) throw new Win32Exception();
           session.LogonId=statistics.AuthenticationId.High.ToString("X8")+statistics.AuthenticationId.Low.ToString("X8");
           using(WindowsIdentity id=new WindowsIdentity(token)) {
             session.Sid=id.User.Value;
             session.IsAdministrator=HasAdministratorsGroup(token);
           }
         } finally { CloseHandle(token); }
       }
       list.Add(session);
     }
     return list.ToArray();
   } finally { WTSFreeMemory(p); }
 }
}
'@
}

function Get-LabSessions([switch]$Identity) {
    Initialize-NativeSessions
    [PublicLabSessions20]::List($Identity.IsPresent)
}

function Get-LabProfile([string]$Sid,$Config) {
    $profiles=@(Get-CimInstance Win32_UserProfile -Filter "SID='$Sid'" -ErrorAction Stop)
    if ($profiles.Count -ne 1 -or $profiles[0].Special -ne $false -or $profiles[0].LocalPath -ne $Config.ProfilePath -or $null -eq $profiles[0].Loaded) {
        throw 'Shared profile SID, path, or state could not be verified.'
    }
    Assert-SafePath $Config.ProfilePath
    if (-not (Test-Path -LiteralPath $Config.ProfilePath -PathType Container)) { throw 'Shared profile path is absent.' }
    return $profiles[0]
}

function Get-IdleBlock([string]$Sid,$Config) {
    if (@(Get-LabSessions).Count -ne 0) { return 'Interactive or indeterminate session exists.' }
    if ((Get-LabProfile $Sid $Config).Loaded -ne $false) { return 'Shared profile is loaded.' }
}

function Test-SharedSession($Session,[string]$Sid,$Config) {
    return $Session.State -eq 0 -and $Session.Domain -eq $Config.SharedDomain -and
        $Session.User -eq $Config.SharedUser -and $Session.Sid -eq $Sid -and
        $Session.IsAdministrator -eq $false -and $Session.LogonId -match '^[0-9A-F]{16}$'
}

function Test-RecordBinding($Record,$Binding) {
    if ($null -eq $Record) { return $false }
    foreach ($key in $Binding.Keys) {
        if ([string]$Record.$key -cne [string]$Binding[$key]) { return $false }
    }
    return $true
}

function Get-WarningPath($Session,[string]$State) {
    return [IO.Path]::Combine($State,('Warning-{0}-{1}.json' -f [int]$Session.Id,$Session.LogonId))
}

function Test-Warned($Record,$Session,$Binding,[DateTimeOffset]$Now,[int]$Minimum,$Times) {
    if (-not (Test-RecordBinding $Record $Binding) -or $Record.Session -ne $Session.Id -or
        $Record.LogonId -cne $Session.LogonId -or $Record.Dispatched -ne $true) { return $false }
    $stamp=[DateTimeOffset]::MinValue
    if (-not [DateTimeOffset]::TryParseExact(([string]$Record.SentUtc -replace '^utc:', ''),'o',[Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::None,[ref]$stamp)) { return $false }
    return $stamp -le $Now -and ($Now-$stamp).TotalMinutes -ge $Minimum -and
        $stamp.LocalDateTime.ToString('yyyy-MM-dd') -eq $Binding.Date -and (Test-Window $stamp.LocalDateTime $Times Warning)
}

function Invoke-SessionAction([string]$Action,$Config,$Times,$Binding,[string]$State) {
    $sessions=@(Get-LabSessions -Identity | Where-Object { Test-SharedSession $_ $Binding.Sid $Config })
    $completed=0
    foreach ($session in $sessions) {
        $now=Get-MaintenanceNow
        if (-not (Test-Window $now.LocalDateTime $Times $Action)) { Write-Log 'SKIP: window closed.'; break }
        $file=Get-WarningPath $session $State
        $record=Read-Record $file
        $current=@(Get-LabSessions -Identity | Where-Object {
            $_.Id -eq $session.Id -and $_.LogonId -ceq $session.LogonId -and (Test-SharedSession $_ $Binding.Sid $Config)
        })
        if ($current.Count -ne 1) { Write-Log "SKIP: session $($session.Id) changed."; continue }
        if ($Action -eq 'Warning') {
            if (Test-Warned $record $session $Binding $now 0 $Times) {
                Write-Log "SKIP: warning already dispatched for session $($session.Id)."; continue
            }
            $title='Scheduled Lab Maintenance'
            $message="Your shared session is scheduled to end at $($Config.SignOutStart) local time. Save your work, close applications, and move important files to approved personal storage. Prepare to sign out."
            $dispatch=$Binding.Clone()
            $dispatch.Session=$session.Id; $dispatch.LogonId=$session.LogonId
            $dispatch.AttemptUtc=$now.UtcDateTime.ToString('o').Replace('Z','+00:00'); $dispatch.Dispatched=$false
            Write-Record $file $dispatch
            Write-Log "WARNING ATTEMPT: session $($session.Id)"
            $response=0
            if (-not [PublicLabSessions20]::Send([IntPtr]::Zero,$session.Id,$title,$title.Length*2,$message,$message.Length*2,48,600,[ref]$response,$false)) {
                throw "Warning dispatch failed for session $($session.Id)."
            }
            $dispatch.Dispatched=$true
            $dispatch.SentUtc='utc:'+[DateTimeOffset]::UtcNow.ToString('o')
            Write-Record $file $dispatch
            Write-Log "WARNING DISPATCHED: session $($session.Id); no read confirmation."
        } else {
            if (-not (Test-Warned $record $session $Binding $now $Config.RequiredWarningMinutes $Times)) {
                Write-Log "SKIP: no qualifying warning for current logon of session $($session.Id)."; continue
            }
            if (-not (Test-Window (Get-MaintenanceNow).LocalDateTime $Times SignOut)) { Write-Log 'SKIP: sign-out window closed.'; break }
            if (-not [PublicLabSessions20]::WTSLogoffSession([IntPtr]::Zero,$session.Id,$true)) { throw "Sign-out failed for session $($session.Id)." }
            Write-Log "SIGNED OUT: session $($session.Id)"
        }
        $completed++
    }
    if (-not $completed) { Write-Log 'SKIP: no eligible session action completed.'; return 3 }
    return 0
}

function Test-SafeTree([string]$Path,[bool]$ProtectApps=$true) {
    Assert-SafePath $Path
    $item=Get-Item -LiteralPath $Path -Force
    if ($ProtectApps -and ($item.Name -match '^(AppData|OneDrive.*|anaconda\d*|miniconda\d*|miniforge\d*|mambaforge|Python\d*|PyCharm(?:[ -].*)?|WinPython.*|\.venv|venv|desktop\.ini)$' -or
        (-not $item.PSIsContainer -and ($item.Extension -in @('.lnk','.url','.website') -or
         $item.Name -match '^(pythonw?\.exe|python\d+\.dll|conda\.exe|pycharm64\.exe)$')))) { return $false }
    if ($item.PSIsContainer) {
        foreach ($child in Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop) {
            if (-not (Test-SafeTree $child.FullName $ProtectApps)) { return $false }
        }
    }
    return $true
}

function Copy-VerifiedTree([string]$Source,[string]$Destination) {
    Assert-SafePath $Source; Assert-SafePath $Destination
    $item=Get-Item -LiteralPath $Source -Force
    if (Test-Path -LiteralPath $Destination) { throw "Destination conflict: $Destination" }
    if ($item.PSIsContainer) {
        [IO.Directory]::CreateDirectory($Destination) | Out-Null
        foreach ($child in Get-ChildItem -LiteralPath $Source -Force -ErrorAction Stop) {
            Copy-VerifiedTree $child.FullName (Join-Path $Destination $child.Name)
        }
        return
    }
    # A source with NTFS alternate streams is left in place. Do not silently drop streams.
    if (@(Get-Item -LiteralPath $Source -Stream * -ErrorAction Stop | Where-Object { $_.Stream -ne ':$DATA' -and $_.Stream -ne '$DATA' }).Count) {
        throw "Alternate data streams require administrator review: $Source"
    }
    $inputStream=[IO.File]::Open($Source,'Open','Read','Read')
    try {
        $outputStream=[IO.File]::Open($Destination,'CreateNew','Write','None')
        try { $inputStream.CopyTo($outputStream); $outputStream.Flush($true) }
        finally { $outputStream.Dispose() }
        $inputStream.Position=0
        if ((Get-FileHash -InputStream $inputStream -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash) {
            throw "Quarantine verification failed: $Source"
        }
    } finally { $inputStream.Dispose() }
    [IO.File]::SetLastWriteTimeUtc($Destination,$item.LastWriteTimeUtc)
}

function Assert-TreeMatches([string]$Source,[string]$Destination) {
    Assert-SafePath $Source; Assert-SafePath $Destination
    $src=Get-Item -LiteralPath $Source -Force
    $dst=Get-Item -LiteralPath $Destination -Force
    if ($src.PSIsContainer -ne $dst.PSIsContainer) { throw 'Quarantine item type changed.' }
    if ($src.PSIsContainer) {
        $children=@(Get-ChildItem -LiteralPath $Source -Force -ErrorAction Stop)
        if ($children.Count -ne @(Get-ChildItem -LiteralPath $Destination -Force -ErrorAction Stop).Count) { throw 'Source folder changed while copying.' }
        foreach ($child in $children) { Assert-TreeMatches $child.FullName (Join-Path $Destination $child.Name) }
        return
    }
    if (@(Get-Item -LiteralPath $Source -Stream * -ErrorAction Stop | Where-Object { $_.Stream -ne ':$DATA' -and $_.Stream -ne '$DATA' }).Count -or
        (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash) {
        throw 'Source content or streams changed while copying.'
    }
}

function Complete-VerifiedMove([string]$Source,[string]$Destination) {
    Assert-SafePath $Source
    Assert-SafePath $Destination
    $item=Get-Item -LiteralPath $Source -Force
    if ($item.PSIsContainer) {
        # Walk the verified copy rather than recursively deleting the source tree.
        foreach ($copy in Get-ChildItem -LiteralPath $Destination -Force -ErrorAction Stop) {
            Complete-VerifiedMove (Join-Path $Source $copy.Name) $copy.FullName
        }
        [IO.Directory]::Delete($Source,$false)
        return
    }
    if (-not (Test-SafeTree $Source)) { throw 'A protected item appeared during the move.' }
    if (@(Get-Item -LiteralPath $Source -Stream * -ErrorAction Stop | Where-Object { $_.Stream -ne ':$DATA' -and $_.Stream -ne '$DATA' }).Count) {
        throw 'A source alternate stream appeared during the move.'
    }
    $stream=[IO.File]::Open($Source,'Open','Read',([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
    try {
        if ((Get-FileHash -InputStream $stream -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash) {
            throw 'Source changed before quarantine commit.'
        }
        Assert-SafePath $Source
        [IO.File]::Delete($Source)
    } finally { $stream.Dispose() }
}

function Invoke-Retention($Config,[string]$Sid) {
    $removed=0; $failed=0
    foreach ($old in Get-ChildItem -LiteralPath $Config.QuarantinePath -Directory -Force) {
        if ($old.Name -notmatch '^\d{8}_\d{6}_[a-f0-9]{32}$') { continue }
        try {
            Assert-Restricted $old.FullName
            if (Test-Path -LiteralPath (Join-Path $old.FullName '.retain')) { Write-Log "RETAINED: $($old.Name) requires review."; continue }
            $seal=Read-Record (Join-Path $old.FullName 'Batch.json')
            $time=[DateTimeOffset]::MinValue
            if ($null -eq $seal -or $seal.Batch -cne $old.Name -or $seal.Sid -cne $Sid -or $seal.Computer -ne $env:COMPUTERNAME -or
                -not [DateTimeOffset]::TryParseExact(([string]$seal.SealedUtc -replace '^utc:', ''),'o',[Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::None,[ref]$time)) { Write-Log "RETAINED: unverified batch $($old.Name)."; continue }
            if ($time -gt [DateTimeOffset]::UtcNow.AddDays(-$Config.RetentionDays)) { continue }
            if (-not (Test-SafeTree $old.FullName $false)) { throw 'Unsafe quarantine tree.' }
            $block=Get-IdleBlock $Sid $Config
            if ($block) { throw $block }
            # Preserve the hold marker throughout payload removal.
            $hold=Join-Path $old.FullName '.retain'
            $manifestPath=Join-Path $old.FullName 'Batch.json'
            Write-Record $hold @{Reason='Expiry in progress'}
            foreach ($payload in Get-ChildItem -LiteralPath $old.FullName -Force -ErrorAction Stop) {
                if ($payload.Name -in @('.retain','Batch.json')) { continue }
                Assert-SafePath $payload.FullName
                Remove-Item -LiteralPath $payload.FullName -Recurse -Force -ErrorAction Stop
            }
            [IO.File]::Delete($manifestPath)
            [IO.File]::Delete($hold)
            [IO.Directory]::Delete($old.FullName,$false)
            Write-Log "EXPIRED QUARANTINE DELETED: $($old.Name)"; $removed++
        } catch { Write-Log "RETENTION FAILED: $($old.Name) | $_"; $failed++ }
    }
    return @{Removed=$removed;Failed=$failed}
}

function Invoke-CleanupFiles($Config,$Binding,[string]$RunId) {
    $batchName=[datetime]::UtcNow.ToString('yyyyMMdd_HHmmss')+'_'+$RunId
    $batch=Join-Path $Config.QuarantinePath $batchName
    $marker=Join-Path $batch '.retain'
    $moved=0; $preserved=0; $failed=0; $removed=0; $found=0
    Open-MaintenanceDirectory $batch -Root
    Write-Record $marker @{Reason='Incomplete cleanup'}
    foreach ($name in $Config.Targets) {
        $target=Join-Path $Config.ProfilePath $name
        try {
            Assert-SafePath $target
            if (-not (Test-Path -LiteralPath $target)) { Write-Log "PRESERVED: target absent: $name"; continue }
            if (-not (Test-Path -LiteralPath $target -PathType Container)) { throw 'Target exists but is not a directory.' }
            $found++
            foreach ($item in Get-ChildItem -LiteralPath $target -Force -ErrorAction Stop) {
                try {
                    if (-not (Test-SafeTree $item.FullName)) {
                        Write-Log "PRESERVED: $($item.FullName)"; $preserved++; continue
                    }
                    $folder=Join-Path $batch $name
                    [IO.Directory]::CreateDirectory($folder) | Out-Null
                    $destination=Join-Path $folder $item.Name
                    Copy-VerifiedTree $item.FullName $destination
                    Assert-TreeMatches $item.FullName $destination
                    $block=Get-IdleBlock $Binding.Sid $Config
                    if ($block) { throw $block }
                    if (-not (Test-SafeTree $item.FullName)) { throw 'Protected source appeared during copy.' }
                    # This is the commit of the verified quarantine move, never a fallback.
                    Complete-VerifiedMove $item.FullName $destination
                    if (Test-Path -LiteralPath $item.FullName) { throw 'Source entry remains after verified move.' }
                    Write-Log "MOVED: $($item.FullName) -> $destination"; $moved++
                } catch { Write-Log "ITEM FAILED: $($item.FullName) | $_"; $failed++ }
            }
        } catch { Write-Log "TARGET FAILED: $name | $_"; $failed++ }
    }
    if ($found -eq 0) { Write-Log 'FAILED: no configured target directories exist.'; $failed++ }
    if ($failed -eq 0) {
        $retention=Invoke-Retention $Config $Binding.Sid
        $failed+=$retention.Failed; $removed=$retention.Removed
    }
    if ($failed -eq 0) {
        Write-Record (Join-Path $batch 'Batch.json') @{
            Batch=$batchName; Sid=$Binding.Sid; Computer=$Binding.Computer; SealedUtc='utc:'+[DateTimeOffset]::UtcNow.ToString('o')
        }
        [IO.File]::Delete($marker)
    }
    return @{Moved=$moved;Preserved=$preserved;Failed=$failed;ExpiredRemoved=$removed}
}

function Invoke-CleanupCycle($Config,$Times,$Binding,[string]$State,[string]$RunId,[DateTimeOffset]$Now) {
    $success=Join-Path $State 'CleanupSuccess.json'
    Assert-SafePath $success
    if (Test-Path -LiteralPath $success) { Assert-Restricted $success; [IO.File]::Delete($success) }
    if (-not (Test-Window $Now.LocalDateTime $Times Cleanup)) { Write-Log 'SKIP: outside cleanup window. Previous authorization cleared.'; return 3 }
    $block=Get-IdleBlock $Binding.Sid $Config
    if ($block) { Write-Log "SKIP: $block"; return 3 }
    $result=Invoke-CleanupFiles $Config $Binding $RunId
    Write-Log "SUMMARY: moved=$($result.Moved) preserved=$($result.Preserved) failures=$($result.Failed) expiredRemoved=$($result.ExpiredRemoved)"
    if ($result.Failed -ne 0) { return 1 }
    $finished=Get-MaintenanceNow
    $block=Get-IdleBlock $Binding.Sid $Config
    if ($block -or $finished.LocalDateTime.ToString('yyyy-MM-dd') -ne $Binding.Date -or
        -not (Test-Window $finished.LocalDateTime $Times Cleanup)) {
        Write-Log "Completed without shutdown authorization: $block | cleanup window or idle state not confirmed."
        return 3
    }
    $record=$Binding.Clone()
    $record.StartedUtc='utc:'+$Now.ToUniversalTime().ToString('o')
    $record.CompletedUtc='utc:'+$finished.ToUniversalTime().ToString('o')
    $record.RunId=$RunId; $record.Failures=0; $record.Complete=$true
    Write-Log 'Cleanup completed within window with zero failures. Recording shutdown eligibility.'
    Write-Record $success $record
    return 0
}

function Get-ShutdownBlock($Record,$Binding,$Config,$Times,[DateTimeOffset]$Now) {
    if (-not $Config.EnableShutdown) { return 'Automatic shutdown is disabled.' }
    if (-not (Test-Window $Now.LocalDateTime $Times Shutdown)) { return 'Outside shutdown window.' }
    if (-not (Test-RecordBinding $Record $Binding) -or $Record.Complete -ne $true -or
        $null -eq $Record.Failures -or $Record.Failures -ne 0 -or $Record.RunId -notmatch '^[a-f0-9]{32}$') { return 'Missing or mismatched successful cleanup record.' }
    $start=[DateTimeOffset]::MinValue; $finish=$start
    $culture=[Globalization.CultureInfo]::InvariantCulture
    $style=[Globalization.DateTimeStyles]::None
    if (-not [DateTimeOffset]::TryParseExact(([string]$Record.StartedUtc -replace '^utc:', ''),'o',$culture,$style,[ref]$start) -or
        -not [DateTimeOffset]::TryParseExact(([string]$Record.CompletedUtc -replace '^utc:', ''),'o',$culture,$style,[ref]$finish) -or
        $finish -lt $start -or $finish -gt $Now -or $start.LocalDateTime.ToString('yyyy-MM-dd') -ne $Binding.Date -or
        $finish.LocalDateTime.ToString('yyyy-MM-dd') -ne $Binding.Date -or
        -not (Test-Window $start.LocalDateTime $Times Cleanup) -or -not (Test-Window $finish.LocalDateTime $Times Cleanup)) {
        return 'Cleanup timestamp is stale, outside window, or invalid.'
    }
    return (Get-IdleBlock $Binding.Sid $Config)
}

function Request-LabShutdown {
    & "$env:SystemRoot\System32\shutdown.exe" /s /t 0
    if ($LASTEXITCODE -ne 0) { throw "Shutdown request failed: $LASTEXITCODE" }
}

function Invoke-ConditionalShutdown($Config,$Times,$Binding,[string]$State,[DateTimeOffset]$Now) {
    $file=Join-Path $State 'CleanupSuccess.json'
    $record=Read-Record $file
    $blocked=Get-ShutdownBlock $record $Binding $Config $Times $Now
    if ($blocked) { Write-Log "SKIP SHUTDOWN: $blocked"; return 3 }
    # Consume the record before dispatch. It cannot authorize a second task invocation.
    [IO.File]::Delete($file)
    Write-Log "SHUTDOWN ELIGIBLE: cleanup run $($record.RunId); rechecking idle state."
    $blocked=Get-ShutdownBlock $record $Binding $Config $Times (Get-MaintenanceNow)
    if ($blocked) { Write-Log "SKIP SHUTDOWN: $blocked"; return 3 }
    Request-LabShutdown
    Write-Log 'Non-forced shutdown request accepted.'
    return 0
}

function Invoke-Maintenance([string]$Action,$Config,[string]$ScriptPath) {
    if ($Action -eq 'Disabled') { return 0 }
    $script:LogFile=$null; $lock=$null; $exitCode=1
    try {
        $times=Assert-Configuration $Config
        if ($env:COMPUTERNAME -notin $Config.AllowedComputers) { Write-Log 'SKIP: unauthorized computer.'; return 3 }
        if ($PSVersionTable.PSEdition -ne 'Desktop' -or [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne 'S-1-5-18') {
            throw 'Run the approved script under Windows PowerShell 5.1 as SYSTEM.'
        }
        $runId=[guid]::NewGuid().ToString('N')
        Open-MaintenanceDirectory $Config.BasePath -Root
        $state=Join-Path $Config.BasePath 'State'
        $logs=Join-Path $Config.BasePath 'Logs'
        Open-MaintenanceDirectory $state -Root
        Open-MaintenanceDirectory $logs -Root
        if (($Config.QuarantinePath -split '\\')[-1] -in @('State','Logs','Operation.lock')) { throw 'Reserved quarantine path.' }
        $script:LogFile=Join-Path $logs ($Action+'_'+[datetime]::UtcNow.ToString('yyyyMMdd_HHmmss')+'_'+$runId+'.log')
        Write-Log "START | version=2.0.0 computer=$env:COMPUTERNAME run=$runId mode=$Action"
        $lock=Open-MaintenanceLock (Join-Path $Config.BasePath 'Operation.lock')
        if ($null -eq $lock) { Write-Log 'SKIP: another maintenance operation holds the lock.'; $exitCode=3; return $exitCode }
        # Clear stale state before any profile, identity or runtime check in Cleanup.
        if ($Action -eq 'Cleanup') {
            $marker=Join-Path $state 'CleanupSuccess.json'
            Assert-SafePath $marker
            if (Test-Path -LiteralPath $marker) { Assert-Restricted $marker; [IO.File]::Delete($marker) }
        }
        $now=Get-MaintenanceNow
        if (-not (Test-Window $now.LocalDateTime $times $Action)) { Write-Log 'SKIP: outside authorized window.'; $exitCode=3; return $exitCode }
        if (($Action -eq 'SignOut' -and -not $Config.EnableSignOut) -or ($Action -eq 'Shutdown' -and -not $Config.EnableShutdown)) {
            Write-Log 'SKIP: mode is disabled by configuration.'; $exitCode=3; return $exitCode
        }
        $sid=(New-Object Security.Principal.NTAccount($Config.SharedDomain,$Config.SharedUser)).Translate([Security.Principal.SecurityIdentifier]).Value
        if ($sid -notmatch '^S-1-5-21-(?:\d+-){3}\d+$' -or $sid.EndsWith('-500')) { throw 'Unexpected or built-in account SID.' }
        $boot=(Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
        if ($boot -isnot [datetime]) { throw 'Boot session could not be verified.' }
        $hash=[Security.Cryptography.SHA256]::Create()
        try {
            $inputText=($Config | ConvertTo-Json -Depth 7 -Compress)+'|'+(Get-FileHash -LiteralPath $ScriptPath -Algorithm SHA256).Hash
            $configHash=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($inputText))).Replace('-','')
        } finally { $hash.Dispose() }
        $binding=@{Version='2.0.0';Computer=$env:COMPUTERNAME;Boot='boot:'+$boot.ToUniversalTime().ToString('o')
            Date=$now.LocalDateTime.ToString('yyyy-MM-dd');Sid=$sid;Configuration=$configHash
            Cycle=($times.CleanupStart.ToString()+'|'+$times.ShutdownStart.ToString())}
        if ($Action -eq 'Cleanup') {
            Open-MaintenanceDirectory $Config.QuarantinePath -Root
            $exitCode=Invoke-CleanupCycle $Config $times $binding $state $runId $now
        } elseif ($Action -eq 'Shutdown') {
            $exitCode=Invoke-ConditionalShutdown $Config $times $binding $state $now
        } else {
            $exitCode=Invoke-SessionAction $Action $Config $times $binding $state
        }
        return $exitCode
    } catch { Write-Log "FAILED: $_"; return 1 }
    finally {
        if ($lock) { $lock.Dispose() }
        if ($script:LogFile) { Write-Log "COMPLETE | exit=$exitCode" }
    }
}

$ErrorActionPreference='Stop'
exit (Invoke-Maintenance $Mode (Get-Configuration) $PSCommandPath)
