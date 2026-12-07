#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([Parameter(Mandatory)][string]$PlanPath,[Parameter(Mandatory)][string]$TargetServer,[Parameter(Mandatory)][string]$JournalPath,[string[]]$OperationIds,[switch]$Apply,[switch]$AcceptSamMatching)
Import-Module (Join-Path $PSScriptRoot 'ADGroupAuditor.psm1') -Force -ErrorAction Stop
Invoke-ADGRepair @PSBoundParameters
