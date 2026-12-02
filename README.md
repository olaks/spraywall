<p align="center">
  <img src="flutter_app/icon/icon.svg" alt="Spraywall icon" width="128">
</p>

# Spraywall

Set boulder problems on a climbing spray wall by marking holds on photos of it.

Take a photo of your wall, tap the holds that make up a problem, and give it a
name and a grade. A tap on a hold traces its outline; you can also draw the
outline with your finger. Problems are listed by grade. When you reset the
wall, the old layout is archived with its photos and problems, and you start a
new one.

Runs on **Android**, **Linux desktop** and **the web** (including iPhone and
iPad, from the Home Screen), built from one Flutter codebase. Everything stays on your device: no account and no server.

**[Download the latest release](https://github.com/olaks/spraywall/releases/latest)** ·
**[Open the web app](https://olaks.github.io/spraywall/)** ·
[All releases](https://github.com/olaks/spraywall/releases)

## Install

### Android

1. Open the [latest release](https://github.com/olaks/spraywall/releases/latest)
   on your phone and download `spraywall-vX.Y.Z.apk`.
2. Open the downloaded file. If Android asks, allow your browser or file
   manager to *install unknown apps*.
3. Tap **Install**.

To update, tap **Settings → Check for updates**: the app asks GitHub for the
latest release and, if it's newer, downloads it and opens the installer (the
first time, allow Spraywall to *install unknown apps*). Or install the newer
APK over the old one yourself. Either way your walls and problems are kept.
The update check is the only time the app goes online, and only when you tap it.

### Linux (x64)

1. Download `spraywall-linux-vX.Y.Z.zip` from the
   [latest release](https://github.com/olaks/spraywall/releases/latest).
2. Unzip it and run the app:

   ```bash
   unzip spraywall-linux-vX.Y.Z.zip
   ./bundle/spraywall
   ```

The bundle needs GTK 3, which most desktop distributions already have. Keep
the `bundle/` folder in one piece: the binary loads its `lib/` and `data/`
folders from next to it.

### Web

Open **<https://olaks.github.io/spraywall/>** in a recent Chrome, Edge or
Firefox. You don't need to install anything. Your data is stored in the
browser (SQLite in OPFS). It's tied to that browser and site, and clearing
site data deletes it, so export a backup now and then (see below). If the
browser asks to let the site keep data persistently, allow it.

### iPhone and iPad

There is no App Store version. Use the web app, added to your Home Screen:

1. Open **<https://olaks.github.io/spraywall/>** in **Safari**.
2. Tap the **Share** button (the square with an arrow), then **Add to Home
   Screen**, then **Add**.
3. Start Spraywall from its Home Screen icon from now on. It opens full
   screen, like an app.

Use the Home Screen icon rather than a Safari tab. Safari can delete a site's
data after a few weeks without a visit, but it keeps the data of apps added to
the Home Screen. The Home Screen app and Safari also keep their data apart, so
walls you make in one don't appear in the other.

To add a wall photo, tap **Add a wall photo** and choose **Take Photo** or
**Photo Library**. An exported backup goes through the share sheet or
downloads; choose **Save to Files** to keep it. Export backups now and then
anyway. Your data lives only on this device, and deleting the Home Screen icon
deletes it.

## Usage

The app uses a few words in a specific way. They are defined in
[GLOSSARY.md](GLOSSARY.md).

| Term          | Meaning                                                               |
| ------------- | --------------------------------------------------------------------- |
| **Wall**      | A physical wall you set on, such as your home spray wall             |
| **Layout**    | The wall as it stands between two resets                              |
| **Wall photo**| A picture of the current layout (you can add several)                 |
| **Problem**   | A named climb on a layout, defined by its marked holds                |
| **Mark**      | A hold highlighted on a photo, coloured by its role                   |
| **Role**      | What a hold is for: start, hand, foot or finish                       |

### 1. Create a wall

On the first screen, tap **Create your first wall** (later: **New wall**). Give
it a name and pick a grade scale, **Font** or **V**. You can drag walls to
reorder the list.

### 2. Add wall photos

Open the wall and tap **Add a wall photo**. On Android, take one with the
camera. On Linux and the web, pick an image file. Photos are turned the right
way up, downscaled, and stripped of GPS and other location data.

You can add more photos from the wall menu (**⋮ → Photos**), for example the
whole wall, the left half, and a close-up of the kicker. Small footholds are
easier to tap on a close-up. You can label and reorder photos there too.

### 3. Set a problem

Tap **New problem**. The editor opens on the photo. The holds the app
already knows on it are drawn with faint outlines: when you add a wall photo,
the app finds its holds in the background (about half a minute on a desktop,
longer on a phone; they appear from the top down as it goes, and the editor
says **Finding holds…** until it's done), and every hold you mark is kept for
the next problem.

- **Choose a role** in the palette (start, hand, foot, finish). The selected
  role is your brush.
- **Tap a hold** to mark it. On a hold you've marked before, the mark takes
  that hold as it is. On a hold the app found by itself, or anywhere else, the
  app outlines the hold at your tap. If it can't find a hold, it draws a
  circle instead.
- **Long-press a faint outline** that isn't a hold (a patch of wall, or a
  piece of a hold) to delete it. You can undo. A hold a problem has marked
  can't be deleted.
- **Tap a mark** to select it. Tap another role to change its colour, drag it
  to move it, drag its handles to adjust the outline, or use the trash button
  to delete it (you can undo).
- **Draw** an outline with your finger when tracing runs into a neighbouring
  hold: turn on **Draw**, trace the edge, then turn it off.
- **Zoom and pan** with pinch, the mouse wheel or a trackpad. A drag that
  doesn't start on the selected mark pans the photo.
- With several photos, **switch between them** using the thumbnail strip. It
  shows how many holds of each role you've marked on each photo.

To clean up a photo's holds in one go, open **⋮ → Holds** on the wall (with
several photos, choose **Edit holds** on one in the list). Holds the app found
by itself are yellow. Tap a hold to fix its outline or delete it, tap bare
wall to add a hold there, or use **Draw** to outline one by finger. Tap
**Save** when you're done.

Tap **Save** and give the problem a name, a grade (or leave it ungraded while
it's a project), an optional description, and the date it was set.

### Tips for poor outlines

The tracer looks for the edge around the spot you tap. It does best on
coloured holds against plain plywood. It has trouble with pale holds on pale
wood, chalky holds, and holds that touch each other.

- **Zoom in before you tap.** The tracer searches about 200 screen pixels
  around your tap, so zooming in on a small or low-contrast hold gives it
  finer detail. This helps most with tiny footholds on the kicker.
- **Tap the middle of the hold**, not its edge or a chalky patch near the
  rim.
- **Use a close-up photo.** Add a photo of the busy area (for example the
  kicker) and mark the holds there. A whole-wall photo has too few pixels per
  hold.
- **Take good photos.** Even light without hard shadows, straight on to the
  wall, and in focus. Shadows and glare create edges that aren't there.
- **Fix the outline by hand.** Select the mark to show its point handles.
  Drag a handle to move that point, tap the midpoint between two handles to
  add a point, or double-tap a handle to remove it. The fix is saved with the
  problem and applies to every problem that marks the hold.
- **Draw it when tracing leaks into a neighbour.** Delete the bad mark, turn
  on **Draw**, and trace the hold's edge with one finger (two fingers still
  zoom). Turn **Draw** off to go back to tapping.
- **Accept a circle for very pale holds.** When the tracer finds no hold, it
  places a circle. Drag the circle's handle to fit it to the hold. A circle is
  often clear enough.
- **Fix each hold only once.** When you tap inside an outline that another
  problem on the same layout already saved on that photo, the app reuses that
  outline instead of tracing again. A hold you fixed once stays fixed for
  every later problem on that photo. After a reset you start fresh, because
  the new layout has new photos.

### 4. Browse and climb

The wall screen lists the current layout's problems. You can sort them by
**Grade** or **Newest** and filter by grade or name. Open a problem to see its
marks on each photo. From the problem menu you can **Edit**, **Share**,
**Retire** or **Delete** it.

**Share** creates one JPEG per photo, with the marks and a caption, and sends
it to the share sheet (Android), a folder (Linux) or your downloads (web).

From **Photos**, open a photo and choose **Show problems** to see every
problem's marks on it at once. Tap a hold to list the problems that use it.

### 5. When holds change

- **A few holds moved?** Retire the problems that no longer work (**⋮ →
  Retire**). They're kept and can still be viewed with **Show retired**.
- **Wall rebuilt?** Use **⋮ → Reset** on the wall. The current layout is
  archived with its photos and problems, and a new empty layout starts. Old
  layouts are under **⋮ → Past layouts**.

### Back up and move between devices

Open **Settings** and tap **Export everything** to save a `.zip` with all your
walls, photos and problems. To export a single wall, use **Edit wall → Export
this wall**.

**Import backup** merges a backup into what's already on the device. It only
adds things that are missing and never deletes or overwrites anything, so
importing the same file twice does nothing. You can move your data between
Android, Linux and the web this way. The app reminds you to back up from time
to time.

## Build from source

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install)
(Dart ^3.11). For Android builds you also need JDK 17.

```bash
git clone https://github.com/olaks/spraywall.git
cd spraywall
scripts/fetch_ml.sh          # the hold model and ONNX Runtime, checked by hash
cd flutter_app
flutter pub get

flutter run -d linux                         # Linux desktop
flutter run -d web-server --web-port 8080    # web, at http://localhost:8080
flutter run                                  # a connected Android device

flutter test                                 # tests
```

For release builds (`flutter build apk --release`, `flutter build linux
--release`, `flutter build web --wasm`), see
[CLAUDE.md](CLAUDE.md). It also covers the architecture, database migrations,
pinned dependencies, and the COOP/COEP headers the web build needs.
Maintainers cut releases with `./release.sh` and deploy the web app with
`./deploy-web.sh`.

Hold outlines come from [MobileSAM](https://github.com/ChaoningZhang/MobileSAM)
(Apache-2.0; ONNX export by [Acly](https://huggingface.co/Acly/MobileSAM), MIT),
run on the device with [ONNX Runtime](https://onnxruntime.ai) (MIT). The model
files are downloaded at build time, not kept in the repository.

Project docs:

- [GLOSSARY.md](GLOSSARY.md): the domain vocabulary
- [docs/adr/](docs/adr/): architecture decisions
- [CODING_STANDARDS.md](CODING_STANDARDS.md): review rules
