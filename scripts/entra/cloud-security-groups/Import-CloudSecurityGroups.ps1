#Requires -Version 5.1
<#
.SYNOPSIS
Create assigned cloud security groups and restore direct user memberships from CSV.
.NOTES
Preview by default. No deletion, no tenant switching, no modification of existing group settings.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='Medium')]
param(
 [Parameter(Mandatory)][string]$GroupsCsv,
 [Parameter(Mandatory)][string]$MembershipsCsv,
 [Parameter(Mandatory)][string]$TenantId,
 [Parameter(Mandatory)][string]$SourceUpnSuffix,
 [Parameter(Mandatory)][string]$TargetUpnSuffix,
 [Parameter(Mandatory)][string]$StatePath,
 [string]$ReportDirectory='.',
 [char]$GroupsDelimiter=';',
 [char]$MembershipsDelimiter=';',
 [string]$MembershipTypeColumn='membershipType',
 [switch]$ReuseExistingGroups,
 [switch]$Apply
)
$ErrorActionPreference='Stop'
function Cell($row,[string]$name) {
 if($row.PSObject.Properties.Name -contains $name){return ([string]$row.$name).Trim()}
 return ''
}
function IsFalse([string]$value,[switch]$AllowEmpty) {
 return ($value -in @('false','faux','0') -or ($AllowEmpty -and [string]::IsNullOrWhiteSpace($value)))
}
function Eligible($row) {
 return ((Cell $row 'groupType') -eq 'Security' -and (Cell $row 'source') -eq 'Cloud' -and
 (Cell $row $MembershipTypeColumn) -eq 'assigned' -and (IsFalse (Cell $row 'mailEnabled')) -and
 (IsFalse (Cell $row 'onPremisesSyncEnabled') -AllowEmpty))
}
function TargetUpn([string]$upn) {
 $parts=$upn.Trim().Split('@')
 if($parts.Count -ne 2 -or !$parts[0]){throw "Invalid source UPN: $upn"}
 if($parts[1] -ine $SourceUpnSuffix){throw "Unexpected UPN suffix: $upn"}
 return $parts[0]+'@'+$TargetUpnSuffix
}
function ReadRows([string]$path,[char]$delimiter,[string[]]$columns) {
 $rows=@(Import-Csv -LiteralPath $path -Delimiter $delimiter -Encoding UTF8)
 if(!$rows.Count){throw "Empty CSV: $path"}
 foreach($c in $columns){if($rows[0].PSObject.Properties.Name -notcontains $c){throw "Missing column '$c' in $path (check delimiter/header)."}}
 return $rows
}
function Graph([string]$method,[string]$uri,$body=$null) {
 $p=@{Method=$method;Uri=$uri;OutputType='PSObject';ErrorAction='Stop'}
 if($null -ne $body){$p.Body=($body|ConvertTo-Json -Depth 10 -Compress);$p.ContentType='application/json'}
 # Do not retry POST automatically: an ambiguous response can follow a successful server write.
 return Invoke-MgGraphRequest @p
}
function GetAll([string]$uri) {
 do {
  $page=Graph 'GET' $uri
  foreach($item in @($page.value)){$item}
  $uri=[string]$page.'@odata.nextLink'
 } while($uri)
}
function SafeGroup($g,[string]$name) {
 if($g.displayName -cne $name -or $g.securityEnabled -ne $true -or $g.mailEnabled -ne $false -or
 $g.onPremisesSyncEnabled -eq $true -or @($g.groupTypes).Count -ne 0 -or $g.isAssignableToRole -eq $true){
  throw 'Existing target group is incompatible (name/type/sync/dynamic/role-assignable).'
 }
}
function SaveState {
 $temp=$StatePath+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
 $state | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temp -Encoding UTF8
 Move-Item -LiteralPath $temp -Destination $StatePath -Force
}
function Record([string]$kind,[string]$sourceId,[string]$name,[string]$upn,[string]$targetId,[string]$status,[string]$detail) {
 $r=[pscustomobject]@{TimeUtc=[datetime]::UtcNow.ToString('o');Kind=$kind;SourceGroupId=$sourceId;GroupName=$name;TargetGroupId=$targetId;TargetUserUPN=$upn;Status=$status;Detail=$detail}
 # Incremental write: a report-write failure stops the run, including inside catch blocks.
 $r | Export-Csv -LiteralPath $report -Append -NoTypeInformation -Encoding UTF8
 $counts[$status]=1+$counts[$status]
}
$SourceUpnSuffix=$SourceUpnSuffix.Trim().TrimStart('@')
$TargetUpnSuffix=$TargetUpnSuffix.Trim().TrimStart('@')
if(!$SourceUpnSuffix -or !$TargetUpnSuffix){throw 'UPN suffixes cannot be empty.'}
$groups=@(ReadRows $GroupsCsv $GroupsDelimiter @('id','displayName','groupType','source','mailEnabled','onPremisesSyncEnabled',$MembershipTypeColumn))
$members=@(ReadRows $MembershipsCsv $MembershipsDelimiter @('User UPN','Group ID','Group name','Group type'))
$ctx=Get-MgContext
if(!$ctx -or $ctx.TenantId -ine $TenantId){throw 'Connect to the target tenant first. TenantId must be its GUID, identical to Get-MgContext.'}
$StatePath=[IO.Path]::GetFullPath($StatePath)
$state=[pscustomobject]@{Schema=1;TenantId=$TenantId;Mappings=@()}
if(Test-Path -LiteralPath $StatePath){
 $state=Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
 if($state.Schema -ne 1 -or $state.TenantId -ine $TenantId){throw 'State file schema/tenant mismatch.'}
}
foreach($id in @($state.Mappings|Group-Object SourceGroupId)){if($id.Count -gt 1){throw 'Duplicate source ID in state file.'}}
$duplicateTargets=@($state.Mappings|Group-Object TargetGroupId|Where-Object Count -gt 1)
if($duplicateTargets.Count){throw 'Multiple source groups mapped to one target in state.'}
# A run lock prevents concurrent creation with the same state file.
$lock=$null
$report=$null
$counts=@{}
try {
 if(!(Test-Path -LiteralPath (Split-Path $StatePath -Parent))){throw 'State parent directory must already exist.'}
 $lock=[IO.File]::Open($StatePath+'.lock',[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
 [void][IO.Directory]::CreateDirectory([IO.Path]::GetFullPath($ReportDirectory))
 $report=Join-Path $ReportDirectory ('CloudGroups-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N')+'.csv')
 $selected=@{}
 $blocked=@{}
 $names=@{}
 foreach($g in $groups){
  $sid=Cell $g 'id';$name=Cell $g 'displayName'
  if(!(Eligible $g)){Record 'Group' $sid $name '' '' 'Excluded' 'Not an assigned non-mail-enabled cloud security group.';continue}
  try{$sid=([guid]$sid).ToString();if(!$name){throw 'Empty group name'}}
  catch{Record 'Group' $sid $name '' '' 'Error' $_.Exception.Message;continue}
  if($selected.ContainsKey($sid)){$blocked[$sid]=$true}
  $selected[$sid]=$g
  if(!$names.ContainsKey($name)){$names[$name]=@()}
  $names[$name]+=$sid
 }
 foreach($n in $names.Keys){if(@($names[$n]|Select-Object -Unique).Count -gt 1){foreach($sid in $names[$n]){$blocked[$sid]=$true}}}
 $links=@{}
 foreach($m in $members){
  $raw=Cell $m 'Group ID'
  try{$sid=([guid]$raw).ToString()}catch{Record 'Membership' $raw (Cell $m 'Group name') (Cell $m 'User UPN') '' 'Error' 'Invalid source group GUID.';continue}
  if(!$selected.ContainsKey($sid)){Record 'Membership' $sid (Cell $m 'Group name') (Cell $m 'User UPN') '' 'Excluded' 'Group not in eligible source inventory.';continue}
  if(!$links.ContainsKey($sid)){$links[$sid]=@()}
  $links[$sid]+=$m
 }
 $userCache=@{}
 $usedTargets=@{}
 foreach($sid in $selected.Keys){
  $g=$selected[$sid];$name=Cell $g 'displayName';$tid='';$resolved=$false;$future=$false
  if($blocked.ContainsKey($sid)){Record 'Group' $sid $name '' '' 'Error' 'Duplicate source ID or displayName in eligible CSV.';continue}
  try {
   $mapping=@($state.Mappings|Where-Object SourceGroupId -eq $sid)
   $select='id,displayName,securityEnabled,mailEnabled,groupTypes,onPremisesSyncEnabled,isAssignableToRole'
   if($mapping.Count){
    $tid=([guid]$mapping[0].TargetGroupId).ToString()
    $tg=Graph 'GET' ("https://graph.microsoft.com/v1.0/groups/"+$tid+'?$select='+$select)
    SafeGroup $tg $name
   } else {
    $escaped=$name.Replace("'","''")
    $filter=[uri]::EscapeDataString("displayName eq '$escaped'")
    $existing=@(GetAll ('https://graph.microsoft.com/v1.0/groups?$filter='+$filter+'&$select='+$select))
    if($existing.Count -gt 1){throw 'Ambiguous target displayName; no automatic reuse.'}
    if($existing.Count -eq 1){
     if(!$ReuseExistingGroups){throw 'Target name already exists. Review it, then use -ReuseExistingGroups to explicitly permit reuse.'}
     SafeGroup $existing[0] $name
     $tid=[string]$existing[0].id
     if(@($state.Mappings|Where-Object {$_.TargetGroupId -eq $tid -and $_.SourceGroupId -ne $sid}).Count){throw 'Target is already mapped to a different source group.'}
     if($Apply -and !$WhatIfPreference){$state.Mappings+= [pscustomobject]@{SourceGroupId=$sid;TargetGroupId=$tid;DisplayName=$name};SaveState}
    } elseif($Apply -and $PSCmdlet.ShouldProcess($name,'Create cloud assigned security group')){
     Record 'Group' $sid $name '' '' 'CreateIntent' 'A timeout after POST requires manual inspection before retry.'
     $body=@{displayName=$name;mailEnabled=$false;securityEnabled=$true;groupTypes=@();mailNickname=('mig'+$sid.Replace('-',''));description=('Migrated security group; source ID '+$sid)}
     $tg=Graph 'POST' 'https://graph.microsoft.com/v1.0/groups' $body
     if(!$tg.id){throw 'Create returned no ID. Inspect target before retry.'}
     $tid=[string]$tg.id
     $state.Mappings+=[pscustomobject]@{SourceGroupId=$sid;TargetGroupId=$tid;DisplayName=$name}
     try{SaveState}catch{throw "CRITICAL_STATE: created group $tid but failed to save mapping: $($_.Exception.Message)"}
     Record 'Group' $sid $name '' $tid 'Created' ''
    } else {
     $future=$true
     Record 'Group' $sid $name '' '' 'WouldCreate' ''
    }
   }
   if($tid){
    if($usedTargets.ContainsKey($tid) -and $usedTargets[$tid] -ne $sid){throw 'Target reused by multiple source IDs.'}
    $usedTargets[$tid]=$sid
    $resolved=$true
    Record 'Group' $sid $name '' $tid 'Resolved' ''
   }
  } catch {
   if($_.Exception.Message -like 'CRITICAL_STATE:*'){throw}
   Record 'Group' $sid $name '' $tid 'Error' $_.Exception.Message
   continue
  }
  $current=@{}
  if($resolved){
   try{foreach($member in @(GetAll ("https://graph.microsoft.com/v1.0/groups/"+$tid+'/members?$select=id'))){$current[[string]$member.id]=$true}}
   catch{Record 'Group' $sid $name '' $tid 'Error' ("Cannot read direct membership: "+$_.Exception.Message);continue}
  }
  $seen=@{}
  foreach($m in @($links[$sid])){
   if($null -eq $m){continue}
   $upn=''
   try {
    if((Cell $m 'Group name') -cne $name){throw 'Membership group name disagrees with source Group ID.'}
    if((Cell $m 'Group type') -notin @('Security','Security group')){throw 'Membership row is not a security group.'}
    $upn=TargetUpn (Cell $m 'User UPN')
    if($seen.ContainsKey($upn)){Record 'Membership' $sid $name $upn $tid 'DuplicateRow' '';continue}
    $seen[$upn]=$true
    if(!$userCache.ContainsKey($upn)){
     # Cache only successful lookups; transient errors remain retryable on next row.
     $user=Graph 'GET' ('https://graph.microsoft.com/v1.0/users/'+[uri]::EscapeDataString($upn)+'?$select=id,userPrincipalName,userType')
     if(!$user.id -or $user.userPrincipalName -ine $upn -or $user.userType -ne 'Member'){throw 'Target UPN not found as an exact Member user; no mail/displayName fallback.'}
     $userCache[$upn]=$user
    }
    $uid=[string]$userCache[$upn].id
    if($current.ContainsKey($uid)){Record 'Membership' $sid $name $upn $tid 'AlreadyMember' '';continue}
    if($future -or !$Apply){Record 'Membership' $sid $name $upn $tid 'WouldAdd' '';continue}
    if($PSCmdlet.ShouldProcess("$name <- $upn",'Add direct user membership')){
     Record 'Membership' $sid $name $upn $tid 'AddIntent' ''
     $null=Graph 'POST' ("https://graph.microsoft.com/v1.0/groups/"+$tid+'/members/$ref') @{'@odata.id'=("https://graph.microsoft.com/v1.0/directoryObjects/"+$uid)}
     # Verify direct membership by ID, never transitive.
     $null=Graph 'GET' ("https://graph.microsoft.com/v1.0/groups/"+$tid+'/members/'+$uid+'?$select=id')
     $current[$uid]=$true
     Record 'Membership' $sid $name $upn $tid 'AddedAndVerified' ''
    } else {Record 'Membership' $sid $name $upn $tid 'WouldAdd' ''}
   } catch {Record 'Membership' $sid $name $upn $tid 'Error' $_.Exception.Message}
  }
 }
 Write-Host "Report: $report"
 $counts.GetEnumerator()|Sort-Object Name|Select-Object @{N='Status';E={$_.Key}},Value
} finally {
 if($lock){$lock.Dispose()}
}

