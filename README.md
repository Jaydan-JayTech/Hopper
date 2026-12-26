# Hopper

A camera card offload app for college media rooms. Works on **macOS and Windows**, with **any camera** (Canon, Sony, Panasonic, Fujifilm, Nikon, Blackmagic, DJI, GoPro, audio recorders…).

Plug in a card, pick where it goes, press the big orange button. Hopper copies everything, checks every file, and tells you when the card is safe to format.

## Three ways to run it (new in 1.1)

The first time Hopper opens it asks what the computer is for. You can change it later in Settings.

- **Room screen** (for a media room): a full-screen kiosk for students.
  - **Attract screen** when nothing's plugged in: "Pop a card in", this term's stats, rotating tips, "Room free until 15:00" (from the bookings in Settings) and a ticker of recent offloads.
  - **Step 1, Cards:** every card in the slots becomes one shoot.
  - **Step 2, What you filmed:** Normal footage (default), Podcast, Interview, Event, Photos or Short film, an optional course, an optional title, and a random **shoot code** like `ORANGE-FOX-42`. No names.
  - **Copy + check:** everything goes to `Footage folder / [Course] / [Preset] / YYYY-MM-DD CODE - Title / Video|Photos|Audio / <camera>`, plus the backup folder if set.
  - **Health check:** clipped or silent sound (needs FFmpeg), tiny accidental clips, mismatched frame rates. Then eject all cards, a PDF receipt, and anonymous 👍/👎 feedback.
  - The **Staff** button needs the staff PIN and opens the dashboard, the Pro screens or Settings.
- **Staff mode** (for your office): reads the shared **stats folder** and shows live rooms (copying %, ready, offline), today's offloads with any warnings, the trial so far, and **Export trial report (PDF)**.
- **Just me:** the original Hopper with Easy and Pro modes.

### Quick start (new in 1.2)

Room screens and staff mode open a guided setup the first time: Welcome → This room → Server folders → Backup drive → Presets → Staff PIN → Updates → Test offload (staff mode only needs Welcome, Folders and Updates). Each step checks itself live: folder found, can write, network speed, rooms reporting. When something needs IT, a **Do this now** panel gives you a message to copy and send. Run it again from Settings → This computer.

### Updates (new in 1.2)

- **Automatic** (default): installs overnight inside a time window (01:00–05:00 by default), only when nobody's using Hopper, never during a copy.
- **Ask staff first:** shows the orange Update button and waits.
- **Off:** only checks when someone presses Check now.

There's also **undo a bad update** (keeps the previous version and puts it back if the new one doesn't stay open), **beta versions** (includes pre-releases), and a **"what's new"** note on the room screen for a day after updating.

### Footage browser (new in 1.2)

In staff mode, open the **Footage** tab. It lists every shoot in the footage folder by shoot code, with type, course, cameras, size, photo previews and health warnings (from the stats folder).
- **Plain-English search:** "podcasts last week with problems", "L3 Y2 this month", "clipped", "ORANGE-FOX-42".
- **Library sections:** Needs a look, by type, by course.
- **Preview panel:** pick any clip to see a frame (videos need FFmpeg), play it in the default player, open the folder, copy the whole shoot to this computer, or open its receipt.

### FFmpeg download + motion (new in 1.3)

- **Settings → Extras → Download FFmpeg** (also an optional quick start step). Hopper finds the newest build on GitHub (BtbN/FFmpeg-Builds on Windows, eugeneware/ffmpeg-static on Mac), downloads it with a progress bar into its own folder (`%LOCALAPPDATA%\\Hopper\\ffmpeg` or `~/Library/Application Support/Hopper/ffmpeg`), checks it runs, then turns on thumbnails, clip details, sound checks and proxies. No admin rights needed. You can remove it or check for a newer one from the same card.
- **Smooth motion:**
  - Screens slide and fade between steps.
  - Cards pop in when they're plugged in.
  - Progress bars glide with a soft shine, and the big percentage counts up.
  - Live dots pulse while copying.
  - The "Safe to format" stamp thumps down, and health results rise in one after another.
  - **Settings → Look → Reduce motion** turns animations off, and Hopper also follows the computer's own reduce-motion setting.

