#!/bin/bash
# GitHub Actions(tailscale tag:ci) 배포 전용 진입점.
# 파이의 ~/.ssh/authorized_keys 에서 배포 키에 command= 로 묶여 있어, 이 키로는 이 스크립트만 실행된다.
#   restrict,command="/home/jh/sejong-life/ci-entry.sh" ssh-ed25519 ... github-actions-sejong-life-deploy
# 허용: "deploy <커밋 SHA>" 한 가지.
set -euo pipefail
read -r cmd tag extra <<<"${SSH_ORIGINAL_COMMAND:-}"
if [[ "$cmd" != deploy || -n "${extra:-}" || ! "$tag" =~ ^[0-9a-f]{7,40}$ ]]; then
  echo "허용되지 않은 명령: ${SSH_ORIGINAL_COMMAND:-}" >&2
  exit 1
fi
exec sudo /home/jh/sejong-life/deploy.sh "$tag"
