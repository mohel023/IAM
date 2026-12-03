# Comparer les utilisateurs source et destination

Executer les exports separement depuis un serveur membre ou un DC de chaque domaine.
Le module ActiveDirectory (RSAT) et les droits de lecture sont requis.
Sans -Server, le script decouvre un DC ADWS du domaine de la machine.
Pour cibler un DC precis, ajouter -Server 'dc01.example.local'.
La connectivite ADWS (TCP 9389) vers ce DC est necessaire.
Le parametre Role choisit le type d'export ; il ne choisit pas le domaine.
Source : uniquement les utilisateurs de la vague.
Destination : tous les utilisateurs, pour distinguer compte absent et marqueur absent.
Comptes desactives inclus. Lecture seule AD.
Remplacer WAVE_01 par la valeur reelle localement. Aucun CSV client dans Git.

## DC source

~~~powershell
.\Export-ADWaveComparison.ps1 -Role Source -Attribute extensionAttribute12 -Value WAVE_01 -OutputPath C:\Reports\Source.csv
~~~

## DC destination

~~~powershell
.\Export-ADWaveComparison.ps1 -Role Destination -Attribute extensionAttribute12 -Value WAVE_01 -OutputPath C:\Reports\Destination.csv
~~~

## Comparaison hors ligne

Rassembler les deux CSV sur une meme machine :

~~~powershell
.\Compare-ADWaveExports.ps1 -SourceCsv C:\Reports\Source.csv -DestinationCsv C:\Reports\Destination.csv -OutputDirectory C:\Reports\Comparison
~~~

- Absents_Destination.csv : comptes source sans correspondance et OU source.
- OU_Absents.csv : conteneurs parents uniques avec nombre de comptes absents.
- Presents_Sans_Marqueur.csv : comptes retrouves mais marqueur attendu absent.
- Comparison.csv : tous les resultats, y compris cles ambigues.
- Summary.csv : compteurs.

Le rapprochement suppose sAMAccountName conserve. En cas de renommage,
utiliser le mapping Quest avant de conclure a un echec.
La colonne OU represente le conteneur parent direct ; CN=Users peut apparaitre.
Un ecart de compteurs ne donne pas a lui seul le nombre d'echecs :
des comptes supplementaires en cible ou un marqueur absent changent cet ecart.
Verifier perimetre, replication et dates des exports.

Validation : revue statique ; non execute contre un AD client.
