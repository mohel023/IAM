#Requires -Version 5.1
Set-StrictMode -Version Latest

function Read-JsonFile([string]$Path) {
    Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
}
function Save-JsonFile($Value, [string]$Path) {
    $Value | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop
}
function Get-PrincipalKey($Object) {
    if ([string]::IsNullOrWhiteSpace([string]$Object.Sam)) { return '' }
    return ('{0}:{1}' -f $Object.Type, $Object.Sam).ToLowerInvariant()
}
function Get-ObjectIndex($Snapshot) {
    $map = @{}
    foreach ($o in @($Snapshot.Objects)) {
        $id = ([string]$o.Guid).ToLowerInvariant()
        if (!$id -or $map.ContainsKey($id)) { throw "Invalid or duplicate GUID: $id" }
        $map[$id] = $o
    }
    return $map
}
function Test-GraphPath {
    param([hashtable]$Graph, [string]$From, [string]$To, [int]$Limit = 200000)
    $stack = New-Object 'System.Collections.Generic.Stack[string]'
    $seen = @{}
    $stack.Push($From)
    while ($stack.Count) {
        $node = $stack.Pop()
        if ($node -eq $To) { return $true }
        if ($seen.ContainsKey($node)) { continue }
        $seen[$node] = $true
        if ($seen.Count -gt $Limit) { throw 'Graph traversal limit exceeded; result incomplete.' }
        if ($Graph.ContainsKey($node)) {
            foreach ($child in @($Graph[$node])) { $stack.Push([string]$child) }
        }
    }
    return $false
}
function Get-GroupDepth {
    param([hashtable]$Graph, [string]$Root, [int]$MaxDepth = 64, [int]$MaxVisits = 200000)
    # Iterative path walk, root=0. Fail closed on cycles or truncation.
    $stack = New-Object System.Collections.Stack
    $stack.Push(@{ Node=$Root; Path=@($Root); Depth=0 })
    $depth=0; $visits=0; $cycle=$false; $limited=$false
    while ($stack.Count) {
        $item=$stack.Pop(); $visits++
        if ($visits -gt $MaxVisits) { $limited=$true; break }
        if ($item.Depth -gt $depth) { $depth=$item.Depth }
        if ($Graph.ContainsKey($item.Node)) {
            foreach ($child in @($Graph[$item.Node])) {
                if ($child -in $item.Path) { $cycle=$true; continue }
                if ($item.Depth -ge $MaxDepth) { $limited=$true; continue }
                $stack.Push(@{ Node=$child; Path=@($item.Path)+@($child); Depth=$item.Depth+1 })
            }
        }
    }
    [pscustomobject]@{ Depth=if ($cycle -or $limited) { $null } else { $depth }; Status=if($cycle){'CYCLE'}elseif($limited){'LIMIT'}else{'COMPLETE'} }
}
function Get-SnapshotDepth($Snapshot, [hashtable]$Index, [hashtable]$Graph, [string]$Root) {
    $result=Get-GroupDepth $Graph $Root
    $stack=New-Object 'System.Collections.Generic.Stack[string]';$stack.Push($Root);$seen=@{}
    while($stack.Count){
        $id=$stack.Pop();if($seen.ContainsKey($id)){continue};$seen[$id]=$true
        if($Index[$id].Unresolved.Count -or @($Index[$id].Members | Where-Object { !$Index.ContainsKey([string]$_) -or $Index[[string]$_].Type -eq 'foreignSecurityPrincipal' }).Count){
            $result.Depth=$null;$result.Status='UNRESOLVED';break
        }
        foreach($child in @($Graph[$id])){$stack.Push([string]$child)}
    }
    return $result
}
function Get-SnapshotGraph($Snapshot, [hashtable]$Index) {
    $g=@{}
    foreach ($o in @($Snapshot.Objects | Where-Object Type -eq 'group')) {
        $g[[string]$o.Guid]=@($o.Members | Where-Object { $Index.ContainsKey([string]$_) -and $Index[[string]$_].Type -eq 'group' })
    }
    return ,$g
}
function Test-ProtectedGroup($Group) {
    if ([int]$Group.AdminCount -eq 1) { return $true }
    if ($Group.Sid -match '-(\d+)$') { if ([long]$Matches[1] -lt 1000) { return $true } }
    return $false
}

