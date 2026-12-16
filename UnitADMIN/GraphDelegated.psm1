#Requires -Modules Microsoft.Graph.Authentication
Set-StrictMode -Version Latest

function Connect-UADelegated {
    param([string]$TenantId,[string]$ClientId,[string[]]$Scopes,[switch]$UseDeviceCode)
    Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
    $context = Get-MgContext
    $missing = @($Scopes | Where-Object { -not $context -or $_ -notin $context.Scopes })
    if (-not $context -or $context.AuthType -ne 'Delegated' -or
        $context.TenantId -ne $TenantId -or $context.ClientId -ne $ClientId -or $missing.Count) {
        $login = @{
            TenantId=$TenantId; ClientId=$ClientId; Scopes=$Scopes
            ContextScope='Process'; NoWelcome=$true
        }
        if ($UseDeviceCode) { $login.UseDeviceCode = $true }
        Connect-MgGraph @login | Out-Null
    }
    $context = Get-MgContext
    if ($context.AuthType -ne 'Delegated' -or $context.TenantId -ne $TenantId -or $context.ClientId -ne $ClientId) {
        throw 'Unexpected Graph context: expected delegated authentication with the specified tenant and application.'
    }
    $missing = @($Scopes | Where-Object { $_ -notin $context.Scopes })
    if ($missing.Count) { throw "Missing delegated scopes: $($missing -join ', ')" }
    Write-Host "Delegated Graph: $($context.Account) / tenant $($context.TenantId)"
}

function Get-UACollection {
    param([Parameter(Mandatory)][string]$Uri)
    do {
        if (-not $Uri.StartsWith('https://graph.microsoft.com/v1.0/')) {
            throw 'Unexpected Graph pagination URL.'
        }
        $page = Invoke-MgGraphRequest -Method GET -Uri $Uri -OutputType PSObject -ErrorAction Stop
        foreach ($item in $page.value) { $item }
        $next = $page.PSObject.Properties['@odata.nextLink']
        $Uri = if ($next) { [string]$next.Value } else { $null }
    } while ($Uri)
}

function Get-UAMemberPlan {
    param(
        [AllowEmptyCollection()][object[]]$Desired,
        [AllowEmptyCollection()][object[]]$Existing,
        [ValidateSet('user','device')][string]$MemberType
    )
    $desiredIds = @{}
    foreach ($item in $Desired) {
        if (-not $item.id) { throw 'Desired member has no object ID.' }
        $desiredIds[[string]$item.id] = $true
    }
    $existingIds = @{}
    foreach ($item in $Existing) { $existingIds[[string]$item.id] = $true }
    foreach ($id in $desiredIds.Keys) {
        if (-not $existingIds.ContainsKey($id)) {
            [pscustomobject]@{Action='Add'; ObjectId=$id}
        }
    }
    foreach ($item in $Existing) {
        # Only remove the managed resource type. Preserve other UA/group members.
        if ($item.'@odata.type' -eq "#microsoft.graph.$MemberType" -and
            -not $desiredIds.ContainsKey([string]$item.id)) {
            [pscustomobject]@{Action='Remove'; ObjectId=[string]$item.id}
        }
    }
}

