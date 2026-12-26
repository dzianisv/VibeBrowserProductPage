# OpenCode Mobile website

The standalone Next.js site for [opencode.agentlabs.cc](https://opencode.agentlabs.cc).

## Local development

```bash
npm ci
npm run dev
```

## iOS waitlist

`POST /api/ios-waitlist` adds contacts to a dedicated Brevo list. Configure:

```bash
BREVO_API_KEY=
BREVO_OPENCODE_IOS_LIST_ID=
```

The endpoint returns an error when Brevo is unavailable or misconfigured so the UI never shows a false success.

`POST /api/beta-signup` uses `BREVO_OPENCODE_BETA_LIST_ID` the same way.

## Deploy

The production host is the Cloudflare Worker `opencode-mobile-site`, built
with the OpenNext adapter (`@opennextjs/cloudflare`). Pushes to `main` that
change `OpenCodeMobileSite/**` deploy automatically through
`.github/workflows/deploy-opencode-mobile-site.yml`. The workflow fetches
showcase media, builds the Worker, checks the OpenNext assets for LFS
pointers, deploys with Wrangler, and smoke-tests the iOS page, privacy
policy, security headers, and signup routes.

GitHub Actions uses `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`.
The Worker runtime secret `BREVO_API_KEY` is set on the Worker itself:

```bash
npx wrangler secret put BREVO_API_KEY --name opencode-mobile-site
```

List ids live as plain vars in `wrangler.jsonc`:
`BREVO_OPENCODE_BETA_LIST_ID=4` and `BREVO_OPENCODE_IOS_LIST_ID=6`.
Custom domain `opencode.agentlabs.cc` is attached to Worker
`opencode-mobile-site`.

For a manual deploy from this directory:

```bash
npm ci
rm -rf node_modules/sharp node_modules/@img
node ../scripts/media-assets.cjs fetch opencode-mobile
npx opennextjs-cloudflare build
node ../scripts/media-assets.cjs verify opencode-mobile
npx wrangler deploy
```
