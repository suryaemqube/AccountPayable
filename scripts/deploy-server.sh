#!/usr/bin/env bash
# Deploy, or restore from backup, AccountPayable (PayPro) on the Ubuntu server (swn-appsrv2).
#
# Run from Git Bash, in the repo root:
#   bash scripts/deploy-server.sh [--backup|--no-backup] [--with-db|--without-db|--only-db]
#   bash scripts/deploy-server.sh restore --with-db|--without-db [--date DATE]
#
# Deploy options (defaults: --backup --with-db):
#   --backup       back up the database and app files before deploying (default)
#   --no-backup    skip the backup
#   --with-db      deploy the code and apply backend/db/changes.sql (default)
#   --without-db   deploy the code only; database is not touched
#   --only-db      apply backend/db/changes.sql only; code is not deployed
#
# Restore options:
#   --with-db      restore app files and database
#   --without-db   restore app files only
#   --date DATE    YYYY-MM-DD backup folder under /home/swn-appsrv2/Backup/Paypro (default: latest)
#
# Backups are written to /home/swn-appsrv2/Backup/Paypro/<YYYY-MM-DD>/.
# .env is never touched by a deploy.
#
# Overrides (optional): PP_SERVER=user@host  PP_APP_DIR=/var/www/paypro
#                       PP_PM2_NAME=paypro  PP_PORT=5002
#                       PP_NODE_DIR=/c/Users/NoteBook/AppData/Local/nvm/v24.19.0

set -euo pipefail

SERVER="${PP_SERVER:-swn-appsrv2@192.168.0.93}"
APP_DIR="${PP_APP_DIR:-/var/www/paypro}"
PM2_NAME="${PP_PM2_NAME:-paypro}"
APP_PORT="${PP_PORT:-5002}"
NODE_DIR="${PP_NODE_DIR:-/c/Users/NoteBook/AppData/Local/nvm/v24.19.0}"
BACKUP_ROOT=/home/swn-appsrv2/Backup/Paypro

usage() {
  cat <<'EOF'
Usage:
  bash scripts/deploy-server.sh [--backup|--no-backup] [--with-db|--without-db|--only-db]
      deploy (defaults: --backup --with-db)
        --backup      back up database and app files first
        --no-backup   skip the backup
        --with-db     deploy code and apply db/changes.sql
        --without-db  deploy code only
        --only-db     apply db/changes.sql only, no code deploy

  bash scripts/deploy-server.sh restore --with-db|--without-db [--date DATE]
      restore app files (and database with --with-db)
      DATE is YYYY-MM-DD. Default: the latest backup.
EOF
}

MODE=deploy
DEPLOY_BACKUP=1
DEPLOY_DB=with
RESTORE_DB=""
RESTORE_DATE=""
HAVE_DEPLOY_FLAG=""
HAVE_RESTORE_FLAG=""

if [ $# -gt 0 ]; then
  case "$1" in
    restore) MODE=restore; shift ;;
    -h|--help) usage; exit 0 ;;
  esac
fi

while [ $# -gt 0 ]; do
  case "$1" in
    --backup)     DEPLOY_BACKUP=1; HAVE_DEPLOY_FLAG=1 ;;
    --no-backup)  DEPLOY_BACKUP=0; HAVE_DEPLOY_FLAG=1 ;;
    --with-db)
      DEPLOY_DB=with; RESTORE_DB=1; HAVE_DEPLOY_FLAG=1; HAVE_RESTORE_FLAG=1 ;;
    --without-db)
      DEPLOY_DB=without; RESTORE_DB=0; HAVE_DEPLOY_FLAG=1; HAVE_RESTORE_FLAG=1 ;;
    --only-db)    DEPLOY_DB=only; HAVE_DEPLOY_FLAG=1 ;;
    --date)
      RESTORE_DATE="${2:-}"
      HAVE_RESTORE_FLAG=1
      shift
      ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

