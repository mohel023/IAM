Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$form=New-Object Windows.Forms.Form
$form.Text='AD Group Migration Auditor - Offline';$form.Size=New-Object Drawing.Size(1120,750);$form.StartPosition='CenterScreen'
$src=New-Object Windows.Forms.TextBox;$src.SetBounds(110,15,820,25);$form.Controls.Add($src)
$tgt=New-Object Windows.Forms.TextBox;$tgt.SetBounds(110,50,820,25);$form.Controls.Add($tgt)
foreach($entry in @(@('Source',15),@('Target',50))){$l=New-Object Windows.Forms.Label;$l.Text=$entry[0];$l.SetBounds(15,[int]$entry[1],85,24);$form.Controls.Add($l)}
function Add-Browse($box,$y){$b=New-Object Windows.Forms.Button;$b.Text='Browse...';$b.SetBounds(945,$y,125,26);$b.Add_Click({$d=New-Object Windows.Forms.OpenFileDialog;$d.Filter='JSON files (*.json)|*.json';if($d.ShowDialog() -eq 'OK'){$box.Text=$d.FileName}}.GetNewClosure());$form.Controls.Add($b)}
Add-Browse $src 15;Add-Browse $tgt 50
$run=New-Object Windows.Forms.Button;$run.Text='Compare';$run.SetBounds(15,90,120,32);$form.Controls.Add($run)
$save=New-Object Windows.Forms.Button;$save.Text='Export CSV';$save.SetBounds(145,90,120,32);$save.Enabled=$false;$form.Controls.Add($save)
$summary=New-Object Windows.Forms.Label;$summary.SetBounds(285,90,780,35);$summary.Text='Select two snapshots';$form.Controls.Add($summary)
$grid=New-Object Windows.Forms.DataGridView;$grid.SetBounds(15,140,1055,530);$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.AutoSizeColumnsMode='Fill';$form.Controls.Add($grid)
$script:results=@()
function Normalize-Key($obj){if($obj.sam){return ([string]$obj.sam).ToLowerInvariant()};return ([string]$obj.dn).ToLowerInvariant()}
function Get-Depth($g,$map,$seen){
 $key=Normalize-Key $g
 if($seen.Contains($key)){return -1}
 $next=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
 foreach($s in $seen){[void]$next.Add($s)}
 [void]$next.Add($key)
 $max=0
 foreach($m in @($g.members)){
  if($m.type -eq 'group'){
   $mk=Normalize-Key $m
   if($map.ContainsKey($mk)){
    $d=Get-Depth $map[$mk] $map $next
    if($d -eq -1){return -1}
    if(($d+1) -gt $max){$max=$d+1}
   }
  }
 }
 return $max
}
$run.Add_Click({
 try{
  $a=Get-Content -LiteralPath $src.Text -Raw | ConvertFrom-Json
  $b=Get-Content -LiteralPath $tgt.Text -Raw | ConvertFrom-Json
  $am=@{};$bm=@{}
  foreach($g in @($a.groups)){$k=Normalize-Key $g;if($am.ContainsKey($k)){throw "Duplicate source group key: $k"};$am[$k]=$g}
  foreach($g in @($b.groups)){$k=Normalize-Key $g;if($bm.ContainsKey($k)){throw "Duplicate target group key: $k"};$bm[$k]=$g}
  $script:results=@(foreach($k in @($am.Keys + $bm.Keys | Sort-Object -Unique)){
   $sg=$am[$k];$tg=$bm[$k];$sMembers=@();$tMembers=@()
   if($sg){$sMembers=@($sg.members | ForEach-Object {"$($_.type):$(Normalize-Key $_)"} | Sort-Object -Unique)}
   if($tg){$tMembers=@($tg.members | ForEach-Object {"$($_.type):$(Normalize-Key $_)"} | Sort-Object -Unique)}
   $missing=@($sMembers | Where-Object {$_ -notin $tMembers});$extra=@($tMembers | Where-Object {$_ -notin $sMembers})
   $sd=if($sg){Get-Depth $sg $am (New-Object 'System.Collections.Generic.HashSet[string]')}else{$null}
   $td=if($tg){Get-Depth $tg $bm (New-Object 'System.Collections.Generic.HashSet[string]')}else{$null}
   [pscustomobject]@{Group=$k;SourceScope=if($sg){$sg.scope}else{''};TargetScope=if($tg){$tg.scope}else{''};Status=if(-not $sg){'EXTRA'}elseif(-not $tg){'MISSING'}elseif($sg.scope -ne $tg.scope){'SCOPE_MISMATCH'}elseif($missing.Count -or $extra.Count){'MEMBERS_MISMATCH'}else{'OK'};SourceMembers=$sMembers.Count;TargetMembers=$tMembers.Count;MissingMembers=($missing -join '; ');ExtraMembers=($extra -join '; ');SourceDepth=$sd;TargetDepth=$td}
  })
  $grid.DataSource=$null;$grid.DataSource=$script:results
  $summary.Text="Source: $($am.Count) | Target: $($bm.Count) | OK: $( @($script:results | Where-Object Status -eq 'OK').Count ) | Differences: $( @($script:results | Where-Object Status -ne 'OK').Count )"
  $save.Enabled=$true
 }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Error') | Out-Null}
})
$save.Add_Click({$d=New-Object Windows.Forms.SaveFileDialog;$d.Filter='CSV (*.csv)|*.csv';if($d.ShowDialog() -eq 'OK'){$script:results | Export-Csv -LiteralPath $d.FileName -NoTypeInformation -Encoding UTF8}})
[void]$form.ShowDialog()
