#requires -Modules ActiveDirectory
<#
Lecture seule AD. Comparaison par sAMAccountName conserve entre domaines.
SIDHistory source -> cible controle aussi les renommages et correspondances multiples.
Les coincidences mail/employeeID sont des indices, pas des preuves de doublon.
Utiliser exactement le perimetre source Quest et les OU cibles correspondantes.
#>
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$SourceDC,
 [Parameter(Mandatory)][string]$TargetDC,
 [Parameter(Mandatory)][string[]]$SourceOU,
 [Parameter(Mandatory)][string[]]$TargetOU,
 [string]$SourceLDAPFilter = '(&(objectCategory=person)(objectClass=user)(extensionAttribute12=MIGRATION_SCOPE))',
 [string]$TargetLDAPFilter = '(&(objectCategory=person)(objectClass=user))',
 [PSCredential]$SourceCredential,
 [PSCredential]$TargetCredential,
 [string]$OutputPath = (Join-Path $PWD ('QuestCompare_' + (Get-Date -Format 'yyyyMMdd_HHmmss')))
)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory
function Read-Users($Server, $Bases, $Filter, $Credential) {
 $params = @{Server=$Server; LDAPFilter=$Filter; SearchScope='Subtree';
 Properties=@('mail','employeeID','SIDHistory','whenCreated','DisplayName','UserPrincipalName')}
 if ($Credential) { $params.Credential = $Credential }
 # Deduplicate overlapping search bases by objectGUID.
 @($Bases | ForEach-Object { Get-ADUser @params -SearchBase $_ } |
 Sort-Object -Property ObjectGUID -Unique)
}
function Normalize($Value) { ([string]$Value).Trim().ToLowerInvariant() }
function Add-Index($Index, $Key, $User) {
 $k = Normalize $Key
 if ($k) { if (-not $Index.ContainsKey($k)) { $Index[$k] = @() }; $Index[$k] += $User }
}
function Row($User) {
 [pscustomobject]@{SamAccountName=$User.SamAccountName; DisplayName=$User.DisplayName;
 UPN=$User.UserPrincipalName; Mail=$User.mail; EmployeeID=$User.employeeID;
 Enabled=$User.Enabled; WhenCreated=$User.whenCreated; SID=[string]$User.SID;
 SIDHistory=(@($User.SIDHistory | ForEach-Object { [string]$_ }) -join ';');
 ObjectGUID=[string]$User.ObjectGUID; DN=$User.DistinguishedName}
}
$source = @(Read-Users $SourceDC $SourceOU $SourceLDAPFilter $SourceCredential)
$target = @(Read-Users $TargetDC $TargetOU $TargetLDAPFilter $TargetCredential)
if (-not $source.Count -or -not $target.Count) { throw 'Perimetre source ou cible vide : verifier acces, OU et filtres.' }
$samIndex = @{}; $historyIndex = @{}
foreach ($t in $target) {
 Add-Index $samIndex $t.SamAccountName $t
 foreach ($sid in $t.SIDHistory) { Add-Index $historyIndex ([string]$sid) $t }
}
$matchedTargets = @{}
$mapping = @(foreach ($s in $source) {
 $bySam = @($samIndex[(Normalize $s.SamAccountName)] | Where-Object { $null -ne $_ })
 $bySID = @($historyIndex[(Normalize ([string]$s.SID))] | Where-Object { $null -ne $_ })
 $hits = @(@($bySam) + @($bySID) | Sort-Object ObjectGUID -Unique)
 foreach ($t in $hits) { $matchedTargets[[string]$t.ObjectGUID] = $true }
 $status = if ($hits.Count -eq 0) {'MissingInTarget'} elseif ($hits.Count -gt 1) {'MultipleCandidates'} else {'Matched'}
 [pscustomobject]@{SourceSam=$s.SamAccountName; SourceDN=$s.DistinguishedName;
 Status=$status; TargetCount=$hits.Count;
 TargetSam=($hits.SamAccountName -join ';'); TargetDN=($hits.DistinguishedName -join ';');
 SamMatches=$bySam.Count; SIDHistoryMatches=$bySID.Count}
})
$extra = @($target | Where-Object { -not $matchedTargets.ContainsKey([string]$_.ObjectGUID) })
# Target accounts sharing nonempty identity attributes; these require manual review.
$duplicates = @(foreach ($attribute in @('mail','employeeID','UserPrincipalName')) {
 $index = @{}
 foreach ($t in $target) { Add-Index $index $t.$attribute $t }
 foreach ($key in $index.Keys) {
  if ($index[$key].Count -gt 1) {
   foreach ($t in $index[$key]) {
    [pscustomobject]@{Attribute=$attribute; Value=$key; Sam=$t.SamAccountName;
     DN=$t.DistinguishedName; WhenCreated=$t.whenCreated}
   }
  }
 }
})
# Evidence linking an unmatched target account to a source user by mail/employeeID.
$clues = @(foreach ($t in $extra) {
 foreach ($s in $source) {
  foreach ($a in @('mail','employeeID')) {
   if ((Normalize $t.$a) -and (Normalize $t.$a) -eq (Normalize $s.$a)) {
    [pscustomobject]@{TargetSam=$t.SamAccountName; TargetDN=$t.DistinguishedName;
     SourceSam=$s.SamAccountName; SourceDN=$s.DistinguishedName; Attribute=$a; Value=$t.$a}
   }
  }
 }
})
New-Item -ItemType Directory -Path $OutputPath -ErrorAction Stop | Out-Null
function Export-Report($Rows, $Name, $Columns) {
 $path = Join-Path $OutputPath $Name
 if (@($Rows).Count) { $Rows | Export-Csv $path -NoTypeInformation -Encoding UTF8 -Delimiter ';' }
 else { Set-Content $path -Value ($Columns -join ';') -Encoding UTF8 }
}
Export-Report @($source | ForEach-Object { Row $_ }) '01_Source.csv' @('SamAccountName','DN')
Export-Report @($target | ForEach-Object { Row $_ }) '02_Target.csv' @('SamAccountName','DN')
Export-Report $mapping '03_Mapping.csv' @('SourceSam','SourceDN','Status','TargetCount','TargetSam','TargetDN','SamMatches','SIDHistoryMatches')
Export-Report @($extra | ForEach-Object { Row $_ }) '04_TargetOnly.csv' @('SamAccountName','DN')
Export-Report $duplicates '05_PotentialDuplicates.csv' @('Attribute','Value','Sam','DN','WhenCreated')
Export-Report $clues '06_TargetOnlyClues.csv' @('TargetSam','TargetDN','SourceSam','SourceDN','Attribute','Value')
$summary = [pscustomobject]@{Source=$source.Count; Target=$target.Count; Difference=($target.Count-$source.Count);
 Missing=@($mapping | Where-Object Status -eq 'MissingInTarget').Count;
 MultipleCandidates=@($mapping | Where-Object Status -eq 'MultipleCandidates').Count;
 TargetOnly=$extra.Count; OutputPath=$OutputPath}
$summary | ConvertTo-Json | Set-Content (Join-Path $OutputPath 'Summary.json') -Encoding UTF8
$extra | Select-Object SamAccountName,DisplayName,mail,whenCreated,DistinguishedName | Format-Table -AutoSize
$summary | Format-List
