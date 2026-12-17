#Requires -Version 5.1
<#
.SYNOPSIS
Generate the device group -> administrative unit mapping using the legacy 3-character suffix.
.DESCRIPTION
Reads only Graph; never creates or changes directory objects.
Uses the existing delegated Graph session. GroupInventoryCsv is an optional offline inventory (Id,DisplayName).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$AdministrativeUnitsCsv,
    [ValidatePattern('^[A-Za-z0-9]{3}$')][string]$Code,
    [string]$OutputCsv = '.\AdministrativeUnits.local.csv',
    [string]$AdministrativeUnitPrefix = 'AZU-AU-DEVICES-',
    [string]$GroupPrefix = 'AZU-Intune-Site Devices ',
    [string]$GroupInventoryCsv,
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($AdministrativeUnitPrefix) -or [string]::IsNullOrWhiteSpace($GroupPrefix)) {
    throw 'Prefixes must not be empty.'
}
$inputPath = (Resolve-Path -LiteralPath $AdministrativeUnitsCsv).Path
$outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputCsv)
if ($inputPath -eq $outputPath) { throw 'Input and output CSV paths must differ.' }
if ((Test-Path -LiteralPath $outputPath) -and -not $Force) {
    throw "Output already exists: $outputPath. Use a new path or -Force after review."
}
$rows = @(Import-Csv -LiteralPath $inputPath)
if (-not $rows.Count -or 'AdministrativeUnitName' -notin $rows[0].PSObject.Properties.Name) {
    throw 'Input CSV must contain AdministrativeUnitName and at least one row.'
}
$names = @($rows | ForEach-Object { ([string]$_.AdministrativeUnitName).Trim() } |
    Where-Object { $_.StartsWith($AdministrativeUnitPrefix,[StringComparison]::OrdinalIgnoreCase) })
if ($Code) {
    $names = @($names | Where-Object {
        $_.Length -ge 3 -and $_.EndsWith($Code,[StringComparison]::OrdinalIgnoreCase)
    })
}
if (-not $names.Count) { throw 'No device administrative units match the requested prefix/code.' }
if (@($names | Group-Object | Where-Object Count -gt 1).Count) { throw 'Duplicate administrative unit names in input CSV.' }
if ($GroupInventoryCsv) {
    $inventoryPath = (Resolve-Path -LiteralPath $GroupInventoryCsv).Path
    if ($inventoryPath -eq $outputPath) { throw 'Inventory and output CSV paths must differ.' }
    $groups = @(Import-Csv -LiteralPath $inventoryPath)
    if (-not $groups.Count -or 'Id' -notin $groups[0].PSObject.Properties.Name -or
        'DisplayName' -notin $groups[0].PSObject.Properties.Name) {
        throw 'Offline inventory requires Id and DisplayName columns and at least one row.'
    }
    Write-Host 'Using offline group inventory; verify it belongs to the target tenant.'
} else {
    Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
    $context = Get-MgContext
    if (-not $context -or $context.AuthType -ne 'Delegated') {
        throw 'Connect first with Connect-MgGraph -TenantId ... -ClientId ... -Scopes Group.Read.All'
    }
    $allowed = @('Group.Read.All','Group.ReadWrite.All','Directory.Read.All','Directory.ReadWrite.All')
    if (-not @($context.Scopes | Where-Object { $_ -in $allowed }).Count) {
        throw 'Reconnect using the same application with delegated Group.Read.All.'
    }
    Write-Host "Reading groups: $($context.Account) / tenant $($context.TenantId)"
    $escapedPrefix = $GroupPrefix.Replace("'","''")
    $filter = [uri]::EscapeDataString("startswith(displayName,'$escapedPrefix')")
    $uri = "https://graph.microsoft.com/v1.0/groups?%24filter=$filter&%24select=id,displayName"
    $groups = @(
        do {
            if (-not $uri.StartsWith('https://graph.microsoft.com/v1.0/')) { throw 'Unexpected pagination URL.' }
            $page = Invoke-MgGraphRequest -Method GET -Uri $uri -OutputType PSObject -ErrorAction Stop
            $page.value
            $uri = $page.'@odata.nextLink'
        } while ($uri)
    )
}
$groups = @($groups | Where-Object {
    ([string]$_.DisplayName).StartsWith($GroupPrefix,[StringComparison]::OrdinalIgnoreCase)
})
$mapping = @(
    foreach ($name in $names) {
        $suffix = $name.Substring($name.Length - 3)
        $matches = @($groups | Where-Object {
            ([string]$_.DisplayName).EndsWith($suffix,[StringComparison]::OrdinalIgnoreCase)
        })
        $status = if ($name.Length -lt ($AdministrativeUnitPrefix.Length + 3)) {
            'InvalidName'
        } elseif ($matches.Count -eq 0) {
            'NotFound'
        } elseif ($matches.Count -gt 1) {
            'Ambiguous'
        } else {
            $parsed = [guid]::Empty
            if ([guid]::TryParse([string]$matches[0].Id,[ref]$parsed) -and $parsed -ne [guid]::Empty) {
                'OK'
            } else { 'InvalidGroupId' }
        }
        [pscustomobject]@{
            AdministrativeUnitName=$name
            SourceGroupId=if ($status -eq 'OK') { [string]$matches[0].Id } else { '' }
            MemberType='device'
            SourceGroupName=($matches.DisplayName -join ' | ')
            Code=$suffix
            Status=$status
        }
    }
)
$directory = Split-Path -Parent $outputPath
New-Item -ItemType Directory -Path $directory -Force | Out-Null
$stem = [IO.Path]::GetFileNameWithoutExtension($outputPath)
$controlPath = Join-Path $directory ($stem + '.control.local.csv')
$mapping | Export-Csv -LiteralPath $controlPath -NoTypeInformation -Encoding UTF8
$mapping | Format-Table AdministrativeUnitName,SourceGroupName,Status -AutoSize | Out-Host
Write-Host "Control report: $controlPath"
if (@($mapping | Where-Object Status -ne 'OK').Count) {
    throw 'Missing, invalid or ambiguous matches. Final mapping was NOT written. Any existing output is unchanged; do not use it as this run result.'
}
$mapping | Select-Object AdministrativeUnitName,SourceGroupId,MemberType |
    Export-Csv -LiteralPath $outputPath -NoTypeInformation -Encoding UTF8
Write-Host "Mapping generated ($($mapping.Count) rows): $outputPath"
