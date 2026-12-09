# Hopper

A camera card offload app for college media rooms. Works on **macOS and Windows**, with **any camera** (Canon, Sony, Panasonic, Fujifilm, Nikon, Blackmagic, DJI, GoPro, audio recorders…).

Plug in a card, pick where it goes, press the big orange button. Hopper copies everything, checks every file, and tells you when the card is safe to format.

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

Push a tag like `v1.0.0` and both installers are attached to a GitHub **Release** automatically.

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
