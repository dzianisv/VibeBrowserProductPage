#!/usr/bin/env bash
# demo-video.sh — prepare, privacy-audit, and publish vibebrowser.app demo videos.
#
# Videos are NOT committed to git (*.mp4/*.webm are gitignored). They are
# uploaded as assets of the public GitHub Release "media-v1" and served via
# https://dl.agentlabs.cc/media/<name>. See docs/media-upload.md and
# .opencode/skills/content-video/SKILL.md.
set -euo pipefail

REPO="dzianisv/VibeBrowserProductPage"
TAG="media-v1"
CDN="https://dl.agentlabs.cc/media"
SITE="https://www.vibebrowser.app"
NAME_RE='^[A-Za-z0-9][A-Za-z0-9._-]*\.(mp4|webm)$'

die() { echo "ERROR: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is required but not installed"; }

usage() {
  cat <<'EOF'
Usage:
  scripts/demo-video.sh prepare <input> <output.mp4> [options]
  scripts/demo-video.sh upload <file.mp4|file.webm> --confirm-privacy-reviewed
  scripts/demo-video.sh --help

prepare — crop / blur / scale / encode, then write poster + audit frames
  <input>                  source recording (any format ffmpeg reads)
  <output.mp4>             encoded result (H.264 High, yuv420p, no audio, faststart)
  --crop w:h:x:y           crop the source (ffmpeg crop syntax), applied first
  --blur x:y:w:h[:t0:t1]   blur a rectangle with gblur sigma=28; repeatable.
                           Coordinates are in the CROPPED frame, before scaling.
                           Optional t0:t1 (seconds) limit the blur to a time range.
  --scale-width N          scale to width N, keeping aspect ratio (e.g. 1920)
  --crf N                  x264 CRF (default 26)
  --fps N                  output frame rate (default: keep source)
  --poster-time SEC        poster frame time (default 1.0)
  --poster PATH            poster output (default <output-dir>/<output-stem>-poster.jpg)
  --audit-dir DIR          1 fps audit frames (default <output-dir>/<output-stem>-audit/)

  Example:
    scripts/demo-video.sh prepare raw.mp4 ibkr-demo-v2.mp4 \
      --crop 1920:1080:0:40 --blur 0:0:1920:60 --blur 1200:80:300:40:5:9 \
      --scale-width 1920 --audit-dir audit/

  Then LOOK AT every file in the audit dir (and the poster). If any private
  detail is readable, adjust --blur/--crop and run prepare again.

upload — publish to the public media-v1 release (makes the file PUBLIC)
  --confirm-privacy-reviewed   required; asserts every audit frame was checked
                               and the owner approved publishing.
  Refuses to overwrite an existing asset name (dl.agentlabs.cc caches
  immutable for 1 year) — use a new versioned filename instead.
EOF
}
# ---------------------------------------------------------------- prepare
cmd_prepare() {
  need ffmpeg; need ffprobe
  [ $# -ge 2 ] || { usage; die "prepare needs <input> <output.mp4>"; }
  local input="$1" output="$2"; shift 2
  [ -f "$input" ] || die "input not found: $input"
  case "$output" in *.mp4) ;; *) die "output must end in .mp4 (got: $output)";; esac

  local crop="" scale_w="" crf=26 fps="" poster_time="1.0" poster="" audit_dir=""
  local blurs=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --crop) crop="${2:?--crop needs w:h:x:y}"; shift 2;;
      --blur) blurs+=("${2:?--blur needs x:y:w:h[:t0:t1]}"); shift 2;;
      --scale-width) scale_w="${2:?--scale-width needs N}"; shift 2;;
      --crf) crf="${2:?--crf needs N}"; shift 2;;
      --fps) fps="${2:?--fps needs N}"; shift 2;;
      --poster-time) poster_time="${2:?--poster-time needs SEC}"; shift 2;;
      --poster) poster="${2:?--poster needs PATH}"; shift 2;;
      --audit-dir) audit_dir="${2:?--audit-dir needs DIR}"; shift 2;;
      -h|--help) usage; exit 0;;
      *) die "unknown prepare option: $1";;
    esac
  done

  local num='^[0-9]+(\.[0-9]+)?$'
  if [ -n "$crop" ]; then
    [[ "$crop" =~ ^[0-9]+:[0-9]+:[0-9]+:[0-9]+$ ]] || die "--crop must be w:h:x:y (integers)"
  fi
  [ -z "$scale_w" ] || [[ "$scale_w" =~ ^[0-9]+$ ]] || die "--scale-width must be an integer"
  [[ "$poster_time" =~ $num ]] || die "--poster-time must be a number"

  local outdir stem
  outdir="$(dirname "$output")"; stem="$(basename "$output" .mp4)"
  mkdir -p "$outdir"
  [ -n "$poster" ] || poster="$outdir/$stem-poster.jpg"
  [ -n "$audit_dir" ] || audit_dir="$outdir/$stem-audit"

  # Build filter graph: crop -> per-region blur -> scale -> yuv420p
  local pre="" graph="" cur="[0:v]" idx=0
  if [ -n "$crop" ]; then pre="crop=$crop,"; fi
  local b x y w h t0 t1 enable
  for b in "${blurs[@]}"; do
    x=""; y=""; w=""; h=""; t0=""; t1=""
    IFS=: read -r x y w h t0 t1 <<<"$b"
    for v in "$x" "$y" "$w" "$h"; do [[ "$v" =~ ^[0-9]+$ ]] || die "--blur must be x:y:w:h[:t0:t1] (got: $b)"; done
    enable=""
    if [ -n "${t0}${t1}" ]; then
      [[ "$t0" =~ $num && "$t1" =~ $num ]] || die "--blur time range must be t0:t1 seconds (got: $b)"
      enable=":enable='between(t,$t0,$t1)'"
    fi
    idx=$((idx+1))
    graph+="${cur}${pre}split[b${idx}a][b${idx}b];"
    pre=""
    graph+="[b${idx}b]crop=${w}:${h}:${x}:${y},gblur=sigma=28[b${idx}c];"
    graph+="[b${idx}a][b${idx}c]overlay=${x}:${y}${enable}[v${idx}];"
    cur="[v${idx}]"
  done
  local post="$pre"
  [ -z "$scale_w" ] || post+="scale=${scale_w}:-2:flags=lanczos,"
  post+="format=yuv420p"
  graph+="${cur}${post}[vout]"

  local fps_args=()
  [ -z "$fps" ] || fps_args=(-r "$fps")

  echo "Encoding $output ..."
  ffmpeg -hide_banner -loglevel error -nostdin -y -i "$input" \
    -filter_complex "$graph" -map "[vout]" \
    -c:v libx264 -profile:v high -preset slow -crf "$crf" "${fps_args[@]}" \
    -an -movflags +faststart "$output"

  echo "Writing poster $poster ..."
  ffmpeg -hide_banner -loglevel error -nostdin -y -ss "$poster_time" -i "$output" \
    -frames:v 1 -q:v 3 "$poster"

  rm -rf "$audit_dir"; mkdir -p "$audit_dir"
  echo "Extracting 1 fps audit frames to $audit_dir ..."
  ffmpeg -hide_banner -loglevel error -nostdin -y -i "$output" -vf fps=1 "$audit_dir/frame-%04d.jpg"

  echo
  ffprobe -v error -select_streams v:0 \
    -show_entries stream=codec_name,profile,pix_fmt,width,height,r_frame_rate \
    -show_entries format=duration,size -of compact "$output"
  ffprobe -v error -select_streams a -show_entries stream=codec_name -of compact "$output" | grep -q . \
    && echo "WARNING: output has an audio stream" || echo "audio: none"
  local frames; frames=$(find "$audit_dir" -name 'frame-*.jpg' | wc -l | tr -d ' ')
  cat <<EOF

