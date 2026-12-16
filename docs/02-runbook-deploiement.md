# Runbook 2 : déploiement manuel de l'API

Ce document décrit ce que j'ai fait pour déployer l'API sur le VPS et la rendre accessible en ligne.

> L'adresse IP est remplacée par `<IP_DU_SERVEUR>`. Les secrets restent dans le fichier `.env`, qui n'est pas dans ce dépôt.

## 1. Vue d'ensemble

```
Internet
  → hôte partagé, port 8132
  → Nginx de la VM, port 80
  → Nginx Docker, 127.0.0.1:7700
  → API, port 3000
  → PostgreSQL, port 5432
```

| Élément            | Valeur                                       |
| ------------------ | -------------------------------------------- |
| URL publique       | `http://<IP_DU_SERVEUR>:8132`                |
| Dossier sur le VPS | `~/apps/Based-repo-for-deploiement-on-vps`   |
| Conteneurs         | `nginx`, `api`, `db`, `adminer`              |
| Configuration web  | `/etc/nginx/sites-available/default`         |

## 2. Préparation du serveur

Docker n'était pas installé. J'ai ajouté son dépôt officiel :

```bash
sudo apt update
sudo apt install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list
```

Puis j'ai installé Docker et Compose, et autorisé mon utilisateur à s'en servir sans `sudo` :

```bash
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker $USER
```

Je me suis reconnecté pour appliquer ce droit, puis j'ai vérifié l'installation :

| Outil          | Version |
| -------------- | ------- |
| Docker         | 29.10.2 |
| Docker Compose | 5.8.1   |
| Git            | 2.43.0  |

Le serveur a 1,9 Go de RAM et n'avait pas de swap. J'ai ajouté 2 Go de swap, une mémoire de secours sur le disque, pour éviter un plantage pendant le build :

```bash
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

La dernière ligne réactive le swap à chaque redémarrage.

## 3. Récupération du code

```bash
mkdir -p ~/apps && cd ~/apps
git clone https://github.com/Arnaud6216/Based-repo-for-deploiement-on-vps.git
cd Based-repo-for-deploiement-on-vps
```

## 4. Création du fichier `.env`

J'ai copié le modèle, puis remplacé toutes les valeurs d'exemple par des secrets aléatoires :

```bash
cp .env.example .env
chmod 600 .env
sed -i "s|^DB_PASSWORD=.*|DB_PASSWORD=$(openssl rand -hex 24)|" .env
sed -i "s|^JWT_SECRET=.*|JWT_SECRET=$(openssl rand -hex 32)|" .env
sed -i "s|^SEED_ADMIN_PASSWORD=.*|SEED_ADMIN_PASSWORD=$(openssl rand -hex 16)|" .env
sed -i "s|^SEED_USER_PASSWORD=.*|SEED_USER_PASSWORD=$(openssl rand -hex 16)|" .env
```

Les mots de passe de la base et des comptes sont enregistrés au premier lancement. Modifier `.env` ensuite ne suffit pas à les changer.

## 5. Lancement de l'application

```bash
docker compose up -d --build
docker compose ps
docker compose logs api
```

Les 4 conteneurs sont démarrés et `db` est `healthy`. Les logs de l'API affichent :

```
Seed : utilisateur admin@example.com créé
Seed : utilisateur user@example.com créé
Seed terminé
Connecté à PostgreSQL (migrations à jour)
API démarrée sur http://localhost:3000
```

J'ai ensuite testé l'API depuis le serveur :

```bash
curl -i http://127.0.0.1:7700/auth
curl -s http://127.0.0.1:7700/categories
```

Résultat : `200 OK` et les 4 catégories.

## 6. Configuration de Nginx sur la VM

Dans `/etc/nginx/sites-available/default`, j'ai remplacé le bloc `location /` existant par :

```nginx
location / {
    proxy_pass http://127.0.0.1:7700;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

Puis j'ai contrôlé la configuration et rechargé Nginx :

```bash
sudo nginx -t && sudo systemctl reload nginx
curl -i http://127.0.0.1/categories
```

Résultat : `200 OK`, cette fois en passant par le Nginx de la VM.

## 7. Vérifications depuis l'extérieur

| Test                       | Résultat                |
| -------------------------- | ----------------------- |
| `GET /categories`          | 200, les 4 catégories   |
| `GET /auth`                | 200                     |
| `GET /books` sans jeton    | 401, refusé             |
| `GET /`                    | 404, aucune route ici   |

J'ai aussi testé avec Postman la connexion (`POST /auth/login`), puis `GET /books` avec le jeton reçu.

Adminer n'est pas exposé sur Internet. Je l'ai ouvert avec un tunnel SSH depuis mon PC :

```bash
ssh -L 8081:127.0.0.1:8080 vm-32
```

Sur `http://localhost:8081`, j'ai vu les tables `users`, `categories`, `books` et `migrations`.

## 8. Commandes utiles

À lancer dans le dossier du projet, sur le VPS :

| Besoin                             | Commande                                       |
| ---------------------------------- | ---------------------------------------------- |
| Voir l'état                        | `docker compose ps`                            |
| Lire les logs de l'API             | `docker compose logs api`                      |
| Mettre à jour l'application        | `git pull && docker compose up -d --build`     |
| Arrêter en gardant les données     | `docker compose down`                          |

**Ne pas lancer `docker compose down -v` :** cette commande supprime aussi la base de données.

## 9. Questions de compréhension

**Pourquoi le port 7700 est-il publié sur `127.0.0.1` et pas sur `0.0.0.0` ?**
Pour que l'API ne soit joignable que depuis la VM. Les requêtes extérieures doivent passer par le Nginx de la VM, qui sert de reverse proxy. Avec `0.0.0.0`, le port serait ouvert sur toutes les interfaces réseau et on pourrait contourner ce Nginx.

**Où sont stockées les données de PostgreSQL ? Que fait `docker compose down -v` ?**
Elles sont dans le volume Docker `pgdata`, sur le disque du VPS, et non dans le conteneur. `docker compose down` supprime les conteneurs mais garde le volume. Avec `-v`, le volume est supprimé et les données sont perdues.

**Si on redémarre `api`, le seed recrée-t-il les utilisateurs ?**
Non. Le seed se relance, mais il vérifie si chaque email existe déjà en base et passe au suivant si c'est le cas. Il est idempotent : on peut le relancer sans créer de doublon.

**Pourquoi préférer les migrations à `synchronize: true` en production ?**
`synchronize` modifie automatiquement les tables pour les faire correspondre au code et peut supprimer des données, par exemple si une colonne est renommée. Les migrations sont écrites, relues, versionnées dans Git et appliquées dans un ordre connu.

**Pourquoi `.env` n'est-il pas dans Git ? Comment l'application le reçoit-elle ?**
Il contient des secrets, et le dépôt est public. Il est donc ignoré grâce à `.gitignore` et créé directement sur le serveur. Docker Compose lit ce fichier et transmet les valeurs au conteneur `api` sous forme de variables d'environnement.

## 10. Limites et améliorations possibles

- L'URL fournie est en HTTP : les mots de passe et les jetons circulent en clair. Il faudrait un domaine et un certificat HTTPS.
- Aucune sauvegarde de la base n'est prévue.
- Le `docker-compose.yml` ne définit pas de règle `restart` : les conteneurs ne redémarrent pas seuls après un redémarrage du serveur.
