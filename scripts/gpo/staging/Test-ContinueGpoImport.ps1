# Launcher tests: runs a fake engine in a temporary directory, never AD.
$ErrorActionPreference='Stop'
$dir=Join-Path ([IO.Path]::GetTempPath()) ('gpo-launch-'+[guid]::NewGuid().ToString())
[void][IO.Directory]::CreateDirectory($dir)
Copy-Item (Join-Path $PSScriptRoot 'Continue-GpoImport.ps1') $dir
$fake=@'
[CmdletBinding(SupportsShouldProcess=$true)]
param($ExcelPath,$BackupPath,$TargetDomain,$TargetServer,$Mode,$OnlyName,$ReportPath,[switch]$Apply,[switch]$ContinueOnError)
if($Mode -ne 'ImportNew' -or !$ContinueOnError){throw 'Bad engine options'}
if($OnlyName.Count -ne 1 -or $OnlyName[0] -ne 'Remaining'){throw 'Launcher selected non-Ready rows'}
@([pscustomobject]@{Name='Remaining';Status=if($Apply){'ImportedVerifiedStructure'}else{'Preview'};SourceGpoId=[guid]::Empty}) | Export-Csv $ReportPath -NoTypeInformation
@([pscustomobject]@{Name='';Stage='';Detail=''}) | ConvertTo-Csv -NoTypeInformation | Select-Object -First 1 | Set-Content ([IO.Path]::ChangeExtension($ReportPath,'errors.csv'))
'@
$fake | Set-Content (Join-Path $dir 'Import-GpoStaging.ps1')
$source=Join-Path $dir 'ImportNew-initial-apply01.csv'
@(
 [pscustomobject]@{Name='Remaining';Status='Ready';SourceGpoId=[guid]::NewGuid()},
 [pscustomobject]@{Name='Failed';Status='Error';SourceGpoId=[guid]::NewGuid()},
 [pscustomobject]@{Name='Done';Status='ImportedVerifiedStructure';SourceGpoId=[guid]::NewGuid()}
) | Export-Csv $source -NoTypeInformation
$p=@{ExcelPath=(Join-Path $dir 'input.xlsx');BackupPath=$dir;TargetDomain='target.example';TargetServer='dc.target.example';Mode='Resume';PreviousReportPath='old';OnlyName='Wrong';Apply=$true}
try{
 & (Join-Path $dir 'Continue-GpoImport.ps1') -Settings $p -PreviousReportPath $source
 $preview=Get-ChildItem $dir -Filter 'ImportNew-suite-preview-*.csv' | Where-Object Name -NotLike '*.errors.csv'
 if((Import-Csv $preview.FullName).Status -ne 'Preview'){throw 'Default preview failed'}
 Write-Host 'PASS: default preview, Ready-only selection and inherited options cleaned'
 & (Join-Path $dir 'Continue-GpoImport.ps1') -Settings $p -PreviousReportPath $source -Apply -Confirm:$false
 $applied=Get-ChildItem $dir -Filter 'ImportNew-suite-apply-*.csv' | Where-Object Name -NotLike '*.errors.csv'
 if((Import-Csv $applied.FullName).Status -ne 'ImportedVerifiedStructure'){throw 'Apply not passed through'}
 Write-Host 'PASS: single-command apply delegates ContinueOnError and generates reports'
 $before=@(Get-ChildItem $dir -Filter 'ImportNew-suite-apply-*.csv').Count
 & (Join-Path $dir 'Continue-GpoImport.ps1') -Settings $p -PreviousReportPath $source -Apply -WhatIf
 if(@(Get-ChildItem $dir -Filter 'ImportNew-suite-apply-*.csv').Count -ne $before){throw 'WhatIf invoked engine'}
 Write-Host 'PASS: WhatIf does not invoke engine'
 if($p.Mode -ne 'Resume' -or !$p.ContainsKey('PreviousReportPath')){throw 'Caller settings mutated'}
 Write-Host 'PASS: original settings preserved'
}
finally{Remove-Item -LiteralPath $dir -Recurse -Force}
