# Uploading Demo Videos & Media

How demo videos get onto https://www.vibebrowser.app. Every detail below was
checked against the repo on `main` and the live URLs on 2026-12-21.

## TL;DR

Use `scripts/demo-video.sh` (`prepare`, then the privacy check, then `upload`).
Follow the skill `.opencode/skills/content-video/SKILL.md`. The manual
equivalents are below.

1. **Never commit `.mp4` / `.webm` to git.** Put them on the public GitHub
   Release **`media-v1`** of this repo as release assets.
2. Reference a video from a page as a same-origin root path, e.g.
   `/ibkr-demo.mp4`. The site 307-redirects it to
   `https://dl.agentlabs.cc/media/ibkr-demo.mp4`, which serves the release asset.
3. Put poster images in `public/images/` (these **are** committed).
4. **Never publish a video that shows private information.** Blur or cut it
   first (checklist below). Uploading to `media-v1` makes the file public.

## Why videos are not in git

- `.gitignore` ignores `*.mp4` and `*.webm`. Its comment explains why: the
  videos used to live in Git LFS, LFS egress was billed to the repo owner, and
  once that quota ran out production deploys stopped (`#207`). Release-asset
  egress is unmetered.
- `scripts/check-no-lfs.sh` (CI job `no-lfs-reintroduction`) fails if LFS
  tracking comes back, if an LFS pointer is committed, or if any tracked file
  is over 5 MB.
- `scripts/media-assets.cjs fetch root` deletes any video under `public/`
  before the build, and `verify root` fails the deploy if any video ends up in
  `.open-next/assets`. The root site is meant to ship **no** video bytes.
- Agent skill: `.opencode/skills/content-video/SKILL.md` is the step-by-step
  version of this guide. Script: `scripts/demo-video.sh` (`--help`).

## How a video URL resolves

```
https://www.vibebrowser.app/<name>.mp4
  --307-->  https://dl.agentlabs.cc/media/<name>.mp4
  --200-->  https://github.com/dzianisv/VibeBrowserProductPage/releases/download/media-v1/<name>.mp4
```

- **`next.config.mjs` → `redirects()`**: `/:filename(.*\.mp4)` and
  `/:filename(.*\.webm)` redirect (307, `permanent: false`) to
  `https://dl.agentlabs.cc/media/:filename`. Only root-level filenames match.
- **`workers/dl-agentlabs-cdn/worker.mjs`** (Cloudflare Worker behind
  `dl.agentlabs.cc`, script name `agentpod-apk-cdn`): route
  `GET /media/<name>.(mp4|webm)` fetches
  `https://github.com/dzianisv/VibeBrowserProductPage/releases/download/media-v1/<name>`.
  It sets `content-type: video/mp4` or `video/webm`, sends no
  `content-disposition` (so the video plays inline), sets
  `cache-control: public, max-age=31536000, immutable`, and supports `Range`
  requests (seeking returns 206).
- **Filename rule:** the Worker only accepts
  `^[A-Za-z0-9][A-Za-z0-9._-]*\.(mp4|webm)$`. Use letters, digits, `. _ -`,
  start with a letter or digit, and end in `.mp4` or `.webm`. Anything else
  returns 404. Release assets are a flat namespace, so the basename must be
  unique.
- **Caching:** responses are cached as `immutable` for a year. **To replace a
  video, upload it under a new name** (e.g. add a version suffix) and change
  the page reference. Overwriting the same name (`--clobber`) can keep serving
  the old bytes from cache.

Live check on 2026-12-21:

```
www.vibebrowser.app/gemma4-on-device-demo.mp4   307 -> https://dl.agentlabs.cc/media/gemma4-on-device-demo.mp4
dl.agentlabs.cc/media/gemma4-on-device-demo.mp4 200 video/mp4, 225096 bytes, accept-ranges: bytes
dl.agentlabs.cc/media/gemma4-on-device-demo.webm 200 video/webm, 387172 bytes
```