if [ "$MODE" = restore ]; then
  if [ -z "$RESTORE_DB" ]; then
    echo "ERROR: restore needs --with-db or --without-db" >&2
    usage >&2
    exit 1
  fi
  if [ "$HAVE_DEPLOY_FLAG" = 1 ] && [ -z "$HAVE_RESTORE_FLAG" ]; then
    echo "ERROR: --backup, --no-backup and --only-db are deploy options" >&2
    exit 1
  fi
  if [ -n "$RESTORE_DATE" ] && ! [[ "$RESTORE_DATE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    echo "ERROR: --date must be YYYY-MM-DD" >&2
    exit 1
  fi
  if [ "$RESTORE_DB" = 1 ]; then
    echo "This restores the app files AND the paypro database on $SERVER"
    echo "(from ${RESTORE_DATE:-the latest backup}). Current data will be replaced."
  else
    echo "This restores the app files only on $SERVER (from ${RESTORE_DATE:-the latest backup})."
    echo "The database is left as it is, so it must match the backup's code."
  fi
  read -r -p "Type 'restore' to continue: " answer
  if [ "$answer" != restore ]; then
    echo "Cancelled."
    exit 1
  fi

  ssh "$SERVER" bash -s -- "$APP_DIR" "$PM2_NAME" "$APP_PORT" "$BACKUP_ROOT" "$RESTORE_DB" "$RESTORE_DATE" <<'REMOTE'
set -euo pipefail
APP_DIR="$1"; PM2_NAME="$2"; APP_PORT="$3"; BACKUP_ROOT="$4"; WITH_DB="$5"; DATE="$6"
NODE_BIN_DIR="$(ls -d "$HOME"/.nvm/versions/node/v24.*/bin | sort -V | tail -n 1)"
export PATH="$NODE_BIN_DIR:$PATH"
NODE_BIN="$NODE_BIN_DIR/node"

if [ -n "$DATE" ]; then
  DIR="$BACKUP_ROOT/$DATE"
else
  DIR="$(ls -1d "$BACKUP_ROOT"/*/ 2>/dev/null | sort | tail -n 1 | sed 's:/$::' || true)"
fi
if [ -z "$DIR" ] || [ ! -d "$DIR" ]; then
  echo "ERROR: no backup folder found in $BACKUP_ROOT (date: ${DATE:-latest})" >&2
  exit 1
fi
FILES="$(ls -1 "$DIR"/paypro-files-*.tar.gz 2>/dev/null | sort | tail -n 1 || true)"
DBFILE="$(ls -1 "$DIR"/paypro-db-*.dump 2>/dev/null | sort | tail -n 1 || true)"
if [ -z "$FILES" ]; then
  echo "ERROR: no app files backup in $DIR" >&2
  exit 1
fi
if [ "$WITH_DB" = 1 ] && [ -z "$DBFILE" ]; then
  echo "ERROR: no database backup in $DIR" >&2
  exit 1
fi
if [ "$WITH_DB" = 1 ] && [ ! -f "$HOME/.pgpass" ]; then
  echo "ERROR: ~/.pgpass is missing (needed for the database restore)." >&2
  exit 1
fi

echo "--> Restoring from $DIR"
echo "    files:    $(basename "$FILES")"
[ "$WITH_DB" = 1 ] && echo "    database: $(basename "$DBFILE")"

TODAY_DIR="$BACKUP_ROOT/$(date +%F)"
STAMP="$(date +%H%M%S)"
mkdir -p "$TODAY_DIR"
echo "--> Safety snapshot of current state"
tar -czf "$TODAY_DIR/pre-restore-files-$STAMP.tar.gz" -C "$APP_DIR" --exclude=node_modules .
if [ "$WITH_DB" = 1 ]; then
  pg_dump -h localhost -U swan_app -Fc paypro > "$TODAY_DIR/pre-restore-db-$STAMP.dump"
fi
echo "    saved in $TODAY_DIR"

echo "--> Stopping $PM2_NAME"
pm2 stop "$PM2_NAME" >/dev/null 2>&1 || true

echo "--> Restoring app files"
cd "$APP_DIR"
rm -rf src frontend
tar -xzf "$FILES" -C "$APP_DIR"
PUPPETEER_SKIP_DOWNLOAD=1 npm ci --omit=dev --no-audit --no-fund
find "$APP_DIR/frontend" -type d -exec chmod 755 {} +
find "$APP_DIR/frontend" -type f -exec chmod 644 {} +

if [ "$WITH_DB" = 1 ]; then
  echo "--> Restoring database paypro"
  psql -h localhost -U swan_app -d paypro -v ON_ERROR_STOP=1 -q \
    -c "DROP SCHEMA public CASCADE; CREATE SCHEMA public;"
  pg_restore -h localhost -U swan_app -d paypro --no-owner --role=swan_app "$DBFILE"
fi

echo "--> Starting $PM2_NAME"
pm2 delete "$PM2_NAME" >/dev/null 2>&1 || true
pm2 start src/index.js --name "$PM2_NAME" --cwd "$APP_DIR" --interpreter "$NODE_BIN"
pm2 save >/dev/null

echo "--> Health check"
ok=""
for _ in $(seq 1 20); do
  if curl -fsS "http://127.0.0.1:$APP_PORT/health" >/dev/null 2>&1; then ok=1; break; fi
  sleep 1
done
if [ -z "$ok" ]; then
  echo "ERROR: backend did not answer on port $APP_PORT. Last log lines:" >&2
  pm2 logs "$PM2_NAME" --lines 30 --nostream >&2 || true
  exit 1
fi
echo "OK: http://127.0.0.1:$APP_PORT/health responded"
REMOTE

  echo "==> Restore finished"
  exit 0
fi

if [ -n "$RESTORE_DATE" ]; then
  echo "ERROR: --date is only valid with 'restore'" >&2
  exit 1
fi

echo "Deploy plan: backup=$([ "$DEPLOY_BACKUP" = 1 ] && echo yes || echo no), database=$DEPLOY_DB"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ "$DEPLOY_DB" != only ]; then
  if [ -d "$NODE_DIR" ]; then
    export PATH="$NODE_DIR:$PATH"
  fi
  NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]')"
  if [ "$NODE_MAJOR" -lt 20 ]; then
    echo "ERROR: Node 20+ is required on this PC (found $(node -v)). Set PP_NODE_DIR." >&2
    exit 1
  fi
  echo "Node: $(node -v)"

  echo "==> Building frontend"
  cd "$ROOT/frontend"
  npm ci --no-audit --no-fund
  VITE_API_URL=https://paypro.swansol.net/api npm run build
  if [ ! -f dist/index.html ]; then
    echo "ERROR: frontend/dist/index.html was not produced." >&2
    exit 1
  fi
  if grep -rq "localhost:5002" dist; then
    echo "ERROR: production bundle still contains localhost:5002. Not deploying." >&2
    exit 1
  fi

  echo "==> Packing release"
  tar -czf "$WORK/ap-backend.tar.gz" -C "$ROOT/backend" src db package.json package-lock.json
  tar -czf "$WORK/ap-frontend.tar.gz" -C "$ROOT/frontend/dist" .

  echo "==> Uploading to $SERVER"
  scp -q "$WORK/ap-backend.tar.gz" "$WORK/ap-frontend.tar.gz" "$SERVER:/tmp/"
