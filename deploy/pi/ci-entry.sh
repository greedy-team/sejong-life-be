#!/bin/bash
# GitHub Actions(tailscale tag:ci) 배포 전용 진입점.
# 파이의 ~/.ssh/authorized_keys 에서 배포 키에 command= 로 묶여 있어, 이 키로는 이 스크립트만 실행된다.
#   restrict,command="/home/jh/sejong-life/ci-entry.sh" ssh-ed25519 ... github-actions-sejong-life-deploy
#
# 허용 명령: "deploy <커밋 SHA>" 한 가지.
# 표준입력: GitHub 시크릿에서 온 KEY=VALUE 줄들. 아래 ALLOWED 키만 받아 ci.env 에 쓴다(compose 가 app.env 다음에 읽음).
set -euo pipefail
DIR=/home/jh/sejong-life
ALLOWED="NAVER_CLIENT_ID NAVER_CLIENT_SECRET KAKAO_REST_API_KEY GOOGLE_MAPS_API_KEY"

read -r cmd tag extra <<<"${SSH_ORIGINAL_COMMAND:-}"
if [[ "$cmd" != deploy || -n "${extra:-}" || ! "$tag" =~ ^[0-9a-f]{7,40}$ ]]; then
  echo "허용되지 않은 명령: ${SSH_ORIGINAL_COMMAND:-}" >&2
  exit 1
fi

umask 077
tmp=$(mktemp "$DIR/.ci.env.XXXXXX")
trap 'rm -f "$tmp"' EXIT
while IFS= read -r line || [ -n "$line" ]; do
  key="${line%%=*}"
  [ "$key" != "$line" ] || continue # '=' 없는 줄은 무시
  if [[ " $ALLOWED " == *" $key "* ]]; then
    printf '%s\n' "$line" >>"$tmp"
  else
    echo "무시한 키: $key" >&2
  fi
done
if [ -s "$tmp" ]; then
  mv "$tmp" "$DIR/ci.env"
  echo "ci.env 갱신: $(cut -d= -f1 "$DIR/ci.env" | tr '\n' ' ')"
fi

exec sudo "$DIR/deploy.sh" "$tag"