The `media-v1` release is shared with agentlabs.cc and
opencode.agentlabs.cc (see its release notes). **Do not delete the tag or its
assets.**

## Where pages embed videos

- **Landing page** (`landing-page.tsx`, rendered by `app/page.tsx`): the
  Gemma 4 on-device demo.
  ```tsx
  <video className="w-full h-auto block" autoPlay loop muted playsInline
         preload="none" poster="/images/gemma4-on-device-demo-poster.jpg" aria-label="...">
    <source src="/gemma4-on-device-demo.webm" type="video/webm" />
    <source src="/gemma4-on-device-demo.mp4" type="video/mp4" />
    <img src="/images/gemma4-on-device-1.1.42.jpg" alt="..." className="w-full h-auto" loading="lazy" />
  </video>
  ```
  Posters live in `public/images/`, e.g.
  `public/images/gemma4-on-device-demo-poster.jpg` and
  `public/images/ph-demo-1.1.39-poster.jpg`.
- **Profession pages** (`components/profession-template.tsx`) play
  `src={`${config.demos[currentDemo].videoSrc}.mp4`}` with
  `autoPlay loop muted playsInline preload="auto"`. The `videoSrc` values have
  no extension: `app/copilot/page.tsx` uses `/linkedin-warm-outreach-demo` and
  `/gmail-inbox-summary-demo`, and `app/developers/page.tsx` uses
  `/github-ticket-demo`.

To add a demo, put the player in the page and open a PR. Deploying the page
does not upload the video; upload the asset to `media-v1` separately.

## Prepare with `scripts/demo-video.sh prepare`

```bash
scripts/demo-video.sh prepare input.mp4 ibkr-demo-v2.mp4 \
  --crop 1920:1080:0:40 \
  --blur 0:0:1920:60 \
  --blur 1200:80:300:40:5:9 \
  --scale-width 1920 \
  --poster-time 1.0 \
  --audit-dir ibkr-demo-audit/
```

| Option | Meaning |
|--------|---------|
| `--crop w:h:x:y` | Crop the source first (e.g. remove the OS dock or a debug banner). |
| `--blur x:y:w:h[:t0:t1]` | Repeatable. Blurs the rectangle with `gblur=sigma=28`. Coordinates are in the cropped frame, before scaling. `t0:t1` (seconds) limits it to a time range. |
| `--scale-width N` | Scale to width N, keeping the aspect ratio. |
| `--crf N`, `--fps N` | x264 quality (default 26) and output frame rate. |
| `--poster-time SEC` | Poster frame time (default 1.0). `--poster PATH` overrides the output path. |
| `--audit-dir DIR` | Where the 1 fps audit frames go (default `<output-stem>-audit/`). |

The script encodes H.264 High, `yuv420p`, no audio (`-an`), `-movflags +faststart`.
It writes `<stem>-poster.jpg` (commit posters under `public/images/`) and the
1 fps audit frames, then prints `ffprobe` info.

### Manual equivalent

Checked with `ffprobe` on the current `media-v1` assets: the MP4s are H.264
High, `yuv420p`, with `moov` before `mdat` (faststart). The newer ones
(`gemma4-on-device-demo.mp4`, `ph-demo-1.1.39.mp4`) have **no audio track**.
The WebM is VP9.

```bash
ffmpeg -i input.mov \
  -vf "scale=1920:-2:flags=lanczos,format=yuv420p" \
  -c:v libx264 -profile:v high -preset slow -crf 26 -r 30 \
  -an -movflags +faststart \
  ibkr-demo.mp4 -y

ffmpeg -ss 1 -i ibkr-demo.mp4 -frames:v 1 -q:v 3 public/images/ibkr-demo-poster.jpg -y
mkdir -p ibkr-demo-audit && ffmpeg -i ibkr-demo.mp4 -vf fps=1 ibkr-demo-audit/frame-%04d.jpg
```

