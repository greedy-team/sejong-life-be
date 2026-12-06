#!/bin/bash
# 세종라이프 운영 무중단 배포 — 사용: sudo ./deploy.sh <이미지 태그(커밋 SHA)>
# GitHub Actions 는 ci-entry.sh 를 거쳐 이 스크립트를 부른다.
#
# 순서: 이미지 pull → 쉬는 자리(blue/green)에 새 이미지 기동 → healthy 대기
#       → Caddy 프록시 대상 전환(reload, 연결 안 끊김) → 기존 자리 정상 종료.
#       새 자리가 healthy 가 되지 못하면 전환하지 않고 새 자리만 치운다(기존 자리 그대로).
#
# Caddy 는 moondeuk-dev 의 것을 같이 쓴다. 이 스크립트는 그 Caddy 디렉터리의
# sejong-life-upstream.caddy 한 파일만 바꿔 쓰고 reload 한다.
set -euo pipefail
exec </dev/null

TAG="${1:?사용: deploy.sh <이미지 태그>}"
cd "$(dirname "$0")"

IMAGE=sejonglife/sejong-life
PROJECT=sejong-life
CADDY_DIR=/home/jh/moondeuk-dev/caddy
CADDY_CONTAINER=moondeuk-dev-caddy-1
UPSTREAM_FILE="$CADDY_DIR/sejong-life-upstream.caddy"

[ -f app.env ] || { echo "app.env 가 없습니다 (app.env.example 참고)" >&2; exit 1; }
export APP_VERSION="$TAG"
compose() { docker compose --env-file app.env "$@"; }
running() { [ "$(docker inspect --format '{{.State.Running}}' "$1" 2>/dev/null)" = "true" ]; }
write_upstream() { # $1 = 프록시 대상 (compose 서비스 이름)
  printf 'reverse_proxy %s:8080\n' "$1" > "$UPSTREAM_FILE.tmp"
  mv "$UPSTREAM_FILE.tmp" "$UPSTREAM_FILE"
}
caddy_reload() {
  docker exec "$CADDY_CONTAINER" caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1
}

# SHA 태그는 내용이 바뀌지 않으므로 이미 있으면 다시 받지 않는다
if ! docker image inspect "$IMAGE:$TAG" >/dev/null 2>&1; then
  echo "이미지 받기: $IMAGE:$TAG"
  docker pull -q "$IMAGE:$TAG"
fi

# --- 지금 트래픽을 받는 자리 찾기 ---------------------------------------------
OLD=""
if [ -f "$UPSTREAM_FILE" ]; then
  OLD=$(awk '$1 == "reverse_proxy" { sub(/:8080$/, "", $2); print $2 }' "$UPSTREAM_FILE")
fi
case "$OLD" in
  sejong-blue) NEW=sejong-green ;;
  sejong-green) NEW=sejong-blue ;;
  *) NEW=sejong-blue; OLD="" ;;
esac
NEW_CONTAINER="$PROJECT-$NEW-1"
echo "배포: $IMAGE:$TAG → $NEW (현재: ${OLD:-없음})"

# --- DB·Redis 확인 후 새 자리 기동 ----------------------------------------------
compose up -d mysql redis
compose rm -sf "$NEW" >/dev/null 2>&1 || true # 지난 배포가 중간에 실패해 남은 것이 있으면 치운다
compose up -d --no-deps "$NEW"

echo "기동 대기: $NEW_CONTAINER"
status=none
for i in $(seq 1 60); do
  status=$(docker inspect --format '{{.State.Health.Status}}' "$NEW_CONTAINER" 2>/dev/null || echo "none")
  [ "$status" = "healthy" ] && break
  sleep 5
done
if [ "$status" != "healthy" ]; then
  echo "5분 안에 healthy 가 되지 않았습니다 (상태: $status). 전환하지 않습니다. 최근 로그:" >&2
  docker logs --tail 80 "$NEW_CONTAINER" >&2 || true
  compose rm -sf "$NEW" >/dev/null 2>&1 || true
  exit 1
fi
echo "healthy ($((i * 5))초 이내)"

# --- Caddy 전환 -----------------------------------------------------------------
write_upstream "$NEW"
if ! caddy_reload; then
  echo "Caddy reload 실패 — 프록시 대상을 되돌리고 새 자리를 치웁니다" >&2
  docker exec "$CADDY_CONTAINER" caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >&2 || true
  if [ -n "$OLD" ]; then write_upstream "$OLD"; caddy_reload || true; fi
  compose rm -sf "$NEW" >/dev/null 2>&1 || true
  exit 1
fi
echo "트래픽 전환: $NEW"

# --- 기존 자리 종료 ---------------------------------------------------------------
if [ -n "$OLD" ] && running "$PROJECT-$OLD-1"; then
  sleep 10 # reload 전에 기존 자리로 들어간 요청이 끝나도록
  compose stop -t 60 "$OLD" >/dev/null
  compose rm -f "$OLD" >/dev/null 2>&1 || true
  echo "기존 자리 종료: $OLD"
fi

# 옛 이미지 정리 — 최근 3개만 남긴다 (롤백용). 다른 이미지는 건드리지 않는다.
docker images "$IMAGE" --format '{{.Tag}} {{.CreatedAt}}' | sort -k2,3 -r | awk 'NR>3 {print $1}' \
  | while read -r old; do docker rmi "$IMAGE:$old" >/dev/null 2>&1 || true; done
echo "배포 완료: $IMAGE:$TAG ($NEW)"
