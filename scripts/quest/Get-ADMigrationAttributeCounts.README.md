# Compter extensionAttribute12

Lecture seule, module ActiveDirectory (RSAT) requis. Inclut utilisateurs actives et desactives. Server est obligatoire pour choisir explicitement le DC source ou cible.

```powershell
.\Get-ADMigrationAttributeCounts.ps1 -Server $DCCible
```

Compte Total, AvecAttribut (valeur non vide et non composee uniquement d'espaces), SansAttribut et AvecValeurAttendue (BSS_migration par defaut, comparaison PowerShell insensible a la casse).

Option : -SearchBase 'OU=Migration,DC=example,DC=com' pour limiter le perimetre ; -ExpectedValue 'AUTRE_VALEUR' pour changer la valeur recherchee. Sans SearchBase, perimetre par defaut du domaine du DC interroge.

Aucune modification AD. Pas de validation sur un AD reel.
