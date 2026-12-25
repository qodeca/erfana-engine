#!/bin/bash
# Trial-apply Erfana's Chromium patches against the exact Chromium version an
# Electron commit pins, without a Chromium checkout.
#   chromium-check.sh <electron-commit> [<scratch-dir>]
# Prints one "RESULT|<patch>|<status>|<detail>" line per patch; exit 1 on any failure.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
repo="${ELECTRON_CLONE:-$here/.local/electron}"
commit="$(git -C "$repo" rev-parse "$1^{commit}")"
scratch="${2:-$here/.local/scratch/cr-check-$(echo "$commit" | cut -c1-10)}"
ver="$(git -C "$repo" show "$commit:DEPS" | awk "/'chromium_version':/{getline; gsub(/[ ',]/,\"\"); print; exit}")"
[ -n "$ver" ] || { echo "RESULT|-|FAILED|could not read chromium_version from DEPS"; exit 1; }
echo "INFO|chromium_version|$ver"
"$here/tools/fetch-chromium.sh" "$ver" "$here/tools/chromium-patch-files.txt" "$here/tools/chromium-api-files.txt" \
  || { echo "RESULT|-|FAILED|could not fetch Chromium files for $ver"; exit 1; }
src="$here/.local/chromium-files/$ver"
rc=0

# 1. Scratch tree holding only the Chromium files our patches touch.
rm -rf "$scratch"; mkdir -p "$scratch"
while IFS= read -r f || [ -n "$f" ]; do
  case "$f" in ''|'#'*) continue;; esac
  if [ "${f#\?}" != "$f" ]; then
    f="${f#\?}"
    [ -e "$src/$f" ] && { echo "RESULT|-|FAILED|upstream now has $f, which our patch creates"; rc=1; }
    continue
  fi
  [ -s "$src/$f" ] || { echo "RESULT|-|FAILED|Chromium $ver has no $f (moved or deleted upstream)"; rc=1; continue; }
  mkdir -p "$scratch/$(dirname "$f")"; cp "$src/$f" "$scratch/$f"
done < "$here/tools/chromium-patch-files.txt"
g() { git -C "$scratch" -c user.name=Qodeca -c user.email=noreply@qodeca.com -c commit.gpgsign=false -c core.autocrlf=false "$@"; }
g init -q . ; g add -A ; g commit -qm "Chromium $ver (files under test)"

# 2. Electron's own patches come first in a real build: apply the parts of
#    them that touch the same files (upstream entries only, ours are skipped).
pdir="$here/.local/electron-patches/$commit"
if [ ! -d "$pdir/patches/chromium" ]; then
  mkdir -p "$pdir"; git -C "$repo" archive "$commit" patches/chromium | tar -x -C "$pdir"
fi
ours="$(grep -v '^#' "$here/series/chromium/order.txt" | cut -d'|' -f1)"
inc=(); while IFS= read -r f || [ -n "$f" ]; do case "$f" in ''|'#'*|'?'*) ;; *) inc+=("--include=$f");; esac; done < "$here/tools/chromium-patch-files.txt"
pre=0
while IFS= read -r name || [ -n "$name" ]; do
  [ -n "$name" ] || continue
  echo "$ours" | grep -qxF "$name" && continue
  pf="$pdir/patches/chromium/$name"
  [ -f "$pf" ] || continue
  hit=0
  for i in "${inc[@]}"; do grep -qF "+++ b/${i#--include=}" "$pf" && hit=1; done
  [ $hit = 1 ] || continue
  pre=$((pre+1))
  if g apply "${inc[@]}" "$pf" 2>/dev/null; then g add -A; g commit -qm "electron: $name (subset)"; echo "INFO|electron-patch-on-same-files|$name"
  else echo "RESULT|$name|FAILED|upstream Electron patch does not apply to fetched files"; rc=1; fi
done < "$pdir/patches/chromium/.patches"
echo "INFO|electron-patches-touching-our-files|$pre"

# 3. The stale-content-id fix the PR carried as a patch must already be upstream.
if awk '/SurfaceEmbedHandle::FromID\(content_id\)|GuestContentsHandle::FromID\(content_id\)/{f=NR} f&&NR>f&&NR<=f+2&&/if \(!(guest_)?handle\)/{ok=1} END{exit !ok}' \
     "$scratch/components/surface_embed/browser/surface_embed_host.cc"; then
  echo "RESULT|tolerate_a_stale_content_id_in_surfaceembedhost_attachconnector.patch|DROPPED|already in Chromium $ver (AttachConnector returns early)"