Prepared:
  video : $output ($(stat -c %s "$output") bytes)
  poster: $poster   (commit posters under public/images/)
  audit : $audit_dir ($frames frames at 1 fps)

PRIVACY CHECK (required before upload): open EVERY audit frame and the poster.
Look for bookmarks, account IDs, names, emails, bank/institution names, chat
history, debug banners, the OS dock, and other windows. Also scrub through the
video itself, because 1 fps can miss brief flashes. If anything private is
visible, re-run prepare with more --blur/--crop. Never upload otherwise.
EOF
}

# ----------------------------------------------------------------- upload
cmd_upload() {
  need gh; need curl
  local file="" confirmed=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --confirm-privacy-reviewed) confirmed=1; shift;;
      -h|--help) usage; exit 0;;
      -*) die "unknown upload option: $1";;
      *) [ -z "$file" ] || die "upload takes one file"; file="$1"; shift;;
    esac
  done
  [ -n "$file" ] || { usage; die "upload needs <file>"; }
  [ -f "$file" ] || die "file not found: $file"
  local name; name="$(basename "$file")"

  [[ "$name" =~ $NAME_RE ]] || die "filename '$name' is rejected by dl.agentlabs.cc (must match $NAME_RE)"
  local size; size=$(stat -c %s "$file")
  [ "$size" -gt 1024 ] || die "$file is only $size bytes — not a real video"

  if [ "$confirmed" -ne 1 ]; then
    die "upload publishes '$name' on the PUBLIC $TAG release. Review every audit frame first, get the owner's approval, then re-run with --confirm-privacy-reviewed"
  fi

  local existing
  existing=$(gh release view "$TAG" --repo "$REPO" --json assets --jq '.assets[].name') \
    || die "could not read release $TAG (is gh logged in with access to $REPO?)"
  if printf '%s\n' "$existing" | grep -qxF "$name"; then
    die "'$name' already exists on $TAG. Refusing to overwrite: dl.agentlabs.cc caches assets immutable for 1 year, so visitors could keep getting the old bytes. Upload under a new versioned name (e.g. ${name%.*}-v2.${name##*.}) and update the page reference."
  fi

  echo "Uploading $name ($size bytes) to $REPO release $TAG ..."
  gh release upload "$TAG" "$file" --repo "$REPO"

  # Verify CDN (retry briefly: the asset can take a few seconds to appear)
  local hdr="" ok=0 i
  for i in 1 2 3 4 5 6; do
    hdr=$(curl -sSI -m 30 "$CDN/$name" || true)
    if printf '%s' "$hdr" | grep -qE '^HTTP/[0-9.]+ 200'; then ok=1; break; fi
    sleep 5
  done
  [ "$ok" -eq 1 ] || { printf '%s\n' "$hdr" >&2; die "$CDN/$name did not return 200"; }
  local ct cl
  ct=$(printf '%s' "$hdr" | tr -d '\r' | awk -F': ' 'tolower($1)=="content-type"{print $2}')
  cl=$(printf '%s' "$hdr" | tr -d '\r' | awk -F': ' 'tolower($1)=="content-length"{print $2}')
  case "$name" in
    *.mp4)  [ "$ct" = "video/mp4" ]  || die "$CDN/$name content-type is '$ct', expected video/mp4";;
    *.webm) [ "$ct" = "video/webm" ] || die "$CDN/$name content-type is '$ct', expected video/webm";;
  esac
  [ "$cl" = "$size" ] || die "$CDN/$name content-length $cl != local size $size"
  echo "OK  $CDN/$name -> 200 $ct, $cl bytes"

  hdr=$(curl -sSI -m 30 "$SITE/$name" || true)
  printf '%s' "$hdr" | grep -qE '^HTTP/[0-9.]+ 307' || { printf '%s\n' "$hdr" >&2; die "$SITE/$name did not return 307"; }
  printf '%s' "$hdr" | tr -d '\r' | grep -qiE "^location: $CDN/$name$" || { printf '%s\n' "$hdr" >&2; die "$SITE/$name did not redirect to $CDN/$name"; }
  echo "OK  $SITE/$name -> 307 $CDN/$name"

  echo
  echo "Published. Reference it from the page as /$name and open a PR for the page + poster change."
}

case "${1:-}" in
  prepare) shift; cmd_prepare "$@";;
  upload) shift; cmd_upload "$@";;
  -h|--help|help|"") usage;;
  *) usage; die "unknown subcommand: $1";;
esac
