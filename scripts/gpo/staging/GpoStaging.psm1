#Requires -Version 5.1
Set-StrictMode -Version Latest
function Read-StagingXml([string]$Path) {
    $settings=New-Object Xml.XmlReaderSettings
    $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver=$null
    $reader=[Xml.XmlReader]::Create($Path,$settings)
    try{$doc=New-Object Xml.XmlDocument;$doc.XmlResolver=$null;$doc.Load($reader);return ,$doc}finally{$reader.Dispose()}
}
function Read-StagingXmlText([string]$Text) {
    $settings=New-Object Xml.XmlReaderSettings;$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit;$settings.XmlResolver=$null
    $inputReader=New-Object IO.StringReader($Text);$reader=[Xml.XmlReader]::Create($inputReader,$settings)
    try{$doc=New-Object Xml.XmlDocument;$doc.XmlResolver=$null;$doc.Load($reader);return ,$doc}finally{$reader.Dispose();$inputReader.Dispose()}
}
function Get-RequiredXmlValue($Xml,[string]$Name) {
    $nodes=@($Xml.SelectNodes("//*[local-name()='$Name']"))
    if($nodes.Count -ne 1 -or [string]::IsNullOrWhiteSpace($nodes[0].InnerText)){throw "Missing/ambiguous backup metadata: $Name"}
    return $nodes[0].InnerText.Trim()
}
function Get-StagingBackupCatalog {
    [CmdletBinding()]param([Parameter(Mandatory)][string]$BackupPath)
    $ErrorActionPreference='Stop'
    foreach($folder in @(Get-ChildItem -LiteralPath $BackupPath -Directory)){
        $info=Join-Path $folder.FullName 'bkupInfo.xml'
        if(!(Test-Path -LiteralPath $info)){continue}
        $xml=Read-StagingXml $info
        $id=([guid](Get-RequiredXmlValue $xml 'ID')).ToString()
        $sourceId=([guid](Get-RequiredXmlValue $xml 'GPOGuid')).ToString()
        if(([guid]$folder.Name).ToString() -ne $id){throw "Backup folder / backup ID mismatch: $($folder.FullName)"}
        $time=[DateTimeOffset]::Parse((Get-RequiredXmlValue $xml 'BackupTime'),[Globalization.CultureInfo]::InvariantCulture)
        $report=Join-Path $folder.FullName 'gpreport.xml'
        if(!(Test-Path -LiteralPath $report)){throw "Missing gpreport.xml: $($folder.FullName)"}
        if(!(Test-Path -LiteralPath (Join-Path $folder.FullName 'DomainSysvol\GPO'))){throw "Missing DomainSysvol/GPO: $($folder.FullName)"}
        [pscustomobject]@{BackupId=$id;SourceGpoId=$sourceId;Name=(Get-RequiredXmlValue $xml 'GPODisplayName');Time=$time;Folder=$folder.FullName;Report=$report}
    }
}
function Get-StagingTreeHash([string]$Folder) {
    $root=(Get-Item -LiteralPath $Folder -ErrorAction Stop).FullName.TrimEnd([char[]]'\/')
    $lines=@(Get-ChildItem -LiteralPath $root -File -Recurse -Force -ErrorAction Stop | Sort-Object FullName | ForEach-Object {
        '{0}|{1}' -f $_.FullName.Substring($root.Length).Replace('\','/'),(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
    })
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($lines -join "`n"))))).Replace('-','')}finally{$sha.Dispose()}
}
function Get-StagingShape($Xml) {
    if($Xml.DocumentElement.LocalName -ne 'GPO'){throw 'Expected a single GPO XML report.'}
    $result=[ordered]@{}
    foreach($section in @('Computer','User')){
        $node=$Xml.DocumentElement.SelectSingleNode("./*[local-name()='$section']")
        if(!$node){throw "Missing $section report section."}
        foreach($field in @('VersionDirectory','VersionSysvol')){
            $v=$node.SelectSingleNode("./*[local-name()='$field']")
            if(!$v){throw "Missing $section/$field."}
            $result[$section+$field]=[long]$v.InnerText
        }
        $extensions=@($node.SelectNodes("./*[local-name()='ExtensionData']/*[local-name()='Extension']"))
        # Structural verification deliberately ignores values changed by migration tables.
        $shape=New-Object 'System.Collections.Generic.List[string]'
        $leaves=New-Object 'System.Collections.Generic.List[string]'
        foreach($ext in $extensions){
            foreach($element in @($ext.SelectNodes('.//*'))){
                $path=New-Object 'System.Collections.Generic.List[string]';$p=$element
                while($p -and $p -ne $ext){$path.Insert(0,$p.LocalName);$p=$p.ParentNode}
                $pathText=($path -join '/')
                $shape.Add($pathText)
                if(@($element.SelectNodes('./*')).Count -eq 0){$leaves.Add($pathText+'='+$element.InnerText)}
            }
        }
        $result[$section+'Extensions']=$extensions.Count
        $result[$section+'Shape']=(@($shape.ToArray() | Sort-Object) -join "`n")
        $result[$section+'Values']=(@($leaves.ToArray() | Sort-Object) -join "`n")
    }
    $result['HasSettings']=($result.ComputerExtensions -gt 0 -or $result.UserExtensions -gt 0)
    $result['Links']=@($Xml.DocumentElement.SelectNodes("./*[local-name()='LinksTo']")).Count
    return [pscustomobject]$result
}
function Get-RecoveryTargetGuid($Row) {
    $values=New-Object 'System.Collections.Generic.List[string]'
    if($Row.PSObject.Properties.Name -contains 'TargetGpoId' -and [string]$Row.TargetGpoId){$values.Add(([guid]$Row.TargetGpoId).ToString())}
    foreach($m in [regex]::Matches([string]$Row.Detail,'(?i)GPO\s+cible\s+\{?([0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12})\}?')){$values.Add(([guid]$m.Groups[1].Value).ToString())}
    $unique=@($values.ToArray() | Sort-Object -Unique)
    if($unique.Count -ne 1){throw 'Missing or conflicting target GUID in previous report.'}
    return $unique[0]
}
function Set-StagingDisabled($Gpo,[string]$Domain,[string]$Server) {
    $Gpo.GpoStatus='AllSettingsDisabled'
    $check=Get-GPO -Guid $Gpo.Id -Domain $Domain -Server $Server -ErrorAction Stop
    if([string]$check.GpoStatus -ne 'AllSettingsDisabled'){throw "CRITICAL: GPO $($Gpo.Id) is not disabled."}
    return $check
}
function Assert-StagingEmpty($Gpo,$Xml,[string]$Domain,[string]$Server) {
    $shape=Get-StagingShape $Xml
    if($shape.Links){throw 'Target GPO has domain/OU links; recovery blocked.'}
    if($shape.HasSettings -or $shape.ComputerVersionDirectory -ne 0 -or $shape.ComputerVersionSysvol -ne 0 -or $shape.UserVersionDirectory -ne 0 -or $shape.UserVersionSysvol -ne 0){throw 'Target GPO is not an empty version-0 shell; recovery blocked.'}
    $folder='\\{0}\SYSVOL\{1}\Policies\{{{2}}}' -f $Server,$Domain,$Gpo.Id
    if(!(Test-Path -LiteralPath $folder -ErrorAction Stop)){throw "SYSVOL folder unavailable: $folder"}
    $payload=@(Get-ChildItem -LiteralPath $folder -Recurse -File -Force -ErrorAction Stop | Where-Object { $_.FullName -ne ($folder.TrimEnd('\')+'\GPT.INI') })
    if($payload.Count){throw 'Target SYSVOL contains files other than GPT.INI; recovery blocked.'}
}
function Assert-StagingNoLinks([string]$Guid,[string]$DomainDN,[string]$ConfigurationNC,[string]$Server) {
    foreach($base in @($DomainDN,('CN=Sites,'+$ConfigurationNC))){
        $links=@(Get-ADObject -Server $Server -SearchBase $base -SearchScope Subtree -LDAPFilter ('(gPLink=*{'+([guid]$Guid).ToString()+'}*)') -Properties gPLink -ResultSetSize 1 -ErrorAction Stop)
        if($links.Count){throw 'GPO has a domain/OU/site link (including disabled links); import blocked.'}
    }
}
function Assert-StagingImported($SourceShape,$TargetShape) {
    if($TargetShape.Links){throw 'Target GPO is linked; inspection required.'}
    if(!$TargetShape.HasSettings){throw 'Post-import report is empty.'}
    foreach($section in @('Computer','User')){
        if($SourceShape.($section+'Extensions') -ne $TargetShape.($section+'Extensions') -or $SourceShape.($section+'Shape') -ne $TargetShape.($section+'Shape')){throw "$section settings structure differs from source backup."}
        if($TargetShape.($section+'Extensions') -gt 0 -and $TargetShape.($section+'VersionDirectory') -eq 0){throw "$section reported settings but revision is zero."}
        if($TargetShape.($section+'VersionDirectory') -ne $TargetShape.($section+'VersionSysvol')){throw "$section AD/SYSVOL version mismatch on selected DC."}
    }
}
function Normalize-StagingHeader([string]$Name) {
    return ([regex]::Replace($Name.Normalize([Text.NormalizationForm]::FormKC),'[^\p{L}\p{Nd}]','')).ToLowerInvariant()
}
function Resolve-StagingColumn($Row,[string]$Requested,[string]$Default,[string[]]$Aliases) {
    $properties=@($Row.PSObject.Properties)
    $names=@($properties | ForEach-Object {$_.Name})
    $wanted=@(Normalize-StagingHeader $Requested)
    if($Requested -eq $Default){$wanted+=@($Aliases | ForEach-Object {Normalize-StagingHeader $_})}
    $found=@($names | Where-Object {(Normalize-StagingHeader $_) -in $wanted})
    if($found.Count -ne 1){throw "Missing or ambiguous Excel column '$Requested'. Columns found: $($names -join ' | '). Specify -NameColumn, -IdColumn, -ActionColumn, -WorksheetName and/or -HeaderRow to match the workbook."}
    return $found[0]
}
function Convert-StagingExcelRows($Rows,[string]$NameColumn,[string]$IdColumn,[string]$ActionColumn) {
    if(!$Rows.Count){throw 'Excel import returned no rows. Check WorksheetName and HeaderRow.'}
    $name=Resolve-StagingColumn $Rows[0] $NameColumn 'GPO Name' @('GPOName','GPODisplayName','DisplayName','Nom GPO')
    $id=Resolve-StagingColumn $Rows[0] $IdColumn 'GPO ID' @('GpoId','SourceGpoId','GPO GUID')
    $action=Resolve-StagingColumn $Rows[0] $ActionColumn 'Final Action' @('FinalAction','Action finale')
    Write-Verbose "Excel columns: Name='$name', ID='$id', Action='$action'"
    foreach($row in $Rows){
        foreach($column in @($name,$id,$action)){
            if($row.PSObject.Properties.Name -notcontains $column){throw "Inconsistent Excel row: missing '$column'. No GPO writes performed."}
        }
        [pscustomobject]@{Name=([string]$row.PSObject.Properties[$name].Value).Trim();SourceGpoId=([string]$row.PSObject.Properties[$id].Value).Trim();Action=([string]$row.PSObject.Properties[$action].Value).Trim()}
    }
}

function Invoke-GpoStaging {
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
    $ErrorActionPreference='Stop'
    Import-Module GroupPolicy -ErrorAction Stop
    Import-Module ImportExcel -ErrorAction Stop
    Import-Module ActiveDirectory -ErrorAction Stop
    foreach($path in @($ExcelPath,$BackupPath)){if(!(Test-Path -LiteralPath $path)){throw "Path not found: $path"}}
    if($MigrationTable -and !(Test-Path -LiteralPath $MigrationTable)){throw 'Migration table not found.'}
    if($Mode -eq 'Resume' -and (!$PreviousReportPath -or !(Test-Path -LiteralPath $PreviousReportPath))){throw 'Resume requires an existing PreviousReportPath.'}
    $domain=Get-ADDomain -Identity $TargetDomain -Server $TargetServer -ErrorAction Stop
    if([string]$domain.DNSRoot -ine $TargetDomain){throw 'Target DC/domain mismatch.'}
    $dc=Get-ADDomainController -Identity $TargetServer -Server $TargetServer -ErrorAction Stop
    if($dc.IsReadOnly){throw 'Target DC is read-only.'}
    $rootDse=Get-ADRootDSE -Server $TargetServer -ErrorAction Stop
    if([string]$dc.Domain -ine $TargetDomain -or [string]$rootDse.defaultNamingContext -ine [string]$domain.DistinguishedName){throw 'Selected DC does not host the target domain.'}
    $catalog=@(Get-StagingBackupCatalog $BackupPath)
    if(!$catalog.Count){throw 'No native GPMC backups found at the backup root.'}
    $excelArgs=@{Path=$ExcelPath;StartRow=$HeaderRow;ErrorAction='Stop'}
    if($WorksheetName){$excelArgs.WorksheetName=$WorksheetName}
    $rawRows=@(Import-Excel @excelArgs)
    $normalized=@(Convert-StagingExcelRows $rawRows $NameColumn $IdColumn $ActionColumn)
    $selected=@($normalized | Where-Object Action -ieq 'To keep')
    if($OnlyName){$selected=@($selected | Where-Object Name -in $OnlyName)}
    if($ExcludeName){$selected=@($selected | Where-Object Name -notin $ExcludeName)}
    if(!$selected.Count){throw 'No selected GPO rows.'}
    $history=@();if($Mode -eq 'Resume'){$history=@(Import-Csv -LiteralPath $PreviousReportPath)}
    $runId=[guid]::NewGuid().ToString()
    $fullReport=[IO.Path]::GetFullPath($ReportPath)
    if(Test-Path -LiteralPath $fullReport){throw 'Choose a NEW ReportPath; reports are never overwritten.'}
    $errorReport=[IO.Path]::ChangeExtension($fullReport,'errors.csv')
    if(Test-Path -LiteralPath $errorReport){throw 'Choose a NEW ReportPath; companion error report already exists.'}
    $reportDir=Split-Path -Parent $fullReport
    if(!(Test-Path -LiteralPath $reportDir)){throw 'Report parent directory must already exist.'}
    $runDir=Join-Path $reportDir ('GpoStaging-'+$runId)
    $pre=@();$seenIds=@{};$seenNames=@{};$seenTargets=@{}
    $existing=@(Get-GPO -All -Domain $TargetDomain -Server $TargetServer -ErrorAction Stop)
    $migrationHash='';if($MigrationTable){$migrationHash=(Get-FileHash -LiteralPath $MigrationTable -Algorithm SHA256).Hash}
    foreach($row in $selected){
        $name=$row.Name;$sourceId=$row.SourceGpoId;$entry=$null
        try{
            $sourceId=([guid]$sourceId).ToString()
            if(!$name){throw 'Empty GPO Name.'}
            if($seenIds.ContainsKey($sourceId) -or $seenNames.ContainsKey($name)){throw 'Duplicate source GUID or target name in Excel.'}
            $seenIds[$sourceId]=$true;$seenNames[$name]=$true
            $matches=@($catalog | Where-Object SourceGpoId -eq $sourceId | Sort-Object Time -Descending)
            if(!$matches.Count){throw 'No backup for source GPO GUID.'}
            if($matches.Count -gt 1 -and $matches[0].Time -eq $matches[1].Time){throw 'Ambiguous newest backup timestamp.'}
            $backup=$matches[0];$sourceXml=Read-StagingXml $backup.Report
            $reportId=$sourceXml.DocumentElement.SelectSingleNode("./*[local-name()='Identifier']/*[local-name()='Identifier']")
            if(!$reportId -or ([guid]$reportId.InnerText).ToString() -ne $sourceId){throw 'Backup report source GUID differs from Excel/metadata.'}
            $sourceShape=Get-StagingShape $sourceXml
            if(!$sourceShape.HasSettings){throw 'Source backup has no reported settings; import blocked.'}
            $targetId='';$target=$null
            if($Mode -eq 'Resume'){
                $prior=@($history | Where-Object { $_.SourceGpoId -and ([string]$_.SourceGpoId).Trim('{}') -ieq $sourceId })
                if($prior.Count -ne 1){throw 'Expected exactly one previous report row for source GUID.'}
                if($prior[0].Status -ne 'Error' -or [string]$prior[0].Detail -notmatch 'Set-GPO'){throw 'Resume accepts only recorded Set-GPO failures.'}
                if([string]$prior[0].Name -ine $name){throw 'Excel name differs from previous report.'}
                $targetId=Get-RecoveryTargetGuid $prior[0]
                if($seenTargets.ContainsKey($targetId)){throw 'Multiple source rows point at one target GUID.'};$seenTargets[$targetId]=$true
                $target=Get-GPO -Guid $targetId -Domain $TargetDomain -Server $TargetServer -ErrorAction Stop
                if($target.DisplayName -ine $name){throw 'Target name/GUID mismatch.'}
                $targetXml=Read-StagingXmlText (Get-GPOReport -Guid $targetId -Domain $TargetDomain -Server $TargetServer -ReportType Xml -ErrorAction Stop)
                Assert-StagingEmpty $target $targetXml $TargetDomain $TargetServer
                Assert-StagingNoLinks $targetId $domain.DistinguishedName $rootDse.configurationNamingContext $TargetServer
            }
            elseif(@($existing | Where-Object DisplayName -eq $name).Count){throw 'Target name already exists. ImportNew will not overwrite it.'}
            $entry=[pscustomobject]@{SourceGpoId=$sourceId;Name=$name;TargetGpoId=$targetId;BackupId=$backup.BackupId;BackupFolder=$backup.Folder;BackupHash=(Get-StagingTreeHash $backup.Folder);SourceShape=$sourceShape;Status='Ready';Detail='';SafetyBackupId='';ResultDirectory=$runDir;Stage='Preflight';ValueComparison='NotRun';ErrorTimeUtc=''}
        }
        catch{$entry=[pscustomobject]@{SourceGpoId=$sourceId;Name=$name;TargetGpoId='';BackupId='';BackupFolder='';BackupHash='';SourceShape=$null;Status='Blocked';Detail=$_.Exception.Message;SafetyBackupId='';ResultDirectory=$runDir;Stage='Preflight';ValueComparison='NotRun';ErrorTimeUtc=''}}
        $pre+=,$entry
    }
    # Any preflight blocker prevents ALL writes for the selected batch.
    $blocked=@($pre | Where-Object Status -eq 'Blocked').Count
    [IO.Directory]::CreateDirectory($runDir) | Out-Null
    $writeReport={
        $pre | Select-Object SourceGpoId,Name,TargetGpoId,BackupId,BackupHash,Status,Stage,Detail,SafetyBackupId,ValueComparison,ResultDirectory,ErrorTimeUtc |
            Export-Csv -LiteralPath $fullReport -NoTypeInformation -Encoding UTF8 -WhatIf:$false -ErrorAction Stop
        $errorRows=@($pre | Where-Object { $_.Status -in @('Error','Blocked') })
        if($errorRows.Count){
            $errorRows | Select-Object SourceGpoId,Name,TargetGpoId,BackupId,Status,Stage,Detail,ErrorTimeUtc,ResultDirectory |
                Export-Csv -LiteralPath $errorReport -NoTypeInformation -Encoding UTF8 -WhatIf:$false -ErrorAction Stop
        }
        else{
            [IO.File]::WriteAllText($errorReport,'"SourceGpoId","Name","TargetGpoId","BackupId","Status","Stage","Detail","ErrorTimeUtc","ResultDirectory"'+[Environment]::NewLine)
        }
    }
    & $writeReport
    if($blocked){throw "$blocked blocked preflight rows. NO GPO writes performed. Report: $fullReport"}
    if(!$Apply){foreach($e in $pre){$e.Status='Preview';$e.Detail='No GPO writes. Use -Apply after reviewing this report.'};& $writeReport;return $pre | Select-Object Name,TargetGpoId,Status,Detail}
    foreach($e in $pre){
        if(!$PSCmdlet.ShouldProcess("$TargetDomain / $($e.Name) / $($e.TargetGpoId)",'Back up target, disable, import settings and verify')){$e.Status='WhatIfOrDeclined';continue}
        $gpo=$null;$operationError=$null;$mayDisable=$false;$criticalFailure=$false
        try{
            if((Get-StagingTreeHash $e.BackupFolder) -ne $e.BackupHash){throw 'Source backup changed since preflight.'}
            if($MigrationTable -and (Get-FileHash -LiteralPath $MigrationTable -Algorithm SHA256).Hash -ne $migrationHash){throw 'Migration table changed since preflight.'}
            if($Mode -eq 'Resume'){
                $gpo=Get-GPO -Guid $e.TargetGpoId -Domain $TargetDomain -Server $TargetServer -ErrorAction Stop
                if($gpo.DisplayName -ine $e.Name){throw 'Target name changed since preflight.'}
                $before=Get-GPOReport -Guid $gpo.Id -Domain $TargetDomain -Server $TargetServer -ReportType Xml -ErrorAction Stop
                Assert-StagingEmpty $gpo (Read-StagingXmlText $before) $TargetDomain $TargetServer
                Assert-StagingNoLinks $e.TargetGpoId $domain.DistinguishedName $rootDse.configurationNamingContext $TargetServer
                $safety=Join-Path $runDir 'SafetyBackups';[IO.Directory]::CreateDirectory($safety) | Out-Null
                $e.Stage='BackupTarget'
                $saved=Backup-GPO -Guid $gpo.Id -Domain $TargetDomain -Server $TargetServer -Path $safety -ErrorAction Stop
                if(!$saved -or !$saved.Id){throw 'Target backup did not return a backup ID.'}
                $e.SafetyBackupId=[string]$saved.Id
                [IO.File]::WriteAllText((Join-Path $runDir ($e.TargetGpoId+'-before.xml')),[string]$before)
                $mayDisable=$true
            }
            else{
                # Recheck to prevent overwriting a same-name GPO created after preflight.
                if(@(Get-GPO -All -Domain $TargetDomain -Server $TargetServer -ErrorAction Stop | Where-Object DisplayName -eq $e.Name).Count){throw 'Target name appeared after preflight.'}
                $e.Stage='CreateTarget'
                $gpo=New-GPO -Name $e.Name -Domain $TargetDomain -Server $TargetServer -ErrorAction Stop
                $e.TargetGpoId=[string]$gpo.Id;$mayDisable=$true
            }
            Assert-StagingNoLinks $e.TargetGpoId $domain.DistinguishedName $rootDse.configurationNamingContext $TargetServer
            $e.Status='InProgress';$e.Stage='DisableBeforeImport';& $writeReport
            $gpo=Set-StagingDisabled $gpo $TargetDomain $TargetServer
            $e.Stage='ImportSettings';& $writeReport
            $p=@{BackupId=$e.BackupId;Path=$BackupPath;TargetGuid=$e.TargetGpoId;Domain=$TargetDomain;Server=$TargetServer;Confirm=$false;ErrorAction='Stop'}
            if($MigrationTable){$p.MigrationTable=$MigrationTable}
            Import-GPO @p | Out-Null
            $e.Stage='VerifyContent'
        }
        catch{$operationError=$_.Exception.Message}
        finally{
            # Always re-disable after an import, even if the import failed.
            if($gpo -and $mayDisable){try{$gpo=Set-StagingDisabled $gpo $TargetDomain $TargetServer}catch{$criticalFailure=$true;$operationError=([string]$operationError+' | CRITICAL DISABLE FAILURE: '+$_.Exception.Message)}}
        }
        if(!$operationError){
            try{
                $after=Get-GPOReport -Guid $e.TargetGpoId -Domain $TargetDomain -Server $TargetServer -ReportType Xml -ErrorAction Stop
                [IO.File]::WriteAllText((Join-Path $runDir ($e.TargetGpoId+'-after.xml')),[string]$after)
                Get-GPOReport -Guid $e.TargetGpoId -Domain $TargetDomain -Server $TargetServer -ReportType Html -Path (Join-Path $runDir ($e.TargetGpoId+'-after.html')) -ErrorAction Stop
                $shape=Get-StagingShape (Read-StagingXmlText $after)
                Assert-StagingImported $e.SourceShape $shape
                Assert-StagingNoLinks $e.TargetGpoId $domain.DistinguishedName $rootDse.configurationNamingContext $TargetServer
                $equal=($e.SourceShape.ComputerValues -ceq $shape.ComputerValues -and $e.SourceShape.UserValues -ceq $shape.UserValues)
                $e.ValueComparison=if($equal){'ReportedElementTextEqual'}else{'DifferentReviewRequired'}
                $final=Get-GPO -Guid $e.TargetGpoId -Domain $TargetDomain -Server $TargetServer -ErrorAction Stop
                if([string]$final.GpoStatus -ne 'AllSettingsDisabled'){$criticalFailure=$true;throw 'CRITICAL: GPO is not disabled at final check.'}
                $e.Status=if($equal){'ImportedVerifiedStructure'}else{'ImportedReviewRequired'}
                $e.Stage='Complete';$e.Detail='Unlinked; disabled; XML structure checked. Review values, references, scripts, ACLs and WMI before deployment.'
            }
            catch{$operationError=$_.Exception.Message}
        }
        if($operationError){
            $e.Status='Error';$e.Detail=$operationError;$e.ErrorTimeUtc=(Get-Date).ToUniversalTime().ToString('o')
            & $writeReport
            if($ContinueOnError -and !$criticalFailure){
                Write-Warning "GPO error recorded: $($e.Name) | $operationError | Continuing. Errors: $errorReport" -WarningAction Continue
                continue
            }
            throw "GPO processing stopped at $($e.Name). See $fullReport"
        }
        & $writeReport
    }
    & $writeReport
    Write-Host "Main report: $fullReport | Error report: $errorReport"
    $pre | Select-Object Name,TargetGpoId,Status,Detail
}
Export-ModuleMember -Function Invoke-GpoStaging
