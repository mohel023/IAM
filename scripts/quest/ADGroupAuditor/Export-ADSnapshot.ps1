param([Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory -ErrorAction Stop
$groups = @(Get-ADGroup -LDAPFilter '(&(objectCategory=group)(groupType:1.2.840.113556.1.4.803:=2147483648)(|(groupType:1.2.840.113556.1.4.803:=2)(groupType:1.2.840.113556.1.4.803:=4)))' -Properties GroupCategory,GroupScope,member,objectSid,sAMAccountName,distinguishedName -ResultSetSize $null | Where-Object { $_.GroupCategory -eq 'Security' -and $_.GroupScope -in @('Global','DomainLocal') })
$objects = @{}
foreach($g in $groups){
 foreach($dn in @($g.member)){
  if(-not $objects.ContainsKey($dn)){
   try {$o=Get-ADObject -Identity $dn -Properties sAMAccountName,objectSid,objectClass -ErrorAction Stop; $objects[$dn]=[ordered]@{dn=$dn;sam=$o.sAMAccountName;sid=if($o.objectSid){$o.objectSid.Value}else{''};type=$o.ObjectClass}}catch{$objects[$dn]=[ordered]@{dn=$dn;sam='';sid='';type='unresolved'}}
  }
 }
}
$rows = foreach($g in $groups){
 $members = @(); foreach($dn in @($g.member)){$members+= $objects[$dn]}
 [ordered]@{dn=$g.DistinguishedName;sam=$g.SamAccountName;sid=$g.SID.Value;scope=$g.GroupScope.ToString();category='Security';members=@($members)}
}
$snapshot=[ordered]@{schema=1;domain=(Get-ADDomain).DNSRoot;timestamp=(Get-Date).ToString('o');groups=@($rows)}
$snapshot | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
Write-Host "Exported $($groups.Count) groups to $OutputPath"
