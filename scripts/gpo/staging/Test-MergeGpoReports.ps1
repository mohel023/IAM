$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('gpo-merge-'+[guid]::NewGuid().ToString());[void][IO.Directory]::CreateDirectory($root)
$a=[guid]::NewGuid().ToString();$b=[guid]::NewGuid().ToString();$c=[guid]::NewGuid().ToString();$d=[guid]::NewGuid().ToString();$t=[guid]::NewGuid().ToString()
function Row($id,$name,$status,$detail='') {[pscustomobject]@{SourceGpoId=$id;Name=$name;TargetGpoId=$t;Status=$status;Stage=if($status -eq 'Error'){'VerifyContent'}else{'Complete'};Detail=$detail}}
try{
 $one=Join-Path $root 'ImportNew-first-apply.csv'
 $initial=@((Row $a 'A' 'Error' 'old failure'),(Row $b 'B' 'Error' 'still fails'),(Row $c 'C' 'Ready'),(Row $d 'D' 'ImportedReviewRequired' 'review values'))
 $initial[0].TargetGpoId=[guid]::NewGuid().ToString()
 $initial | Export-Csv $one -NoTypeInformation
 (Get-Item $one).LastWriteTimeUtc=[datetime]'2026-01-01T10:00:00Z'
 $two=Join-Path $root 'ImportNew-second-apply.csv'
 @((Row $a 'A' 'ImportedVerifiedStructure'),(Row $b 'B' 'Ready')) | Export-Csv $two -NoTypeInformation
 (Get-Item $two).LastWriteTimeUtc=[datetime]'2026-01-01T11:00:00Z'
 $dup=Join-Path $root 'ImportNew-first-apply.errors.csv';@((Row $b 'B' 'Error' 'still fails')) | Export-Csv $dup -NoTypeInformation
 (Get-Item $dup).LastWriteTimeUtc=[datetime]'2026-01-01T10:01:00Z'
 $out=Join-Path $root 'bilan.csv'
 & (Join-Path $PSScriptRoot 'Merge-GpoReports.ps1') -Root $root -OutputPath $out
 $r=@(Import-Csv $out)
 if($r.Count -ne 4){throw 'Duplicate rows counted'}
 if(($r | Where-Object Name -eq 'A').Statut -ne 'ImportedVerifiedStructure'){throw 'Resolved error not replaced by success'}
 if(($r | Where-Object Name -eq 'B').Statut -ne 'Error'){throw 'Ready masked previous execution error'}
 if($r[0].TotalImportesSignales -ne '2' -or $r[0].TotalInterventions -ne '2' -or $r[0].TotalNonTraites -ne '1'){throw 'Totals incorrect'}
 Write-Host 'PASS: four GPOs deduplicated; resolved error, pending retry, review and counters verified'
}
finally{Remove-Item $root -Recurse -Force}
