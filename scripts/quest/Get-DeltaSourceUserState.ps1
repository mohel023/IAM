#Requires -Version 5.1
# Read-only source AD lookup; requires RSAT ActiveDirectory.
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$DeltaCsv,
 [Parameter(Mandatory)][string]$Server,
 [string]$OutputPath='C:\Migration\Delta-Etat-AD-Source.csv',
 [char]$Delimiter=',',
 [string]$StatusFilter
)
$ErrorActionPreference='Stop'
$rows=@(Import-Csv -LiteralPath $DeltaCsv -Delimiter $Delimiter -Encoding UTF8)
if(!$rows.Count){throw 'Input CSV is empty.'}
if($rows[0].PSObject.Properties.Name -notcontains 'SamAccountName'){throw 'Missing SamAccountName column; check delimiter.'}
if($StatusFilter){
 if($rows[0].PSObject.Properties.Name -notcontains 'Statut'){throw 'Missing Statut column required for StatusFilter.'}
 $rows=@($rows|Where-Object Statut -eq $StatusFilter)
}
if(!$rows.Count){throw 'No rows selected; no output written.'}
$keys=@($rows|ForEach-Object {([string]$_.SamAccountName).Trim()}|Where-Object {$_}|Sort-Object -Unique)
$empty=@($rows|Where-Object {[string]::IsNullOrWhiteSpace([string]$_.SamAccountName)}).Count
if(!$keys.Count){throw 'No nonempty SamAccountName found.'}
if(Test-Path -LiteralPath $OutputPath){throw 'Output already exists; choose a new OutputPath.'}
$parent=Split-Path ([IO.Path]::GetFullPath($OutputPath)) -Parent
if(!(Test-Path -LiteralPath $parent -PathType Container)){throw 'Output directory must already exist.'}
# A failed or partial AD query must never be reported as missing users.
$source=@(Get-ADUser -Server $Server -Filter * -Properties UserPrincipalName,extensionAttribute12 -ErrorAction Stop)
$index=@{}
foreach($u in $source){
 $key=([string]$u.SamAccountName).Trim()
 if($index.ContainsKey($key)){throw "Ambiguous source key: $key"}
 $index[$key]=$u
}
$result=@(foreach($sam in $keys){
 $u=$index[$sam]
 [pscustomobject]@{
  SamAccountName=$sam
  Etat=if($null -eq $u){'Absent'}elseif($u.Enabled){'Actif'}else{'Desactive'}
  Name=if($u){$u.Name}else{''}
  UserPrincipalName=if($u){$u.UserPrincipalName}else{''}
  DistinguishedName=if($u){$u.DistinguishedName}else{''}
  extensionAttribute12=if($u){$u.extensionAttribute12}else{''}
  ServeurInterroge=$Server
 }
})
$temp=Join-Path $parent ([IO.Path]::GetRandomFileName())
try{
 $result|Export-Csv -LiteralPath $temp -NoTypeInformation -Encoding UTF8
 Move-Item -LiteralPath $temp -Destination $OutputPath -ErrorAction Stop
}finally{if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp -Force}}
Write-Host "Report: $OutputPath"
Write-Host "Selected rows: $($rows.Count); unique SAM: $($keys.Count); empty SAM ignored: $empty"
$result|Group-Object Etat|Select-Object Count,Name|Format-Table -AutoSize
