# Runbook 1 : prise en main et sécurisation du VPS

Ce document décrit ce que j'ai fait pour me connecter au VPS et sécuriser son accès SSH.

> L'adresse IP est remplacée par `<IP_DU_SERVEUR>`. Aucun mot de passe ni clé privée ne figure dans ce dépôt.

## 1. Le serveur

| Élément             | Valeur             |
| ------------------- | ------------------ |
| Nom de la machine   | `vm-32`            |
| Système             | Ubuntu             |
| Utilisateur         | `ubuntu`           |
| Port SSH public     | `2232`             |
| Port SSH dans la VM | `22`               |
| Authentification    | clé SSH uniquement |

La VM est hébergée sur un serveur partagé. L'hôte redirige le port public `2232` vers le port `22` de la VM. Je n'ai donc pas modifié le port SSH dans la VM.

## 2. Première connexion

Je me suis connecté avec l'adresse, le port et le mot de passe fournis :

```bash
ssh ubuntu@<IP_DU_SERVEUR> -p 2232
```

J'ai ensuite mis à jour le système :

```bash
sudo apt update
sudo apt upgrade
```

## 3. Connexion par clé SSH

Sur mon PC, j'ai créé une clé dédiée à ce serveur :

```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519_vm32
```

J'avais d'abord créé une clé avec une passphrase, mais je l'ai oubliée. J'ai donc créé cette deuxième clé, sans passphrase.

J'ai copié la clé publique (`id_ed25519_vm32.pub`) sur le serveur, dans `~/.ssh/authorized_keys`. La clé privée est restée sur mon PC.

## 4. Raccourci de connexion

Sur mon PC, j'ai ajouté ceci dans `~/.ssh/config` :

```
Host vm-32
    HostName <IP_DU_SERVEUR>
    User ubuntu
    Port 2232
    IdentityFile ~/.ssh/id_ed25519_vm32
    IdentitiesOnly yes
```

Je me connecte maintenant avec :

```bash
ssh vm-32
```

## 5. Désactivation du mot de passe

Une fois la connexion par clé fonctionnelle, j'ai désactivé la connexion par mot de passe dans `/etc/ssh/sshd_config` :

```
PasswordAuthentication no
```

Puis j'ai redémarré SSH :

```bash
sudo systemctl restart ssh
```

Un robot ne peut donc plus essayer de deviner le mot de passe.

## 6. Installation de fail2ban

J'ai installé fail2ban, qui bannit temporairement les adresses IP après plusieurs échecs de connexion :

```bash
sudo apt install fail2ban
```

Je l'ai configuré dans `/etc/fail2ban/jail.local` :

```
[sshd]
enabled = true
maxretry = 5
findtime = 10m
bantime = 1h
```

Après 5 échecs en 10 minutes, l'adresse IP est bannie pendant 1 heure.

J'ai vérifié que la protection SSH était active :

```bash
sudo fail2ban-client status sshd
```

Résultat obtenu :

```
Status for the jail: sshd
|- Filter
|  |- Currently failed: 0
|  |- Total failed:     0
|  `- Journal matches:  _SYSTEMD_UNIT=sshd.service + _COMM=sshd
`- Actions
   |- Currently banned: 0
   |- Total banned:     0
   `- Banned IP list:
```

La prison `sshd` est active. Au moment du contrôle, aucun échec de connexion n'avait été détecté et aucune adresse n'était bannie.
