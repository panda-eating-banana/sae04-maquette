# SAÉ3.AdminCloud.04 — Scripts de la maquette Big Bredele Factory

David Valadares et Paul Beaucamp — IUT, Université de Haute-Alsace — BUT R&T, parcours Administration système et Cloud — 2026-2027.

Ces scripts montent la maquette Hyper-V décrite dans notre dossier technique : un Windows Server 2025 avec Hyper-V imbriqué, un pare-feu OPNsense (FW-01) et 4 VM Debian 13 (WEB-01 PrestaShop 9.2.1, ERP-01 Odoo 20, DB-01 MariaDB 11.8 et PostgreSQL 17, OPS-01 journaux et sauvegardes Borg).

## Ordre de lancement

Les scripts se lancent dans l'ordre des numéros. Le détail de chaque étape et les vérifications sont dans la section 05 du dossier technique. L'installation d'OPNsense et de Debian se fait à la main dans la console Hyper-V entre les étapes 05 et 06.

| Script | Où le lancer | Rôle |
|---|---|---|
| `01-creer-vm-ws2025.ps1` | Portable (hôte) | Crée la VM WS2025-HV : génération 2, 20 Go, 12 vCPU, Hyper-V imbriqué |
| `02-copier-iso-dans-vm.ps1` | Portable (hôte) | Copie les ISO et les scripts dans WS2025-HV |
| `03-role-hyperv.ps1` | WS2025-HV | Installe le rôle Hyper-V |
| `04-vswitch.ps1` | WS2025-HV | Crée les 5 commutateurs virtuels et l'IP du poste d'admin |
| `05-creer-vm.ps1` | WS2025-HV | Crée les 5 VM (FW-01, WEB-01, ERP-01, DB-01, OPS-01), mémoire fixe |
| `06-base-db-01.sh` | DB-01 | Disque de données (label donnees), montages des bases |
| `07-bdd-db-01.sh` | DB-01 | MariaDB 11.8 et PostgreSQL 17 : bases, comptes, accès limités à WEB-01 et ERP-01 |
| `07b-rotation-mdp-db-01.sh` | DB-01 | Change les mots de passe des deux comptes de base |
| `08-base-debian.sh` | Toutes les VM Debian | Base commune : SSH par clé, services Hyper-V, heure sur FW-01 |
| `09-web-01.sh` | WEB-01 | Apache, PHP-FPM 8.4 et site HTTPS de la boutique |
| `10-erp-01.sh` | ERP-01 | Odoo 20 (paquet officiel), configuration, nginx en HTTPS |
| `11-ops-01.sh` | OPS-01 | Serveur rsyslog central et disque du dépôt Borg |
| `11b-borg-cles.sh` | OPS-01 | Clés Borg par VM, en mode ajout seul (append-only) |
| `12-client-journaux-borg.sh` | WEB-01, ERP-01, DB-01 | Envoi des journaux vers OPS-01, script de sauvegarde Borg, minuterie 10 min |
| `13-borg-init.sh` | WEB-01, ERP-01, DB-01 | Initialise le dépôt Borg chiffré et lance la première sauvegarde |
| `14-sonde-rpo.sh` | DB-01 | Sonde qui écrit l'heure en base chaque minute, pour mesurer la perte (T6) |
| `15-mode-restauration.sh` | DB-01 et ERP-01 | Mode restauration des clones du test T6 |
| `15b-disques-transfert.ps1` | WS2025-HV | Disques de transfert du dépôt Borg vers les clones (T6) |
| `16-test-t6.ps1` | WS2025-HV | Déroulé du test T6 : clones isolés, restauration, mesures |
| `17-restreindre-admin-web-01.sh` | WEB-01 | Administration de PrestaShop réservée au réseau ADMIN |
| `18a-creer-vm-t0.ps1` | WS2025-HV | Crée les VM jetables du rejeu T0 |
| `18a-preseed.cfg` | WS2025-HV | Installation Debian automatique des VM du rejeu T0 |
| `18b-installer-prestashop-cli.sh` | T0-WEB | Installe PrestaShop en ligne de commande (rejeu T0) |
| `18c-odoo-base-locale.sh` | T0-ERP | Base PostgreSQL locale pour Odoo (rejeu T0) |

## Sans secrets

Aucun mot de passe ni aucune clé ne se trouve dans ce dépôt. Les mots de passe sont générés sur la VM qui les utilise et restent dans un fichier lisible par root seulement. La phrase de passe Borg et les clés SSH sont aussi créées sur les VM. Dans `18a-preseed.cfg`, `CLE_SSH_PUBLIQUE` est à remplacer par votre clé publique. Le sudo sans mot de passe qu'il donne ne sert que pour les VM jetables du rejeu T0.

## Vérifier les fichiers

Le fichier `SHA256SUMS` donne l'empreinte de chaque script. Ce sont les mêmes que dans l'annexe Scripts de notre livrable PDF :

```
sha256sum -c SHA256SUMS
```