function Export-ADGSnapshot {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$OutputPath, [string]$Server)
    $ErrorActionPreference='Stop'
    Import-Module ActiveDirectory -ErrorAction Stop
    if (!$Server) { $Server=[string](Get-ADDomainController -Discover -Service ADWS).HostName }
    $domain=Get-ADDomain -Server $Server
    $base=(Get-ADRootDSE -Server $Server).defaultNamingContext
    $raw=@(Get-ADObject -Server $Server -SearchBase $base -SearchScope Subtree -LDAPFilter '(|(objectCategory=person)(objectCategory=group)(objectCategory=computer)(objectClass=msDS-ManagedServiceAccount)(objectClass=msDS-GroupManagedServiceAccount)(objectClass=foreignSecurityPrincipal))' -Properties sAMAccountName,objectSid,member,groupType,adminCount -ResultSetSize $null)
    $dns=@{}
    foreach($o in $raw){ $dns[$o.DistinguishedName]=[string]$o.ObjectGUID }
    $rows=@(foreach($o in $raw){
        $type=[string]$o.ObjectClass
        if($type -eq 'msDS-ManagedServiceAccount' -or $type -eq 'msDS-GroupManagedServiceAccount'){ $type='serviceAccount' }
        $memberIds=@(); $unresolved=@()
        if($type -eq 'group'){
            foreach($dn in @($o.member)){
                if($dns.ContainsKey($dn)){ $memberIds+= $dns[$dn] } else { $unresolved+=[string]$dn }
            }
        }
        $gt=0L; if($null -ne $o.groupType){ $gt=[long]$o.groupType }
        [pscustomobject]@{
            Guid=[string]$o.ObjectGUID; DN=$o.DistinguishedName; Sam=[string]$o.sAMAccountName
            Type=$type; Sid=if($o.objectSid){ [string]$o.objectSid.Value }else{''}
            Scope=if($gt -band 2){'Global'}elseif($gt -band 4){'DomainLocal'}elseif($gt -band 8){'Universal'}else{''}
            Category=if($gt -band 2147483648L){'Security'}elseif($type -eq 'group'){'Distribution'}else{''}
            AdminCount=if($o.adminCount){[int]$o.adminCount}else{0}
            Members=@($memberIds); Unresolved=@($unresolved)
        }
    })
    $snapshot=[pscustomobject]@{ Schema=2; Domain=$domain.DNSRoot; DomainGuid=[string]$domain.ObjectGUID; Server=$Server; Timestamp=(Get-Date).ToUniversalTime().ToString('o'); Objects=@($rows) }
    Save-JsonFile $snapshot $OutputPath
    Write-Host "Exported $($rows.Count) objects from $($domain.DNSRoot) on $Server"
}

