#Requires -Version 5.1
[CmdletBinding()]
param(
 [string]$OneDriveCsv='C:\Migration\Onedrive_users.csv',
 [string]$AdCsv='C:\Migration\AD-Cible-BSS.csv',
 [string]$OutputDirectory='C:\Migration',
 [char]$OneDriveDelimiter=',',
 [char]$AdDelimiter=','
)
$ErrorActionPreference='Stop'
function ReadList($path,$delimiter){
 $rows=@(Import-Csv -LiteralPath $path -Delimiter $delimiter -Encoding UTF8)
 if(!$rows.Count){throw "Empty input: $path"}
 if($rows[0].PSObject.Properties.Name -notcontains 'SamAccountName'){throw "Missing SamAccountName: $path (check delimiter)."}
 return $rows
}
function Cell($row,$name){
 if($row.PSObject.Properties.Name -contains $name){return [string]$row.$name}
 return ''
}
$od=@(ReadList $OneDriveCsv $OneDriveDelimiter)
$ad=@(ReadList $AdCsv $AdDelimiter)
$maps=@{OneDrive=@{};AD=@{}}
$invalid=New-Object 'System.Collections.Generic.List[object]'
foreach($side in @('OneDrive','AD')){
 $list=if($side -eq 'OneDrive'){$od}else{$ad}
 $number=1
 foreach($row in $list){
  $number++
  $key=(Cell $row 'SamAccountName').Trim().ToLowerInvariant()
  if(!$key){
   $invalid.Add([pscustomobject]@{Statut='CleVide';SamAccountName='';NbLignesOneDrive=if($side -eq 'OneDrive'){1}else{0};NbLignesAD=if($side -eq 'AD'){1}else{0};NomOneDrive=if($side -eq 'OneDrive'){Cell $row 'Name'}else{''};UPNOneDrive=if($side -eq 'OneDrive'){Cell $row 'UserPrincipalName'}else{''};NomAD=if($side -eq 'AD'){Cell $row 'Name'}else{''};UPNAD=if($side -eq 'AD'){Cell $row 'UserPrincipalName'}else{''};Detail="Input $side, CSV record $number"})
   continue
  }
  if(!$maps[$side].ContainsKey($key)){$maps[$side][$key]=@()}
  $maps[$side][$key]+=$row
 }
}
$result=@(foreach($key in @(@($maps.OneDrive.Keys)+@($maps.AD.Keys)|Sort-Object -Unique)){
 $left=@();$right=@()
 if($maps.OneDrive.ContainsKey($key)){$left=@($maps.OneDrive[$key])}
 if($maps.AD.ContainsKey($key)){$right=@($maps.AD[$key])}
 $status=if($left.Count -gt 1 -or $right.Count -gt 1){'DoublonAExaminer'}elseif($left.Count -and $right.Count){'PresentDesDeuxCotes'}elseif($left.Count){'OneDriveSansADMarque'}else{'ADMarqueSansOneDrive'}
 [pscustomobject]@{
  Statut=$status;SamAccountName=$key;NbLignesOneDrive=$left.Count;NbLignesAD=$right.Count
  NomOneDrive=(@($left|ForEach-Object {Cell $_ 'Name'}|Sort-Object -Unique)-join ' | ')
  UPNOneDrive=(@($left|ForEach-Object {Cell $_ 'UserPrincipalName'}|Sort-Object -Unique)-join ' | ')
  NomAD=(@($right|ForEach-Object {Cell $_ 'Name'}|Sort-Object -Unique)-join ' | ')
  UPNAD=(@($right|ForEach-Object {Cell $_ 'UserPrincipalName'}|Sort-Object -Unique)-join ' | ')
  Detail=if($status -eq 'DoublonAExaminer'){'Duplicate key: no automatic identity conclusion.'}else{''}
 }
})
$result+=@($invalid.ToArray())
[void][IO.Directory]::CreateDirectory([IO.Path]::GetFullPath($OutputDirectory))
$report=Join-Path $OutputDirectory ('Delta-OneDrive-AD-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N')+'.csv')
$result|Sort-Object Statut,SamAccountName|Export-Csv -LiteralPath $report -NoTypeInformation -Encoding UTF8
[pscustomobject]@{LignesOneDrive=$od.Count;LignesAD=$ad.Count;ClesOneDriveUniques=$maps.OneDrive.Count;ClesADUniques=$maps.AD.Count;EcartClesNet=($maps.OneDrive.Count-$maps.AD.Count);Rapport=$report}|Format-List
$result|Group-Object Statut|Select-Object Count,Name|Format-Table -AutoSize
