# Comparer le delta AD et la liste sans licence OneDrive

Script : Compare-DeltaADOneDriveLicense.ps1. Lecture seule des fichiers ; aucune interrogation AD ou Graph.

Depuis le dossier du script :

```powershell
.\Compare-DeltaADOneDriveLicense.ps1
```

Valeurs par defaut :
- Delta : C:\Migration\delta-ad-source.csv, separateur point-virgule ; colonnes NbLignesAD et UPNOneDrive obligatoires.
- Liste : C:\Migration\NON_Licence_onedrive.csv, un UPN par ligne, sans en-tete. La premiere ligne est une donnee et est conservee.
- Rapport : Comparaison-AD-Licence-<GUID>.csv dans le dossier du delta, separateur point-virgule. Un fichier existant n'est pas ecrase.

Le script selectionne uniquement NbLignesAD = 0 puis compare UPNOneDrive, sans distinction de casse et en ignorant les espaces aux extremites. Aucun changement de suffixe UPN ni rapprochement approximatif. La liste sans licence est dedupliquee pour la recherche ; les lignes du delta sont conservees, donc les compteurs portent sur les lignes et non necessairement les personnes uniques.

Rapport : SamAccountName, NomOneDrive, UPNOneDrive, ComparaisonLicence. Les classifications sont Present dans liste sans licence, Absent de la liste sans licence et UPN vide. Absent de la liste ne prouve pas une licence attribuee. NbLignesAD=0 reprend le sens du delta d'entree, sans nouvelle verification dans AD. Ce fichier n'utilise pas Etat=Absent.

Chemins alternatifs :

```powershell
.\Compare-DeltaADOneDriveLicense.ps1 -DeltaCsv 'D:\Exports\delta-ad-source.csv' -NoLicenseFile 'D:\Exports\NON_Licence_onedrive.csv'
```

Code relu ; pas d'execution sur les fichiers client. Ne pas publier les CSV ni les rapports contenant des donnees personnelles sur GitHub.
