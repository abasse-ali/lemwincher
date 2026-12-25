# Lemwincher

Le moins cher, près de chez vous : une app iPhone (iOS 26+) qui compare les prix des supermarchés et des carburants autour de vous, chiffre la liste de courses magasin par magasin et tient le budget du mois.

| Onglet | Ce qu'on y fait |
|---|---|
| **Autour de moi** | La carte des magasins, l'enseigne et le carburant les moins chers, les promos, le classement des enseignes, les horaires (« Ouverts maintenant »). |
| **Produits** | Scanner un produit pour voir son prix dans chaque magasin, parcourir les rayons, comparer au kilo ou à la pièce, suivre un prix, vérifier les rappels de produits. |
| **Recettes** | Des idées avec ce qu'il y a dans la liste, un plat à composer, le menu de la semaine et ses courses, ses propres recettes, un mode cuisine pas à pas avec des minuteurs. |
| **Ma liste** | Ce qu'il reste à acheter et à quel prix, le magasin le moins cher pour tout le panier, la meilleure combinaison de magasins. Un article coché devient une dépense. |
| **Budget** | Ce qu'il reste ce mois-ci et par jour, les dépenses, le ticket de caisse lu en photo, les prix qu'on a relevés soi-même. |

Avec Siri : « Ajoute à ma liste Lemwincher », « Combien il me reste Lemwincher ».

## Installer l'app sur l'iPhone (gratuit)