else
  echo "==> Uploading db/changes.sql to $SERVER"
  scp -q "$ROOT/backend/db/changes.sql" "$SERVER:/tmp/ap-changes.sql"
fi

echo "==> Deploying on the server"
ssh "$SERVER" bash -s -- "$APP_DIR" "$PM2_NAME" "$APP_PORT" "$BACKUP_ROOT" "$DEPLOY_BACKUP" "$DEPLOY_DB" <<'REMOTE'
set -euo pipefail
APP_DIR="$1"; PM2_NAME="$2"; APP_PORT="$3"; BACKUP_ROOT="$4"; DO_BACKUP="$5"; DB_MODE="$6"
NODE_BIN_DIR="$(ls -d "$HOME"/.nvm/versions/node/v24.*/bin | sort -V | tail -n 1)"
export PATH="$NODE_BIN_DIR:$PATH"
NODE_BIN="$NODE_BIN_DIR/node"
echo "Node: $("$NODE_BIN" -v)"

if [ ! -f "$APP_DIR/.env" ]; then
  echo "ERROR: $APP_DIR/.env is missing. Create it before deploying." >&2
  exit 1
fi
if { [ "$DO_BACKUP" = 1 ] || [ "$DB_MODE" != without ]; } && [ ! -f "$HOME/.pgpass" ]; then
  echo "ERROR: ~/.pgpass is missing (needed for the database backup or changes)." >&2
  echo "       Create it: echo \"localhost:5432:paypro:swan_app:swan@123\" >> ~/.pgpass && chmod 600 ~/.pgpass" >&2
  exit 1
