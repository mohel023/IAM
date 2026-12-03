#requires -Version 5.1
#requires -Modules ActiveDirectory
<#
.SYNOPSIS
Audit group nesting on one AD domain. Run separately on source and destination.
.DESCRIPTION
Root group depth = 0. A direct child group has depth 1.
Reads direct member links, preserves intermediate groups and detects cycles.
Includes user/computer members in edge comparison. Ignores OU differences.
Does not audit primaryGroupID, ACLs, application roles or effective access.
All errors and traversal limits make the affected root INCOMPLETE.
.EXAMPLE
.\Export-ADGroupNestingAudit.ps1 -Server dc01.example.local -Group GG_App,DL_App -OutputDirectory C:\Reports\SourceNesting
.EXAMPLE
.\Export-ADGroupNestingAudit.ps1 -AllGroups -OutputDirectory C:\Reports\SourceNesting
#>
[CmdletBinding(DefaultParameterSetName='Selected')]
param(
    [Parameter(Mandatory,ParameterSetName='Selected')][string[]]$Group,
    [Parameter(Mandatory,ParameterSetName='All')][switch]$AllGroups,
    [string]$Server,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [ValidateRange(1,256)][int]$MaxDepth=32,
    [ValidateRange(1,10000000)][int]$MaxVisitsPerRoot=100000
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module ActiveDirectory
if ([string]::IsNullOrWhiteSpace($Server)) {
    $domain=[System.DirectoryServices.ActiveDirectory.Domain]::GetComputerDomain().Name
    $dc=Get-ADDomainController -Discover -DomainName $domain -Service ADWS -ForceDiscover
    $Server=[string]($dc.HostName | Select-Object -First 1)
}
$rootDse=Get-ADRootDSE -Server $Server
# A fresh directory avoids mixing old and new audit files.
if (Test-Path -LiteralPath $OutputDirectory) {
    if (@(Get-ChildItem -LiteralPath $OutputDirectory -Force).Count -gt 0) {
        throw 'Use an empty output directory for each audit.'
    }
}
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$started=(Get-Date).ToString('o')
$script:nodes=@{}
$script:groups=@{}
$issues=New-Object 'System.Collections.Generic.List[object]'
$summaries=New-Object 'System.Collections.Generic.List[object]'
$edges=New-Object 'System.Collections.Generic.List[object]'
$paths=New-Object 'System.Collections.Generic.List[object]'

function ParentDN([string]$DN) {
    for ($i=0;$i -lt $DN.Length;$i++) {
        if ($DN[$i] -ne ',') {continue}
        $slashes=0
        for ($j=$i-1;$j -ge 0 -and $DN[$j] -eq '\';$j--) {$slashes++}
        if ($slashes % 2 -eq 0) {return $DN.Substring($i+1)}
    }
    return ''
}
function Get-Node([string]$DN) {
    if ($script:nodes.ContainsKey($DN)) {return $script:nodes[$DN]}
    # Foreign-domain DNs must not be queried against the wrong domain DC.
    if (-not $DN.EndsWith(','+[string]$rootDse.DefaultNamingContext,[StringComparison]::OrdinalIgnoreCase)) {
        throw "Cross-domain member requires an additional audit/DC: $DN"
    }
    $o=Get-ADObject -Server $Server -Identity $DN -Properties sAMAccountName -ErrorAction Stop
    $sam=[string]$o.sAMAccountName
    $kind=[string]$o.ObjectClass
    if ($kind -eq 'foreignSecurityPrincipal') {throw "Foreign Security Principal requires SID mapping review: $DN"}
    if ([string]::IsNullOrWhiteSpace($sam)) {throw "Member has no sAMAccountName for cross-domain comparison: $DN"}
    $n=[pscustomobject]@{DN=$DN;Key=($kind+':'+$sam).ToLowerInvariant();Sam=$sam;Kind=$kind}
    $script:nodes[$DN]=$n
    return $n
}
function Get-GroupData([string]$DN) {
    if (-not $script:groups.ContainsKey($DN)) {
        $script:groups[$DN]=Get-ADGroup -Server $Server -Identity $DN -Properties member -ErrorAction Stop
    }
    return $script:groups[$DN]
}
if ($AllGroups) {
    $identities=@(Get-ADGroup -Server $Server -SearchBase $rootDse.DefaultNamingContext -Filter * |
        Select-Object -ExpandProperty SamAccountName | Sort-Object -Unique)
}
else {$identities=@($Group | Sort-Object -Unique)}
foreach ($identity in $identities) {
    $before=$issues.Count
    $maxSeen=0
    $visits=0
    $rootSam=$identity
    $rootDN=''
    $rootCategory=''
    $rootScope=''
    $edgeSet=@{}
    $groupSet=@{}
    try {
        $g=Get-ADGroup -Server $Server -Identity $identity -Properties member
        $rootSam=[string]$g.SamAccountName
        $rootDN=[string]$g.DistinguishedName
        $rootCategory=[string]$g.GroupCategory
        $rootScope=[string]$g.GroupScope
        $script:groups[$rootDN]=$g
        $node=Get-Node $rootDN
        $stack=New-Object 'System.Collections.Generic.Stack[object]'
        $stack.Push([pscustomobject]@{DN=$rootDN;Depth=0;Ancestors=@();Keys=@($node.Key);Names=@($rootSam)})
        while ($stack.Count -gt 0) {
            if ($visits -ge $MaxVisitsPerRoot) {
                $issues.Add([pscustomobject]@{Root=$rootSam;Type='VisitLimit';DN=$rootDN;Detail="Traversal stopped at $MaxVisitsPerRoot visits"})
                break
            }
            $frame=$stack.Pop()
            $visits++
            try {
                $n=Get-Node $frame.DN
                $current=Get-GroupData $frame.DN
                $groupSet[$n.Key]=$true
                $maxSeen=[Math]::Max($maxSeen,[int]$frame.Depth)
                $paths.Add([pscustomobject]@{
                    Root=$rootSam;GroupKey=$n.Key;Depth=$frame.Depth
                    PathKeys=(ConvertTo-Json -InputObject @($frame.Keys) -Compress)
                    Path=($frame.Names -join ' > ')
                    GroupDN=$frame.DN;GroupOU=(ParentDN $frame.DN)
                    Category=[string]$current.GroupCategory;Scope=[string]$current.GroupScope
                })
                foreach ($memberDN in @($current.member)) {
                    try {
                        $member=Get-Node ([string]$memberDN)
                        $edgeID=ConvertTo-Json -InputObject @($n.Key,$member.Key) -Compress
                        if (-not $edgeSet.ContainsKey($edgeID)) {
                            $edgeSet[$edgeID]=$true
                            $edges.Add([pscustomobject]@{
                                Root=$rootSam;ParentKey=$n.Key;MemberKey=$member.Key
                                MemberType=$member.Kind;ParentDN=$frame.DN;MemberDN=$member.DN
                            })
                        }
                        if ($member.Kind -ne 'group') {continue}
                        if ($member.DN -eq $frame.DN -or $member.DN -in @($frame.Ancestors)) {
                            $issues.Add([pscustomobject]@{Root=$rootSam;Type='Cycle';DN=$member.DN;Detail=(($frame.Names+@($member.Sam)) -join ' > ')})
                            continue
                        }
                        if ($frame.Depth -ge $MaxDepth) {
                            $issues.Add([pscustomobject]@{Root=$rootSam;Type='DepthLimit';DN=$member.DN;Detail="Group depth exceeds $MaxDepth"})
                            continue
                        }
                        $stack.Push([pscustomobject]@{
                            DN=$member.DN;Depth=($frame.Depth+1)
                            Ancestors=@($frame.Ancestors)+@($frame.DN)
                            Keys=@($frame.Keys)+@($member.Key)
                            Names=@($frame.Names)+@($member.Sam)
                        })
                    }
                    catch {
                        $issues.Add([pscustomobject]@{Root=$rootSam;Type='MemberRead';DN=[string]$memberDN;Detail=$_.Exception.Message})
                    }
                }
            }
            catch {$issues.Add([pscustomobject]@{Root=$rootSam;Type='GroupRead';DN=$frame.DN;Detail=$_.Exception.Message})}
        }
    }
    catch {$issues.Add([pscustomobject]@{Root=$rootSam;Type='RootRead';DN=$identity;Detail=$_.Exception.Message})}
    $count=$issues.Count-$before
    $summaries.Add([pscustomobject]@{
        Root=$rootSam;RootDN=$rootDN;RootOU=$(if($rootDN){ParentDN $rootDN}else{''})
        Category=$rootCategory;Scope=$rootScope
        MaxGroupDepthObserved=$maxSeen;DistinctGroups=$groupSet.Count
        DirectEdges=$edgeSet.Count;Visits=$visits;IssueCount=$count
        AuditStatus=$(if($count -eq 0){'COMPLETE'}else{'INCOMPLETE'})
    })
}
function Write-CsvFile($Items,[string]$Name,[string]$Header) {
    $p=Join-Path $OutputDirectory $Name
    if ($Items.Count -gt 0) {$Items | Export-Csv -LiteralPath $p -NoTypeInformation -Encoding UTF8}
    else {Set-Content -LiteralPath $p -Value $Header -Encoding UTF8}
}
Write-CsvFile $summaries 'Summary.csv' '"Root","RootDN","RootOU","Category","Scope","MaxGroupDepthObserved","DistinctGroups","DirectEdges","Visits","IssueCount","AuditStatus"'
Write-CsvFile $edges 'Edges.csv' '"Root","ParentKey","MemberKey","MemberType","ParentDN","MemberDN"'
Write-CsvFile $paths 'Paths.csv' '"Root","GroupKey","Depth","PathKeys","Path","GroupDN","GroupOU","Category","Scope"'
Write-CsvFile $issues 'Issues.csv' '"Root","Type","DN","Detail"'
[pscustomobject]@{
    SchemaVersion=1;DC=$rootDse.DnsHostName;DomainDN=$rootDse.DefaultNamingContext
    StartedAt=$started;FinishedAt=(Get-Date).ToString('o')
    MaxDepth=$MaxDepth;MaxVisitsPerRoot=$MaxVisitsPerRoot;RootCount=$summaries.Count
    Definition='Root=0; counts group-to-group links; explicit member links only'
} | ConvertTo-Json | Set-Content (Join-Path $OutputDirectory 'Manifest.json') -Encoding UTF8
$summaries | Sort-Object MaxGroupDepthObserved -Descending |
    Format-Table Root,MaxGroupDepthObserved,DistinctGroups,AuditStatus,IssueCount -AutoSize | Out-Host
Write-Host "Reports: $OutputDirectory"
Write-Warning 'COMPLETE means the traversal finished. It does not certify permissions, primary-group membership, SIDHistory or effective access.'
