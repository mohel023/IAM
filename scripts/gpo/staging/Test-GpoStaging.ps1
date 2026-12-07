# Synthetic regression tests. No GroupPolicy/AD/ImportExcel modules or live GPOs used.
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'GpoStaging.psm1') -Force
$module=Get-Module GpoStaging
$dir=Join-Path ([IO.Path]::GetTempPath()) ('gpo-test-'+[guid]::NewGuid().ToString());[void][IO.Directory]::CreateDirectory($dir)
$sourceId=[guid]::NewGuid().ToString();$backupId=[guid]::NewGuid().ToString();$targetId=[guid]::NewGuid().ToString()
$backupRoot=Join-Path $dir 'Backups';$backupFolder=Join-Path $backupRoot ('{'+$backupId+'}')
[void][IO.Directory]::CreateDirectory((Join-Path $backupFolder 'DomainSysvol/GPO'))
$info="<BackupInst xmlns='http://www.microsoft.com/GroupPolicy/GPOOperations/BackupInfo'><GPOGuid>{$sourceId}</GPOGuid><ID>{$backupId}</ID><BackupTime>2026-12-01T10:00:00Z</BackupTime><GPODisplayName>Test policy</GPODisplayName></BackupInst>"
$info | Set-Content (Join-Path $backupFolder 'bkupInfo.xml')
function ReportXml($Id,[bool]$Settings,[bool]$Linked=$false){
    $extension='';$version=0;$links=''
    if($Settings){$extension='<ExtensionData><Extension xmlns:q="urn:test" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:type="q:RegistrySettings"><q:Policy><q:Name>Test</q:Name><q:State>Enabled</q:State></q:Policy></Extension></ExtensionData>';$version=1}
    if($Linked){$links='<LinksTo><SOMPath>target.example/OU</SOMPath></LinksTo>'}
    return "<GPO xmlns='http://www.microsoft.com/GroupPolicy/Settings'><Identifier><Identifier>{$Id}</Identifier></Identifier>$links<Computer><VersionDirectory>$version</VersionDirectory><VersionSysvol>$version</VersionSysvol>$extension</Computer><User><VersionDirectory>0</VersionDirectory><VersionSysvol>0</VersionSysvol></User></GPO>"
}
ReportXml $sourceId $true | Set-Content (Join-Path $backupFolder 'gpreport.xml')
$excel=Join-Path $dir 'selection.xlsx';'' | Set-Content $excel
$historyPath=Join-Path $dir 'previous.csv'
@([pscustomobject]@{SourceGpoId=$sourceId;Name='Test policy';TargetGpoId=$targetId;Status='Error';Detail="The term 'Set-GPO' is not recognized | VERIFIER IMMEDIATEMENT GPO cible $targetId"}) | Export-Csv $historyPath -NoTypeInformation
& $module {
    param($sourceId,$backupId,$targetId)
    $script:Fake=@{SourceId=$sourceId;BackupId=$backupId;TargetId=$targetId;Gpo=[pscustomobject]@{Id=$targetId;DisplayName='Test policy';GpoStatus='AllSettingsEnabled'};Settings=$false;Linked=$false;SiteLinked=$false;Payload=$false;FailImport=$false;FailName='';MismatchName='';FailDisableName='';FailBackup=$false;EmptyAfterImport=$false;WrongName=$false;BackupCalls=0;ImportCalls=0;NewCalls=0;SnapshotCalls=0;ConcurrentSettings=$false;Rows=@([pscustomobject]@{'GPO ID'=$sourceId;'GPO Name'='Test policy';'Final Action'='To keep'})}
    function script:Import-Module {[CmdletBinding()]param($Name)}
    function script:Import-Excel {[CmdletBinding()]param($Path,$StartRow,$WorksheetName) $script:Fake.LastSheet=$WorksheetName;$script:Fake.LastHeader=$StartRow;$script:Fake.Rows}
    function script:Get-ADDomain {[CmdletBinding()]param($Identity,$Server) [pscustomobject]@{DNSRoot='target.example';DistinguishedName='DC=target,DC=example'}}
    function script:Get-ADDomainController {[CmdletBinding()]param($Identity,$Server) [pscustomobject]@{IsReadOnly=$false;Domain='target.example'}}
    function script:Get-ADRootDSE {[CmdletBinding()]param($Server) [pscustomobject]@{defaultNamingContext='DC=target,DC=example';configurationNamingContext='CN=Configuration,DC=target,DC=example'}}
    function script:Get-ADObject {[CmdletBinding()]param($Server,$SearchBase,$SearchScope,$LDAPFilter,$Properties,$ResultSetSize) if($script:Fake.SiteLinked){[pscustomobject]@{Name='LinkedSite'}}}
    function script:Get-GPO {
        [CmdletBinding()]param($Guid,$Domain,$Server,[switch]$All)
        if($All){return $script:Fake.Gpo}
        if([string]$Guid -ne [string]$script:Fake.Gpo.Id){throw 'Mock target GUID absent'}
        if($script:Fake.Gpo.DisplayName -eq $script:Fake.FailDisableName){$script:Fake.Gpo.GpoStatus='AllSettingsEnabled'}
        return $script:Fake.Gpo
    }
    function script:Get-GPOReport {
        [CmdletBinding()]param($Guid,$Domain,$Server,$ReportType,$Path)
        $script:Fake.SnapshotCalls++
        if($script:Fake.ConcurrentSettings -and $script:Fake.SnapshotCalls -ge 2){$script:Fake.Settings=$true}
        $extension='';$v=0;$links=''
        if($script:Fake.Settings){$extension='<ExtensionData><Extension xmlns:q="urn:test" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:type="q:RegistrySettings"><q:Policy><q:Name>Test</q:Name><q:State>Enabled</q:State></q:Policy></Extension></ExtensionData>';$v=1}
        if($script:Fake.Linked){$links='<LinksTo><SOMPath>target.example/OU</SOMPath></LinksTo>'}
        $xml="<GPO xmlns='http://www.microsoft.com/GroupPolicy/Settings'><Identifier><Identifier>{$Guid}</Identifier></Identifier>$links<Computer><VersionDirectory>$v</VersionDirectory><VersionSysvol>$v</VersionSysvol>$extension</Computer><User><VersionDirectory>0</VersionDirectory><VersionSysvol>0</VersionSysvol></User></GPO>"
        if($script:Fake.Settings -and $script:Fake.Gpo.DisplayName -eq $script:Fake.MismatchName){$xml=$xml.Replace('<q:State>Enabled</q:State>','')}
        if($Path){[IO.File]::WriteAllText($Path,$xml)}else{return $xml}
    }
    function script:Backup-GPO {
        [CmdletBinding()]param($Guid,$Domain,$Server,$Path)
        $script:Fake.BackupCalls++;if($script:Fake.FailBackup){throw 'Mock backup failure'}
        [pscustomobject]@{Id=[guid]::NewGuid().ToString()}
    }
    function script:New-GPO {
        [CmdletBinding()]param($Name,$Domain,$Server)
        $script:Fake.NewCalls++;$script:Fake.Gpo=[pscustomobject]@{Id=[guid]::NewGuid().ToString();DisplayName=$Name;GpoStatus='AllSettingsEnabled'};$script:Fake.Settings=$false
        return $script:Fake.Gpo
    }
    function script:Import-GPO {
        [CmdletBinding(SupportsShouldProcess=$true)]param($BackupId,$Path,$TargetGuid,$Domain,$Server,$MigrationTable)
        $script:Fake.ImportCalls++
        if($script:Fake.Gpo.GpoStatus -ne 'AllSettingsDisabled'){throw 'GPO was not disabled before import'}
        if($BackupId -ne $script:Fake.BackupId -and (!$script:Fake.ContainsKey('OtherBackup') -or $BackupId -ne $script:Fake.OtherBackup)){throw 'Source GPO ID confused with Backup ID'}
        if($TargetGuid -ne $script:Fake.Gpo.Id){throw 'Wrong target GUID'}
        if($script:Fake.FailImport -or $script:Fake.Gpo.DisplayName -eq $script:Fake.FailName){throw 'Mock import failure'}
        $script:Fake.Settings=(!$script:Fake.EmptyAfterImport)
        # Simulate the importer changing status: finally must disable it again.
        $script:Fake.Gpo.GpoStatus='AllSettingsEnabled'
    }
    function script:Test-Path {
        [CmdletBinding()]param([string]$LiteralPath)
        if($LiteralPath.StartsWith('\\')){return $true}
        Microsoft.PowerShell.Management\Test-Path @PSBoundParameters
    }
    function script:Get-ChildItem {
        [CmdletBinding()]param([string]$LiteralPath,[switch]$Directory,[switch]$Recurse,[switch]$File,[switch]$Force)
        if($LiteralPath.StartsWith('\\')){
            [pscustomobject]@{FullName=($LiteralPath.TrimEnd('\')+'\GPT.INI')}
            if($script:Fake.Payload){[pscustomobject]@{FullName=($LiteralPath+'\Machine\Registry.pol')}}
        }
        else{Microsoft.PowerShell.Management\Get-ChildItem @PSBoundParameters}
    }
} $sourceId $backupId $targetId
$script:passed=0
function Assert($Condition,[string]$Message){if(!$Condition){throw "FAIL: $Message"};$script:passed++;Write-Host "PASS: $Message"}
function Fails([scriptblock]$Action,[string]$Pattern){try{& $Action | Out-Null;return $false}catch{Write-Host "Expected error: $($_.Exception.Message)";return $_.Exception.Message -like $Pattern}}
function Params {
    @{ExcelPath=$excel;BackupPath=$backupRoot;TargetDomain='target.example';TargetServer='dc.target.example';Mode='Resume';PreviousReportPath=$historyPath;ReportPath=(Join-Path $dir ([guid]::NewGuid().ToString()+'.csv'))}
}
try{
    # Header compatibility tests exercise the incident before any directory writes.
    & $module {$script:Fake.Rows=@([pscustomobject]@{'GPO_Name'='Test policy';'GPO_ID'=$script:Fake.SourceId;'Final_Action'='To keep'})}
    $p=Params;$r=@(Invoke-GpoStaging @p)
    Assert ($r[0].Status -eq 'Preview') 'Underscore headers normalize to expected Excel columns'
    & $module {$script:Fake.Rows=@([pscustomobject]@{(" GPO"+[char]0xA0+"Name ")='Test policy';'GPO ID'=$script:Fake.SourceId;'Final Action'='To keep'})}
    $p=Params;$r=@(Invoke-GpoStaging @p)
    Assert ($r[0].Status -eq 'Preview') 'Nonbreaking and surrounding header spaces accepted'
    & $module {$script:Fake.Rows=@([pscustomobject]@{DisplayName='Test policy';SourceGpoId=$script:Fake.SourceId;FinalAction='To keep'})}
    $p=Params;$r=@(Invoke-GpoStaging @p)
    Assert ($r[0].Status -eq 'Preview') 'Explicit known DisplayName and SourceGpoId aliases accepted'
    & $module {$script:Fake.Rows=@([pscustomobject]@{'Wrong column'='Test policy';'GPO ID'=$script:Fake.SourceId;'Final Action'='To keep'})}
    $p=Params;$ok=Fails {Invoke-GpoStaging @p} '*Columns found:*'
    Assert ($ok -and (& $module {$script:Fake.ImportCalls}) -eq 0) 'Missing name header explains actual columns without writes'
    $p=Params;$p.NameColumn='Wrong column';$p.WorksheetName='Migration';$p.HeaderRow=3;$r=@(Invoke-GpoStaging @p)
    Assert ($r[0].Status -eq 'Preview' -and (& $module {$script:Fake.LastSheet}) -eq 'Migration' -and (& $module {$script:Fake.LastHeader}) -eq 3) 'Custom column, worksheet and header row passed through'
    & $module {$script:Fake.Rows=@([pscustomobject]@{'GPO Name'='Test policy';'GPO_Name'='Other';'GPO ID'=$script:Fake.SourceId;'Final Action'='To keep'})}
    $p=Params;$ok=Fails {Invoke-GpoStaging @p} '*ambiguous*'
    Assert $ok 'Conflicting normalized headers rejected rather than guessed'
    & $module {$script:Fake.Rows=@([pscustomobject]@{'GPO ID'=$script:Fake.SourceId;'GPO Name'='Test policy';'Final Action'='To keep'})}
    $p=Params;$result=@(Invoke-GpoStaging @p)
    Assert ($result[0].Status -eq 'Preview' -and (& $module {$script:Fake.ImportCalls}) -eq 0 -and (& $module {$script:Fake.Gpo.GpoStatus}) -eq 'AllSettingsEnabled') 'Default preview performs no import or status change'
    $p=Params;Invoke-GpoStaging @p -Apply -WhatIf | Out-Null
    Assert ((& $module {$script:Fake.ImportCalls}) -eq 0 -and (& $module {$script:Fake.BackupCalls}) -eq 0) 'WhatIf prevents GPO creation, backup and import'
    & $module {$script:Fake.Linked=$true}
    $p=Params;$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*NO GPO writes*'
    Assert ($ok -and (& $module {$script:Fake.ImportCalls}) -eq 0) 'Linked GPO blocks entire recovery batch'
    & $module {$script:Fake.Linked=$false;$script:Fake.SiteLinked=$true}
    $p=Params;$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*NO GPO writes*'
    Assert $ok 'Site links invisible in GPMC domain link list also block recovery'
    & $module {$script:Fake.SiteLinked=$false;$script:Fake.Payload=$true}
    $p=Params;$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*NO GPO writes*'
    Assert $ok 'Hidden SYSVOL payload blocks empty-shell recovery'
    & $module {$script:Fake.Payload=$false;$script:Fake.FailBackup=$true}
    $p=Params;$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*processing stopped*'
    Assert ($ok -and (& $module {$script:Fake.Gpo.GpoStatus}) -eq 'AllSettingsEnabled' -and (& $module {$script:Fake.ImportCalls}) -eq 0) 'Backup failure prevents import AND target status mutation'
    & $module {$script:Fake.FailBackup=$false;$script:Fake.FailImport=$true}
    $p=Params;$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*processing stopped*'
    $r=Import-Csv $p.ReportPath
    Assert ($ok -and $r.Status -eq 'Error' -and $r.TargetGpoId -eq $targetId -and $r.SafetyBackupId) 'Import failure retains target GUID and safety backup in report'
    Assert ((& $module {$script:Fake.Gpo.GpoStatus}) -eq 'AllSettingsDisabled') 'Failed import leaves target disabled'
    & $module {$script:Fake.FailImport=$false;$script:Fake.EmptyAfterImport=$true}
    $p=Params;$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*processing stopped*'
    Assert ($ok -and (Import-Csv $p.ReportPath).Detail -like '*empty*') 'Importer success with empty content is NOT reported as success'
    & $module {$script:Fake.EmptyAfterImport=$false}
    $p=Params;$r=@(Invoke-GpoStaging @p -Apply -Confirm:$false)
    Assert ($r[0].Status -eq 'ImportedVerifiedStructure') 'Recovery imports real settings into existing GUID and verifies structure'
    Assert ((& $module {$script:Fake.Gpo.GpoStatus}) -eq 'AllSettingsDisabled' -and (& $module {$script:Fake.NewCalls}) -eq 0) 'Recovery creates no new GPO and re-disables after import'
    $report=Import-Csv $p.ReportPath
    Assert ($report.ValueComparison -eq 'ReportedElementTextEqual' -and (Test-Path (Join-Path $report.ResultDirectory ($targetId+'-after.html')))) 'Value comparison and after-report exported'
    $p=Params;$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*NO GPO writes*'
    Assert $ok 'Populated GPO is never overwritten by recovery retry'
    & $module {$script:Fake.Settings=$false;$script:Fake.SnapshotCalls=0;$script:Fake.ConcurrentSettings=$true;$script:Fake.Gpo.GpoStatus='AllSettingsEnabled'}
    $p=Params;$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*processing stopped*'
    Assert ($ok -and (& $module {$script:Fake.Gpo.GpoStatus}) -eq 'AllSettingsEnabled') 'Concurrent content change detected before backup or disable'
    & $module {$script:Fake.Settings=$false;$script:Fake.ConcurrentSettings=$false}
    # Invalid source backup cannot create target shells.
    $old=Get-Content (Join-Path $backupFolder 'gpreport.xml') -Raw
    ReportXml $sourceId $false | Set-Content (Join-Path $backupFolder 'gpreport.xml')
    $p=Params;$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*NO GPO writes*'
    Assert $ok 'Empty source backup blocks import before any GPO changes'
    $old | Set-Content (Join-Path $backupFolder 'gpreport.xml')
    $p=Params;$p.Mode='ImportNew';$ok=Fails {Invoke-GpoStaging @p -Apply -Confirm:$false} '*NO GPO writes*'
    Assert $ok 'ImportNew does not overwrite existing same-name GPO'
    & $module {$script:Fake.Rows=@([pscustomobject]@{'GPO ID'=$script:Fake.SourceId;'GPO Name'='New policy';'Final Action'='To keep'})}
    $p=Params;$p.Mode='ImportNew';$r=@(Invoke-GpoStaging @p -Apply -Confirm:$false)
    Assert ($r[0].Status -eq 'ImportedVerifiedStructure' -and (& $module {$script:Fake.NewCalls}) -eq 1) 'Fresh import creates, disables, imports and verifies without Set-GPO or Get-GPOBackup'
    $ok=Fails {Invoke-GpoStaging @p} '*NEW ReportPath*'
    Assert $ok 'Existing report is never overwritten'
    # Distinct source GUIDs/backups allow a real two-row batch to exercise continuation.
    $secondSource=[guid]::NewGuid().ToString();$secondBackup=[guid]::NewGuid().ToString()
    $secondFolder=Join-Path $backupRoot ('{'+$secondBackup+'}')
    [void][IO.Directory]::CreateDirectory((Join-Path $secondFolder 'DomainSysvol/GPO'))
    $info.Replace($sourceId,$secondSource).Replace($backupId,$secondBackup) | Set-Content (Join-Path $secondFolder 'bkupInfo.xml')
    ReportXml $secondSource $true | Set-Content (Join-Path $secondFolder 'gpreport.xml')
    # The mock importer accepts either valid backup ID.
    & $module {param($other)$script:Fake.OtherBackup=$other} $secondBackup
    & $module {param($second)
        $script:Fake.FailName='Batch bad'
        $script:Fake.Rows=@(
            [pscustomobject]@{'GPO ID'=$script:Fake.SourceId;'GPO Name'='Batch bad';'Final Action'='To keep'},
            [pscustomobject]@{'GPO ID'=$second;'GPO Name'='Batch good';'Final Action'='To keep'}
        )
    } $secondSource
    $p=Params;$p.Mode='ImportNew';$r=@(Invoke-GpoStaging @p -Apply -ContinueOnError -Confirm:$false)
    Assert ($r.Count -eq 2 -and $r[0].Status -eq 'Error' -and $r[1].Status -eq 'ImportedVerifiedStructure') 'ContinueOnError imports next GPO after actual import error'
    $errors=Import-Csv ([IO.Path]::ChangeExtension($p.ReportPath,'errors.csv'))
    Assert ($errors.Name -eq 'Batch bad' -and $errors.TargetGpoId -and $errors.ErrorTimeUtc) 'Companion error CSV records GPO identity, detail and UTC timestamp'
    & $module {param($second)
        $script:Fake.FailName='';$script:Fake.MismatchName='Mismatch bad'
        $script:Fake.Rows=@(
            [pscustomobject]@{'GPO ID'=$script:Fake.SourceId;'GPO Name'='Mismatch bad';'Final Action'='To keep'},
            [pscustomobject]@{'GPO ID'=$second;'GPO Name'='Mismatch good';'Final Action'='To keep'}
        )
    } $secondSource
    $p=Params;$p.Mode='ImportNew';$r=@(Invoke-GpoStaging @p -Apply -ContinueOnError -Confirm:$false)
    Assert ($r[0].Status -eq 'Error' -and $r[1].Status -eq 'ImportedVerifiedStructure') 'XML structural mismatch remains Error while next GPO continues'
    Assert ((Import-Csv ([IO.Path]::ChangeExtension($p.ReportPath,'errors.csv'))).Detail -like '*structure differs*') 'Structural validation is logged rather than silently bypassed'
    & $module {param($second)
        $script:Fake.MismatchName='';$script:Fake.FailDisableName='Disable bad'
        $script:Fake.Rows=@(
            [pscustomobject]@{'GPO ID'=$script:Fake.SourceId;'GPO Name'='Disable bad';'Final Action'='To keep'},
            [pscustomobject]@{'GPO ID'=$second;'GPO Name'='Disable later';'Final Action'='To keep'}
        )
    } $secondSource
    $p=Params;$p.Mode='ImportNew';$ok=Fails {Invoke-GpoStaging @p -Apply -ContinueOnError -Confirm:$false} '*processing stopped*'
    $r=Import-Csv $p.ReportPath
    Assert ($ok -and $r[0].Status -eq 'Error' -and $r[1].Status -eq 'Ready') 'Failure to maintain disabled state still halts batch with ContinueOnError'
    Assert ((Import-Csv ([IO.Path]::ChangeExtension($p.ReportPath,'errors.csv'))).Detail -like '*CRITICAL DISABLE FAILURE*') 'Critical disable failure persists in companion error CSV'
    Write-Host "PASSED $script:passed synthetic assertions"
}
catch{Get-ChildItem -LiteralPath $dir -Filter *.csv | ForEach-Object {Get-Content $_.FullName};throw}
finally{Remove-Item -LiteralPath $dir -Recurse -Force}