function New-ADGRepairPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$TargetPath,
        [Parameter(Mandatory)][string]$OutputDirectory,
        [string]$MappingCsv,
        [switch]$IncludePrincipals
    )
    $ErrorActionPreference='Stop'
    if(Test-Path -LiteralPath (Join-Path $OutputDirectory 'Plan.json')){throw 'Output directory already contains a plan. Choose a new output directory.'}
    $source=Read-JsonFile $SourcePath; $target=Read-JsonFile $TargetPath
    if($source.Schema -ne 2 -or $target.Schema -ne 2){ throw 'Use v2 snapshots on both domains.' }
    if($source.DomainGuid -eq $target.DomainGuid){ throw 'Source and target must be different domains.' }
    $si=Get-ObjectIndex $source; $ti=Get-ObjectIndex $target
    $sg=Get-SnapshotGraph $source $si; $tg=Get-SnapshotGraph $target $ti
    $byKey=@{}
    foreach($o in $target.Objects){ $k=Get-PrincipalKey $o; if($k){ if(!$byKey.ContainsKey($k)){$byKey[$k]=@()}; $byKey[$k]+=$o } }
    $explicit=@{}; $used=@{}
    if($MappingCsv){
        foreach($row in @(Import-Csv -LiteralPath $MappingCsv)){
            $s=([guid]$row.SourceGuid).ToString(); $t=([guid]$row.TargetGuid).ToString()
            if(!$si.ContainsKey($s) -or !$ti.ContainsKey($t)){throw "Mapping GUID absent from snapshot: $s -> $t"}
            if($si[$s].Type -ne $ti[$t].Type){throw 'Mapping object types differ.'}
            if($explicit.ContainsKey($s) -or $used.ContainsKey($t)){throw 'Mapping must be one-to-one.'}
            $explicit[$s]=$t; $used[$t]=$s
        }
    }
    $matches=@{}; $methods=@{}
    foreach($o in $source.Objects){
        $id=[string]$o.Guid
        if($explicit.ContainsKey($id)){ $matches[$id]=$explicit[$id]; $methods[$id]='ExplicitGuid'; continue }
        $key=Get-PrincipalKey $o
        if($key -and $byKey.ContainsKey($key) -and $byKey[$key].Count -eq 1){
            $candidate=[string]$byKey[$key][0].Guid
            if(!$used.ContainsKey($candidate)){ $matches[$id]=$candidate; $methods[$id]='SamAndType' }
        }
    }
    # Reject any many-to-one automatic matches, even with malformed snapshots.
    foreach($bucket in @($matches.Keys | Group-Object { $matches[$_] } | Where-Object Count -gt 1)){
        foreach($id in $bucket.Group){ $matches.Remove($id); $methods.Remove($id) }
    }
    $roots=@($source.Objects | Where-Object { $_.Type -eq 'group' -and $_.Category -eq 'Security' -and $_.Scope -in @('Global','DomainLocal') })
    $closure=@{}; $stack=New-Object 'System.Collections.Generic.Stack[string]'
    foreach($r in $roots){$stack.Push([string]$r.Guid)}
    while($stack.Count){$id=$stack.Pop();if($closure.ContainsKey($id)){continue};$closure[$id]=$true;foreach($ch in @($sg[$id])){$stack.Push([string]$ch)}}
    $rows=New-Object System.Collections.Generic.List[object]
    foreach($id in @($closure.Keys | Sort-Object)){
        $parent=$si[$id]
        if(!$matches.ContainsKey($id)){
            $rows.Add([pscustomobject]@{Id=[guid]::NewGuid().ToString();Status='Blocked';Reason='ParentMissingOrAmbiguous';SourceGroup=$parent.Sam;SourceDN=$parent.DN;SourceMember='';TargetGroupGuid='';TargetMemberGuid='';MatchMethod='';MemberType='';TargetGroupSam='';TargetMemberSam=''})
            continue
        }
        $pg=$ti[$matches[$id]]
        foreach($mid in @($parent.Members)){
            if(!$si.ContainsKey([string]$mid)){throw "Invalid snapshot member GUID: $mid"}
            $member=$si[[string]$mid]
            if($member.Type -ne 'group' -and !$IncludePrincipals){continue}
            $status='Ready';$reason='MissingMembership';$tm=$null;$method=''
            if(!$matches.ContainsKey([string]$mid)){ $status='Blocked';$reason='MemberMissingOrAmbiguous' }
            else { $tm=$ti[$matches[[string]$mid]]; $method="$($methods[$id])/$($methods[[string]$mid])" }
            if($member.Type -notin @('group','user','computer','serviceAccount')){$status='Blocked';$reason='UnsupportedOrForeignPrincipal'}
            if($parent.Unresolved.Count -or $pg.Unresolved.Count){$status='Blocked';$reason='UnresolvedParentMembership'}
            if($parent.Scope -ne $pg.Scope -or $parent.Category -ne $pg.Category){$status='Blocked';$reason='ScopeOrCategoryMismatch'}
            if(Test-ProtectedGroup $pg){$status='Blocked';$reason='ProtectedOrBuiltinGroup'}
            if($tm -and $tm.Guid -in $pg.Members -and $status -eq 'Ready'){$status='Present';$reason='AlreadyPresent'}
            if($tm -and $member.Type -eq 'group' -and (Test-ProtectedGroup $tm)){$status='Blocked';$reason='ProtectedOrBuiltinMemberGroup'}
            if($tm -and $member.Type -eq 'group' -and (($pg.Scope -eq 'Global' -and $tm.Scope -ne 'Global') -or ($pg.Scope -eq 'Universal' -and $tm.Scope -eq 'DomainLocal'))){$status='Blocked';$reason='InvalidTargetNestingScope'}
            if($tm -and $member.Type -eq 'group' -and ($member.Scope -ne $tm.Scope -or $member.Category -ne $tm.Category)){$status='Blocked';$reason='MemberScopeOrCategoryMismatch'}
            $rows.Add([pscustomobject]@{ Id=[guid]::NewGuid().ToString();Status=$status;Reason=$reason;SourceGroup=$parent.Sam;SourceDN=$parent.DN;SourceMember=$member.Sam;TargetGroupGuid=[string]$pg.Guid;TargetMemberGuid=if($tm){[string]$tm.Guid}else{''};MatchMethod=$method;MemberType=$member.Type;TargetGroupSam=$pg.Sam;TargetGroupScope=$pg.Scope;TargetGroupCategory=$pg.Category;TargetMemberScope=if($tm -and $tm.Type -eq 'group'){$tm.Scope}else{''};TargetMemberCategory=if($tm -and $tm.Type -eq 'group'){$tm.Category}else{''};TargetMemberSam=if($tm){$tm.Sam}else{''} })
        }
        foreach($dn in @($parent.Unresolved)){
            $rows.Add([pscustomobject]@{Id=[guid]::NewGuid().ToString();Status='Blocked';Reason='UnresolvedSourceMember';SourceGroup=$parent.Sam;SourceDN=$parent.DN;SourceMember=$dn;TargetGroupGuid=[string]$pg.Guid;TargetMemberGuid='';MatchMethod='';MemberType='';TargetGroupSam=$pg.Sam;TargetMemberSam=''})
        }
    }
    # Consider the union of existing target edges and ALL proposed group edges.
    $projected=@{};foreach($k in $tg.Keys){$projected[$k]=@($tg[$k])}
    foreach($r in @($rows | Where-Object { $_.Status -eq 'Ready' -and $_.MemberType -eq 'group' })){
        $projected[$r.TargetGroupGuid]=@($projected[$r.TargetGroupGuid])+@($r.TargetMemberGuid)
    }
    foreach($r in @($rows | Where-Object { $_.Status -eq 'Ready' -and $_.MemberType -eq 'group' })){
        if(Test-GraphPath $projected $r.TargetMemberGuid $r.TargetGroupGuid){$r.Status='Blocked';$r.Reason='WouldReachOrCreateCycle'}
    }
    $depths=@(foreach($r in $roots){
        $sd=Get-SnapshotDepth $source $si $sg ([string]$r.Guid);$td=$null
        if($matches.ContainsKey([string]$r.Guid)){$td=Get-SnapshotDepth $target $ti $tg $matches[[string]$r.Guid]}
        [pscustomobject]@{SourceGroup=$r.Sam;SourceDN=$r.DN;SourceDepth=$sd.Depth;SourceDepthStatus=$sd.Status;TargetDepth=if($td){$td.Depth}else{$null};TargetDepthStatus=if($td){$td.Status}else{'MISSING'};TargetGuid=if($td){$matches[[string]$r.Guid]}else{''}}
    })
    $baseline=@(foreach($id in @($rows | Where-Object Status -eq 'Ready' | Select-Object -ExpandProperty TargetGroupGuid -Unique)){
        [pscustomobject]@{Guid=$id;Members=@($ti[$id].Members | Sort-Object);Unresolved=@($ti[$id].Unresolved | Sort-Object)}
    })
    $extras=@(foreach($id in $closure.Keys){if($matches.ContainsKey($id)){
        $expected=@(foreach($mid in $si[$id].Members){if($matches.ContainsKey([string]$mid)){$matches[[string]$mid]}})
        foreach($mid in $ti[$matches[$id]].Members){if($mid -notin $expected){[pscustomobject]@{TargetGroup=$ti[$matches[$id]].Sam;MemberGuid=$mid;Action='REPORT_ONLY'}}}
    }})
    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
    $plan=[pscustomobject]@{Schema=2;Id=[guid]::NewGuid().ToString();Created=(Get-Date).ToUniversalTime().ToString('o');TargetDomainGuid=$target.DomainGuid;TargetDomain=$target.Domain;SourceDomain=$source.Domain;SourceHash=(Get-FileHash -LiteralPath $SourcePath -Algorithm SHA256).Hash;TargetHash=(Get-FileHash -LiteralPath $TargetPath -Algorithm SHA256).Hash;Operations=@($rows.ToArray());Baseline=@($baseline)}
    Save-JsonFile $plan (Join-Path $OutputDirectory 'Plan.json')
    $rows.ToArray() | Export-Csv -LiteralPath (Join-Path $OutputDirectory 'Memberships.csv') -NoTypeInformation -Encoding UTF8
    $counts=@(foreach($scope in @('Global','DomainLocal')){
        [pscustomobject]@{Scope=$scope;Source=@($source.Objects | Where-Object {$_.Type -eq 'group' -and $_.Category -eq 'Security' -and $_.Scope -eq $scope}).Count;Target=@($target.Objects | Where-Object {$_.Type -eq 'group' -and $_.Category -eq 'Security' -and $_.Scope -eq $scope}).Count}
    })
    $summary=[pscustomobject]@{PlanId=$plan.Id;GroupCounts=@($counts);Ready=@($rows | Where-Object Status -eq 'Ready').Count;Blocked=@($rows | Where-Object Status -eq 'Blocked').Count;Present=@($rows | Where-Object Status -eq 'Present').Count;SourceRoots=$roots.Count;UnmatchedSourceRoots=@($roots | Where-Object {!$matches.ContainsKey([string]$_.Guid)}).Count;Note='Counts cover the whole domain. Review source migration scope and mapping before sign-off. Depth COMPLETE only covers readable snapshot data.'}
    Save-JsonFile $summary (Join-Path $OutputDirectory 'Summary.json')
    $depths | Export-Csv -LiteralPath (Join-Path $OutputDirectory 'Depths.csv') -NoTypeInformation -Encoding UTF8
    $extras | Export-Csv -LiteralPath (Join-Path $OutputDirectory 'TargetExtras.csv') -NoTypeInformation -Encoding UTF8
    $plan
}

