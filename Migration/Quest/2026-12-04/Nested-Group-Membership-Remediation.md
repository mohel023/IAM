# Appartenances imbriquées — constat et démarche de correction

## Statut et portée

Les traitements de migration des utilisateurs et des objets groupes sont annoncés terminés par l'équipe. La validation des appartenances reste ouverte. Le constat communiqué est une conservation de la chaîne jusqu'au niveau 5, avec des liens vers les parents manquants à partir du niveau 6, alors que les groupes existent dans la cible. Ce seuil est une observation dans cet environnement, pas une limite générale Quest confirmée. Certains groupes ont été signalés sans warning malgré des liens absents. Les filtres de groupes proposés précédemment n'ont pas donné les résultats attendus et ont été annulés : ils ne sont pas validés pour ce profil.

La réconciliation des utilisateurs précédemment relevée (4 sans correspondance source vers cible, 9 comptes cibles sans correspondance, écart net +5) doit rester tracée tant que sa résolution n'est pas confirmée. Fin des traitements et validation complète sont distinctes.

## Solution proposée

Restaurer les liens directs parent → groupe membre manquants, sans aplatir la structure ni ajouter les utilisateurs directement à tous les parents. Aucune correction en masse n'a été exécutée dans le cadre de ce document.

| Étape | Action et résultat attendu |
| --- | --- |
| 1. Inventaire source | Exporter localement les relations directes entre groupes, leurs DN, identifiants, portées et catégories. Éviter la récursivité qui masque les liens directs. |
| 2. Inventaire cible | Réaliser le même export côté cible ; les DC n'ont pas besoin de communiquer. |
| 3. Comparaison hors ligne | Copier les exports sur un troisième poste et traduire les deux extrémités de chaque lien avec un mapping source/cible validé. Ne pas comparer directement des DN de domaines différents. |
| 4. Qualification | Séparer liens absents, groupes absents, correspondances ambiguës et incompatibilités de portée. Détecter les cycles et documenter la convention de comptage des niveaux. |
| 5. Diagnostic Quest | Vérifier les associations source/cible, le traitement effectif du parent et l'option Do Not Sync Group Members dans son profil. Fournir à Quest Support version, paramètres, journaux et chaîne reproductible. |
| 6. Pilote | Sur une chaîne affectée au-delà du niveau 5, établir la liste exacte des ajouts et un aperçu WhatIf. Vérifier droits d'écriture, portées et absence du lien avant ajout. |
| 7. Correction | Ajouter uniquement les liens absents approuvés dans la cible, avec journal des ajouts réellement réussis et des erreurs. |
| 8. Validation | Réexporter et comparer toutes les relations directes du périmètre, vérifier les chaînes profondes et tester les accès représentatifs. |
| 9. Pérennité | Relancer un cycle Quest contrôlé après le pilote et confirmer que les liens restent présents. Définir la responsabilité des appartenances pendant la coexistence avant généralisation. |

## Exemple ciblé — aperçu uniquement

À exécuter côté cible avec les identités cibles validées. Groupe_Enfant doit devenir membre de Groupe_Parent.

```powershell
Add-ADGroupMember -Identity "Groupe_Parent" -Members "Groupe_Enfant" -WhatIf
```

Après validation, retirer WhatIf pour appliquer l'ajout. Cette commande illustre un seul lien ; ce n'est pas un script complet de réconciliation. Pour l'automatisation, tester préalablement la présence du lien, gérer les erreurs et journaliser chaque ajout réussi. Le retour arrière retire seulement les liens effectivement ajoutés par cette intervention ; ne pas retirer des appartenances préexistantes.

Critère de clôture : zéro lien attendu manquant et inexpliqué sur le périmètre validé ; exceptions explicitement acceptées ; absence de régression après cycle Quest. L'égalité des nombres de groupes seule ne suffit pas.

## Mail anglais proposé

Subject: Identity migration completed – outstanding nested group memberships

Hello everyone,

The migration of user accounts and group objects within the agreed scope to the target Active Directory domain is complete.

Group membership validation has identified an outstanding issue: in our current environment, nesting relationships are preserved up to level 5. From level 6 onwards, some child groups are missing from their expected parent groups, although both group objects exist in the target domain. This may affect access inherited through these relationships.

We propose the following remediation:

- Export direct group-to-group memberships separately from the source and target domains.
- Compare the exports offline and identify missing relationships using validated source-to-target group mappings.
- Restore the missing memberships in the target domain through a controlled PowerShell procedure, starting with a pilot.
- Recheck nesting relationships and validate access to representative resources.

We will also raise the observed behaviour with Quest Support to confirm the cause and determine whether a configuration change or product fix is required.

Group membership remediation and validation remain open until all identified discrepancies have been resolved or formally accepted.

Best regards,
[Signature]

Before sending: confirm the wording on user migration completion against the outstanding user reconciliation status. This template has not been sent.
