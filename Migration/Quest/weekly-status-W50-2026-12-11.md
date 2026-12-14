# Bilan hebdomadaire S50 — 7 au 11 décembre 2026

Brouillon de mail. Synthèse des travaux documentés ; aucun envoi effectué. Les simulations et préparations ne sont pas assimilées à une exécution validée en production. Version générique sans données nominatives ni détails d’infrastructure client.

Objet : Bilan hebdomadaire — Migration AD/M365 et architecture SCEP — 7 au 11 décembre 2026

Bonjour,

Voici le bilan des travaux réalisés la semaine dernière sur les chantiers de migration et de gestion des identités.

• Migration AD et groupes Quest : poursuite des contrôles de cohérence entre source et cible, analyse des groupes non synchronisés et des appartenances imbriquées manquantes. Les investigations ont porté sur le périmètre des profils, les correspondances et les objets membres absents de la cible. La remédiation des groupes concernés reste à finaliser et à valider.

• Groupes de sécurité cloud : préparation de l’automatisation de création des groupes et d’ajout des appartenances directes à partir des exports CSV. Les simulations ont permis de distinguer les groupes à créer, les groupes déjà présents et les utilisateurs non retrouvés. Le traitement des groupes dynamiques et la validation de l’exécution restent des étapes distinctes.

• Rapprochement OneDrive et identités : réalisation du comparatif entre la liste OneDrive et les comptes du périmètre de migration exportés depuis Entra ID. Préparation des contrôles complémentaires sur l’existence et l’état des comptes dans l’AD source, puis du rapprochement par UPN avec la liste des utilisateurs sans licence OneDrive. La qualification des écarts est en cours ; l’absence d’un compte dans un export filtré ne permet pas, à elle seule, de conclure à son absence dans AD.

• GPO : poursuite des travaux de reprise des imports et de consolidation des erreurs, afin de fiabiliser le suivi et les contrôles des paramètres importés avant activation.

• SCEP et PKI : rédaction du HLD, puis mise à jour vers l’architecture Microsoft Cloud PKI BYOCA adossée à AD CS. Le document couvre la signature interne de la CA cloud, le maintien des services AD CS en réseau privé, les flux réseau, la publication séparée des certificats publics et CRL, ainsi que les prérequis de confiance et de mapping d’identité.

Les scripts et documents produits ont été centralisés dans le dépôt de travail pour faciliter leur suivi et leur réutilisation.

Les prochaines priorités sont de finaliser la qualification des écarts OneDrive/AD/licences, de valider la remédiation des groupes et de leurs appartenances, de poursuivre les contrôles GPO et de soumettre l’architecture Cloud PKI à validation avant le pilote.

Cordialement,
Mounir