### Stats folder (staff-only)

Pick the same folder on the college server on every computer, e.g. `\\server\Hopper\Stats`. Ask IT to make it read/write for media staff and the room PCs only. Room computers write `rooms/<room>.json` every 5 seconds and `offloads/<id>.json` after each shoot. These contain codes, course, preset, sizes, times and health results, **never names or footage**. Records older than 30 days are deleted automatically.

## Features

- **Easy mode** for students (2 steps + one button) and **Pro mode** for staff. Switch at the top.
- **Light and dark mode** (or match the computer).
- Finds cards automatically and works out the camera brand. You can also add any folder by hand.
- Clip grid with filters (Video / RAW / JPEG / Audio / Already copied) and select / deselect.
- **New project** (makes the full folder template) or **add to an existing project**. It picks up other folder structures too, e.g. `Media/Video/Blackmagic 4k/Day 3`.
- Automatic **Day 1, Day 2…** folders and a folder per camera (both can be turned off).
- Live preview of where every file will go.
- Copies to a **main drive and a backup drive at the same time**.
- **Checks every file** (MD5) after copying.
- **Skips files already copied** and never overwrites a different file with the same name.
- Optional **clip renaming** (`OpenDay_D2_001.MP4`, keeping RAW+JPEG pairs together).
- Sidecar files (Sony XML and others) travel with their clips.
- **Card memory**: remembers what it has copied and checked, so it can say "Safe to format".
- Pause / Stop, speed and time left, a status for every file.
- **PDF report + CSV log** saved in `_Hopper Reports` inside the project.
- Eject the card, open the project folder, and "Start next card" straight from the report.
- Optional with [FFmpeg](https://ffmpeg.org) installed: video thumbnails, clip details (resolution, fps, codec, length) and 540p **proxies**.

## Download

Every push to `main` builds proper installers in **GitHub → Actions → Build Hopper → Artifacts**:

- **`Hopper-1.0.0.dmg`** (Mac): a styled drag-to-Applications window with its own background and volume icon. The first time you open Hopper, right-click it → Open (or System Settings → Privacy & Security → Open Anyway), because it isn't notarised by Apple.
- **`Hopper-Setup-1.0.0.exe`** (Windows): a branded setup wizard with Start menu and desktop shortcuts, an uninstaller and "Open Hopper now". It installs without admin rights (per user), or for everyone if you choose. The Visual C++ runtime is bundled so it runs on fresh PCs. If SmartScreen warns, click More info → Run anyway.

## Updates

Hopper checks this repo's GitHub **Releases** when it opens (and every 6 hours). If there's a newer version, an orange **Update** button appears at the top. One click downloads the right installer, installs it and reopens Hopper. Settings and card memory are kept. There's also **Settings → Updates → Check now**.

To ship an update:

1. Change the code and push it.
2. On GitHub go to **Releases → Draft a new release**, type a new tag like `v1.1.0` (higher than the last one), write what's new, then **Publish release**.
3. GitHub Actions builds both installers (about 15 minutes) and attaches them to that release. Every copy of Hopper then offers the update.

The repo needs to be **public** for the updater to see releases.

## Build it yourself

You need [Flutter](https://docs.flutter.dev/get-started/install) (stable).

```bash
bash tool/setup_platforms.sh   # once: creates the macos/ and windows/ folders
flutter run -d macos           # or: flutter run -d windows
flutter build macos            # or: flutter build windows
```

Installers:

```bash
brew install create-dmg && bash installer/macos/make_dmg.sh 1.0.0      # Mac → dist/Hopper-1.0.0.dmg
"C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\windows\hopper.iss   # Windows → dist\Hopper-Setup-1.0.0.exe
```

Artwork (icon, DMG background, wizard images) is drawn by `python3 tool/make_art.py` into `assets/branding/`.

On Windows run the setup script from Git Bash.

## Where things live

| File | What it does |
| --- | --- |
| `lib/app_state.dart` | Everything the app is doing (cards, project, plan, offload) |
| `lib/services/scanner.dart` | Finds media on a card and works out the camera brand |
| `lib/services/planner.dart` | Decides the folder for every file (layout, days, renaming, duplicates) |
| `lib/services/offload.dart` | Copies to every drive at once, then checks every file |
| `lib/services/report.dart` | PDF report and CSV log |
| `lib/services/system.dart` | Mac/Windows bits: drives, free space, eject, sounds, FFmpeg |
| `lib/screens/` | Setup (Easy + Pro), Copying, Report, Settings |
| `lib/theme.dart` | Light and dark colours and fonts |

Fonts: Space Grotesk, Inter and JetBrains Mono (SIL Open Font License).

## Folder layout (1.4)

```
Footage folder/
├── <Course>/<Preset>/2026-12-10 ORANGE-FOX-42 - Title/      ← Course
├── Apprenticeships/<Project>/2026-12-10 ORANGE-FOX-42 - Title/  ← Apprenticeship project
└── <Preset>/2026-12-10 ORANGE-FOX-42 - Title/               ← Skip
      ├── Video/Cam A - Sony FX30/…
      ├── Photos/Cam B - Canon EOS R6/RAW + JPEG
      ├── Audio/Audio - Zoom recorder/ZOOM0001/…
      └── _Hopper Reports/
```

Cameras are named Cam A, B, C… in the order the cards go in, remembered per card,
and can be renamed on the cards screen. Cards added mid-copy or after finishing
go into the same shoot folder.

## Find my footage (1.5)

Room screens have a **Find my footage** button. Students tap their shoot code
(colour, word, number), see their files, then open the folder in File Explorer /
Finder or copy the whole shoot to their own drive.

- Forgot the code? Staff open **Footage** on the dashboard, search (e.g. "today room 2 canon")
  and press **Show code to student**.
- Safe by design: no names or logins; 3 wrong codes locks it for a minute; only the
  last 30 days; Hopper never deletes; closes itself after 3 minutes.
- Look-ups are logged in `<stats folder>/lookups/` (codes and rooms only) and deleted
  with the other logs.
- Turn it off in Settings → "Find my footage on room screens".

## 1.6

- **Room screen:** big clock card with "Room free until…", tidier top bar, small brand chips,
  Copy my cards + Find my footage side by side.
- **Shoot codes:** 8 colours × 12 animals × 10–99 (8,640 codes). Hopper checks a new code
  isn't already used in the last 30 days. Old codes still work (type them in).
- **Can't remember the code:** put the card back in (Hopper reads `HOPPER-CODE.txt` or
  remembers the card), check your phone, or staff unlock today's shoots with their PIN.
- **Folder layouts:** Simple (default for courses), Sorted by type, Editor-ready, By day.
  Courses use the layout in Settings; each apprenticeship project picks its own.
- **Take it to my computer:** copies a shoot from the server to this computer, an SSD or any
  folder, checks every file with MD5, carries on if interrupted, optional editing folder.
- **Fixes:** chips/boxes no longer stretch full width; top bar reaches the edge; plain
  folders in `/Volumes` (e.g. a test "Fake_SD_Card") are ignored unless Settings →
  "Show test folders as cards"; empty cards go back to the room screen.

## 1.7

- **Copy screens follow along:** the file list keeps the current file in view; scroll up and a
  "Jump to current file" button appears. The big % now matches the bar (copy, then check).
- **Take it home** shows time left, speed, files, GB copied, a bar per camera and every file.
- **Editing now?** Premiere Pro, DaVinci Resolve or just the files. Hopper writes a project file
  (FCP 7 XML, which both apps open) with one timeline per camera and the footage linked.
  Nothing else: no effects or settings. Needs FFmpeg. *Experimental — test on each app version.*
- **Staff unlock:** one big code at a time, "Open their footage", locks itself after a minute.
- **Add a folder:** students pick a folder from a plugged-in drive (Hopper's own picker, never the
  server or this computer). Folders get Remove, cards get Eject. Settings → "Students can add a folder".
- **Go back to an older version** (Settings → Updates, staff PIN). Pauses automatic updates.
- **Fixes:** selected tiles no longer turn solid black/orange; course chips line up on the left.

## How the code is laid out (1.7.1)

```
lib/
  main.dart, app_scope.dart, theme.dart, models.dart
  app_state.dart            app state (cards, copying, room flow, codes)
  state/find_state.dart     Find my footage + Take it home state
  services/                 no UI: scanning, planning, copying, hashing, find,
                            edit_project, library, stats, updater, settings…
  screens/
    room_screens.dart       room flow, split into room/ (shared, attract,
                            cards_step, what_step, report)
    find_screens.dart       Find my footage, split into find/ (code_step,
                            forgot_step, found_step, take_home, widgets)
    staff_dashboard.dart, footage_browser.dart, settings_dialog.dart, …
  widgets/                  shared bits: buttons, motion, follow_list…
test/                       logic tests (codes, folders, layouts, bookings, updates)
```


## Security (1.7.2)

A security review and an independent red-team review were done on 1.7.1 (code review only).
Fixed in 1.7.2:

- Opening a file on Windows no longer goes through `cmd`, so file names can't run commands.
- Take-home's "Choose another folder" uses Hopper's own picker (no full file window).
- Drive lists never include network drives / server shares (Windows drive type 4, Mac smbfs/afp/nfs/webdav).
- Folder names: `.`/`..`, trailing dots, Windows reserved names and very long names are made safe;
  every file is checked to land inside its shoot folder.
- Shoot-code lockout is saved (restarting Hopper doesn't reset it) and gets longer each time
  (1, 5, 15, 60 min). If two folders share a code, Hopper refuses and sends the student to staff.
- Staff PIN: salted PBKDF2 hash (old PINs upgrade automatically), wrong-PIN lockout, and staff
  mode re-locks after 15 minutes on room computers.
- Updates are checked against GitHub's SHA-256 fingerprint before installing.
- FFmpeg is stopped if it runs too long; oversized stats files are skipped.
- Logs only keep Hopper's own camera names (not names students type).
- Staff switch to turn off "Open in File Explorer" in Find my footage.
- GitHub Actions: read-only by default; only the release job can write.

Still needs IT (see the security report): server folder permissions, code signing,
per-machine install, kiosk lock-down (Assigned Access / macOS restrictions).

## 1.8

- **Computer types:** Ingest station (cards in), Edit station (Find my footage + Take it home only,
  e.g. apprenticeship Macs), Staff computer. Chosen in quick start or Settings.
- **Keep Hopper open:** closing needs the staff PIN; optional start at login and reopen if force
  quit (Mac LaunchAgent, Windows hidden watcher). Login items apply from the next login.
- **Countdown rings** on the wrong-PIN lock and the wrong-code wait.
- **Going back to an older version keeps the staff PIN working** (saved in the old format first).
- Clear "not enough room" message, scrolling bottom banner, gentler clock blink, centred intro.
- Installer disk images and Mac system volumes (Recovery…) no longer appear as drives.
- Testing switch: footage drive as a take-home destination (turns off after 24 hours).
- `make_test_card.sh` can make a Zoom-style audio card: `bash make_test_card.sh /Volumes/ZOOM_H6 2 audio`.
- **1.8.1:** new Settings: a sidebar with This computer, Footage & folders, Room screen,
  Staff & security, Look & sound, Updates, About & help. Every setting has a plain-English line.
- **1.8.2:** Find my footage → "Add another card to this shoot" adds a card to an earlier shoot
  (same folder, same code). New cameras get their own folder (Sony 2…).
- **1.8.3:** cards screen: "More for an earlier shoot?" button, and a "copied earlier today, same shoot?"
  question. Both ask for the shoot code (same lockout as Find my footage) and never show the old code.
- **1.8.4:** hard drives no longer show as cards: drives over 1 TB are ignored (Settings switch to allow them),
  and staff can hide any drive with "Not a card?" (staff PIN). Hidden drives can be shown again in Settings.
- **1.8.5:** free space is re-checked when the footage folder changes (and every 30 seconds),
  and Hopper won't copy if the footage or backup drive isn't plugged in.
- **1.9.0:** new **Pro design** (Settings → Look & sound → Design): dark and calm like an editing app,
  with a new waiting dashboard. Classic stays as it was. New **ON AIR** button for recording rooms
  (Settings → Room screen → ON AIR): a 3-second countdown, a red top bar and a timer. It turns off
  after 2 hours or when a card goes in, and writes on/off to the stats folder for Hopper Board.
  Tested with `flutter analyze` and 43 tests, including drawing the new screens at 720p, 860p and 1080p.
- **1.9.1:** Pro layouts for every room step: a sidebar with the steps, cards with three frames each
  and a details panel, a copying screen with a countdown and one bar per camera, and the done screen.
  The done screen's Done button now always stays in view on small screens (Classic too).
- **1.10.0:** staff shoot tools in Staff → Footage, on any shoot: **Add footage** (no code needed,
  any age, on ingest room computers), **Fix this shoot** (move it to another course or project,
  change the day, fix the title; the code stays the same, on the server and the backup), and
  **Check it again** (re-reads every file against Hopper's receipt, puts damaged or missing files
  back from the backup, and saves the result as a report). New footage-drive panel on the staff
  dashboard with weeks until full; students see a note when the server is 85% full.
- **1.11.0:** picks up where it left off. **Card taken out mid-copy:** copying pauses with
  "Cam B was taken out. Put it back in." When it's back, the file it was on is copied again from the
  start. After 10 minutes (or **Finish without it**) the rest is copied without that card.
  **Hopper closed or computer off mid-copy:** next time the start screen says "A copy didn't finish
  last time"; **Carry on** keeps the same shoot code and file names, skips files already copied (it
  still checks them against the card) and copies the rest. Staff PIN to **Forget it**.
  **Server down:** set "If the server is down" in Settings → Footage (room computers). Students then
  get **Keep it here for now**. The copy goes to that folder, the done screen says don't format the
  card yet, and Hopper moves it to the server when it's back: every file is MD5-checked before the
  held copy is deleted, and an existing different file on the server is never overwritten. Staff
  see held shoots on the room's card in the staff dashboard. The notes it keeps are
  `unfinished-copy.json` and `held-shoots.json` in Hopper's app data folder: shoot codes, folder
  names and card file names only, no names of people.
- **1.12.0:** timecode in the edit project (Take it home → Premiere Pro / DaVinci Resolve).
  Every clip keeps its camera's start timecode (read by FFmpeg, or from the Sony `M01.XML` next to
  the clip). When two or more cameras have timecode, the project also gets an **All cameras, synced
  by timecode** timeline: one track per camera, lined up, and WAV recorders with timecode (Zoom,
  Tascam, Tentacle-synced) on their own audio tracks. Mixed frame rates line up by time. The done
  screen says which cameras were lined up, and warns if a camera's timecode never overlaps the
  others (it probably wasn't jammed) or a camera had no timecode (it keeps its own timeline).
  Cameras without timecode still get their own timeline as before.
- **1.13.0:** the copying. **Much faster**, especially over the network: copying, checking and
  Take it home now run in background workers with big 8 MB reads, the next block is read while
  the last one is written, the server and backup are written at the same time, small files (photos,
  audio) copy 4 at a time, and each file is checked while the next ones copy. Take it home reads the
  server once instead of twice. (Before, small reads over the network could crawl to a few MB/s.)
  **One bar** for the whole job: it reaches 100% when everything is copied and checked, and never
  starts again. **Screen stays on** while copying, checking or taking footage home (Mac: caffeinate,
  and App Nap is off; Windows: SetThreadExecutionState), then back to normal sleep.
  **Hands-off lock** on room computers: after 10 seconds with no touches the screen locks (taps
  and keys do nothing); hold "Hold to see details" for 3 seconds to look for 30 seconds; stopping a
  copy needs the staff PIN, and students don't get Pause. **Pro copying** gets Classic's scrolling
  list of files.
- **1.14.0:** Pro polish. Pro uses two corner sizes (10 and 14), sentence-case labels in Inter
  (no capitals), and a sidebar with 3 steps to match "Step 1 of 3", plus a "Server · free space"
  box. Who's it for: shorter "Apprenticeship" tab with an orange underline, slim course chips,
  the shoot code in a Pro panel with an orange outline, a thin "No names" box with the shield,
  and a clear "Copy + check" when it can't start yet, with the reason underneath. Start screen:
  tiles only as tall as they need, no black line on the card picture, a tip that changes every
  3 minutes. Copying: a big percentage and "About 9 min left". Done: a panel only as tall as its
  contents, a green "Safe to format" badge that pops in, and the health check as a list.
  **Apprenticeship computer** (Settings, Computer): skips the big shoot code; the code is still
  saved with the footage. The copy bar now holds its highest point, so it never steps back.
- **1.15.0:** **Files** and **Migrate**, on the start screen and the staff dashboard.
  Files is a simple file browser. Apprenticeship computers, staff computers and staff (PIN) see
  everything: every drive, this computer and the server. Room computers (students) see plugged-in
  drives plus Movies, Documents and Downloads, never the server (their footage is in Find my
  footage). Everyone can copy, move, rename and make folders; only full access gets Delete.
  Delete goes to the Trash / Recycle Bin; on the server it goes to `_Deleted/<date>/` in Hopper's
  folder, kept 30 days, then cleared when Hopper starts. Hopper never deletes for good from Files.
  **Migrate** moves a lot of footage: pick from and to, Copy or Move. It keeps every folder, uses
  the fast checked copy (each file is read back and compared before it gets its real name), never
  overwrites a different file (keeps both), waits if a drive or the server drops out, and after an
  interruption offers "Carry on" (checked files are kept). Move removes the originals only after
  everything is checked. The screen stays on and room computers lock while it runs.
- **1.16.0:** **New setup**: Welcome, then 4 steps. 1: what the computer is for (Room PC,
  Apprenticeship PC or Staff office; Pro look by default). 2: join the other Hopper computers: pick
  the footage folder on the server and Hopper lists the others and copies their setup (staff PIN,
  courses, apprenticeship projects, folder layout, copying settings, look) in one go, or set up from
  scratch (make the PIN). 3: live checks (server write and speed, backup drive speed, card reader
  speed, stay awake), each with a plain fix. 4: ready. Each computer leaves a note on the server in
  `.hopper/computers/`; the shared setup itself is kept in the staff-only stats folder (no PIN on
  the server). "Just me" is still on the welcome screen.
  **Room bookings**: a tap-to-book weekly timetable in Settings, Room screen. Every week or this
  week only (saved as `2027-01-13 14:00-16:00 …`; weekly lines are unchanged, so Board still reads
  them). **Server clear-out**: off until staff turn it on (Settings, Staff). Course shoots leave
  after 6 months, 1 year or 2 years, counted from the copy date, to `_Deleted/<date>/` for 30 days
  first. Apprenticeship projects are never cleared; staff can mark "Keep"; Find my footage warns 2
  or 4 weeks before; the staff dashboard lists the week ahead and saves a CSV for IT. Rules are in
  `.hopper/clearout.json` on the server; any Hopper computer with it on clears once a day, with a
  lock. Also fixed: pop-ups (Copy to…, bookings, clear-out) can now reach the app's state.
