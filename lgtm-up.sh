#!/usr/bin/env bash
# Ensure the LGTM observability stack is running.
# Invoked by the com.justinabrahms.lgtm LaunchAgent at login and on an interval.
# Idempotent: if Docker is down it starts it and waits; then `compose up -d`
# which is a fast no-op when everything is already healthy.
set -euo pipefail

COMPOSE_DIR="/Users/justin.abrahms/src/github.com/justinabrahms/lgtm"
DOCKER_APP="Docker"
WAIT_SECS=120

log() { echo "[$(date '+%Y-%m-%dT%H:%M:%S%z')] $*"; }

# 1. Make sure the Docker daemon is reachable, launching Docker Desktop if not.
if ! docker info >/dev/null 2>&1; then
  log "Docker daemon down; launching $DOCKER_APP"
  open -ga "$DOCKER_APP"
  waited=0
  until docker info >/dev/null 2>&1; do
    sleep 3
    waited=$((waited + 3))
    if [ "$waited" -ge "$WAIT_SECS" ]; then
      log "ERROR: Docker daemon not ready after ${WAIT_SECS}s; giving up this run"
      exit 1
    fi
  done
  log "Docker daemon is up after ${waited}s"
fi

# 2. Bring the stack up (idempotent).
cd "$COMPOSE_DIR"
log "docker compose up -d"
docker compose up -d
log "LGTM stack ensured up"
