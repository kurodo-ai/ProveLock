# ProveLock Photo Judge Proxy (Cloudflare Worker)

App Store / TestFlight 公開時に `GEMINI_API_KEY` をアプリ本体（`.ipa`）へ埋め込まないための中継サーバーです。

## デプロイ手順

```bash
cd Server/photo-judge-proxy
npx wrangler secret put GEMINI_API_KEY
# 任意: アプリ側と共有する簡易トークン（設定する場合）
# npx wrangler secret put PROXY_CLIENT_TOKEN
npx wrangler deploy
```

デプロイ後に発行された URL を `Secrets.xcconfig` に設定し、公開ビルドでは `GEMINI_API_KEY` を空にしてください:

```xcconfig
PHOTO_JUDGE_PROXY_URL = https://provelock-photo-judge.<subdomain>.workers.dev
GEMINI_API_KEY =
```
