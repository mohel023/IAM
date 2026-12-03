# Classement des groupes par profondeur

Script : `Get-ADDeepestGroups.ps1`. Lecture seule, sans dependance Quest.

## Execution dans le domaine cible

Depuis un serveur membre du domaine cible avec le module RSAT ActiveDirectory :

```powershell
.\Get-ADDeepestGroups.ps1 | Format-List
```

Le premier resultat est le groupe de profondeur maximale parmi les groupes classes. Les ex aequo sont tries par nom.

Pour choisir explicitement un DC et afficher 20 resultats :

```powershell
.\Get-ADDeepestGroups.ps1 -Server dc01.target.example -Top 20 | Format-List
```

Export local facultatif (ne pas publier les donnees AD sur GitHub) :

```powershell
.\Get-ADDeepestGroups.ps1 -Top 100000 | Export-Csv .\GroupDepth.csv -NoTypeInformation -Encoding UTF8
```

## Interpretation et limites

- Profondeur 0 : aucun sous-groupe inventorie. A -> B -> C : profondeur de A = 2.
- Inventaire de tous les groupes lisibles dans le domaine du DC choisi ; groupes de securite et distribution.
- Lecture de member uniquement : les appartenances par primaryGroupID ne sont pas incluses.
- Les membres externes, FSP et groupes d'autres domaines ne sont pas parcourus. Le resultat mesure uniquement la profondeur dans le domaine inventorie.
- Chaque groupe dont une branche atteint une boucle est exclu avec avertissement : le classement est alors partiel.
- Les droits de lecture incomplets peuvent sous-estimer les profondeurs. Utiliser un compte autorise a lire tous les groupes et appartenances du perimetre.
- Un cache evite de recalculer les sous-arbres deja resolus. Une imbrication exceptionnellement profonde peut atteindre les limites de recursion PowerShell.
- Ce classement ne prouve ni les permissions effectives sur les ressources, ni l'integrite d'une migration source/cible, ni une limite supportee par Quest.

## Validation

Script non execute contre un Active Directory dans cet environnement. PowerShell/RSAT indisponibles pour une validation d'execution locale. Verifier sur le domaine cible avant utilisation operationnelle.
