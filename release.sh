#!/usr/bin/env bash
set -euo pipefail

# Build APK + Linux bundle and publish a versioned GitHub release
# for the version in flutter_app/pubspec.yaml.

JDK17="/usr/lib/jvm/java-17-openjdk"
if [[ -d "$JDK17" ]]; then
  export JAVA_HOME="$JDK17"
  export PATH="$JAVA_HOME/bin:$PATH"
fi

REPO="olaks/spraywall"
ROOT="$(cd "$(dirname "$0")" && pwd)"
# The hold model and ONNX Runtime (ADR 0003): the builds below bundle them.
"$ROOT/scripts/fetch_ml.sh"
cd "$ROOT/flutter_app"

VERSION=$(awk -F'[ +]' '/^version:/ {print $2}' pubspec.yaml)
if [[ -z "$VERSION" ]]; then
  echo "Could not parse version from pubspec.yaml" >&2
  exit 1
fi
TAG="v$VERSION"

echo "Releasing $TAG"

if ! git rev-parse "$TAG" >/dev/null 2>&1; then
  echo "Tag $TAG does not exist locally — create & push it first." >&2
  exit 1
fi

NOTES="${1:-Release $TAG}"

# CI no longer runs on push; this and the pre-commit hook are the gates
# before a build goes out. Skip it with SKIP_CHECKS=1 when re-cutting a
# release that has already been checked.
if [[ "${SKIP_CHECKS:-0}" != "1" ]]; then
  "$ROOT/scripts/check.sh"
fi

# The tests run on the VM only, so a web-only break (the drift worker, the
# WASM SQLite assets, a dart:html import) would otherwise ship unnoticed.
echo "Checking the web build..."
flutter build web --wasm

# What the VM tests can't reach. Walk it on real targets before tagging.
cat <<'CHECKLIST'
Manual checklist (spec: Testing Decisions):
  [ ] Web: add a photo, reload; it is still there and storage is OPFS, not memory
  [ ] Web: navigator.storage.persisted() is true (or the browser asked)
  [ ] Android: taking a wall photo with the camera works
  [ ] Android: with "Don't keep activities" on, a camera photo is still added
  [ ] Linux: picking a wall photo from a file works
  [ ] Marks look right on the sample wall photo
  [ ] Hold outlines on the sample wall, on Android and the web: a tap on a
      coloured hold traces it with no visible wait; a pale hold traces
      roughly or gives a circle, never a speck; zoomed in on a small
      hold, the outline follows its edge
  [ ] Outline fix-up on a phone: a selected outline's point handles are easy
      to grab without moving the whole mark; drag one, tap a midpoint to
      add one, double-tap one to remove it
  [ ] Holds: add a wall photo and open the editor on it straight away:
      "Finding holds…" shows, faint outlines appear from the top down
      within a minute or two (longer on a phone), the label goes when
      they're done, and the editor stays smooth meanwhile
  [ ] A tap on a faint outline marks that hold; a long press on one that
      isn't a hold deletes it, and Undo brings it back; one another
      problem marks says which and stays
  [ ] Photos → a photo → Holds: found holds yellow; delete one, add one
      by a tap on bare wall and one by Draw, fix an outline; Save, and the
      editor's faint outlines match; the bottom bar fits on a phone
  [ ] Fix a hold's outline in one problem: the other problems on it show
      the fix; Discard changes leaves it as it was
  [ ] Draw on a phone: one finger draws a hold's outline and the photo
      doesn't pan; two fingers still zoom; Draw off, a tap traces again
  [ ] Export everything: the share sheet on Android, a save dialog on Linux,
      a download on the web; the .zip opens and holds backup.json + photos/
  [ ] Import that .zip on another platform: the summary adds everything,
      photos and thumbnails show; importing it again adds nothing
  [ ] Share a problem on two photos: two JPEGs, marks and caption readable
      at phone size (share sheet / a folder on Linux / two downloads)
  [ ] Photos → a photo → Show problems on the sample wall: marks faint but
      findable, a tap on a shared hold lists the right problems
  [ ] Android: Settings → Check for updates on the previous release offers
      this one, downloads it, and the installer updates over it with the
      walls still there (the first time it asks to allow installing apps)
CHECKLIST

echo "Building release APK..."
flutter pub get
flutter build apk --release
APK="build/app/outputs/flutter-apk/app-release.apk"
APK_NAMED="build/app/outputs/flutter-apk/spraywall-$TAG.apk"
cp "$APK" "$APK_NAMED"

echo "Building Linux release..."
flutter build linux --release
LINUX_ZIP="build/linux/x64/release/spraywall-linux-$TAG.zip"
rm -f "$LINUX_ZIP"
bsdtar -a -cf "$LINUX_ZIP" --options zip:compression=deflate -C build/linux/x64/release bundle

echo
echo "Artifacts:"
echo "  $APK_NAMED"
echo "  $LINUX_ZIP"
echo

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  echo "Release $TAG already exists — uploading artifacts (--clobber)."
  gh release upload "$TAG" "$APK_NAMED" "$LINUX_ZIP" --clobber --repo "$REPO"
else
  echo "Creating release $TAG..."
  gh release create "$TAG" "$APK_NAMED" "$LINUX_ZIP" \
    --repo "$REPO" \
    --title "$TAG" \
    --notes "$NOTES"
fi

echo "Done: https://github.com/$REPO/releases/tag/$TAG"
