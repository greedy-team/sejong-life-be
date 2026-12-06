# 운영 서버 — 라즈베리파이 (devlab)

`main` 에 push 하면 `.github/workflows/deploy-prod.yml` 이 arm64 이미지를 `sejonglife/sejong-life:<커밋 SHA>` 로 올리고,
Tailscale 로 파이에 붙어 `deploy <SHA>` 를 실행한다.

```
GitHub Actions ──(tailscale tag:ci, devlab:22 만 허용)──▶ ci-entry.sh ──▶ sudo deploy.sh <SHA>
인터넷 ──443──▶ iptime 포트포워딩 ──▶ moondeuk-dev Caddy ──(edge 네트워크)──▶ sejong-blue | sejong-green
                                                                               ├─ mysql:8.4 (sejong_life)
                                                                               └─ redis:7
```

## 파이의 파일 (`/home/jh/sejong-life`)
| 파일 | 내용 |
|---|---|
| `docker-compose.yml`, `deploy.sh`, `ci-entry.sh`, `config/application.yml` | 이 폴더와 같다. 바꾸면 파이에 직접 복사한다 (CI 는 이 파일들을 보내지 않는다) |
| `app.env` | 비밀값 — DB·JWT·카카오 로그인·S3 키 (`app.env.example` 참고, chmod 600). git 에 없다 |
| `ci.env` | 네이버·카카오·구글 API 키. 배포 때 GitHub 시크릿에서 `ci-entry.sh` 가 써 준다 (손으로 고치지 않는다) |
| `logs/` | 앱 로그 (logback 파일) |

배포 키는 `~/.ssh/authorized_keys` 에 `restrict,command="/home/jh/sejong-life/ci-entry.sh"` 로 묶여 있다.

## Caddy (moondeuk-dev 와 공유)
- `~/moondeuk-dev/docker-compose.yml` 의 caddy 가 `edge` 네트워크에 붙어 있다.
- `~/moondeuk-dev/caddy/sejong-life.caddy` — 사이트 블록 (이 폴더의 `sejong-life.caddy`, CORS 포함). caddy/ 는 root 소유라 `sudo cp` 후 `caddy reload`
- `~/moondeuk-dev/caddy/sejong-life-upstream.caddy` — 프록시 대상. `deploy.sh` 가 배포마다 바꿔 쓰고 reload 한다.
- `~/moondeuk-dev/Caddyfile` 끝에 `import sejong-life.caddy` 한 줄 (moondeuk deploy.sh 가 이 파일을 caddy/ 로 복사하므로 원본에 넣는다)

## 자주 쓰는 명령 (파이에서)
```bash
cd ~/sejong-life
sudo ./deploy.sh <SHA>                                     # 수동 배포·롤백 (최근 이미지 3개 보관)
sudo env APP_VERSION=x docker compose --env-file app.env ps
sudo docker logs -f sejong-life-sejong-blue-1              # 또는 sejong-green
sudo docker exec -it sejong-life-mysql-1 sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" sejong_life'
```

## 이전 기록 (2026-12)
- DB: 운영 RDS `sejonglife-dev` 최종 스냅샷(2026-12-06 05:06 KST, MySQL 8.4.8) → mysqldump → 파이 `sejong_life` 로 복원, 18개 테이블 행 수 일치 확인.
- S3: `dev-sejong-life-bucket`(계정 9327…) → `sejong-life-images`(계정 2212…). DB 의 이미지 URL 도 새 버킷으로 바꿔 복원.
