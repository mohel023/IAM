# Synthetic AD mocks inside the module. Never connects to an AD or imports RSAT.
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'ADGroupAuditor.psm1') -Force
$module=Get-Module ADGroupAuditor
$dir=Join-Path ([IO.Path]::GetTempPath()) ('adga-safety-'+[guid]::NewGuid().ToString());[void](New-Item -ItemType Directory $dir)
$domain=[guid]::NewGuid().ToString();$gid=[guid]::NewGuid().ToString();$mid=[guid]::NewGuid().ToString();$opid=[guid]::NewGuid().ToString()
$plan=[pscustomobject]@{Schema=2;Id=[guid]::NewGuid().ToString();TargetDomainGuid=$domain;Operations=@([pscustomobject]@{Id=$opid;Status='Ready';SourceGroup='Parent';SourceMember='Child';TargetGroupGuid=$gid;TargetMemberGuid=$mid;TargetGroupSam='Parent';TargetMemberSam='Child';TargetGroupScope='Global';TargetGroupCategory='Security';TargetMemberScope='Global';TargetMemberCategory='Security';MemberType='group';MatchMethod='SamAndType/SamAndType'});Baseline=@([pscustomobject]@{Guid=$gid;Members=@();Unresolved=@()})}
$planPath=Join-Path $dir 'Plan.json';$plan | ConvertTo-Json -Depth 15 | Set-Content $planPath
& $module {
    param($domain,$gid,$mid)
    $script:Fake=@{Domain=$domain;Group=$gid;Member=$mid;Add=0;Remove=0;FailAdd=$false;Objects=@{}}
    foreach($pair in @(@($gid,'Parent'),@($mid,'Child'))){
        $script:Fake.Objects[$pair[0]]=[pscustomobject]@{ObjectGUID=$pair[0];ObjectClass='group';SamAccountName=$pair[1];DistinguishedName="CN=$($pair[1]),DC=target,DC=example";GroupScope='Global';GroupCategory='Security';SID=[pscustomobject]@{Value='S-1-5-21-1-2-3-2000'};adminCount=0;member=@()}
    }
    function script:Import-Module { [CmdletBinding()]param($Name) }
    function script:Get-ADDomain { [CmdletBinding()]param($Server) [pscustomobject]@{ObjectGUID=$script:Fake.Domain} }
    function script:Get-ADRootDSE { [CmdletBinding()]param($Server) [pscustomobject]@{defaultNamingContext='DC=target,DC=example'} }
    function script:Get-ADObject {
        [CmdletBinding()]param($Identity,$Server,$Properties)
        $o=$script:Fake.Objects[[string]$Identity]
        if(!$o){$o=$script:Fake.Objects.Values | Where-Object DistinguishedName -eq $Identity}
        if(!$o){throw 'Mock identity not found'}
        return $o
    }
    function script:Get-ADGroup { [CmdletBinding()]param($Identity,$Server,$Properties) Get-ADObject -Identity $Identity }
    function script:Add-ADGroupMember {
        [CmdletBinding(SupportsShouldProcess=$true)]param($Identity,$Members,$Server,[switch]$DisablePermissiveModify)
        $script:Fake.Add++
        if($script:Fake.FailAdd){throw 'Simulated transport failure'}
        $g=$script:Fake.Objects[[string]$Identity];$m=$script:Fake.Objects[[string]$Members]
        if($m.DistinguishedName -in $g.member){throw 'Already present'}
        $g.member=@($g.member)+@($m.DistinguishedName)
    }
    function script:Remove-ADGroupMember {
        [CmdletBinding(SupportsShouldProcess=$true)]param($Identity,$Members,$Server,[switch]$DisablePermissiveModify)
        $script:Fake.Remove++
        $g=$script:Fake.Objects[[string]$Identity];$m=$script:Fake.Objects[[string]$Members]
        $g.member=@($g.member | Where-Object {$_ -ne $m.DistinguishedName})
    }
} $domain $gid $mid
$script:passed=0
function Assert($Condition,[string]$Message){if(!$Condition){throw "FAIL: $Message"};$script:passed++;Write-Host "PASS: $Message"}
function Fails([scriptblock]$Action,[string]$Pattern){try{& $Action | Out-Null;return $false}catch{return $_.Exception.Message -like $Pattern}}
try{
    $journal=Join-Path $dir 'repair.jsonl'
    $ok=Fails {Invoke-ADGRepair -PlanPath $planPath -TargetServer mock -JournalPath $journal -Apply -Confirm:$false} '*AcceptSamMatching*'
    Assert $ok 'Unvalidated automatic matching blocks apply'
    $wrong=[guid]::NewGuid().ToString();& $module {param($d)$script:Fake.Domain=$d} $wrong
    $ok=Fails {Invoke-ADGRepair -PlanPath $planPath -TargetServer mock -JournalPath $journal -Apply -AcceptSamMatching -Confirm:$false} '*Wrong target domain*'
    Assert $ok 'Source/wrong domain cannot be modified'
    & $module {param($d)$script:Fake.Domain=$d} $domain
    Invoke-ADGRepair -PlanPath $planPath -TargetServer mock -JournalPath $journal -Apply -AcceptSamMatching -WhatIf | Out-Null
    $count=& $module {$script:Fake.Add}
    Assert ($count -eq 0 -and !(Test-Path $journal)) 'WhatIf performs zero writes and creates no journal'
    & $module { $script:Fake.Objects[$script:Fake.Group].member=@('CN=Unexpected,DC=target,DC=example');$script:Fake.Objects['extra']=[pscustomobject]@{ObjectGUID=[guid]::NewGuid().ToString();DistinguishedName='CN=Unexpected,DC=target,DC=example'} }
    $ok=Fails {Invoke-ADGRepair -PlanPath $planPath -TargetServer mock -JournalPath $journal -Apply -AcceptSamMatching -Confirm:$false} '*Stale plan*'
    Assert $ok 'Stale memberships stop the full batch before writes'
    & $module {$script:Fake.Objects[$script:Fake.Group].member=@()}
    $result=@(Invoke-ADGRepair -PlanPath $planPath -TargetServer mock -JournalPath $journal -Apply -AcceptSamMatching -Confirm:$false)
    Assert ($result.Count -eq 1 -and $result[0].Status -eq 'AddedAndVerified') 'Missing group edge added and read-back verified'
    $events=@(Get-Content $journal | ForEach-Object {$_ | ConvertFrom-Json})
    Assert (($events.Event -join ',') -eq 'Header,Intent,Added,Verified') 'Write-ahead intent and successful write durably journaled'
    $count=& $module {$script:Fake.Add}
    Assert ($count -eq 1) 'Exactly one AD write for one missing edge'
    $undoJournal=Join-Path $dir 'undo.jsonl'
    $preview=@(Undo-ADGRepair -JournalPath $journal -TargetServer mock -RollbackJournalPath $undoJournal)
    Assert ($preview.Count -eq 1 -and (& $module {$script:Fake.Remove}) -eq 0) 'Rollback also defaults to preview'
    Undo-ADGRepair -JournalPath $journal -TargetServer mock -RollbackJournalPath $undoJournal -Apply -Confirm:$false | Out-Null
    Assert ((& $module {$script:Fake.Remove}) -eq 1 -and (& $module {$script:Fake.Objects[$script:Fake.Group].member.Count}) -eq 0) 'Rollback removes only recorded successful addition'
    # A transport error must leave an uncertain journal, not a removable Added record.
    & $module {$script:Fake.FailAdd=$true}
    $uncertain=Join-Path $dir 'uncertain.jsonl'
    $ok=Fails {Invoke-ADGRepair -PlanPath $planPath -TargetServer mock -JournalPath $uncertain -Apply -AcceptSamMatching -Confirm:$false} '*Simulated transport failure*'
    $events=@(Get-Content $uncertain | ForEach-Object {$_ | ConvertFrom-Json})
    Assert ($ok -and ($events.Event -join ',') -eq 'Header,Intent,Uncertain') 'Failed/uncertain AD write stops batch and remains auditable'
    $preview=@(Undo-ADGRepair -JournalPath $uncertain -TargetServer mock -RollbackJournalPath (Join-Path $dir 'unused.jsonl') -WarningAction SilentlyContinue)
    Assert ($preview.Count -eq 0) 'Uncertain intent never automatically removed by rollback'
    Write-Host "PASSED $script:passed mocked repair assertions"
}
finally{Remove-Item -LiteralPath $dir -Recurse -Force}
