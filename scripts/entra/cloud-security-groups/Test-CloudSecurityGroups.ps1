# Synthetic tests only: no Graph connection or production data.
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('cloud-groups-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$tenant='11111111-1111-1111-1111-111111111111'
$sid='22222222-2222-2222-2222-222222222222'
$tid='33333333-3333-3333-3333-333333333333'
$global:CloudTest_mockTarget=$tid
$global:CloudTest_created=$false
$global:CloudTest_added=@{}
$global:CloudTest_posts=0
$global:CloudTest_failUser=$false
function Get-MgContext {[pscustomobject]@{TenantId=$tenant}}
function Invoke-MgGraphRequest {
 param($Method,$Uri,$OutputType,$ErrorAction,$Body,$ContentType)
 if($Method -eq 'GET' -and $Uri -like '*groups`?*'){
  return [pscustomobject]@{value=@(if($global:CloudTest_created){[pscustomobject]@{id=$global:CloudTest_mockTarget;displayName='Example Security';securityEnabled=$true;mailEnabled=$false;groupTypes=@();onPremisesSyncEnabled=$null;isAssignableToRole=$false}})}
 }
 if($Method -eq 'POST' -and $Uri -eq 'https://graph.microsoft.com/v1.0/groups'){
  $b=$Body|ConvertFrom-Json
  if($b.mailEnabled -or !$b.securityEnabled -or @($b.groupTypes).Count){throw 'Bad group create payload'}
  $global:CloudTest_created=$true;$global:CloudTest_posts++
  return [pscustomobject]@{id=$global:CloudTest_mockTarget}
 }
 if($Method -eq 'GET' -and $Uri -like '*/users/*'){
  $name=[uri]::UnescapeDataString(($Uri -split '/users/')[1].Split('?')[0])
  if($name -eq 'missing@target.example'){throw 'Not found'}
  return [pscustomobject]@{id=$name;userPrincipalName=$name;userType='Member'}
 }
 if($Method -eq 'GET' -and $Uri -like '*/members`?*'){
  return [pscustomobject]@{value=@(foreach($id in $global:CloudTest_added.Keys){[pscustomobject]@{id=$id}})}
 }
 if($Method -eq 'POST' -and $Uri -like '*/members/$ref'){
  $uid=(($Body|ConvertFrom-Json).'@odata.id' -split '/')[-1]
  $global:CloudTest_added[$uid]=$true;$global:CloudTest_posts++
  return
 }
 if($Method -eq 'GET' -and $Uri -like '*/members/*'){return [pscustomobject]@{id='verified'}}
 if($Method -eq 'GET' -and $Uri -like ('*/groups/'+$global:CloudTest_mockTarget+'`?*')){
  return [pscustomobject]@{id=$global:CloudTest_mockTarget;displayName='Example Security';securityEnabled=$true;mailEnabled=$false;groupTypes=@();onPremisesSyncEnabled=$null;isAssignableToRole=$false}
 }
 throw "Unexpected Graph call $Method $Uri"
}
function Assert($condition,$message){if(!$condition){throw $message};$global:CloudTest_assertions++}
$global:CloudTest_assertions=0
try {
 $g=[pscustomobject]@{id=$sid;displayName='Example Security';groupType='Security';source='Cloud';membershipType='assigned';mailEnabled='FAUX';onPremisesSyncEnabled=''}
 $other=[pscustomobject]@{id=[guid]::NewGuid().ToString();displayName='Excluded M365';groupType='Microsoft 365';source='Cloud';membershipType='assigned';mailEnabled='VRAI';onPremisesSyncEnabled=''}
 $dynamic=[pscustomobject]@{id=[guid]::NewGuid().ToString();displayName='Excluded dynamic';groupType='Security';source='Cloud';membershipType='dynamic';mailEnabled='FAUX';onPremisesSyncEnabled=''}
 @($g,$other,$dynamic)|Export-Csv (Join-Path $root 'groups.csv') -Delimiter ';' -NoTypeInformation
 @(
 [pscustomobject]@{'User UPN'='first@source.example';'Group ID'=$sid;'Group name'='Example Security';'Group type'='Security group'}
 [pscustomobject]@{'User UPN'='missing@source.example';'Group ID'=$sid;'Group name'='Example Security';'Group type'='Security group'}
 [pscustomobject]@{'User UPN'='last@source.example';'Group ID'=$sid;'Group name'='Example Security';'Group type'='Security group'}
 [pscustomobject]@{'User UPN'='last@source.example';'Group ID'=$sid;'Group name'='Example Security';'Group type'='Security group'}
 )|Export-Csv (Join-Path $root 'members.csv') -Delimiter ';' -NoTypeInformation
 $p=@{GroupsCsv=(Join-Path $root 'groups.csv');MembershipsCsv=(Join-Path $root 'members.csv');TenantId=$tenant;SourceUpnSuffix='source.example';TargetUpnSuffix='target.example';StatePath=(Join-Path $root 'state.json');ReportDirectory=$root}
 $exe=Join-Path $PSScriptRoot 'Import-CloudSecurityGroups.ps1'
 & $exe @p|Out-Null
 Assert ($global:CloudTest_posts -eq 0) 'Preview wrote to Graph'
 Assert (!(Test-Path $p.StatePath)) 'Preview wrote persistent mappings'
 $rows=@(Import-Csv (Get-ChildItem $root -Filter 'CloudGroups*'|Sort-Object LastWriteTimeUtc|Select-Object -Last 1).FullName)
 Assert (@($rows|Where-Object Status -eq 'Excluded').Count -eq 2) 'Type filter failed'
 Assert (@($rows|Where-Object Status -eq 'WouldAdd').Count -eq 2) 'Preview UPN mapping failed'
 & $exe @p -Apply -Confirm:$false|Out-Null
 Assert ($global:CloudTest_posts -eq 3) 'Expected one group and two valid user writes'
 Assert ($global:CloudTest_added.ContainsKey('last@target.example')) 'Did not continue after missing user'
 $saved=Get-Content $p.StatePath -Raw|ConvertFrom-Json
 Assert ($saved.Mappings[0].TargetGroupId -eq $tid) 'State missing target ID'
 & $exe @p -Apply -Confirm:$false|Out-Null
 Assert ($global:CloudTest_posts -eq 3) 'Repeat run duplicated writes'
 $p.TenantId=[guid]::NewGuid().ToString()
 $rejected=$false
 try{& $exe @p|Out-Null}catch{$rejected=$true}
 Assert $rejected 'Wrong tenant was accepted'
 Write-Host "PASS: $global:CloudTest_assertions assertions (mock Graph; no live tenant)."
}finally{Remove-Item -LiteralPath $root -Recurse -Force; Remove-Variable -Name 'CloudTest_*' -Scope Global -ErrorAction SilentlyContinue}

