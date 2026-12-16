#Requires -Version 5.1
#Requires -Modules Microsoft.Graph.Authentication
[CmdletBinding(SupportsShouldProcess)]
param(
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
Import-Module (Join-Path $PSScriptRoot 'GraphDelegated.psm1') -Force
Invoke-UAWork -Mode 'DeviceGroups' @PSBoundParameters
