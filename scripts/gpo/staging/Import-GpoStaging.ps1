#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory)][string]$ExcelPath,
    [Parameter(Mandatory)][string]$BackupPath,
    [Parameter(Mandatory)][string]$TargetDomain,
    [Parameter(Mandatory)][string]$TargetServer,
    [ValidateSet('ImportNew','Resume')][string]$Mode='ImportNew',
    [string]$PreviousReportPath,
    [string]$MigrationTable,
    [string]$WorksheetName,
    [ValidateRange(1,1048576)][int]$HeaderRow=1,
    [string]$NameColumn='GPO Name',
    [string]$IdColumn='GPO ID',
    [string]$ActionColumn='Final Action',
    [string[]]$OnlyName,
    [string[]]$ExcludeName,
    [string]$ReportPath='.\GpoImportReport-v2.csv',
    [switch]$Apply,
    [switch]$ContinueOnError
)
if($PSVersionTable.PSEdition -ne 'Desktop'){throw 'Run this script with Windows PowerShell 5.1 (powershell.exe), not pwsh or a remoting compatibility session.'}
Import-Module (Join-Path $PSScriptRoot 'GpoStaging.psm1') -Force -ErrorAction Stop
Invoke-GpoStaging @PSBoundParameters
