$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $root | Out-Null
try {
    $csv=Join-Path $root 'sites.csv'
    @(
        [pscustomobject]@{AdministrativeUnitName='AZU-AU-DEVICES-JOI'}
        [pscustomobject]@{AdministrativeUnitName='AZU-AU-DEVICES-JOI'}
        [pscustomobject]@{AdministrativeUnitName='AZU-AU-DEVICES-ESS'}
        [pscustomobject]@{AdministrativeUnitName='UA-OTHER'}
    ) | Export-Csv $csv -NoTypeInformation
    function Get-MgContext {
        [pscustomobject]@{AuthType='Delegated';TenantId='tenant-test';ClientId='app-test';Account='test';Scopes=@('Group.ReadWrite.All')}
    }
    function Connect-MgGraph { throw 'Unexpected login in offline test.' }
    $global:SiteUserGroupsTestBodies=New-Object 'System.Collections.Generic.List[object]'
    function Invoke-MgGraphRequest {
        [CmdletBinding()]
        param($Method,$Uri,$OutputType,$Body,$ContentType)
        if ($Method -eq 'GET') {
            if ([uri]::UnescapeDataString($Uri) -match "Users ESS'") {
                return [pscustomobject]@{value=@([pscustomobject]@{
                    id='existing';groupTypes=@('DynamicMembership');securityEnabled=$true;mailEnabled=$false
                    membershipRule='(user.extensionAttribute7 -startsWith "ESS")';membershipRuleProcessingState='On'
                })}
            }
            return [pscustomobject]@{value=@()}
        }
        if ($Method -eq 'POST') {
            $global:SiteUserGroupsTestBodies.Add(($Body | ConvertFrom-Json))
            return [pscustomobject]@{id='new-group'}
        }
        throw 'Unexpected method'
    }
    $file=Join-Path $PSScriptRoot 'New-SiteUserDynamicGroups.ps1'
    $result=@(& $file -CsvPath $csv -WhatIf)
    if ($global:SiteUserGroupsTestBodies.Count -ne 0) { throw 'WhatIf must not write.' }
    if ($result.Count -ne 2) { throw 'Site codes must be deduplicated and unrelated UA ignored.' }
    $result=@(& $file -CsvPath $csv)
    if ($global:SiteUserGroupsTestBodies.Count -ne 1) { throw 'Only the missing group should be created.' }
    $body=$global:SiteUserGroupsTestBodies[0]
    if ($body.displayName -ne 'AZU-Intune-Site Users JOI' -or
        $body.membershipRule -ne '(user.extensionAttribute7 -startsWith "JOI")' -or
        $body.mailEnabled -or -not $body.securityEnabled -or
        $body.groupTypes -notcontains 'DynamicMembership' -or $body.membershipRuleProcessingState -ne 'On') {
        throw 'Incorrect group definition.'
    }
    if (@($result | Where-Object Status -eq 'AlreadyCompliant').Count -ne 1) { throw 'Existing matching group should be preserved.' }
    Write-Host 'PASS: dynamic site groups, exact startsWith rule, site deduplication, existing group preservation, WhatIf without writes.'
} finally {
    Remove-Item $root -Recurse -Force
    Remove-Variable SiteUserGroupsTestBodies -Scope Global -ErrorAction SilentlyContinue
}
