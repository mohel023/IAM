#requires -Version 5.1
<#
.SYNOPSIS
Compare two separate group nesting audit folders without AD connectivity.
.DESCRIPTION
Matches unchanged sAMAccountName, ignores OU and domain DNs.
Checks direct membership edges, every recorded nested path, category and scope.
INCOMPLETE blocks OK even when the partial exports are identical.
Does not certify effective access. Do not compare renamed objects without a mapping.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SourceDirectory,
    [Parameter(Mandatory)][string]$DestinationDirectory,
    [Parameter(Mandatory)][string]$OutputDirectory
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Read-Audit([string]$Directory) {
    $manifest=Get-Content -LiteralPath (Join-Path $Directory 'Manifest.json') -Raw | ConvertFrom-Json
    if ($manifest.SchemaVersion -ne 1) {throw "Unsupported schema in $Directory"}
    $audit=@{}
    foreach ($name in @('Summary','Edges','Paths','Issues')) {
        $audit[$name]=@(Import-Csv -LiteralPath (Join-Path $Directory ($name+'.csv')))
    }
    if ($audit.Summary.Count -ne $manifest.RootCount) {throw "Root count does not match manifest in $Directory"}
    if ($audit.Summary.Count -eq 0) {throw "No roots in $Directory"}
    $audit.Manifest=$manifest
    return $audit
}
$source=Read-Audit $SourceDirectory
$target=Read-Audit $DestinationDirectory
if (Test-Path -LiteralPath $OutputDirectory) {
    if (@(Get-ChildItem -LiteralPath $OutputDirectory -Force).Count -gt 0) {throw 'Use an empty output directory.'}
}
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$results=New-Object 'System.Collections.Generic.List[object]'
$edgeDiff=New-Object 'System.Collections.Generic.List[object]'
$pathDiff=New-Object 'System.Collections.Generic.List[object]'
$sourceIndex=@{}
$targetIndex=@{}
foreach ($pair in @(@{Rows=$source.Summary;Index=$sourceIndex},@{Rows=$target.Summary;Index=$targetIndex})) {
    foreach ($row in $pair.Rows) {
        if ([string]::IsNullOrWhiteSpace($row.Root)) {throw 'Empty root identity'}
        if ($pair.Index.ContainsKey($row.Root)) {throw "Duplicate root: $($row.Root)"}
        $pair.Index[$row.Root]=$row
    }
}
foreach ($root in @($sourceIndex.Keys | Sort-Object)) {
    $s=$sourceIndex[$root]
    if (-not $targetIndex.ContainsKey($root)) {
        $results.Add([pscustomobject]@{
            Root=$root;SourceMaxDepth=$s.MaxGroupDepthObserved;TargetMaxDepth=''
            SourceOU=$s.RootOU;TargetOU='';MissingEdges='';ExtraEdges=''
            PathDifferences='';Status='ROOT_NOT_AUDITED_IN_TARGET'
        })
        continue
    }
    $t=$targetIndex[$root]
    $se=@{};$te=@{};$sp=@{};$tp=@{}
    foreach ($edge in @($source.Edges | Where-Object Root -eq $root)) {
        $k=(ConvertTo-Json -InputObject @($edge.ParentKey,$edge.MemberKey) -Compress).ToLowerInvariant()
        $se[$k]=$edge
    }
    foreach ($edge in @($target.Edges | Where-Object Root -eq $root)) {
        $k=(ConvertTo-Json -InputObject @($edge.ParentKey,$edge.MemberKey) -Compress).ToLowerInvariant()
        $te[$k]=$edge
    }
    foreach ($path in @($source.Paths | Where-Object Root -eq $root)) {
        $k=(ConvertTo-Json -InputObject @($path.PathKeys,$path.Category,$path.Scope) -Compress).ToLowerInvariant()
        $sp[$k]=$path
    }
    foreach ($path in @($target.Paths | Where-Object Root -eq $root)) {
        $k=(ConvertTo-Json -InputObject @($path.PathKeys,$path.Category,$path.Scope) -Compress).ToLowerInvariant()
        $tp[$k]=$path
    }
    $missing=0;$extra=0;$pathCount=0
    foreach ($key in $se.Keys) {
        if (-not $te.ContainsKey($key)) {
            $missing++
            $edgeDiff.Add([pscustomobject]@{Root=$root;Difference='MissingInTarget';ParentKey=$se[$key].ParentKey;MemberKey=$se[$key].MemberKey})
        }
    }
    foreach ($key in $te.Keys) {
        if (-not $se.ContainsKey($key)) {
            $extra++
            $edgeDiff.Add([pscustomobject]@{Root=$root;Difference='ExtraInTarget';ParentKey=$te[$key].ParentKey;MemberKey=$te[$key].MemberKey})
        }
    }
    foreach ($key in $sp.Keys) {
        if (-not $tp.ContainsKey($key)) {
            $pathCount++
            $pathDiff.Add([pscustomobject]@{Root=$root;Difference='MissingOrChangedInTarget';Path=$sp[$key].Path;Depth=$sp[$key].Depth;Category=$sp[$key].Category;Scope=$sp[$key].Scope})
        }
    }
    foreach ($key in $tp.Keys) {
        if (-not $sp.ContainsKey($key)) {
            $pathCount++
            $pathDiff.Add([pscustomobject]@{Root=$root;Difference='ExtraOrChangedInTarget';Path=$tp[$key].Path;Depth=$tp[$key].Depth;Category=$tp[$key].Category;Scope=$tp[$key].Scope})
        }
    }
    $si=@($source.Issues | Where-Object Root -eq $root).Count
    $ti=@($target.Issues | Where-Object Root -eq $root).Count
    $status='OK_MEMBERSHIP'
    if ($s.AuditStatus -ne 'COMPLETE' -or $t.AuditStatus -ne 'COMPLETE' -or $si -gt 0 -or $ti -gt 0) {$status='INCOMPLETE'}
    elseif ($sp.Count -eq 0 -or $tp.Count -eq 0 -or
        $se.Count -ne [int]$s.DirectEdges -or $te.Count -ne [int]$t.DirectEdges) {$status='INCOMPLETE'}
    elseif ($missing -gt 0 -or $extra -gt 0 -or $pathCount -gt 0 -or
        $s.MaxGroupDepthObserved -ne $t.MaxGroupDepthObserved -or
        $s.Category -ne $t.Category -or $s.Scope -ne $t.Scope) {$status='DIFFERENT'}
    $results.Add([pscustomobject]@{
        Root=$root;SourceMaxDepth=$s.MaxGroupDepthObserved;TargetMaxDepth=$t.MaxGroupDepthObserved
        SourceOU=$s.RootOU;TargetOU=$t.RootOU;MissingEdges=$missing;ExtraEdges=$extra
        PathDifferences=$pathCount;Status=$status
    })
}
function Write-Report($Rows,[string]$Name,[string]$Header) {
    $p=Join-Path $OutputDirectory $Name
    if ($Rows.Count -gt 0) {$Rows | Export-Csv -LiteralPath $p -NoTypeInformation -Encoding UTF8}
    else {Set-Content -LiteralPath $p -Value $Header -Encoding UTF8}
}
Write-Report $results 'Comparison.csv' '"Root","SourceMaxDepth","TargetMaxDepth","SourceOU","TargetOU","MissingEdges","ExtraEdges","PathDifferences","Status"'
Write-Report $edgeDiff 'Membership-Differences.csv' '"Root","Difference","ParentKey","MemberKey"'
Write-Report $pathDiff 'Nesting-Differences.csv' '"Root","Difference","Path","Depth","Category","Scope"'
$results | Format-Table Root,SourceMaxDepth,TargetMaxDepth,MissingEdges,ExtraEdges,Status -AutoSize | Out-Host
Write-Host "Reports: $OutputDirectory"
Write-Warning 'OK_MEMBERSHIP verifies this exported membership graph only. ACLs, SIDHistory, primaryGroupID and application access require separate checks.'
