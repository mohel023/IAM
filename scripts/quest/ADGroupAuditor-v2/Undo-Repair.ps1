#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([Parameter(Mandatory)][string]$JournalPath,[Parameter(Mandatory)][string]$TargetServer,[Parameter(Mandatory)][string]$RollbackJournalPath,[switch]$Apply)
Import-Module (Join-Path $PSScriptRoot 'ADGroupAuditor.psm1') -Force -ErrorAction Stop
Undo-ADGRepair @PSBoundParameters
