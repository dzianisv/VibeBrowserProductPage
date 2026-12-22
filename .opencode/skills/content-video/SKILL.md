---
name: content-video
description: Prepare, privacy-redact, and publish vibebrowser.app demo videos to the media-v1 GitHub Release (served via dl.agentlabs.cc) using scripts/demo-video.sh
license: MIT
 compatibility: opencode
metadata:
  audience: developer
  workflow: video-production
---

# Content Video: Prepare, Redact, and Publish Demo Videos

Use this skill whenever you add or replace a demo video on vibebrowser.app.
Do **not** rediscover the flow. Full reference: [docs/media-upload.md](../../../docs/media-upload.md).
Tool: [`scripts/demo-video.sh`](../../../scripts/demo-video.sh) (`--help` lists every option).

## Rules

1. **Never commit `.mp4` / `.webm` and never use Git LFS.** Videos are
   gitignored. They are uploaded as assets of the **public** GitHub Release
   `media-v1` in `dzianisv/VibeBrowserProductPage`. CI
   (`scripts/check-no-lfs.sh`) fails if LFS tracking comes back. (Older
   versions of this skill said to use Git LFS. That is obsolete.)
2. Pages reference a video as `/<name>.mp4`. `next.config.mjs` 307-redirects
   it to `https://dl.agentlabs.cc/media/<name>.mp4`, which serves the
   `media-v1` asset. The filename must match
   `^[A-Za-z0-9][A-Za-z0-9._-]*\.(mp4|webm)$`.
3. **Never publish private information.** `media-v1` is public. If the
   recording shows or discusses private details, blur or cut them, then verify
   every frame. If something can't be hidden reliably, don't upload.
4. **Publishing needs the owner's approval.** Don't upload without it.
5. Never overwrite an existing asset name. `dl.agentlabs.cc` caches
   `immutable` for 1 year, so use a new versioned name (e.g. `-v2`).

## Workflow

### 1. Inspect the source
```bash
ffprobe -v error -show_entries stream=codec_type,codec_name,width,height,r_frame_rate -show_entries format=duration input.mp4
```
Note the resolution and where private details appear (and when).

### 2. Prepare: crop, blur, encode, poster, audit frames
```bash
scripts/demo-video.sh prepare input.mp4 <name>.mp4 \
  --crop 1920:1080:0:40 \
  --blur 0:0:1920:60 \
  --blur 1200:80:300:40:5:9 \
  --scale-width 1920 \
  --poster-time 1.0 \
  --audit-dir <name>-audit/
```
- `--crop w:h:x:y` removes edges such as the OS dock or a debug banner.
- `--blur x:y:w:h[:t0:t1]` can be repeated. It applies `gblur=sigma=28`.
  Coordinates are in the cropped frame, before scaling. Add `t0:t1` to blur
  only during a time range.
- The output is H.264 High, `yuv420p`, no audio (`-an`), `+faststart`.
- It writes `<name>-poster.jpg` and 1 fps frames in the audit dir.
- Generous fixed blur boxes are safer than boxes that try to track moving
  elements.

### 3. Privacy check: mandatory, frame by frame
Open **every** file in the audit dir and the poster. Also scrub the video,
because 1 fps can miss brief flashes. Check for:
- the bookmarks bar and bookmark folders
- account numbers or IDs, and last-4 digits
- real names, emails, phone numbers, addresses, and auto-filled values
- bank, broker, or institution names tied to the account holder, and saved payee rows
- side-panel or chat history, logs, and debug lines
- browser debug banners ("started debugging this browser"), popups, notifications
- the OS dock or taskbar, desktop files, and other windows or tabs
- scroll positions and fast-forwarded sections where blurred elements move

If anything is readable, go back to step 2 with more blur or crop.

### 4. Upload (only after the privacy check passes and the owner approves)
```bash
scripts/demo-video.sh upload <name>.mp4 --confirm-privacy-reviewed
```
The script checks the filename, refuses to overwrite an existing asset, runs
`gh release upload media-v1`, then verifies that
`https://dl.agentlabs.cc/media/<name>` returns 200 with `video/mp4` or
`video/webm` and the right size, and that `https://www.vibebrowser.app/<name>`
returns a 307 to the CDN.

### 5. Wire it into the page (PR)
- Copy the poster to `public/images/<name>-poster.jpg` and commit it.
- Landing page (`landing-page.tsx`): follow the Gemma 4 player pattern:
  `<video autoPlay loop muted playsInline preload="none" poster="/images/<name>-poster.jpg">`
  with `<source src="/<name>.mp4" type="video/mp4" />`.
- Profession pages (`components/profession-template.tsx`): set
  `videoSrc: '/<name>'` (no extension) in the page config.
- After deploy, check the live page.

## Encoding conventions (kept from earlier versions)
- Keep demos short, ideally under 30 seconds.
- Players use `muted` (required for autoplay), `playsInline` (iOS), and `loop`.
- Target size: under ~1 MB loads fast, under ~5 MB is acceptable. If a file is
  too big, raise `--crf` (default 26) or lower `--scale-width` / `--fps`.
