#!/usr/bin/env bash
# e : Arrêt à la première erreur, u : si une variable n'existe pas, o pipefail : si un pipe échoue
set -euo pipefail

URL="http://127.0.0.1:7700/categories"

# Bash lit toute la fonction avant de l'exécuter :
# le git pull peut donc modifier ce fichier sans perturber le script en cours
main() {
  # Se placer dans le dossier du script, peu importe d'où il est lancé
  cd "$(dirname "${BASH_SOURCE[0]}")"

  if [ ! -f .env ]; then
    echo "ERREUR : fichier .env absent" >&2
    exit 1
  fi

  if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "ERREUR : des fichiers ont été modifiés sur le serveur" >&2
    git status --short
    exit 1
  fi

  echo "==> Mise à jour du code"
  git switch main
  git pull --ff-only origin main

  echo "==> Build et lancement des conteneurs"
  docker compose up -d --build

  # Recrée nginx pour prendre en compte default.conf
  docker compose up -d --no-deps --force-recreate nginx

  echo "==> Vérification de l'application"
  for _ in {1..30}; do
    if curl -fs --max-time 5 -o /dev/null "$URL"; then
      # Supprime les images orphelines, jamais les volumes
      docker image prune -f
      echo "==> Déploiement réussi"
      return 0
    fi
    sleep 2
  done

  echo "ERREUR : l'application ne répond pas" >&2
  docker compose ps
  docker compose logs --tail 50 api nginx
  exit 1
}

main "$@"; exit