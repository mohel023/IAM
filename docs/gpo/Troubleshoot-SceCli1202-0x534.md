# Diagnostic GPO : SceCli 1202 / 0x534

0x534 (1332) indique un echec de resolution nom de compte vers SID.
Examiner User Rights Assignment et Restricted Groups : compte supprime,
nom errone ou identite d'un domaine distant dont la resolution/trust echoue.
Cela ne prouve pas un echec de toutes les GPO et ne permet pas d'accuser Quest.

## 1. Collecte sans modification

Executer sur un DC affecte, en PowerShell administrateur :

~~~powershell
.\Get-GPO534Diagnostics.ps1
~~~

Lire les lignes Cannot find puis preciser le nom exact :

~~~powershell
.\Get-GPO534Diagnostics.ps1 -AccountName 'EXAMPLE\ExampleGroup'
~~~

Le script lit les evenements, winlogon.log et les modeles de securite caches.
Il teste la resolution du nom en SID et affiche les references GPOPath trouvees.
Aucun resultat ou journal contenant des identites client ne doit etre pousse sur GitHub.

## 2. Journalisation temporaire, uniquement si necessaire

Les commandes suivantes modifient un parametre de diagnostic local et reappliquent
les strategies ordinateur. Relever/restaurer la valeur precedente. Executer dans
une seule session PowerShell ; le bloc finally restaure le parametre meme en cas
d'erreur. Ne pas interrompre le processus PowerShell pendant le diagnostic.

~~~powershell
$key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\GPExtensions\{827D319E-6EAC-11D2-A4EA-00C04F79F83A}'
$name = 'ExtensionDebugLevel'
$item = Get-Item -LiteralPath $key -ErrorAction Stop
$existed = @($item.GetValueNames()) -contains $name
$previous = $null
if ($existed) { $previous = $item.GetValue($name) }

try {
    New-ItemProperty -LiteralPath $key -Name $name -PropertyType DWord -Value 2 -Force -ErrorAction Stop | Out-Null
    gpupdate.exe /target:computer /force
    Select-String -Path "$env:windir\Security\Logs\winlogon.log" -Pattern 'Cannot find','1332','0x534' -Context 2,2
}
finally {
    if ($existed) {
        Set-ItemProperty -LiteralPath $key -Name $name -Value $previous -ErrorAction Stop
    }
    else {
        Remove-ItemProperty -LiteralPath $key -Name $name -ErrorAction Stop
    }
}
~~~

## 3. Identifier et corriger la GPO

Dans le fichier cache contenant le compte, lire GPOPath et recuperer le GUID :

~~~powershell
Get-GPO -Guid 'GUID-DE-LA-GPO' | Select-Object DisplayName,Id
~~~

Confirmer que cette GPO s'applique au DC via GPMC/Group Policy Results.
Sauvegarder la GPO avant modification.
Dans Computer Configuration > Policies > Windows Settings > Security Settings,
examiner Local Policies > User Rights Assignment et Restricted Groups.
Remplacer l'entree incorrecte par l'identite attendue apres verification.
Ne pas supprimer aveuglement des droits de connexion sur les DC.
Ne pas modifier directement SYSVOL ou reinitialiser les GPO par defaut.

En contexte inter-domaines, verifier si l'identite doit rester dans le domaine
source ou etre remplacee par un groupe cible. Un objet existant peut echouer a se
resoudre en cas de probleme DNS/trust ; ne pas le recreer sans diagnostic.

## 4. Validation

Apres correction et replication, executer gpupdate /target:computer /force
sur le DC concerne. Verifier l'absence de nouveaux evenements SceCli 1202/0x534
depuis le test, le journal et le parametre resultant. Les anciens evenements
restent visibles ; verifier les horodatages. Reproduire sur les autres DC affectes.

## Sources Microsoft

- https://learn.microsoft.com/en-us/troubleshoot/windows-server/group-policy/scecli-1202-events
- https://learn.microsoft.com/en-us/troubleshoot/windows-server/group-policy/event-1202-status-0x534-logged

Le second article decrit aussi un cas historique WdiServiceHost : ne pas appliquer
ce correctif sans retrouver cette identite et verifier le contexte/version.

Validation : revue statique seulement ; aucune execution sur un DC client.
