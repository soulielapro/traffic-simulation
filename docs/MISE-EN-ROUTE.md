# Mise en route de Traffic Simulation (version 0.1.0)

Ce guide décrit, dans l'ordre, tout ce qu'il faut faire une seule fois pour que Codemagic compile Traffic Simulation et l'envoie sur TestFlight. Tout se fait dans le navigateur, depuis le PC. L'ordre compte : Apple doit connaître l'identifiant de l'app avant que Codemagic puisse la signer et l'envoyer.

C'est la même démarche que pour Bobine. Seuls changent le nom, l'identifiant et le dépôt.

| Élément | Valeur |
|---|---|
| Nom affiché sous l'icône | Traffic Sim |
| Identifiant de bundle | `com.soulielapro.trafficsimulation` |
| SKU (App Store Connect) | `trafficsimulation` |
| Dépôt GitHub | `soulielapro/traffic-simulation` (privé) |
| Workflow Codemagic | TestFlight (iOS) |
| Groupe de variables Codemagic | `app_store_3` |

---

## 1. Enregistrer l'identifiant de l'app chez Apple

1. Ouvre https://developer.apple.com/account et connecte-toi avec ton compte Apple Developer.
2. Clique sur **Certificates, IDs & Profiles**, puis, dans la colonne de gauche, sur **Identifiers**.
3. Clique sur le bouton **+** à côté du titre. Choisis **App IDs**, puis clique sur **Continue**. À l'écran suivant, choisis le type **App** et clique encore sur **Continue**.
4. Dans **Description**, saisis `Traffic Simulation`. Pour **Bundle ID**, laisse l'option **Explicit** et saisis exactement `com.soulielapro.trafficsimulation`.
5. Ne coche aucune capacité dans la liste : l'app n'en a pas besoin.
6. Clique sur **Continue**, vérifie le résumé, puis clique sur **Register**.

## 2. Créer l'app dans App Store Connect

1. Ouvre https://appstoreconnect.apple.com et clique sur **Apps**.
2. Clique sur le bouton **+** en haut à gauche, puis sur **Nouvelle app**.
3. Remplis le formulaire ainsi : coche la plateforme **iOS** ; dans **Nom**, saisis `Traffic Simulation` ; choisis **Français** comme langue principale ; dans la liste **Identifiant de bundle**, choisis `com.soulielapro.trafficsimulation` ; dans **SKU**, saisis `trafficsimulation` ; pour l'accès des utilisateurs, choisis **Accès complet**.
4. Clique sur **Créer**.

Deux remarques. Si l'identifiant n'apparaît pas encore dans la liste, attends quelques minutes après l'étape 1 et recharge la page. Le nom d'une app dans App Store Connect doit être unique sur tout l'App Store, même pour une app qui ne sera jamais publiée : « Traffic Simulation » est probablement déjà pris, saisis alors par exemple « Traffic Sim Laurent ». Le nom affiché sous l'icône restera « Traffic Sim », car il vient du réglage `APP_DISPLAY_NAME` de `Config/Base.xcconfig`, pas d'App Store Connect.

## 3. Déposer les fichiers dans le dépôt GitHub

Si le dépôt `traffic-simulation` n'existe pas encore : sur https://github.com, clique sur le bouton **+** en haut à droite, puis sur **New repository**. Dans **Repository name**, saisis `traffic-simulation`, choisis **Private**, et ne coche ni README, ni .gitignore, ni licence (ces fichiers sont déjà dans la livraison). Clique sur **Create repository**.

1. Sur la page du dépôt vide, clique sur le lien **uploading an existing file**.
2. Sur le PC, décompresse le zip de la livraison et ouvre le dossier `traffic-simulation`. Sélectionne **tout son contenu** (les dossiers `App`, `Config`, `docs`, `Packages`, `scripts` et les fichiers `.gitattributes`, `.gitignore`, `codemagic.yaml`, `project.yml`, `README.md`), puis fais-le glisser dans la page GitHub. Il faut glisser le contenu du dossier, et non le dossier `traffic-simulation` lui-même, sinon tout se retrouverait dans un sous-dossier.
3. Les fichiers `.gitattributes` et `.gitignore` commencent par un point : l'Explorateur Windows peut les masquer. Si tu ne les vois pas, ouvre l'onglet **Affichage** de l'Explorateur et coche **Éléments masqués**.
4. Attends la fin du chargement, saisis le message de commit proposé dans la livraison, puis clique sur **Commit changes**.
5. Vérifie le résultat : à la racine du dépôt, tu dois voir les cinq dossiers et les fichiers `codemagic.yaml` et `project.yml`. Ouvre aussi `App/Resources/Assets.xcassets/AppIcon.appiconset` : le fichier `AppIcon.png` doit y être.

## 4. Ajouter l'app dans Codemagic

### 4.1 Relier le dépôt

