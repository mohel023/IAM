#Requires -Version 5.1
# Read-only CSV comparison; no AD or Graph connection.
[CmdletBinding()]
param(
 [string]$DeltaCsv='C:\Migration\delta-ad-source.csv',
 [string]$NoLicenseFile='C:\Migration\NON_Licence_onedrive.csv',
 [char]$DeltaDelimiter=';',
 [string]$OutputPath
)
$ErrorActionPreference='Stop'
$delta=@(Import-Csv -LiteralPath $DeltaCsv -Delimiter $DeltaDelimiter -Encoding UTF8)
if(!$delta.Count){throw 'Delta CSV is empty.'}
foreach($column in 'NbLignesAD','UPNOneDrive'){
 if($delta[0].PSObject.Properties.Name -notcontains $column){throw "Missing column: $column. Check delimiter/header."}
}
$sansLicence=@{}
foreach($line in Get-Content -LiteralPath $NoLicenseFile -Encoding UTF8){
 $upn=([string]$line).Trim().Trim('"').Trim()
 if(!$upn){continue}
 if($upn -notmatch '^[^\s@;,"]+@[^\s@;,"]+$'){throw 'No-license input must have one UPN per line, without a header.'}
 $sansLicence[$upn]=$true
}
if(!$sansLicence.Count){throw 'No UPN found in no-license file.'}
$resultat=@(
 $delta | Where-Object { ([string]$_.NbLignesAD).Trim() -eq '0' } |
 Select-Object SamAccountName,NomOneDrive,UPNOneDrive,
  @{Name='ComparaisonLicence';Expression={
   $upn=([string]$_.UPNOneDrive).Trim()
   if(!$upn){'UPN vide'}
   elseif($sansLicence.ContainsKey($upn)){'Present dans liste sans licence'}
   else{'Absent de la liste sans licence'}
  }}
)
if(!$resultat.Count){throw 'No rows with NbLignesAD = 0; no report written.'}
if(!$OutputPath){
 $OutputPath=Join-Path (Split-Path ([IO.Path]::GetFullPath($DeltaCsv)) -Parent) ('Comparaison-AD-Licence-{0}.csv' -f ([guid]::NewGuid().ToString('N')))
}
if(Test-Path -LiteralPath $OutputPath){throw 'Output already exists; choose a different OutputPath.'}
$resultat | Export-Csv -LiteralPath $OutputPath -Delimiter ';' -NoTypeInformation -Encoding UTF8 -NoClobber
Write-Host "Rapport : $OutputPath"
Write-Host "Lignes delta selectionnees : $($resultat.Count); UPN uniques liste sans licence : $($sansLicence.Count)"
$resultat | Group-Object ComparaisonLicence | Select-Object Count,Name | Format-Table -AutoSize