function Invoke-UAWork {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateSet('Create','Users','Devices','DeviceGroups')][string]$Mode,
        [Parameter(Mandatory)][guid]$TenantId,
        [Parameter(Mandatory)][guid]$ClientId,
        [Parameter(Mandatory)][string]$MappingCsv,
        [string]$ReportDirectory = (Join-Path ([IO.Path]::GetTempPath()) 'UA-Reports'),
        [switch]$Apply,
        [switch]$RemoveStale,
        [ValidateRange(0,100)][int]$MaxRemovalPercent = 10,
        [switch]$UseDeviceCode
    )
    $ErrorActionPreference = 'Stop'
    $rows = @(Import-Csv -LiteralPath $MappingCsv)
    if (-not $rows.Count) { throw 'Mapping CSV is empty.' }
    $columns = if ($Mode -eq 'DeviceGroups') {
        @('SourceUserGroupId','TargetDeviceGroupId')
    } elseif ($Mode -eq 'Create') {
        @('AdministrativeUnitName')
    } else {
        @('AdministrativeUnitName','SourceGroupId','MemberType')
    }
    foreach ($column in $columns) {
        if ($column -notin $rows[0].PSObject.Properties.Name) { throw "Missing CSV column: $column" }
    }
    if ($Mode -in @('Users','Devices')) {
        $kind = if ($Mode -eq 'Users') { 'user' } else { 'device' }
        $rows = @($rows | Where-Object MemberType -eq $kind)
        if (-not $rows.Count) { throw "No mappings with MemberType=$kind" }
    }
    $targetColumn = if ($Mode -eq 'DeviceGroups') { 'TargetDeviceGroupId' } else { 'AdministrativeUnitName' }
    foreach ($row in $rows) {
        foreach ($column in $columns) {
            if ([string]::IsNullOrWhiteSpace([string]$row.$column)) { throw "Empty required field: $column" }
        }
        $idColumns = if ($Mode -eq 'DeviceGroups') { @('SourceUserGroupId','TargetDeviceGroupId') }
            elseif ($Mode -eq 'Create') { @() } else { @('SourceGroupId') }
        foreach ($column in $idColumns) { $null = [guid]$row.$column }
    }
    # One authoritative mapping per target per run; avoids sequential conflicting reconciliations.
    if (@($rows | Group-Object $targetColumn | Where-Object Count -gt 1).Count) {
        throw "Duplicate $targetColumn values. Use one source group per target."
    }
    $scopes = if ($Mode -eq 'DeviceGroups') {
        @('Group.Read.All','GroupMember.ReadWrite.All','Device.Read.All','DeviceManagementManagedDevices.Read.All')
    } elseif ($Mode -eq 'Create') {
        @('AdministrativeUnit.ReadWrite.All')
    } else {
        @('AdministrativeUnit.ReadWrite.All','Group.Read.All')
    }
    Connect-UADelegated -TenantId $TenantId -ClientId $ClientId -Scopes $scopes -UseDeviceCode:$UseDeviceCode
    New-Item -ItemType Directory -Path $ReportDirectory -Force | Out-Null
    $journal = Join-Path $ReportDirectory ("UA-{0}-{1}.csv" -f $Mode,(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    function Write-UAJournal {
        param([string]$Target,[string]$Action,[string]$ObjectId,[string]$Status)
        [pscustomobject]@{
            Time=(Get-Date).ToString('o'); TenantId=[string]$TenantId; Mode=$Mode
            Target=$Target; Action=$Action; ObjectId=$ObjectId; Status=$Status
        } | Export-Csv -LiteralPath $journal -Append -NoTypeInformation -Encoding UTF8
    }
    try {
        $units = @()
        $managedDevices = @()
        if ($Mode -ne 'DeviceGroups') {
            $units = @(Get-UACollection 'https://graph.microsoft.com/v1.0/directory/administrativeUnits')
        } else {
            $managedDevices = @(Get-UACollection 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?$select=id,deviceName,userId,userPrincipalName,azureADDeviceId')
        }
        foreach ($row in $rows) {
            if ($Mode -ne 'DeviceGroups') {
                $name = [string]$row.AdministrativeUnitName
                $found = @($units | Where-Object displayName -eq $name)
                if ($found.Count -gt 1) { throw "Ambiguous administrative unit name: $name" }
                if ($Mode -eq 'Create') {
                    if ($found.Count) {
                        Write-UAJournal $name 'Create' $found[0].id 'AlreadyExists'
                    } elseif (-not $Apply) {
                        Write-UAJournal $name 'Create' '' 'Simulation'
                    } elseif ($PSCmdlet.ShouldProcess($name,'Create static administrative unit')) {
                        Write-UAJournal $name 'Create' '' 'Planned'
                        $body = @{displayName=$name; description='Managed using delegated Graph scripts'} | ConvertTo-Json
                        $created = Invoke-MgGraphRequest -Method POST -Uri 'https://graph.microsoft.com/v1.0/directory/administrativeUnits' -Body $body -ContentType 'application/json' -OutputType PSObject
                        Write-UAJournal $name 'Create' $created.id 'Applied'
                    }
                    continue
                }
                if (-not $found.Count) { throw "Administrative unit missing: $name. Run New-AdministrativeUnits.ps1 first." }
                $unit = $found[0]
                # Fetch details, including dynamic/restricted settings, before altering membership.
                $detail = Invoke-MgGraphRequest -Method GET -Uri "https://graph.microsoft.com/v1.0/directory/administrativeUnits/$($unit.id)?%24select=id,displayName,membershipType,isMemberManagementRestricted" -OutputType PSObject
                if ($detail.membershipType -eq 'Dynamic' -or $detail.isMemberManagementRestricted) {
                    throw "Dynamic or restricted administrative unit is not supported: $name"
                }
                $sourceId = [string]$row.SourceGroupId
                $members = @(Get-UACollection "https://graph.microsoft.com/v1.0/groups/$sourceId/transitiveMembers")
                $desired = @($members | Where-Object { $_.'@odata.type' -eq "#microsoft.graph.$kind" })
                $base = "https://graph.microsoft.com/v1.0/directory/administrativeUnits/$($unit.id)"
                $memberType = $kind
                $target = $name
            } else {
                $sourceId = [string]$row.SourceUserGroupId
                $targetId = [string]$row.TargetDeviceGroupId
                $group = Invoke-MgGraphRequest -Method GET -Uri "https://graph.microsoft.com/v1.0/groups/$targetId?%24select=id,displayName,groupTypes,securityEnabled,mailEnabled,onPremisesSyncEnabled,isAssignableToRole" -OutputType PSObject
                if (-not $group.securityEnabled -or $group.mailEnabled -or $group.onPremisesSyncEnabled -or
                    $group.isAssignableToRole -or 'DynamicMembership' -in $group.groupTypes) {
                    throw 'Target must be a static cloud security group, without role assignment.'
                }
                $users = @(Get-UACollection "https://graph.microsoft.com/v1.0/groups/$sourceId/transitiveMembers" |
                    Where-Object { $_.'@odata.type' -eq '#microsoft.graph.user' })
                $userIds = @{}
                foreach ($user in $users) { $userIds[[string]$user.id] = $true }
                $devices = @($managedDevices | Where-Object { $_.userId -and $userIds.ContainsKey([string]$_.userId) })
                $desired = @()
                foreach ($deviceId in @($devices | Select-Object -ExpandProperty azureADDeviceId -Unique)) {
                    if (-not $deviceId -or $deviceId -eq '00000000-0000-0000-0000-000000000000') {
                        throw 'An Intune device has no Entra device ID. Resolve before reconciliation.'
                    }
                    $null = [guid]$deviceId
                    $filter = [uri]::EscapeDataString("deviceId eq '$deviceId'")
                    $resolved = @(Get-UACollection "https://graph.microsoft.com/v1.0/devices?%24filter=$filter")
                    if ($resolved.Count -ne 1) { throw "Unable to resolve a unique Entra device for $deviceId" }
                    $desired += $resolved[0]
                }
                $base = "https://graph.microsoft.com/v1.0/groups/$targetId"
                $memberType = 'device'
                $target = [string]$group.displayName
            }
            # Any failed/incomplete read aborts before this target's mutations.
            $existing = @(Get-UACollection "$base/members")
            $plan = @(Get-UAMemberPlan -Desired $desired -Existing $existing -MemberType $memberType)
            $remove = @($plan | Where-Object Action -eq 'Remove')
            if ($RemoveStale -and $remove.Count) {
                if (-not $desired.Count) { throw "Removal refused: empty source for $target" }
                $typedCount = @($existing | Where-Object { $_.'@odata.type' -eq "#microsoft.graph.$memberType" }).Count
                if ($typedCount -and (100.0 * $remove.Count / $typedCount) -gt $MaxRemovalPercent) {
                    throw "Removal threshold exceeded for $target. Review simulation before raising MaxRemovalPercent."
                }
            }
            # Additions first; a failed addition aborts and prevents subsequent removals.
            $orderedPlan = @($plan | Sort-Object Action)
            foreach ($change in $orderedPlan) {
                if ($change.Action -eq 'Remove' -and -not $RemoveStale) {
                    Write-UAJournal $target $change.Action $change.ObjectId 'Preserved'
                    continue
                }
                if (-not $Apply) {
                    Write-UAJournal $target $change.Action $change.ObjectId 'Simulation'
                    continue
                }
                if ($PSCmdlet.ShouldProcess("$target / $($change.ObjectId)",$change.Action)) {
                    Write-UAJournal $target $change.Action $change.ObjectId 'Planned'
                    if ($change.Action -eq 'Add') {
                        $body = @{'@odata.id'="https://graph.microsoft.com/v1.0/directoryObjects/$($change.ObjectId)"} | ConvertTo-Json
                        Invoke-MgGraphRequest -Method POST -Uri ($base + '/members/$ref') -Body $body -ContentType 'application/json' | Out-Null
                    } else {
                        # $ref is mandatory: remove membership, never delete the directory object.
                        Invoke-MgGraphRequest -Method DELETE -Uri ($base + '/members/' + $change.ObjectId + '/$ref') | Out-Null
                    }
                    Write-UAJournal $target $change.Action $change.ObjectId 'Applied'
                }
            }
            Write-UAJournal $target 'Summary' '' "Desired=$($desired.Count); Existing=$($existing.Count); Changes=$($plan.Count)"
        }
    } finally {
        Write-Host "Report/journal: $journal"
    }
}

Export-ModuleMember -Function Invoke-UAWork,Get-UAMemberPlan
