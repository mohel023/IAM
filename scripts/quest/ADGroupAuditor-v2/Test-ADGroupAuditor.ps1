# Synthetic offline regression tests. Does NOT connect to AD.
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'ADGroupAuditor.psm1') -Force
$script:passed=0
function Assert($Condition,[string]$Message){if(!$Condition){throw "FAIL: $Message"};$script:passed++;Write-Host "PASS: $Message"}
function O($Guid,$Sam,$Type='group',$Scope='Global',$Members=@(),$Admin=0){
    [pscustomobject]@{Guid=$Guid;Sam=$Sam;Type=$Type;Scope=$Scope;Category=if($Type -eq 'group'){'Security'}else{''};DN="CN=$Sam,DC=example,DC=test";Sid='S-1-5-21-1-2-3-2000';AdminCount=$Admin;Members=@($Members);Unresolved=@()}
}
$dir=Join-Path ([IO.Path]::GetTempPath()) ('adga-test-'+[guid]::NewGuid().ToString());[void](New-Item -ItemType Directory $dir)
$sg1=[guid]::NewGuid().ToString();$sg2=[guid]::NewGuid().ToString();$su=[guid]::NewGuid().ToString()
$tg1=[guid]::NewGuid().ToString();$tg2=[guid]::NewGuid().ToString();$tu=[guid]::NewGuid().ToString()
$sdomain=[guid]::NewGuid().ToString();$tdomain=[guid]::NewGuid().ToString()
function Plan($SourceObjects,$TargetObjects,[switch]$Principals,[string]$Mapping){
    $s=[pscustomobject]@{Schema=2;Domain='source.example';DomainGuid=$sdomain;Objects=@($SourceObjects)}
    $t=[pscustomobject]@{Schema=2;Domain='target.example';DomainGuid=$tdomain;Objects=@($TargetObjects)}
    $s | ConvertTo-Json -Depth 20 | Set-Content (Join-Path $dir 'source.json')
    $t | ConvertTo-Json -Depth 20 | Set-Content (Join-Path $dir 'target.json')
    $args=@{SourcePath=(Join-Path $dir 'source.json');TargetPath=(Join-Path $dir 'target.json');OutputDirectory=$dir;IncludePrincipals=$Principals}
    if($Mapping){$args.MappingCsv=$Mapping}
    Remove-Item -LiteralPath (Join-Path $dir 'Plan.json') -Force -ErrorAction SilentlyContinue
    New-ADGRepairPlan @args
}
try{
    $s=@((O $sg1 'Parent' 'group' 'Global' @($sg2)),(O $sg2 'Child'))
    $t=@((O $tg1 'Parent'),(O $tg2 'Child'))
    $p=Plan $s $t
    Assert (@($p.Operations | Where-Object Status -eq 'Ready').Count -eq 1) 'Missing nested group detected despite different GUIDs / OUs'
    $depth=Import-Csv (Join-Path $dir 'Depths.csv') | Where-Object SourceGroup -eq 'Parent'
    Assert ($depth.SourceDepth -eq '1' -and $depth.TargetDepth -eq '0') 'Source/target depth difference detected'
    $preview=@(Invoke-ADGRepair -PlanPath (Join-Path $dir 'Plan.json') -TargetServer 'unused' -JournalPath (Join-Path $dir 'no-write.jsonl'))
    Assert ($preview.Count -eq 1 -and !(Test-Path (Join-Path $dir 'no-write.jsonl'))) 'Default invocation is offline preview without writes'
    $t[0].Members=@($tg2);$p=Plan $s $t
    Assert (@($p.Operations | Where-Object Status -eq 'Ready').Count -eq 0) 'Replanning is idempotent after repair'
    $t[0].Members=@();$t[1].Members=@($tg1);$p=Plan $s $t
    Assert (@($p.Operations | Where-Object Reason -eq 'WouldReachOrCreateCycle').Count -eq 1) 'Existing target edge blocks cycle-producing addition'
    $t[1].Members=@();$t[0].AdminCount=1;$p=Plan $s $t
    Assert (@($p.Operations | Where-Object Reason -eq 'ProtectedOrBuiltinGroup').Count -eq 1) 'Protected target parent blocked'
    $t[0].AdminCount=0;$p=Plan $s @($t[0])
    Assert (@($p.Operations | Where-Object Reason -eq 'MemberMissingOrAmbiguous').Count -eq 1) 'Missing target child blocked, not created'
    $t=@((O $tg1 'Parent'),(O $tg2 'Child'),(O ([guid]::NewGuid().ToString()) 'Child'))
    $p=Plan $s $t
    Assert (@($p.Operations | Where-Object Reason -eq 'MemberMissingOrAmbiguous').Count -eq 1) 'Ambiguous sAM match blocked'
    $t=@((O $tg1 'Parent'),(O $tg2 'RenamedChild'))
    $mapping=Join-Path $dir 'map.csv';@([pscustomobject]@{SourceGuid=$sg2;TargetGuid=$tg2}) | Export-Csv $mapping -NoTypeInformation
    $p=Plan $s $t -Mapping $mapping
    Assert (@($p.Operations | Where-Object Status -eq 'Ready').Count -eq 1) 'Explicit GUID mapping resolves renamed child'
    $s[0].Scope='DomainLocal';$t[0].Scope='DomainLocal';$s[1].Scope='Universal';$t[1].Scope='Universal';$s[1].Sam='RenamedChild'
    $p=Plan $s $t
    Assert (@($p.Operations | Where-Object Status -eq 'Ready').Count -eq 1) 'Universal intermediate group traversed'
    $s[0].Unresolved=@('CN=Foreign,DC=other');$p=Plan $s $t
    Assert (@($p.Operations | Where-Object Status -eq 'Ready').Count -eq 0) 'Unresolved source membership blocks writes for parent'
    $s[0].Unresolved=@();$s[0].Scope='Global';$t[0].Scope='Global';$s[1].Scope='Global';$t[1].Scope='Global';$s[1].Members=@($sg1);$p=Plan $s $t
    Assert (@($p.Operations | Where-Object Reason -eq 'WouldReachOrCreateCycle').Count -eq 2) 'Combined proposed edges checked for cycles'
    $depth=Import-Csv (Join-Path $dir 'Depths.csv') | Where-Object SourceGroup -eq 'Parent'
    Assert ($depth.SourceDepthStatus -eq 'CYCLE') 'Cycle never reported as finite complete depth'
    $s=@((O $sg1 'Parent' 'group' 'DomainLocal' @($su)),(O $su 'Alice' 'user'))
    $t=@((O $tg1 'Parent' 'group' 'DomainLocal'),(O $tu 'Alice' 'user'))
    $p=Plan $s $t
    Assert (@($p.Operations | Where-Object Status -eq 'Ready').Count -eq 0) 'User changes excluded by default'
    $p=Plan $s $t -Principals
    Assert (@($p.Operations | Where-Object Status -eq 'Ready').Count -eq 1) 'Explicit IncludePrincipals enables missing user membership plan'
    # Depth beyond five must be audited without a hard-coded product limit.
    $chainSource=@();$chainTarget=@();$sourceIds=@();$targetIds=@()
    0..6 | ForEach-Object {$sourceIds+=[guid]::NewGuid().ToString();$targetIds+=[guid]::NewGuid().ToString()}
    foreach($i in 0..6){
        $members=@();if($i -lt 6){$members=@($sourceIds[$i+1])}
        $chainSource+=O $sourceIds[$i] ('G'+$i) 'group' 'Global' $members
        $chainTarget+=O $targetIds[$i] ('G'+$i)
    }
    $p=Plan $chainSource $chainTarget
    $depth=Import-Csv (Join-Path $dir 'Depths.csv') | Where-Object SourceGroup -eq 'G0'
    Assert ($depth.SourceDepth -eq '6' -and @($p.Operations | Where-Object Status -eq 'Ready').Count -eq 6) 'Six-level chain yields six repair edges, with no artificial five-level cutoff'
    $chainSource[6].Unresolved=@('CN=Unreadable,DC=external')
    $p=Plan $chainSource $chainTarget
    $depth=Import-Csv (Join-Path $dir 'Depths.csv') | Where-Object SourceGroup -eq 'G0'
    Assert ($depth.SourceDepthStatus -eq 'UNRESOLVED' -and $depth.SourceDepth -eq '') 'Unreadable deep member prevents a COMPLETE depth claim'
    Write-Host "PASSED $script:passed offline planning assertions"
}
finally{Remove-Item -LiteralPath $dir -Recurse -Force}
