# Inventaire automatique et comparaison des groupes AD

Les deux scripts sont en lecture seule sur Active Directory. Aucun nom de groupe, GUID ou marqueur de migration à renseigner. Tous les groupes du domaine sont inventoriés.

## Exécution (Windows PowerShell 5.1 + module ActiveDirectory pour l'export)

Sur la source :
```powershell
.\Export-ADGroupInventory.ps1 -Server dc-source.example.local -OutputDirectory C:\Reports\SourceNesting
```

Sur la cible :
```powershell
.\Export-ADGroupInventory.ps1 -Server dc-target.example.local -OutputDirectory C:\Reports\TargetNesting
```

Copier les deux dossiers complets sur une même machine, puis :
```powershell
.\Compare-ADGroupInventory.ps1 -SourceDirectory C:\Reports\SourceNesting -DestinationDirectory C:\Reports\TargetNesting -OutputDirectory C:\Reports\Comparison
```

Utiliser des dossiers de sortie vides. Cette version utilise des dossiers CSV + Manifest.json, et non les deux JSON présentés précédemment dans la conversation.

## Contrôles
Rapprochement par sAMAccountName inchangé, sans comparer les DN ou OU entre domaines.
Comparaison des liens directs (groupes, utilisateurs et ordinateurs), des chemins d'imbrication, de la profondeur, du type et de la portée.
Profondeur racine = 0 ; A > B > C donne 2 pour A.
Comparison.csv : résumé ; Membership-Differences.csv : liens différents ; Nesting-Differences.csv : chemins différents.
ROOT_NOT_AUDITED_IN_TARGET : groupe source absent de l'audit cible.
DIFFERENT : différence observée.
INCOMPLETE : erreur, cycle, membre externe, ou limite de parcours ; ne vaut pas conformité.
OK_MEMBERSHIP : graphe exporté identique et parcours complet, sans prouver les accès effectifs.

## Limites
Un domaine par export. Membres d'autres domaines et Foreign Security Principals signalés comme incomplets.
Limites par défaut : 32 niveaux, 100000 visites par groupe racine ; paramètres MaxDepth et MaxVisitsPerRoot disponibles.
Si les comptes ont été renommés, un mapping est nécessaire.
Les ACL, SIDHistory, primaryGroupID et accès applicatifs nécessitent d'autres contrôles.
Pour Get-ADRootDSE : renseigner le FQDN d'un DC joignable disposant d'AD Web Services.
Aucune donnée d'annuaire réelle ou capture n'est incluse. Conserver les exports et résultats localement.
Scripts non exécutés contre les annuaires réels.