Avec un identifiant Apple gratuit, iOS bloque une app au bout de 7 jours (« n'est plus disponible ») si elle n'est pas renouvelée. Deux façons de l'installer et de la renouveler :

| | Avec AltStore | Avec Sideloadly |
|---|---|---|
| Il faut | iOS 27, un compte App Store de l'Union européenne | un PC Windows ou un Mac, un câble |
| Renouveler | sur l'iPhone, en Wi-Fi | le PC allumé, l'iPhone branché (ou en Wi-Fi) |
| Nouvelle version | un bouton dans AltStore | IPA à glisser dans Sideloadly |

**Si l'app est bloquée, ne la supprimez pas** : la liste, le budget et les recettes sont dedans. Réinstallez-la par-dessus **avec le même identifiant Apple**, tout revient.

### Avec AltStore (sans PC)

AltStore, ce sont deux apps : **AltStore PAL**, la boutique, et **AltStore Classic**, qui installe les apps personnelles. Déjà en place pour une autre app, comme Mes Applis ? Passez directement à l'étape 5.

1. **AltStore PAL** : ouvrir <https://altstore.io/download> dans Safari et suivre les étapes affichées.
2. **AltStore Classic** : la prendre dans AltStore PAL, page *Browse*. Venue de là, elle n'expire pas et n'occupe aucune des 3 places d'un identifiant gratuit.
3. **LocalDevVPN**, un VPN qui reste à l'intérieur de l'iPhone et dont AltStore Classic a besoin. Apple l'a retiré de l'App Store en décembre 2026 ; il reste une [copie pour AltStore PAL](https://api.altstore.io/source/localdevvpn-repo.surge.sh/repo.json?app=com.jkcoxson.LocalDevVPN), non officielle mais identique aux [fichiers de son co-auteur](https://github.com/se2crid/adp) (comparés le 25 décembre 2026).

La suite se passe dans **AltStore Classic**, en Wi-Fi :

4. *Settings → Set up Remote AltServer → Begin Setup*. Autoriser l'accès au réseau local, puis aller dans *Réglages → Confidentialité et sécurité → Mode développeur* : sous « Autres appareils », toucher la ligne d'AltStore et taper le code de l'iPhone. Connecter ensuite LocalDevVPN.
5. *Sources → +*, coller cette adresse, ajouter la source, puis toucher *FREE* à côté de Lemwincher :

```
https://github.com/abasse-ali/lemwincher/releases/latest/download/altstore.json
```

6. Se connecter avec son identifiant Apple, si AltStore le demande. Si l'app était déjà installée avec Sideloadly, prendre **le même identifiant** et ne pas la supprimer : elle est remplacée et garde ses données. Sur l'écran *Import Signing Certificate*, toucher *Skip* deux fois.

Lemwincher prend une place sur les 3 d'un identifiant gratuit.

Ensuite, AltStore renouvelle l'app en arrière-plan quand il le peut. Pour le faire soi-même, une fois par semaine : *My Apps → Refresh All*, avec le Wi-Fi et LocalDevVPN connecté. L'app le rappelle.

En cas de blocage :
- Aucune ligne d'AltStore sous « Autres appareils » : activer AltStore dans *Réglages → Confidentialité et sécurité → Réseau local*, couper tout autre VPN, relancer *Set up Remote AltServer* et rester sur la page Mode développeur. Si rien ne vient, redémarrer l'iPhone.
- Erreur -29004, -22410 ou 503 à la connexion : dans *Settings*, sous *REMOTE ALTSERVER*, toucher *Server*, choisir un autre serveur, puis se reconnecter. Réessayer sans en changer ne sert à rien. Il faut souvent plusieurs essais. Éviter les serveurs *jkcoxson*, dont le profil est refusé (constaté le 25 décembre 2026).
- AltStore demande l'UDID de l'iPhone (25 caractères, tiret compris) : sur un PC, iTunes le donne, iPhone branché, page *Résumé*, en cliquant sur *Numéro de série* jusqu'à lire *UDID*. Le copier **avant** de se connecter : Apple ferme vite la session.

À savoir :
- AltStore signe avec son propre certificat : les autres apps installées avec Sideloadly cesseront sans doute de s'ouvrir tant qu'elles n'auront pas été réinstallées ; leurs données restent.
- Un seul VPN à la fois sur l'iPhone : LocalDevVPN coupe les autres tant qu'il est connecté.

### Avec Sideloadly (depuis un PC)

1. **Récupérer l'IPA**, toujours à la même adresse : <https://github.com/abasse-ali/lemwincher/releases/latest/download/Lemwincher.ipa>
2. **Installer Sideloadly** sur le PC : <https://sideloadly.io> (il faut aussi iTunes et iCloud pour Windows, versions du site d'Apple et non du Microsoft Store).
3. Brancher l'iPhone en USB, faire « Se fier à cet ordinateur ».
4. Dans Sideloadly : glisser `Lemwincher.ipa`, saisir son identifiant Apple, laisser **Automatic app refresh** coché, cliquer **Start**.
5. Sur l'iPhone :
   - **Réglages → Général → VPN et gestion de l'appareil** → faire confiance à son identifiant Apple.
   - **Réglages → Confidentialité et sécurité → Mode développeur** → activer (redémarrage demandé).

Sideloadly la renouvelle ensuite tout seul si Sideloadly Daemon démarre avec Windows et si l'iPhone est, au moins une fois par semaine, branché au PC allumé ou sur le même Wi-Fi.

### Mises à jour

L'accueil annonce « Nouvelle version prête » : un bouton ouvre AltStore, qui l'installe par-dessus. Avec Sideloadly, refaire les étapes 1 et 4. La date de fin, la recherche de nouvelle version et les rappels sont dans *Réglages → Installation*.

### Notifications

Baisses de prix des produits et des rayons suivis, produits rappelés, nouvelle version : l'app cherche quand on l'ouvre, et aussi quand elle est fermée, si l'iPhone la réveille. Il le fait quand il le décide, jamais si on l'a fermée en la balayant vers le haut, ni en mode économie d'énergie.

Pour une vérification chaque jour à la même heure : app **Raccourcis** → *Automatisation* → *Heure de la journée*, chaque jour, sans confirmation, puis l'action **Vérifier les prix** de Lemwincher. Ces étapes et une notification d'essai sont dans l'app, *Réglages → Notifications*.

## D'où viennent les données

Gratuites, sans clé ni compte :

- **Prix** : [Open Prices](https://prices.openfoodfacts.org), une base collaborative de prix relevés sur les étiquettes et les tickets. Seuls de vrais prix sont affichés, avec le magasin et la date ; ceux relevés dans un autre magasin de la même enseigne sont signalés. S'y ajoutent les prix notés soi-même et ceux lus sur les sites des enseignes.
- **Magasins et horaires** : OpenStreetMap, avec Plans en secours.
- **Produits** (photo, contenance, Nutri-Score…) : Open Food Facts.
- **Carburants** : prix-carburants.gouv.fr. **Rappels de produits** : RappelConso.
- **Étiquettes et tickets** : lus sur l'iPhone, aucune photo n'est envoyée, sauf partage volontaire sur Open Prices.

La liste, le budget et les recettes restent sur l'iPhone. *Réglages → Sauvegarde* en fait un fichier.

## Développement

Projet généré par [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml`), compilé sans signature par GitHub Actions avec Xcode 26.6 :

- `build-ipa.yml` : chaque changement sur `main` compile l'IPA et lance les tests unitaires en même temps, puis publie une version `v<numéro>` avec `Lemwincher.ipa` et son catalogue AltStore (`tools/altstore.py`, images dans `design/altstore/`). La première ligne du message de commit devient la nouveauté affichée dans l'app et dans AltStore.
- `verifier.yml` : contrôle des types en quelques minutes, sur les branches `type/…`.
- `captures.yml` : tests unitaires et parcours de chaque onglet sur simulateur, avec les captures d'écran, sur les branches `lab/…` ou à la demande.

Dans `Lemwincher/` : `App/` (entrée, onglets, Siri, données de démonstration), `Models/` (données, calculs), `Services/` (sites, magasins, notifications, enregistrement), `Views/` (écrans ; couleurs, cartes et boutons communs dans `Theme.swift` et `Components.swift`). `LemwincherWidgets/` : les minuteurs de la Dynamic Island. Tests dans `LemwincherTests/` et `LemwincherUITests/`.