fi

if [ "$DO_BACKUP" = 1 ]; then
  echo "--> Backing up database and app files"
  BACKUP_DIR="$BACKUP_ROOT/$(date +%F)"
  STAMP="$(date +%H%M%S)"
  mkdir -p "$BACKUP_DIR"
  pg_dump -h localhost -U swan_app -Fc paypro > "$BACKUP_DIR/paypro-db-$STAMP.dump"
  tar -czf "$BACKUP_DIR/paypro-files-$STAMP.tar.gz" -C "$APP_DIR" --exclude=node_modules .
  ls -lh "$BACKUP_DIR"
else
  echo "--> Skipping backup"
fi

if [ "$DB_MODE" != only ]; then
  echo "--> Backend: replacing source"
  cd "$APP_DIR"
  rm -rf src
  tar -xzf /tmp/ap-backend.tar.gz -C "$APP_DIR"
  PUPPETEER_SKIP_DOWNLOAD=1 npm ci --omit=dev --no-audit --no-fund

  echo "--> Frontend: replacing files"
  mkdir -p "$APP_DIR/frontend"
  rm -rf "$APP_DIR/frontend"/*
  tar -xzf /tmp/ap-frontend.tar.gz -C "$APP_DIR/frontend"
  find "$APP_DIR/frontend" -type d -exec chmod 755 {} +
  find "$APP_DIR/frontend" -type f -exec chmod 644 {} +
fi

if [ "$DB_MODE" = with ]; then
  echo "--> Database: applying db/changes.sql"
  psql -h localhost -U swan_app -d paypro -v ON_ERROR_STOP=1 -q -f "$APP_DIR/db/changes.sql"
elif [ "$DB_MODE" = only ]; then
  echo "--> Database: applying db/changes.sql (database only)"
  psql -h localhost -U swan_app -d paypro -v ON_ERROR_STOP=1 -q -f /tmp/ap-changes.sql
else
  echo "--> Database: skipped"
fi

echo "--> Restarting PM2 ($PM2_NAME)"
pm2 delete "$PM2_NAME" >/dev/null 2>&1 || true
pm2 start src/index.js --name "$PM2_NAME" --cwd "$APP_DIR" --interpreter "$NODE_BIN"
pm2 save >/dev/null

echo "--> Health check"
ok=""
for _ in $(seq 1 20); do
  if curl -fsS "http://127.0.0.1:$APP_PORT/health" >/dev/null 2>&1; then ok=1; break; fi
  sleep 1
done
if [ -z "$ok" ]; then
  echo "ERROR: backend did not answer on port $APP_PORT. Last log lines:" >&2
  pm2 logs "$PM2_NAME" --lines 30 --nostream >&2 || true
  exit 1
fi
echo "OK: http://127.0.0.1:$APP_PORT/health responded"

rm -f /tmp/ap-backend.tar.gz /tmp/ap-frontend.tar.gz /tmp/ap-changes.sql
REMOTE

echo "==> Deploy finished: https://paypro.swansol.net"
