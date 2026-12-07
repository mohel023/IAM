#Requires -Version 5.1
# Windows PowerShell: powershell.exe -STA -File .\Start-ADGroupAuditor.ps1
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'ADGroupAuditor.psm1') -Force
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$form=New-Object Windows.Forms.Form
$form.Text='AD Group Auditor v2 - Plan and repair';$form.Size=New-Object Drawing.Size(1250,850);$form.StartPosition='CenterScreen'
$boxes=@{}
$y=15
foreach($name in @('Source snapshot','Target snapshot','Output folder','Mapping CSV (optional)','Target DC')){
    $label=New-Object Windows.Forms.Label;$label.Text=$name;$label.SetBounds(10,$y,160,25);$form.Controls.Add($label)
    $box=New-Object Windows.Forms.TextBox;$box.SetBounds(175,$y,890,25);$form.Controls.Add($box);$boxes[$name]=$box
    if($name -ne 'Target DC'){
        $button=New-Object Windows.Forms.Button;$button.Text='Browse';$button.SetBounds(1080,$y,130,25)
        $folder=($name -eq 'Output folder')
        $button.Add_Click({
            if($folder){$d=New-Object Windows.Forms.FolderBrowserDialog;if($d.ShowDialog() -eq 'OK'){$box.Text=$d.SelectedPath}}
            else{$d=New-Object Windows.Forms.OpenFileDialog;if($d.ShowDialog() -eq 'OK'){$box.Text=$d.FileName}}
        }.GetNewClosure());$form.Controls.Add($button)
    }
    $y+=35
}
$principals=New-Object Windows.Forms.CheckBox;$principals.Text='Include users / computers / service accounts (default: group links only)';$principals.SetBounds(15,195,730,25);$form.Controls.Add($principals)
$acceptSam=New-Object Windows.Forms.CheckBox;$acceptSam.Text='I validated the sAMAccountName matches';$acceptSam.SetBounds(760,195,450,25);$form.Controls.Add($acceptSam)
$compare=New-Object Windows.Forms.Button;$compare.Text='Build plan';$compare.SetBounds(15,230,150,32);$form.Controls.Add($compare)
$apply=New-Object Windows.Forms.Button;$apply.Text='Apply selected Ready rows';$apply.SetBounds(180,230,240,32);$apply.Enabled=$false;$form.Controls.Add($apply)
$select=New-Object Windows.Forms.Button;$select.Text='Select all Ready rows';$select.SetBounds(435,230,200,32);$form.Controls.Add($select)
$summary=New-Object Windows.Forms.Label;$summary.SetBounds(15,275,1190,45);$summary.Text='Build a plan first. No AD changes occur during planning.';$form.Controls.Add($summary)
$grid=New-Object Windows.Forms.DataGridView;$grid.SetBounds(15,330,1190,455);$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.MultiSelect=$true;$grid.SelectionMode='FullRowSelect';$grid.AutoSizeColumnsMode='DisplayedCells';$form.Controls.Add($grid)
$script:plan=$null;$script:planPath=$null
$compare.Add_Click({
    try{
        $apply.Enabled=$false
        $p=@{SourcePath=$boxes['Source snapshot'].Text;TargetPath=$boxes['Target snapshot'].Text;OutputDirectory=$boxes['Output folder'].Text;IncludePrincipals=$principals.Checked}
        if($boxes['Mapping CSV (optional)'].Text){$p.MappingCsv=$boxes['Mapping CSV (optional)'].Text}
        $script:plan=New-ADGRepairPlan @p
        $script:planPath=Join-Path $p.OutputDirectory 'Plan.json'
        $table=New-Object System.Data.DataTable
        foreach($col in @('Id','Status','Reason','SourceGroup','SourceMember','MemberType','MatchMethod','SourceDN')){[void]$table.Columns.Add($col)}
        foreach($op in $script:plan.Operations){$row=$table.NewRow();foreach($col in $table.Columns){$row[$col.ColumnName]=[string]$op.($col.ColumnName)};[void]$table.Rows.Add($row)}
        $grid.DataSource=$table;$grid.ClearSelection()
        $ready=@($script:plan.Operations | Where-Object Status -eq 'Ready').Count
        $blocked=@($script:plan.Operations | Where-Object Status -eq 'Blocked').Count
        $summary.Text="Ready: $ready | Blocked: $blocked. Review Memberships.csv, Depths.csv and TargetExtras.csv in the output folder."
        $apply.Enabled=($ready -gt 0)
    }catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Planning error')}
})
$select.Add_Click({$grid.ClearSelection();foreach($row in $grid.Rows){if([string]$row.Cells['Status'].Value -eq 'Ready'){$row.Selected=$true}}})
$apply.Add_Click({
    try{
        if(!$boxes['Target DC'].Text){throw 'Enter the writable target DC FQDN.'}
        $ids=@($grid.SelectedRows | Where-Object { [string]$_.Cells['Status'].Value -eq 'Ready' } | ForEach-Object {[string]$_.Cells['Id'].Value})
        if(!$ids.Count){throw 'Select one or more Ready rows.'}
        $answer=[Windows.Forms.MessageBox]::Show("Add $($ids.Count) direct memberships on $($boxes['Target DC'].Text)? No existing memberships will be removed.",'Apply reviewed plan','YesNo','Warning')
        if($answer -ne 'Yes'){return}
        $journal=Join-Path $boxes['Output folder'].Text ('Repair-'+[guid]::NewGuid().ToString()+'.jsonl')
        $result=@(Invoke-ADGRepair -PlanPath $script:planPath -TargetServer $boxes['Target DC'].Text -JournalPath $journal -OperationIds $ids -AcceptSamMatching:$acceptSam.Checked -Apply -Confirm:$false)
        $summary.Text="Verified additions: $($result.Count). Journal: $journal. Re-export target and build a NEW plan."
        $apply.Enabled=$false
    }catch{
        $apply.Enabled=$false
        [void][Windows.Forms.MessageBox]::Show(($_.Exception.Message + "`nInspect any repair journal; re-export target before retrying."),'Repair stopped')
    }
})
[void]$form.ShowDialog()
