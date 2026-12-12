# Boîte à outils de maintenance Windows

Trois scripts que j'utilise pour entretenir un poste Windows 10/11 : une intervention se fait toujours dans le même ordre, avec un retour en arrière possible et un journal de ce qui a été fait.

| # | Script | Ce qu'il fait |
|---|---|---|
| 1 | `Creer point de restauration` | Active la protection système si besoin, crée un point de restauration horodaté et vérifie qu'il existe vraiment |
| 2 | `Entretien (pilote NVIDIA + nettoyage)` | Met à jour le pilote NVIDIA Game Ready si une nouvelle version existe, puis vide les fichiers temporaires et les caches de Windows |
| 3 | `Reactiver protections Windows (VBS-HVCI)` | Remet en place la sécurité basée sur la virtualisation, l'intégrité de la mémoire et le blocage des pilotes vulnérables, avec l'état avant / après |

## Utilisation

1. Télécharger le dossier `scripts` (bouton **Code → Download ZIP**).
2. Double-cliquer sur le script voulu : il demande lui-même les droits administrateur.
3. Ordre conseillé pour une intervention : **1** (filet de sécurité), puis **2**, puis **3** si des protections ont été coupées.

Chaque script écrit un journal dans `scripts\logs\` (point-de-restauration.log, entretien.log, protections.log).

## Détails

### 1 - Point de restauration
- Windows refuse un deuxième point en moins de 24 h : le script lève cette limite le temps de la création, puis **remet la valeur d'origine**.
- Le point est relu après création (`Get-ComputerRestorePoint`) : le script ne dit « créé » que s'il l'est vraiment.
- Pour revenir en arrière : touche Windows, `rstrui`, Entrée.

### 2 - Pilote NVIDIA + nettoyage
**Pilote :**
- interroge le service officiel de NVIDIA (pilotes WHQL, version DCH) et compare avec la version installée ;
- vérifie qu'il reste au moins 3 Go libres avant de télécharger ;
- **vérifie la signature numérique** du fichier (Authenticode, éditeur NVIDIA) : sans signature valide, rien n'est installé ;
- installe en silencieux, sans redémarrage forcé, et contrôle le code de retour de l'installateur ;
- retire le raccourci « NVIDIA App » que l'installateur remet sur le bureau ;
- supprime l'installateur dans tous les cas, même en cas d'erreur.

Le pilote Game Ready est commun à toutes les GeForce RTX : la recherche utilise les identifiants d'une RTX 3060 (`$Psid` / `$Pfid` en bas du script). Sur une autre carte, le script s'arrête proprement au lieu d'installer un pilote inadapté.

**Nettoyage (8 étapes) :** fichiers temporaires utilisateur et Windows, cache Windows Update (services arrêtés puis relancés, avec contrôle), cache d'optimisation de la distribution, rapports d'erreurs, restes d'installation NVIDIA, cache des miniatures, corbeille (sur confirmation). L'espace libéré est affiché et journalisé.

Une erreur sur la partie pilote (pas d'Internet, pas de carte NVIDIA…) n'empêche pas le nettoyage.

### 3 - Protections Windows
Remet à 1 les clés de registre de DeviceGuard :

| Protection | Clé |
|---|---|
| VBS | `HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\EnableVirtualizationBasedSecurity` |
| VBS : démarrage sécurisé requis | `...\DeviceGuard\RequirePlatformSecurityFeatures` |
| Intégrité de la mémoire (HVCI) | `...\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity\Enabled` |
| Blocage des pilotes vulnérables | `HKLM\SYSTEM\CurrentControlSet\Control\CI\Config\VulnerableDriverBlocklistEnable` |

Chaque valeur est relue après écriture. Le script affiche l'état réel avant redémarrage (`Win32_DeviceGuard`) et prévient si une stratégie de groupe peut écraser ces réglages. Un redémarrage est nécessaire.

## Exemple de sortie

Script 2, sur un poste dont le pilote est déjà à jour :

```
================================================
   MISE A JOUR DU PILOTE NVIDIA (Game Ready)
================================================

Carte            : NVIDIA GeForce RTX 3060
Pilote installe  : 621.47
Derniere version : 621.47  (Tue Dec 01, 2026)

Pilote 621.47 deja a jour.
```

## Choix techniques
- **Un seul fichier `.bat` par outil :** double-clic, pas de réglage de la stratégie d'exécution PowerShell. La partie PowerShell est placée après le marqueur `:::PS:::` du même fichier et exécutée par le `.bat`.
- **Textes sans accents :** la console Windows et PowerShell 5.1 affichent mal les accents d'un fichier UTF-8 sans BOM.
- **Fins de ligne CRLF imposées** par `.gitattributes` : un `.bat` en LF casse les étiquettes `goto` / `call`.

## Licence
MIT, voir [LICENSE](LICENSE).
