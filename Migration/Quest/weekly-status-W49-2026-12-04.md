# Migration AD / Quest — Compte rendu hebdomadaire S49

**Période :** 30 novembre – 4 décembre 2026  
**Statut :** synthèse de travail, à valider avant communication au client  
**Confidentialité :** exemples génériques uniquement ; aucun domaine, OU, compte, identifiant ou attribut métier réel.

## Dispatching sur cinq jours

| Jour | Activités identifiées | Fiabilité du dispatching |
|---|---|---|
| Lundi 30/11 | Inventaire des groupes et utilisateurs migrés ; recherche des groupes à forte profondeur d'imbrication ; analyse des statuts de synchronisation Quest et des limites de sélection en masse. | Activités documentées dans les échanges |
| Mardi 01/12 | Suivi du chantier AD/M365 ; détail opérationnel à confirmer. | Non documenté précisément |
| Mercredi 02/12 | Suivi du chantier AD/M365 ; détail opérationnel à confirmer. | Non documenté précisément |
| Jeudi 03/12 | Préparation et analyse des contrôles de cohérence entre AD source et cible, notamment comptes et appartenances. | Répartition quotidienne à confirmer |
| Vendredi 04/12 | Filtres Quest pour groupes globaux, groupes de sécurité de portée domaine local et groupes de distribution ; exports séparés source/cible et comparaison hors ligne ; identification de comptes supplémentaires ou manquants ; recherche depuis la racine du domaine ; préparation d'une communication de fin de migration des identités. | Activités documentées dans les échanges |

**Important :** ce tableau est une reconstitution, pas un relevé d'heures certifié. Aucun chiffre de migration n'est affirmé ici sans rapport d'exécution ou exports vérifiés.

## Travaux techniques et contrôles

- **Quest Directory Sync Pro / Migrator Pro :** vérification du périmètre et des filtres par catégorie et portée de groupe ; statut Sync Enabled ; contrôle des correspondances entre objets.
- **Utilisateurs AD :** comparaison des exports source et cible sur un poste tiers, les contrôleurs de domaine n'ayant pas de communication directe ; identification des doublons et écarts.
- **Groupes AD :** vérification des groupes imbriqués et des appartenances ; contrôle du placement dans les OU cibles, différentes de la source.
- **Gouvernance de migration :** distinction entre synchronisation, statut Migrated, validation de la migration et clôture opérationnelle.

## Sécurité Entra ID — backlog à auditer et proposer

Les mesures ci-dessous sont **des recommandations non attestées comme déployées** :

| Priorité | Chantier | Vérifications / mise en œuvre proposées |
|---|---|---|
| P0 | Conditional Access | Inventaire des politiques, MFA administrateur résistant au phishing, blocage legacy authentication, exclusions d'urgence, déploiement Report-only puis pilote |
| P0 | PIM | Rôles éligibles, durée d'activation, justification, MFA, alertes, comptes d'urgence |
| P0 | Hygiène des identités | Doublons source/cible, comptes orphelins, comptes privilégiés, statut des comptes synchronisés et droits résiduels |
| P1 | Identity Protection | Risque de connexion et risque utilisateur, remédiation, alertes |
| P1 | Applications / workload identities | Inventaire app registrations et enterprise apps, consentements Graph, secrets, certificats, permissions des outils de migration |
| P1 | Logs et SIEM | Audit logs, sign-in logs, événements PIM et export vers solution de supervision |
| P1 | Access Reviews | Revues des rôles, groupes sensibles, invités et accès applicatifs |
| P2 | Administrative Units | Étude de délégation d'administration par périmètre |

## Risques et points de vigilance

1. Valider les correspondances source/cible avant de conclure sur les écarts de comptes.
2. Contrôler les appartenances directes **et imbriquées** ; distinguer groupes non migrés et relations non restaurées.
3. Ne pas appliquer de nouvelles politiques CA/PIM directement à l'ensemble des comptes pendant la coexistence.
4. Ne pas considérer les tâches de sécurité Entra ID comme réalisées avant audit et preuves.

## Livrables attendus

- Exports anonymisés des inventaires et écarts AD source/cible.
- Rapport de simulation / exécution Quest et rapport des appartenances.
- Matrice de politiques Conditional Access, matrice des rôles PIM et registre des applications privilégiées.
- Plan de remédiation et validation client.
