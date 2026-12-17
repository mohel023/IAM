#Requires -Version 5.1
#Requires -Modules Microsoft.Graph.Authentication
# Creates missing groups; use -WhatIf for a preview.
[CmdletBinding(SupportsShouldProcess)]
param([string]$CsvPath = '.\UA-Creation.local.csv')
$ErrorActionPreference='Stop'
$rows=@(Import-Csv -LiteralPath $CsvPath)
if (-not $rows.Count -or 'AdministrativeUnitName' -notin $rows[0].PSObject.Properties.Name) {
    throw 'CSV must contain AdministrativeUnitName and at least one row.'
}
$codes=@($rows | ForEach-Object {
    if (([string]$_.AdministrativeUnitName).Trim() -match '^AZU-AU-DEVICES-([A-Z0-9]{3})$') {
        $Matches[1].ToUpperInvariant()
    }
} | Sort-Object -Unique)
if (-not $codes.Count) { throw 'No site codes found in device UA names.' }
$context=Get-MgContext
if (-not $context -or $context.AuthType -ne 'Delegated') {
    throw 'Connect to the target tenant with your registered application using Connect-MgGraph first.'
}
if ('Group.ReadWrite.All' -notin $context.Scopes) {
    Connect-MgGraph -TenantId $context.TenantId -ClientId $context.ClientId -Scopes 'Group.ReadWrite.All' -ContextScope Process -NoWelcome | Out-Null
}
$current=Get-MgContext
if ($current.AuthType -ne 'Delegated' -or $current.TenantId -ne $context.TenantId -or
    $current.ClientId -ne $context.ClientId -or 'Group.ReadWrite.All' -notin $current.Scopes) {
    throw 'Unexpected tenant/application or missing delegated Group.ReadWrite.All.'
}
Write-Host "Target tenant: $($current.TenantId); account: $($current.Account); sites: $($codes.Count)"
foreach ($code in $codes) {
    $name="AZU-Intune-Site Users $code"
    $rule='(user.extensionAttribute7 -startsWith "{0}")' -f $code
    try {
        $filter=[uri]::EscapeDataString("displayName eq '$name'")
        $uri="https://graph.microsoft.com/v1.0/groups?%24filter=$filter&%24select=id,displayName,groupTypes,membershipRule,membershipRuleProcessingState,securityEnabled,mailEnabled"
        $existing=@(
            do {
                if (-not $uri.StartsWith('https://graph.microsoft.com/v1.0/')) { throw 'Unexpected pagination URL.' }
                $page=Invoke-MgGraphRequest -Method GET -Uri $uri -OutputType PSObject -ErrorAction Stop
                $page.value
                $uri=$page.'@odata.nextLink'
            } while ($uri)
        )
        if ($existing.Count) {
            $status='ExistingNeedsReview'
            if ($existing.Count -eq 1 -and $existing[0].groupTypes -contains 'DynamicMembership' -and
                $existing[0].securityEnabled -and -not $existing[0].mailEnabled -and
                ([string]$existing[0].membershipRule).Trim() -eq $rule) {
                $status=if ($existing[0].membershipRuleProcessingState -eq 'On') { 'AlreadyCompliant' } else { 'ExistingPaused' }
            }
            if ($status -ne 'AlreadyCompliant') { Write-Warning "$name : $status; no modification." }
            [pscustomobject]@{DisplayName=$name;Rule=$rule;Id=($existing.id -join ';');Status=$status}
            continue
        }
        if ($PSCmdlet.ShouldProcess("$name / tenant $($current.TenantId)",'Create dynamic user security group')) {
            $body=@{
                displayName=$name
                description="Utilisateurs du site $code"
                mailEnabled=$false
                mailNickname="SiteUsers-$code-$([guid]::NewGuid().ToString('N').Substring(0,8))"
                securityEnabled=$true
                groupTypes=@('DynamicMembership')
                membershipRule=$rule
                membershipRuleProcessingState='On'
            } | ConvertTo-Json -Depth 4
            $request=@{
                Method='POST';Uri='https://graph.microsoft.com/v1.0/groups';Body=$body
                ContentType='application/json';OutputType='PSObject';ErrorAction='Stop'
            }
            $created=Invoke-MgGraphRequest @request
            [pscustomobject]@{DisplayName=$name;Rule=$rule;Id=$created.id;Status='Created'}
        } else {
            [pscustomobject]@{DisplayName=$name;Rule=$rule;Id='';Status='NotApplied'}
        }
    } catch {
        Write-Warning "$name : $($_.Exception.Message)"
        [pscustomobject]@{DisplayName=$name;Rule=$rule;Id='';Status='Failed';Error=$_.Exception.Message}
    }
}
