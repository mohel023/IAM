# Etat des utilisateurs du delta dans AD source

Script Get-DeltaSourceUserState.ps1. Lecture seule, RSAT ActiveDirectory requis. A executer sur un poste ayant acces au DC source. Aucun acces Graph necessaire.

```powershell
$DCSource = Read-Host 'FQDN du DC source'
.\Get-DeltaSourceUserState.ps1 -DeltaCsv 'C:\Migration\Delta.csv' -Server $DCSource
```

Remplacer Delta.csv par le nom exact du rapport. En-tete SamAccountName requis ; separateur virgule par defaut, sinon -Delimiter ';'.

Pour seulement le delta OneDriveSansADMarque :

```powershell
.\Get-DeltaSourceUserState.ps1 -DeltaCsv 'C:\Migration\Delta.csv' -Server $DCSource -StatusFilter 'OneDriveSansADMarque'
```

Le fichier Delta-Etat-AD-Source.csv contient une ligne par SAM non vide unique : Etat=Actif, Desactive ou Absent ; nom, UPN, DN, extensionAttribute12 et serveur interroge. La comparaison ignore la casse et les espaces aux extremites. Les SAM vides sont comptes et ignores. Les doublons d'entree sont dedupliques. Le filtre facultatif ne modifie pas le CSV source.

Absent signifie introuvable parmi les comptes utilisateurs visibles dans le domaine du DC interroge, pas absent de toute la foret ni preuve de suppression. Actif signifie Enabled=true, pas connexion possible ni compte non verrouille. Aucun compte n'est active/desactive. Inclut les comptes source sans attribut de migration pour identifier les ecarts de marquage.

Une erreur de lecture AD arrete le script sans produire un nouveau rapport ; il ne transforme pas les erreurs reseau/droits en Absent. Un rapport existant n'est pas ecrase : le renommer ou fournir -OutputPath. Les droits de lecture du compte executant doivent couvrir le domaine recherche. Si plusieurs domaines sources sont concernes, executer par domaine et ne pas rapprocher automatiquement les homonymes.

Code relu ; pas de validation sur AD client. Ne pas publier les fichiers clients dans GitHub.