1. Sur https://codemagic.io, dans ton compte personnel (celui des 500 minutes gratuites), clique sur **Add application**.
2. Choisis **GitHub**, puis le dépôt `soulielapro/traffic-simulation`. Si le dépôt n'apparaît pas, c'est que Codemagic n'a accès qu'à certains de tes dépôts : sur GitHub, clique sur ta photo, puis sur **Settings**, **Applications**, onglet **Installed GitHub Apps**, bouton **Configure** sur la ligne Codemagic, et ajoute `traffic-simulation` dans **Repository access**. Reviens ensuite dans Codemagic et recharge la liste.
3. Codemagic ne trouve pas de fichier `.xcodeproj`, ce qui est normal puisque XcodeGen le génère pendant le build. Clique sur **Set type manually** et choisis **iOS App** (ou **Other** si cette option n'existe pas).
4. Si Codemagic te propose de choisir entre **Workflow Editor** et **codemagic.yaml**, choisis **codemagic.yaml**.

### 4.2 Donner la clé App Store Connect à l'app

Codemagic range les variables par application : celles de Bobine ne sont pas visibles depuis Traffic Simulation. Tu peux réutiliser la même clé d'équipe, avec les mêmes quatre valeurs.

Dans Codemagic, ouvre l'application traffic-simulation, puis l'onglet **Environment variables**. Ajoute les quatre variables ci-dessous, une par une. Pour chacune, saisis le nom exactement comme indiqué, colle la valeur, tape `app_store_3` dans le champ du groupe (la première fois, cela crée le groupe), coche **Secret**, puis clique sur **Add**.

| Nom de la variable | Valeur | Où la trouver |
|---|---|---|
| `APP_STORE_CONNECT_KEY_ID` | l'identifiant de la clé (10 caractères) | App Store Connect, **Utilisateurs et accès**, onglet **Intégrations** |
| `APP_STORE_CONNECT_ISSUER_ID` | l'identifiant de l'émetteur (36 caractères) | même page, au-dessus de la liste des clés |
| `APP_STORE_CONNECT_KEY_P8` | tout le contenu du fichier `AuthKey_….p8` | le fichier téléchargé à la création de la clé : ouvre-le avec le Bloc-notes et copie tout, y compris les lignes `BEGIN` et `END` |
| `APPLE_TEAM_ID` | l'identifiant d'équipe (10 caractères) | developer.apple.com, **Account**, **Membership details** |

Une valeur marquée Secret n'est plus jamais affichée, ni dans Codemagic ni dans les journaux. C'est pour cela qu'il faut repartir du fichier `.p8` lui-même : Codemagic ne permet pas de relire celui que tu as saisi pour Bobine.

Le groupe s'appelle `app_store_3` : Codemagic refuse les noms `app_store` et `app_store_2`, déjà pris par les autres applis. Si tu choisis un autre nom, remplace-le aussi dans la section `groups` de `codemagic.yaml`.

## 5. Lancer le premier build

1. Dans Codemagic, ouvre l'application traffic-simulation et clique sur **Start new build**.
2. Choisis la branche `main` et le workflow **TestFlight (iOS)**. Ne coche pas l'accès SSH/VNC. Clique sur **Start new build**.
3. Les trois étapes s'enchaînent : vérification de la clé et génération du projet ; tests unitaires du moteur de trafic ; archive, signature et envoi sur TestFlight. Compte environ 10 à 15 minutes : il n'y a aucun composant externe à télécharger.

Aucun build ne part tout seul quand tu déposes des fichiers sur GitHub : il faut toujours le lancer à la main. Tes minutes gratuites ne sont donc consommées que lorsque tu le décides.

## 6. Installer l'app avec TestFlight

1. Quand le build est vert, Apple traite encore la version pendant 10 à 30 minutes. Dans App Store Connect, ouvre **Apps**, puis l'app, puis l'onglet **TestFlight** : le build passe de « En traitement » à « Prêt à tester ».
2. La première fois, crée un groupe de test interne : dans la colonne de gauche, clique sur le **+** à côté de **Tests internes**, nomme le groupe (par exemple « Moi »), puis ajoute-toi comme testeur. Les builds suivants y seront proposés automatiquement.
3. Sur l'iPhone et sur l'iPad, ouvre l'app **TestFlight** : Traffic Sim apparaît, touche **Installer**.

## Pour les livraisons suivantes

Dépose sur GitHub les fichiers modifiés, au bon endroit de l'arborescence, en un seul envoi. Ensuite, dans Codemagic, lance **Tests (TrafficEngine)** pour une vérification rapide du moteur (quelques minutes, sans signature), ou directement **TestFlight (iOS)** pour une nouvelle version sur tes appareils. Le numéro de build augmente tout seul à chaque build Codemagic.

## Si une étape échoue

Clique sur l'étape en rouge pour ouvrir son journal. Les messages qui commencent par `error:` expliquent la cause. Envoie-moi la fin du journal de l'étape en rouge si la cause n'est pas dans ce tableau.

| Message dans le journal | Cause probable | Solution |
|---|---|---|
| `variable … is missing from the app_store_3 group` | variable absente, mal nommée, ou rangée dans un autre groupe | vérifier le nom exact et le groupe dans **Environment variables** |
| `APP_STORE_CONNECT_KEY_P8 is not a readable private key` | contenu du `.p8` incomplet | recoller tout le fichier, lignes `BEGIN` et `END` comprises |
| `error:` suivi d'un nom de fichier `.swift` pendant les tests | erreur de compilation du moteur | m'envoyer les lignes qui contiennent `error:` |
| `Test run with … tests failed` ou une ligne `✘` | un test du moteur échoue | m'envoyer le passage du journal qui nomme le test et la valeur obtenue |
| `** ARCHIVE FAILED **` | erreur de compilation de l'app | m'envoyer les lignes qui contiennent `error:` |
| à l'export : aucun profil, ou aucune app trouvée pour `com.soulielapro.trafficsimulation` | étape 1 ou 2 oubliée, ou faute de frappe dans l'identifiant | refaire l'étape concernée, puis relancer |
| à l'envoi : `No suitable application records were found` | l'app n'existe pas dans App Store Connect avec cet identifiant | vérifier l'étape 2 |