Apply blur and crop filters in the same `-vf` chain, before `format=yuv420p`.

Target size: under ~1 MB loads fast, and under ~5 MB is acceptable. Keep demos
short. Raise `-crf` or lower the resolution or frame rate if the file is too big.

## Privacy checklist (before any upload)

`media-v1` is a **public** release, and anyone can download its assets. Do
not upload a recording that shows or discusses private information. Cut those
parts out or blur them so they can't be read.

- [ ] Browser bookmarks bar and bookmark folders
- [ ] Account numbers or IDs (e.g. brokerage account badges), last-4 digits
- [ ] Real names, email addresses, phone numbers, addresses, auto-filled form values
- [ ] Bank, broker, or other institution names tied to the account holder, plus saved payee/bank rows
- [ ] Side-panel or chat history, logs, and error/debug lines
- [ ] Browser debug banners (e.g. "started debugging this browser"), extension popups, notifications
- [ ] OS dock/taskbar, desktop files, other open windows or tabs
- [ ] Spoken content or captions that mention private details (the script drops audio with `-an`)
- [ ] **Check every frame**: open every 1 fps audit frame from `prepare`, and
      scrub the video itself (1 fps can miss brief flashes). Include
      fast-forwarded sections and scroll positions where blurred elements move.
- [ ] Check the poster image the same way.

If any item can't be hidden reliably, don't upload the video.

## Upload

Needs `gh` logged in with write access to `dzianisv/VibeBrowserProductPage`.
Upload only after the privacy checklist passes and the owner has approved
publishing.

```bash
# Preferred: validates the name, refuses to overwrite, uploads, verifies
scripts/demo-video.sh upload ibkr-demo-v2.mp4 --confirm-privacy-reviewed

# Manual equivalent
gh release view media-v1 --repo dzianisv/VibeBrowserProductPage --json assets --jq '.assets[].name'
gh release upload media-v1 ibkr-demo-v2.mp4 --repo dzianisv/VibeBrowserProductPage
```

## Verify after upload

`upload` runs these checks itself. To run them by hand:

**Check GitHub first.** Wait at least 15 seconds after uploading, then confirm the
direct GitHub Release URL returns `302` followed by `200` *before* you request
`dl.agentlabs.cc` or `www.vibebrowser.app`. Right after upload, GitHub's asset
edge can briefly return 404. The CDN Worker caches upstream responses, and a 404
seen by one Cloudflare colo can stay cached there for days (on 2026-12-21 `IAD`
kept returning 404 for `ibkr-demo.mp4` while `CDG` and `FRA` served it). If GitHub
is not yet `200`, wait and retry; do not probe the CDN.

```bash
curl -sSIL https://github.com/dzianisv/VibeBrowserProductPage/releases/download/media-v1/ibkr-demo-v2.mp4 | grep -iE '^HTTP'
# expect: HTTP/2 302 then HTTP/2 200 — only then continue below

curl -sSI https://dl.agentlabs.cc/media/ibkr-demo-v2.mp4 | grep -iE '^(HTTP|content-type|content-length)'
# expect: HTTP/2 200, content-type: video/mp4, content-length = local file size

curl -sSI https://www.vibebrowser.app/ibkr-demo-v2.mp4 | grep -iE '^(HTTP|location)'
# expect: HTTP/2 307, location: https://dl.agentlabs.cc/media/ibkr-demo-v2.mp4
```

Then open a PR that adds the player and poster to the page.

## Studio framing (rounded corners + backdrop)

After the redacted cut is approved, frame it before uploading:

```bash
scripts/demo-video.sh frame <name>-redacted.mp4 <name>.mp4 --poster-time 11.3
```

This makes a 1920x1080 video with rounded corners on a soft studio gradient, with a
drop shadow. Options: `--theme dark`, `--radius`, `--pad`, `--canvas`, `--crf`. See
`.opencode/skills/content-video/SKILL.md` for the privacy and framing lessons.