else
  echo "RESULT|tolerate_a_stale_content_id_in_surfaceembedhost_attachconnector.patch|FAILED|early return not found in Chromium $ver; re-add series/orig-155 patch or re-check by hand"; rc=1
fi

# 4. Our patches, in order, with the same tool a real build uses (git am --3way).
while IFS='|' read -r name subject || [ -n "$name" ]; do
  case "$name" in ''|'#'*) continue;; esac
  pf="$here/series/chromium/$name"
  out="$(g am --3way --keep-cr "$pf" 2>&1)"
  if [ $? -eq 0 ]; then
    offs="$(g apply --check -v -R "$pf" 2>&1 | grep -c 'offset')"
    if echo "$out" | grep -qi 'falling back\|3-way'; then echo "RESULT|$name|APPLIES-3WAY|needed a 3-way merge; refresh the patch"
    elif [ "$offs" -gt 0 ]; then echo "RESULT|$name|APPLIES|all hunks match; $offs hunk(s) at shifted line numbers"
    else echo "RESULT|$name|APPLIES|exact"; fi
  else
    g am --abort >/dev/null 2>&1
    why="$(g apply --check "$pf" 2>&1 | grep '^error' | head -4 | tr '\n' ';')"
    echo "RESULT|$name|FAILED|$why"; rc=1
  fi
done < "$here/series/chromium/order.txt"

# 5. Static check of the Chromium API the Electron-side port compiles against.
api() { # api <file> <fixed string> <what>
  if grep -qF -- "$2" "$src/$1" 2>/dev/null; then echo "API|ok|$3"; else echo "API|MISSING|$3 ($1)"; rc=1; fi; }
api components/guest_contents/browser/guest_contents_handle.h "static GuestContentsHandle* CreateForWebContents(" "GuestContentsHandle::CreateForWebContents"
api components/guest_contents/browser/guest_contents_handle.h "GuestId id()" "GuestContentsHandle::id()"
api components/guest_contents/browser/guest_contents_handle.h "WebContentsUserData<GuestContentsHandle>" "GuestContentsHandle::FromWebContents (WebContentsUserData)"
api components/surface_embed/browser/surface_embed_host.h "static SurfaceEmbedHost* Create(" "SurfaceEmbedHost::Create"
api components/surface_embed/common/features.h "kSurfaceEmbed" "surface_embed::features::kSurfaceEmbed"
api components/surface_embed/common/surface_embed.mojom "interface SurfaceEmbedHost" "mojom SurfaceEmbedHost"
api components/surface_embed/renderer/create_plugin.h "bool MaybeCreatePlugin(content::RenderFrame* render_frame," "surface_embed::MaybeCreatePlugin"
api components/surface_embed/common/constants.h '"application/x-chromium-surface-embed"' "plugin MIME type used by lib/renderer/web-view"
api components/surface_embed/renderer/surface_embed_web_plugin.cc '"data-content-id"' "data-content-id attribute used by lib/renderer/web-view"
api content/public/browser/web_contents_observer.h "virtual void SurfaceEmbedChildWebContentsAttached(" "WebContentsObserver::SurfaceEmbedChildWebContentsAttached"
api content/public/browser/web_contents.h "GetSurfaceEmbedConnector() const" "WebContents::GetSurfaceEmbedConnector"
api components/surface_embed/browser/BUILD.gn 'static_library("browser")' "gn target //components/surface_embed/browser"
api components/surface_embed/common/BUILD.gn '("common")' "gn target //components/surface_embed/common"
api components/surface_embed/renderer/BUILD.gn '("renderer")' "gn target //components/surface_embed/renderer"
api components/guest_contents/browser/BUILD.gn '("browser")' "gn target //components/guest_contents/browser"
api third_party/blink/renderer/platform/runtime_enabled_features.json5 'name: "SuppressFullscreenFromUnfocusedView"' "blink::features::kSuppressFullscreenFromUnfocusedView (fix 11)"
api content/public/browser/permission_descriptor_util.h "CreatePermissionDescriptorForPermissionType(" "PermissionDescriptorUtil::CreatePermissionDescriptorForPermissionType (fix 14)"
api content/public/browser/permission_controller.h "GetPermissionStatusForCurrentDocument(" "PermissionController::GetPermissionStatusForCurrentDocument (fix 14)"
echo "INFO|scratch|$scratch"
exit $rc
