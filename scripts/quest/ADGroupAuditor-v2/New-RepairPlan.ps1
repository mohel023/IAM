#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$SourcePath,[Parameter(Mandatory)][string]$TargetPath,[Parameter(Mandatory)][string]$OutputDirectory,[string]$MappingCsv,[switch]$IncludePrincipals)
Import-Module (Join-Path $PSScriptRoot 'ADGroupAuditor.psm1') -Force -ErrorAction Stop
New-ADGRepairPlan @PSBoundParameters
