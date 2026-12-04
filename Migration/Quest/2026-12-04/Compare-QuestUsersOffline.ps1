<# Aucune connexion AD, aucun module AD requis. Comparaison CSV uniquement.
Hypothese: sAMAccountName conserve; SIDHistory permet aussi certains renommages.
Une correspondance est un candidat, pas une preuve de migration Quest reussie.
#>
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$SourceCsv,
 [Parameter(Mandatory)][string]$TargetCsv,
 [string]$OutputPath = (Join-Path $PWD ('QuestOffline_' + (Get-Date -Format 'yyyyMMdd_HHmmss')))
)
$ErrorActionPreference = 'Stop'
function N($v) { ([string]$v).Trim().ToLowerInvariant() }
function Add($index,$key,$u) {
 $k=N $key
 if ($k) { if (-not $index.ContainsKey($k)) { $index[$k]=@() }; $index[$k]+=$u }
}
function Read-Export($path) {
 $rows=@(Import-Csv -LiteralPath $path -Delimiter ';' -Encoding UTF8)
 if (-not $rows.Count) { throw "Export vide: $path" }
 foreach ($c in @('SamAccountName','SID','SIDHistory','ObjectGUID','DN','Mail','EmployeeID','UPN')) {
  if ($rows[0].PSObject.Properties.Name -notcontains $c) { throw "Colonne absente: $c dans $path" }
 }
 if (@($rows | Where-Object { -not $_.ObjectGUID }).Count) { throw "ObjectGUID vide: $path" }
 if (@($rows | Group-Object ObjectGUID | Where-Object Count -gt 1).Count) { throw "ObjectGUID repete dans $path : utiliser un export sans doublons de lignes." }
 return $rows
}
$s=@(Read-Export $SourceCsv); $t=@(Read-Export $TargetCsv)
$sam=@{}; $hist=@{}; $used=@{}
foreach ($u in $t) {
 Add $sam $u.SamAccountName $u
 foreach ($sid in ($u.SIDHistory -split ';')) { Add $hist $sid $u }
}
$mapping=@(foreach ($u in $s) {
 $a=@($sam[(N $u.SamAccountName)] | Where-Object { $null -ne $_ })
 $b=@($hist[(N $u.SID)] | Where-Object { $null -ne $_ })
 $hits=@(@($a)+@($b) | Sort-Object ObjectGUID -Unique)
 foreach ($h in $hits) { $used[$h.ObjectGUID]=$true }
 $status=if ($hits.Count -eq 0) {'MissingInTarget'} elseif ($hits.Count -gt 1) {'MultipleCandidates'} else {'Matched'}
 [pscustomobject]@{SourceSam=$u.SamAccountName; SourceDN=$u.DN; Status=$status;
 TargetCount=$hits.Count; TargetSam=($hits.SamAccountName -join ';');
 TargetDN=($hits.DN -join ';'); SamMatches=$a.Count; SIDHistoryMatches=$b.Count}
})
$extra=@($t | Where-Object { -not $used.ContainsKey($_.ObjectGUID) })
$dup=@(foreach ($attr in @('Mail','EmployeeID','UPN')) {
 $idx=@{}; foreach ($u in $t) { Add $idx $u.$attr $u }
 foreach ($key in $idx.Keys) {
  if ($idx[$key].Count -gt 1) {
   foreach ($u in $idx[$key]) {
    [pscustomobject]@{Attribute=$attr; Value=$key; TargetSam=$u.SamAccountName; TargetDN=$u.DN; WhenCreated=$u.WhenCreated}
   }
  }
 }
})
$clues=@(foreach ($u in $extra) {
 foreach ($v in $s) {
  foreach ($attr in @('Mail','EmployeeID')) {
   if ((N $u.$attr) -and (N $u.$attr) -eq (N $v.$attr)) {
    [pscustomobject]@{TargetSam=$u.SamAccountName; TargetDN=$u.DN;
     SourceSam=$v.SamAccountName; SourceDN=$v.DN; Attribute=$attr; Value=$u.$attr}
   }
  }
 }
})
New-Item -ItemType Directory -Path $OutputPath -ErrorAction Stop | Out-Null
function Save($rows,$name,$columns) {
 $path=Join-Path $OutputPath $name
 if (@($rows).Count) { $rows | Export-Csv -LiteralPath $path -NoTypeInformation -Encoding UTF8 -Delimiter ';' }
 else { Set-Content -LiteralPath $path -Value ($columns -join ';') -Encoding UTF8 }
}
Save $mapping '01_Mapping.csv' @('SourceSam','SourceDN','Status','TargetCount','TargetSam','TargetDN','SamMatches','SIDHistoryMatches')
Save $extra '02_TargetOnly.csv' @('SamAccountName','DisplayName','UPN','Mail','EmployeeID','Enabled','WhenCreated','SID','SIDHistory','ObjectGUID','DN')
Save $dup '03_PotentialDuplicates.csv' @('Attribute','Value','TargetSam','TargetDN','WhenCreated')
Save $clues '04_TargetOnlyClues.csv' @('TargetSam','TargetDN','SourceSam','SourceDN','Attribute','Value')
$summary=[pscustomobject]@{Source=$s.Count; Target=$t.Count; Difference=($t.Count-$s.Count);
 Missing=@($mapping | Where-Object Status -eq 'MissingInTarget').Count;
 MultipleCandidates=@($mapping | Where-Object Status -eq 'MultipleCandidates').Count;
 TargetOnly=$extra.Count; OutputPath=$OutputPath}
$summary | ConvertTo-Json | Set-Content (Join-Path $OutputPath 'Summary.json') -Encoding UTF8
$extra | Select-Object SamAccountName,DisplayName,Mail,WhenCreated,DN | Format-Table -AutoSize
$summary | Format-List
