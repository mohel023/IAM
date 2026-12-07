#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputPath,[string]$Server)
Import-Module (Join-Path $PSScriptRoot 'ADGroupAuditor.psm1') -Force -ErrorAction Stop
Export-ADGSnapshot @PSBoundParameters