function Get-LiveMemberGuids($Group, [string]$Server) {
    foreach($dn in @($Group.member)){
        [string](Get-ADObject -Identity $dn -Server $Server -ErrorAction Stop).ObjectGUID
    }
}
function Test-LiveGroupPath([string]$From, [string]$To, [string]$Server, [string]$DomainDN) {
    $stack=New-Object 'System.Collections.Generic.Stack[string]';$stack.Push($From);$seen=@{}
    while($stack.Count){
        $id=$stack.Pop();if($id -eq $To){return $true};if($seen.ContainsKey($id)){continue};$seen[$id]=$true
        if($seen.Count -gt 200000){throw 'Live cycle check exceeded traversal limit.'}
        $g=Get-ADGroup -Identity $id -Server $Server -Properties member -ErrorAction Stop
        foreach($dn in @($g.member)){
            if(!$dn.EndsWith(','+$DomainDN,[StringComparison]::OrdinalIgnoreCase)){throw 'External membership in live cycle check; manual review required.'}
            $o=Get-ADObject -Identity $dn -Server $Server -ErrorAction Stop
            if($o.ObjectClass -eq 'foreignSecurityPrincipal'){throw 'Foreign principal in live cycle check; manual review required.'}
            if($o.ObjectClass -eq 'group'){$stack.Push([string]$o.ObjectGUID)}
        }
    }
    return $false
}
function Write-JournalEvent($Writer, $Event) {
    $Writer.WriteLine(($Event | ConvertTo-Json -Compress -Depth 12))
    $Writer.Flush()
    $Writer.BaseStream.Flush($true)
}
function Open-NewJournal([string]$Path) {
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
    return New-Object IO.StreamWriter($stream, (New-Object Text.UTF8Encoding($false)))
}
function Assert-LiveOperation($Operation, [string]$Server) {
    $g=Get-ADGroup -Identity $Operation.TargetGroupGuid -Server $Server -Properties member,adminCount -ErrorAction Stop
    $m=Get-ADObject -Identity $Operation.TargetMemberGuid -Server $Server -Properties sAMAccountName -ErrorAction Stop
    if([string]$g.GroupScope -ne $Operation.TargetGroupScope -or [string]$g.GroupCategory -ne $Operation.TargetGroupCategory){throw 'Parent scope/category changed since planning.'}
    if($g.SamAccountName -ne $Operation.TargetGroupSam -or $m.sAMAccountName -ne $Operation.TargetMemberSam){throw 'Identity changed since plan creation.'}
    $type=[string]$m.ObjectClass
    if($type -in @('msDS-ManagedServiceAccount','msDS-GroupManagedServiceAccount')){$type='serviceAccount'}
    if($type -ne $Operation.MemberType){throw 'Member type differs from plan.'}
    if($type -eq 'group'){
        $mg=Get-ADGroup -Identity $Operation.TargetMemberGuid -Server $Server -Properties adminCount -ErrorAction Stop
        if([string]$mg.GroupScope -ne $Operation.TargetMemberScope -or [string]$mg.GroupCategory -ne $Operation.TargetMemberCategory){throw 'Member scope/category changed since planning.'}
        if(Test-ProtectedGroup ([pscustomobject]@{AdminCount=if($mg.adminCount){[int]$mg.adminCount}else{0};Sid=[string]$mg.SID.Value})){throw 'Member group is protected or builtin.'}
    }
    $protect=[pscustomobject]@{AdminCount=if($g.adminCount){[int]$g.adminCount}else{0};Sid=[string]$g.SID.Value}
    if(Test-ProtectedGroup $protect){throw 'Target group is protected or builtin.'}
    [pscustomobject]@{Group=$g;Member=$m}
}
function Invoke-ADGRepair {
    [CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$PlanPath,
        [Parameter(Mandatory)][string]$TargetServer,
        [Parameter(Mandatory)][string]$JournalPath,
        [string[]]$OperationIds,
        [switch]$Apply,
        [switch]$AcceptSamMatching
    )
    $ErrorActionPreference='Stop'
    $plan=Read-JsonFile $PlanPath
    if($plan.Schema -ne 2){throw 'Invalid plan schema.'}
    $ops=@($plan.Operations | Where-Object Status -eq 'Ready')
    if($OperationIds){
        foreach($id in $OperationIds){if($id -notin @($ops | ForEach-Object { $_.Id })){throw "Unknown or blocked operation: $id"}}
        $ops=@($ops | Where-Object {$_.Id -in $OperationIds})
    }
    if(!$Apply){ $ops | Select-Object Id,SourceGroup,SourceMember,MemberType,MatchMethod,Status; return }
    if(@($ops | Where-Object MatchMethod -match 'SamAndType').Count -and !$AcceptSamMatching){throw 'Validate sAMAccountName matching, then use -AcceptSamMatching, or supply explicit GUID mapping.'}
    Import-Module ActiveDirectory -ErrorAction Stop
    $domain=Get-ADDomain -Server $TargetServer
    if([string]$domain.ObjectGUID -ne $plan.TargetDomainGuid){throw 'Wrong target domain.'}
    if(!(Get-Command Add-ADGroupMember).Parameters.ContainsKey('DisablePermissiveModify')){throw 'AD module must support DisablePermissiveModify for reliable change tracking.'}
    $base=(Get-ADRootDSE -Server $TargetServer).defaultNamingContext
    # Preflight the complete selected batch BEFORE any write. Block stale parent memberships.
    foreach($gid in @($ops | Select-Object -ExpandProperty TargetGroupGuid -Unique)){
        $baseline=@($plan.Baseline | Where-Object Guid -eq $gid)
        if($baseline.Count -ne 1 -or $baseline[0].Unresolved.Count){throw "Missing/incomplete baseline for $gid"}
        $live=Get-ADGroup -Identity $gid -Server $TargetServer -Properties member -ErrorAction Stop
        $current=@(Get-LiveMemberGuids $live $TargetServer | Sort-Object -Unique)
        $expected=@($baseline[0].Members | Sort-Object -Unique)
        if(($current -join '|') -ne ($expected -join '|')){throw "Stale plan: membership changed for $($live.SamAccountName). Re-export target and re-plan."}
    }
    foreach($op in $ops){[void](Assert-LiveOperation $op $TargetServer)}
    if(!$ops.Count){Write-Host 'No ready operations.';return}
    $writer=$null
    try{
        foreach($op in $ops){
            if(!$PSCmdlet.ShouldProcess("$($op.TargetGroupSam) <- $($op.TargetMemberSam) on $TargetServer",'Add direct membership')){continue}
            if(!$writer){
                $writer=Open-NewJournal $JournalPath
                Write-JournalEvent $writer ([ordered]@{Event='Header';Schema=2;RunId=[guid]::NewGuid().ToString();PlanId=$plan.Id;PlanHash=(Get-FileHash -LiteralPath $PlanPath -Algorithm SHA256).Hash;DomainGuid=$plan.TargetDomainGuid;Server=$TargetServer;Time=(Get-Date).ToUniversalTime().ToString('o')})
            }
            $live=Assert-LiveOperation $op $TargetServer
            if($live.Member.DistinguishedName -in @($live.Group.member)){
                Write-JournalEvent $writer ([ordered]@{Event='SkippedAlreadyPresent';Id=$op.Id});continue
            }
            if($op.MemberType -eq 'group' -and (Test-LiveGroupPath $op.TargetMemberGuid $op.TargetGroupGuid $TargetServer $base)){throw "Would create a cycle: $($op.Id)"}
            # Write-ahead intent persists even if the process dies after the AD write.
            Write-JournalEvent $writer ([ordered]@{Event='Intent';Id=$op.Id;GroupGuid=$op.TargetGroupGuid;MemberGuid=$op.TargetMemberGuid;GroupDN=$live.Group.DistinguishedName;MemberDN=$live.Member.DistinguishedName;Time=(Get-Date).ToUniversalTime().ToString('o')})
            try{
                Add-ADGroupMember -Identity $op.TargetGroupGuid -Members $op.TargetMemberGuid -Server $TargetServer -DisablePermissiveModify -Confirm:$false -ErrorAction Stop
            }
            catch{
                Write-JournalEvent $writer ([ordered]@{Event='Uncertain';Id=$op.Id;Error=$_.Exception.Message})
                throw # Fail closed. A transport error can follow an actual server-side write.
            }
            # Record successful AD write before post-check so it can be rolled back.
            Write-JournalEvent $writer ([ordered]@{Event='Added';Id=$op.Id;GroupGuid=$op.TargetGroupGuid;MemberGuid=$op.TargetMemberGuid;Time=(Get-Date).ToUniversalTime().ToString('o')})
            $after=Get-ADGroup -Identity $op.TargetGroupGuid -Server $TargetServer -Properties member -ErrorAction Stop
            if($live.Member.DistinguishedName -notin @($after.member)){throw "Post-check failed: $($op.Id). Inspect journal."}
            Write-JournalEvent $writer ([ordered]@{Event='Verified';Id=$op.Id})
            [pscustomobject]@{Id=$op.Id;Group=$op.TargetGroupSam;Member=$op.TargetMemberSam;Status='AddedAndVerified'}
        }
    }
    finally{if($writer){$writer.Dispose()}}
}

function Undo-ADGRepair {
    [CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$JournalPath,[Parameter(Mandatory)][string]$TargetServer,[Parameter(Mandatory)][string]$RollbackJournalPath,[switch]$Apply)
    $ErrorActionPreference='Stop'
    $events=@(Get-Content -LiteralPath $JournalPath | Where-Object {$_} | ForEach-Object {$_ | ConvertFrom-Json})
    if(!$events.Count -or $events[0].Event -ne 'Header' -or $events[0].Schema -ne 2){throw 'Invalid journal.'}
    $header=$events[0]
    $added=@($events | Where-Object Event -eq 'Added')
    $completed=@($added | ForEach-Object { $_.Id })
    $pending=@($events | Where-Object { $_.Event -eq 'Intent' -and $_.Id -notin $completed })
    if($pending.Count){Write-Warning "$($pending.Count) uncertain intents require manual reconciliation; they will NOT be removed automatically."}
    [array]::Reverse($added)
    if(!$Apply){$added | Select-Object Id,GroupGuid,MemberGuid;return}
    Import-Module ActiveDirectory -ErrorAction Stop
    if([string](Get-ADDomain -Server $TargetServer).ObjectGUID -ne $header.DomainGuid){throw 'Wrong rollback domain.'}
    if(!(Get-Command Remove-ADGroupMember).Parameters.ContainsKey('DisablePermissiveModify')){throw 'AD module must support DisablePermissiveModify.'}
    $writer=$null
    try{
        foreach($e in $added){
            $g=Get-ADGroup -Identity $e.GroupGuid -Server $TargetServer -Properties member -ErrorAction Stop
            $m=Get-ADObject -Identity $e.MemberGuid -Server $TargetServer -ErrorAction Stop
            if($m.DistinguishedName -notin @($g.member)){continue}
            if(!$PSCmdlet.ShouldProcess("$($e.GroupGuid) <- $($e.MemberGuid)",'Remove membership recorded as Added')){continue}
            if(!$writer){$writer=Open-NewJournal $RollbackJournalPath;Write-JournalEvent $writer ([ordered]@{Event='RollbackHeader';OriginalJournalHash=(Get-FileHash -LiteralPath $JournalPath -Algorithm SHA256).Hash;DomainGuid=$header.DomainGuid;Time=(Get-Date).ToUniversalTime().ToString('o')})}
            Write-JournalEvent $writer ([ordered]@{Event='RemoveIntent';Id=$e.Id;GroupGuid=$e.GroupGuid;MemberGuid=$e.MemberGuid})
            Remove-ADGroupMember -Identity $e.GroupGuid -Members $e.MemberGuid -Server $TargetServer -DisablePermissiveModify -Confirm:$false -ErrorAction Stop
            Write-JournalEvent $writer ([ordered]@{Event='Removed';Id=$e.Id;GroupGuid=$e.GroupGuid;MemberGuid=$e.MemberGuid})
            $check=Get-ADGroup -Identity $e.GroupGuid -Server $TargetServer -Properties member -ErrorAction Stop
            if($m.DistinguishedName -in @($check.member)){throw 'Rollback verification failed.'}
            [pscustomobject]@{Id=$e.Id;Status='RemovedAndVerified'}
        }
    }
    finally{if($writer){$writer.Dispose()}}
}
Export-ModuleMember -Function Export-ADGSnapshot,New-ADGRepairPlan,Invoke-ADGRepair,Undo-ADGRepair
