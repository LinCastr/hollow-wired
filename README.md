<div align="center">

# hollow-wired

**A responsive, hardware-accelerated Hyprland desktop environment powered by Quickshell, dynamic Material You theming, and hybrid GPU orchestration.**

[![Platform](https://img.shields.io/badge/Platform-Arch%20%7C%20CachyOS-1793D1?style=for-the-badge&logo=arch-linux&logoColor=white)](https://archlinux.org)
[![Compositor](https://img.shields.io/badge/Compositor-Hyprland%20(Lua)-00A3E0?style=for-the-badge&logo=hyprland&logoColor=white)](https://hyprland.org)
[![Shell](https://img.shields.io/badge/Shell-Quickshell%20(QML)-41CD52?style=for-the-badge&logo=qt&logoColor=white)](https://quickshell.outfoxxed.me)
[![Theming](https://img.shields.io/badge/Theme-Wallust%20Dynamic-FF69B4?style=for-the-badge)](https://github.com/InitCool/wallust)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue?style=for-the-badge)](LICENSE)

<br />

<img src="quickshell-progress/etapa-28-appearance-tab.png" alt="Desktop Overview & Appearance Hub" width="880" />

</div>

---

## Overview

**hollow-wired** is a modern Linux desktop environment built from the ground up for speed, visual coherence, and ergonomics. It combines the performance of **Hyprland** (configured exclusively with modern Lua) with the power of **Quickshell** for all desktop layer-shell interfaces.

Legacy tools like Waybar, Rofi, SwayOSD, and Wofi are completely omitted. Every shell element—top bar, docks, dynamic island OSD, app launcher, live task switcher, and interactive desktop widgets—is written as native QML components running directly on Wayland layer-shell protocols.

---

## Core Features

<div align="center">
<table>
<tr>
<td width="50%">
<img src="quickshell-progress/etapa-15-launcher.png" alt="App Launcher" />
<p align="center"><b>App Launcher & Fuzzy Search</b></p>
</td>
<td width="50%">
<img src="quickshell-progress/etapa-14-dock-jogos.png" alt="Dock and Game Drawer" />
<p align="center"><b>Smart Autohide Dock & Game Shelf</b></p>
</td>
</tr>
<tr>
<td width="50%">
<img src="quickshell-progress/etapa-12-pop-audio.png" alt="Quick Settings & Audio Flyout" />
<p align="center"><b>TopBar Flyout & Quick Controls</b></p>
</td>
<td width="50%">
<img src="quickshell-progress/etapa-9-sidebar-tray.png" alt="Energy Sidebar & System Trays" />
<p align="center"><b>Slide-out Sidebar & System Trays</b></p>
</td>
</tr>
</table>
</div>

### Desktop Shell (Quickshell)
- **Interface layouts (`ShellLayout.qml`)**: the shell rearranges itself. Four ready-made layouts — *Classic* (top bar + hover dock), *Windows style* (full-width pinned dock and a pinned action center), *Side bar* (narrow vertical bar, the way most Hyprland rices are laid out) and *Clean screen* (everything on hover) — then every piece is adjustable on its own: where the bar sits (top, left, right), what shows up in it, whether the dock spans the full width, and which pieces reserve space for windows. Pick it from the welcome guide, from Settings → Customization, or by right-clicking the desktop.
- **Vertical bar (`VerticalBar.qml`)**: the side-bar alternative to the top bar, with workspaces, a stacked clock and the system indicators in 52px.
- **TopBar (`TopBar.qml`)**: 34px top bar with animated pill workspace indicators, active window titles, center clock with Hub trigger, and flyout menus with rounded inverted corners for Audio, Wi-Fi, Bluetooth, and Battery management.
- **Desktop Widgets (`DesktopWidgets.qml`)**: Layer-shell desktop widgets with 20px magnetic snap-to-grid positioning, visual inspector (glass, solid, glow, borderless styles; scalable 80% to 120%), and 13 native widgets:
  - Real RAM usage (excluding buffers/cache), CPU telemetry, GPU monitor (NVIDIA RTX / AMD / Intel), real-time Network speed monitor, Analog & Digital clocks, MPRIS music player with spinning vinyl animation, Monthly Calendar grid, Battery health, Storage usage, Pomodoro timer, persistent Notepad, Weather, and Daily quote.
  - Toggle edit mode at any time with `Super + W` or right-clicking empty desktop space.
- **Application Launcher (`Launcher.qml`)**: Keyboard-first fuzzy search opened via `Super` or `Super + R`. Features keyboard navigation, right-click contextual actions (pin to dock, add to gaming drawer), and instant query matching.
- **Autohiding Dock (`Dock.qml`)**: Edge-triggered bottom dock with active workspace indicators (`1·3` or `✦`), drag-and-drop reordering, expandable gaming shelf, and **dedicated Launcher button** with custom icon and animated GIF support (`rice-set-dock-icon`).
- **Shell Customization (`ShellCustomization.qml`)**: Unified visual styling engine for Hub, Sidebar, and Dock. Supports Glass, Solid, Glow (Neon), and Borderless styles, custom scales (80%, 100%, 120%), background opacities, and 6 accent colors with live reactive synchronization.
- **Dynamic Island OSD (`OSD.qml`)**: Non-intrusive floating capsule below the top bar providing visual feedback for volume levels, microphone mute, and screen brightness.
- **Energy Sidebar (`EnergySidebar.qml`)**: Slide-out right panel providing system tray icons, update count badges (Repo + AUR + Flatpak + Dotfiles), night light toggle, blur toggle, and two-step power options.
- **Multiple screens**: each monitor gets its own bar, dock and workspaces (1–10 per screen, Super + number acts on the focused one), panels open where you are, Super + X jumps the mouse to the next screen, and Settings → Display lets you pick the main screen, position/centering and an optional "single window takes only the top part" mode for big or portrait monitors. Super + S can apply a wallpaper to one screen only, and each screen's bar and dock follow the colors of its own wallpaper.
- **Performance profiles (`rice-perf-profile`)**: *Minimal*, *Light*, *Medium*, *Heavy* and *Custom* in Settings → Effects & windows. *Minimal* is for 2-core/2-thread CPUs (old Celeron/Pentium): blur, shadows and animations off, no audio visualizer, and the animated wallpaper frozen (Waywallen paused, last frame stays) — on the test machine that halves the idle CPU use of the whole rice (15.7% → 7.8% of one core). The installer picks it by itself on a fresh install when the CPU has 2 threads or fewer.
- **Updates window (`Updater.qml`)**: opened from the sidebar update icon. Lists pending updates per source (CachyOS repositories, AUR, Flatpak and the rice itself), all ticked by default; untick what you want to skip and update the rest without any prompts (no Y/n, no AUR diff review), either inside the window — asking for the admin password once — or in a terminal. The job runs detached from the shell, so closing the window or reloading Quickshell never interrupts pacman.
- **Workspace Overview (`Overview.qml`, `Super + Tab`)**: Workspaces laid out in a spring-animated 3D carousel with live window thumbnails at their real positions; click a window to jump to it, Enter to switch, number keys to jump.
- **Desktop Menu (`DesktopMenu.qml`)**: Right-click on an empty spot of the desktop for Settings, Display, Terminal, Wallpaper (greyed out without Waywallen), Edit widgets and more.
- **Rice Doctor (`rice-doctor`)**: One-click fixer (sidebar, Settings, desktop right-click menu or the launcher: "Fix problems"). Runs ~36 checks (shell services, audio, network, Bluetooth, GPU drivers incl. the Flatpak NVIDIA runtime, pacman lock, pending reboot, missing packages, fonts, disk space). Certain problems are fixed right away (asking for the password once if needed); things that might be a choice — cleaning caches, orphans, a big trash — are offered one by one, default "no". `--auto` fixes without asking, `--check`/`--json` only report.
- **Newcomer helpers**: Usage tips delivered as notifications (`rice-tips`, each tip at most twice, toggle in the welcome screen and in Settings → Shortcuts), and a notification when an app opens a link in a browser sitting on another workspace (`rice-browser-notice`), with a button that takes you to the tab.
- **Alt+Tab Task Switcher (`AltTab.qml`)**: Live window thumbnails rendered via Wayland screencopy buffers, sorted by MRU (most recently used) focus history. Quick close windows on the fly with `Q`.
- **Native Clipboard (`Clipboard.qml`)**: Built-in clipboard manager invoked with `Super + V`, supporting quick search, image preview, and instant history clearing. Picking an entry **pastes it straight into the focused field**, Windows-style (`rice-paste`, toggle in the header, `Ctrl + click` copies without pasting). Copied content survives closing the source application (`wl-clip-persist -e` plus `rice-clipboard-guard`, which hands the last history entry back when the selection is orphaned), and a dedicated **Favourites** tab keeps pinned entries out of the rolling history.
- **Internationalization (i18n)**: Seamless bilingual localization (English & Brazilian Portuguese) across all shell components and settings via reactive JSON dictionaries and `Theme.t(...)`.
- **Media tab**: round album art ringed by a live audio spectrum, a draggable seek bar, shuffle and repeat (greyed out on players that do not support them), and a player picker so Spotify and a browser tab no longer fight over the controls.
- **Central Hub & Control Center (`VisualConfigPanel.qml` / `Super + I`)**: **19 configuration categories** grouped into Appearance, Hardware, System and Help, with a search box that finds individual settings rather than just categories. Highlights:
  - **Display**: every mode the monitor actually reports — resolution, all supported refresh rates, scale and rotation — with a 15-second automatic revert (the way Windows does it) so an unsupported mode can never leave you staring at a black screen.
  - **Notifications**: position, on-screen duration, corners and borders, plus a repair banner that appears when notification banners get stuck on screen or the service dies.
  - **Colors**: the full wallpaper palette, with **any colour replaceable by hand on an HSV colour wheel** and a toggle to lock the palette against wallpaper changes.
  - **Programs**: unified update count (official repos + AUR + Flatpak), a shortcut to whichever graphical package manager is installed, and the rice updater with the list of what is coming in the next update.
  - Keyboard (10 layouts, repeat rate, touchpad), idle/power timings, gaming & GPU, storage, printers, and a first-run **Welcome guide** aimed at people arriving from Windows — six pages with side navigation, its own darker theme and the Wired eye drawn on a canvas (it blinks, looks around and glitches), where you also pick the interface layout and how windows should open.
  - A **Customization** group gathers the interface layout, the keyboard shortcuts editor (create a shortcut by pressing the keys; Discord global mute/deafen and rice actions such as GameMode, Steam, Heroic and drop-down terminal live here too) and the shell look.

- **Lock screen that can't strand you**: if the lock screen app ever dies while the session is locked — a crash, a GPU hiccup — Hyprland normally refuses to lock again and the only way out is a TTY or a hard reboot. Here `allow_session_lock_restore` is on and **Super + L works even while locked**, so pressing it brings the password prompt back.
- **Now-playing pill**: changing tracks briefly expands the OSD into album art (spinning while it plays), title and artist. Stays quiet over fullscreen windows and in Do Not Disturb.
- **Keep awake (`rice-caffeine`)**: the Windows "prevent sleep" equivalent, in the sidebar. Creates a real `systemd-inhibit` lock — which hypridle already honours — instead of suspending the idle daemon, so nothing stays stuck awake if the process dies. Closing the lid still suspends.
- **Scheduled night light (`rice-nightlight`)**: turns itself on at sunset and off at sunrise, or on a fixed schedule. Sunrise and sunset are computed **on the machine** from latitude and longitude, so it keeps working with no network. Settings survive reboots, and flipping it by hand holds the schedule off for a few hours instead of being undone a minute later.
- **Song lyrics (`rice-lyrics`)**: fetched from LRCLIB — open, no signup, no API key — and cached on disk, so a track is fetched once and the lyrics still show offline. Timed LRC files highlight and auto-centre the current line. When there is no exact match it falls back to a looser search that strips YouTube title noise ("(slowed)", "[Official Video]"…), and a track LRCLIB doesn't know is reported as "not found" instead of "no internet".
- **Media tab with two layouts**: *Disc* — a large vinyl that spins while music plays, scrolling title, output-device and player chips; or *Ring* — cover art wrapped in a live spectrum ring, controls in the middle and synced lyrics on the side. One button in the tab flips between them and the choice is remembered.
- **10-band equalizer (`rice-eq`)**: opened from the small music icon next to the top-bar clock, built on PipeWire's own `filter-chain` biquads — no EasyEffects, nothing extra to install. It runs as a transient user unit and registers as a WirePlumber *smart filter*, so it slots in front of whatever output is the default (speakers, Bluetooth headset, HDMI) and follows it when that changes, while the volume controls keep seeing the real device. Gains change live without cutting the audio; eight presets plus custom bands (drag, scroll, double-click to reset), with automatic pre-gain so boosts don't clip.
- **Animation curves (`rice-anim`)**: presets (Smooth, Bouncy, Snappy, Wind — the end-4/ML4W `wind/winIn/winOut` curves — and Material 3), or a Custom mode where each group (open, close, move, fade, workspaces, special workspace) gets its own draggable Bézier curve, duration and style, with a live preview using the same curve. The result is written to `~/.config/hypr/animations.lua`, which `hyprland.lua` loads, so the choice survives `hyprctl reload` — previously it was only applied with `hyprctl eval` and a reload silently reverted it.

- **Universal search**: the launcher finds apps, open windows, Settings pages (opens the right page) and files by name in one box; `=` calculator, `:` emoji (pasted into the focused field), `>` run a command, `/` browse folders.
- **Agenda (Hub)**: a to-do list plus events from `.ics` calendars (local file or link, recurring events included), with dots on the days that have events.
- **Native notifications**: the shell is the notification server — grouped per app, action buttons, swipe to dismiss; `mako` stays as an automatic fallback. The lock screen shows only the app and count unless you allow the text.
- **Privacy dot and color picker**: a dot on the bar while the microphone, camera or screen sharing is in use (hover shows which app), and an eyedropper with the last 8 colours in HEX/RGB/HSL.
- **VPN and saved networks** in the Control Center (NetworkManager VPN/WireGuard on/off, forget a Wi-Fi network).

### Theming & Dynamic Colors
- **Light, dark or automatic (`rice-theme-mode`)**: the same wallpaper palette with a light or dark background for the whole rice (bar, panels, terminal, GTK apps via `color-scheme`), or switching by time of day.
- **Wallust Palette Engine**: Dynamic color palette extracted directly from the active wallpaper. Automatically updates Hyprland window borders, Quickshell UI surfaces, and Kitty terminal colors without requiring session restarts.
- **Hand-picked colour overrides (`rice-colors`)**: any palette entry can be replaced by hand from the Control Center colour wheel. Overrides live in a separate user file and are re-applied on top of every freshly extracted palette, so they survive wallpaper changes. `rice-colors auto 0` freezes the palette entirely.
- **Waywallen Integration**: Animated Wallpaper Engine scenes via Flatpak and a native layer-shell bridge. Wallpapers automatically pause when any application is in fullscreen to guarantee zero resource waste during games or video playback.
- **Wallpaper Switcher (`Super + S`)**: Interactive carousel selector to browse and apply installed wallpapers instantly.
- **Wallpaper transitions (`rice-wallpaper-fade`)**: switching an animated wallpaper kills one renderer and starts another, which costs anywhere from a few frames to almost a second. Instead of trying to blend two videos — which no backend supports — the screen is covered by a still of the incoming wallpaper while the outgoing one keeps animating underneath; the swap happens hidden behind it, and the layer only clears once the new renderer has **settled** — its CPU use is sampled until the texture/shader loading burst is over — and once the new palette (wallust) has been applied, so neither the loading stutter nor the shell recolouring happens in view. The login-screen background is regenerated afterwards at the lowest priority. Four styles, picked in the Colours tab: **fade**, **wipe** (30° diagonal), **wave** (a soft, rounded, blurred-edged front coming in from the right, slightly above centre) and **grow** (circle from the centre). The masks are GPU gradients, so the repo needs no shader build step.
- **Full-resolution stills (`rice-wallpaper-frame`)**: Wallpaper Engine ships a square thumbnail with each item — 140×140 to 1024×1024 — which looks terrible stretched to a screen and is a poor source for the palette. For video wallpapers a real frame is extracted with ffmpeg and cached, and it feeds both the transition and the colour generation.
- **Faithful palettes, never a light background**: the palette is built with `kmeans`, which clusters the image in Lab space and returns the colours the wallpaper actually has — white included. The previous `salience` tuning with `intensity = vibrant` manufactured colour instead: on a near-neutral wallpaper, forcing saturation to the maximum landed on red and turned the whole palette red. `rice-colors palette salience` restores the old, punchier behaviour. Independently of the algorithm, `rice-colors` darkens the background whenever it comes out too bright, preserving hue and saturation, and never touches the accents.
- **Lock Screen (`hyprlock`)**: frosted-glass card over the blurred desktop with a time-of-day greeting, large clock, localized date, rounded password field and a CPU / RAM / battery / weather row. Weather comes from a background-refreshed cache, because hyprlock runs every label synchronously and a slow command there stalls the whole screen. Its colours track the wallpaper through a dedicated wallust template.
- **Lock screen (Quickshell)**: Caelestia-style lock screen — a padlock that spins open into a card with weather, system fetch, media (spinning cover, live lyrics, seek bar, cava), quick controls, interactive notifications and a "while you were away" summary. `rice-lock` is used by Super+L, idle and suspend; hyprlock stays as a fallback.
- **Rice login screen (optional, greetd)**: the same lock screen as the system login, with a session picker (Hyprland, KDE, Gamescope...). `rice-greeter setup` walks through install → live test on a spare VT → enable at boot; also offered by the installer, the settings panel (Super+I) and the welcome guide. `rice-greeter uninstall` goes back to SDDM.
- **Login Screen (SDDM + SilentSDDM)**: themed lock/login screen whose background is generated from the *actual wallpaper image* (adaptively darkened), never from a screenshot of your desktop. `rice-sddm-install` installs the theme, syncs your avatar and remembers the last session you logged into; `rice-sddm-preview` opens the whole thing in a test window so you can iterate without rebooting.

### Architecture & GPU Orchestration
- **Mesa iGPU Compositor**: Hyprland and Quickshell run on the integrated Intel GPU to eliminate inter-GPU copy overhead and maintain rock-solid frametimes at 144Hz.
- **On-Demand NVIDIA dGPU (`prime-run`)**: Heavy 3D applications and games invoke the dedicated NVIDIA RTX GPU on demand.
- **Hardware Screen Recording (`Recording.qml`, `rice-record`)**: records with **gpu-screen-recorder**, which grabs frames straight from the GPU that drives the display and encodes them there (VAAPI on Intel/AMD, NVENC on NVIDIA) — about 5% of one CPU core at 1080p60 on an integrated GPU. Desktop audio and microphone are mixed by the recorder itself (AAC). `wf-recorder` stays as the fallback when gpu-screen-recorder is missing.
- **Edit mode (KDE-style)**: right-click the bar (or pick "Edit mode" on the desktop menu) to drag the bar to another edge, pick what the bar and the right-hand action center show from a catalog (media, app tray, updates, night light, keep awake, record, screenshot, clipboard, NVIDIA GPU, lock, settings, power…; the top bar and the side bar keep separate lists), drag bar items to reorder, rearrange widgets and dock icons, and switch between ready-made layouts from a small, draggable floating tab. Esc or "Done" leaves it.
- **Performance profiles (`rice-perf-profile`)**: Light, Medium, Heavy or Custom in *Effects & windows*. One level sets blur, window shadows, window and workspace animations, shell panel animations and the Super + Tab live preview; Custom lets you pick each one.
- **Quick settings (Windows 11 / macOS style)**: brightness, volume and battery sit in one block on the bar; hover or click it to open a panel with big toggles (Wi‑Fi, Bluetooth, Do not disturb, game mode, blur, night light), brightness/volume/mic sliders, audio output and per-app volume, media controls, power profile, power buttons and a shortcut to Settings.
- **Advanced palette controls**: the Colours tab can pin **accent 1 and accent 2 to any colour** (instead of the two the theme picks from the palette), and an "Advanced wallust" section changes how the palette is extracted — algorithm (kmeans / salience / ansi), image sampling backend, dark or light, extra saturation, colour separation, contrast check. The choices live in `~/.config/hollow-wired/wallust.json` and are merged into a cached copy of `wallust.toml` on every run, so updating the rice never resets them.
- **Safe Coexistence**: Completely isolated configuration paths. Runs cleanly alongside KDE Plasma or GNOME without conflicting with existing desktop environments.

---

## Keybindings

Full list and user guides (getting started, coming from Windows, FAQ): [`docs/`](docs/README.md).

| Shortcut | Description |
|---|---|
| `Super` or `Super + R` | Toggle Application Launcher |
| `Super + Q` | Open Kitty Terminal |
| `Super + E` | Open Dolphin File Manager |
| `Super + I` | Open Control Center / Settings Hub (20 Categories) |
| `Super + F1` | Welcome guide |
| `Super + Shift + F1` | Keybindings Cheatsheet |
| `Super + V` | Native Clipboard History |
| `Super + W` | Toggle Desktop Widgets Edit Mode |
| `Super + S` | Open Wallpaper Switcher |
| `Super + B` | Toggle Compositor Blur |
| `Super + Shift + B` | Toggle Ultra-Performance Mode (Blur & Animations OFF) |
| `Super + '` | Toggle Dropdown Terminal (*Dropterm*) |
| `Super + L` | Lock Screen (Quickshell, `rice-lock`) |
| `Ctrl + Alt + Del` | Session screen: suspend, restart, shut down, log out (or the power sidebar) |
| `Super + G` | Quick Notes (can be detached as a floating note) |
| `Super + Ctrl + A` | AI assistant sidebar: chat and translation — Ollama (local) or Gemini/OpenAI with your own key, stored with 600 permissions outside the repo |
| `Super + D` | Jump to an empty workspace (again to come back) |
| `Super + Shift + T` | Copy the text in a screen region (OCR, optional translation) |
| `Super + M` | Exit Hyprland Session |
| `Alt + Tab` | Live Window Switcher |
| `Super + Tab` | Workspace Overview — 3D carousel of every workspace with live windows, plus a row of all open apps; `/` searches, drag a window to move it to another workspace |
| `Super + Esc` or `Ctrl + Shift + Esc` | Task Manager, a real application window modelled on the Windows one: processes with usage-coloured cells, click an app to see its sub-processes, a Performance tab (CPU, memory, disks, network, Intel and NVIDIA GPU) and configurable columns |
| `Super + Shift + '` | The same Task Manager dropping from the top like the drop-down terminal; press again to close it completely |
| Right-click on the desktop | Quick menu: Settings, Display, Terminal, Wallpaper, Edit widgets, Files, Overview, Shortcuts |
| `Print` or `Super + Shift + S` | Region Screenshot — saves, copies to clipboard and notifies. Cancelling the selection captures the **entire screen** instead of doing nothing |
| `Super + Alt + S` | Interactive Screenshot with Annotation (Swappy) |
| `Super + Shift + R` | Record the entire display (press again to stop) |
| `Super + Shift + C` | Color Picker (`hyprpicker`) |
| `Super + Shift + X` | Force Kill Unresponsive Window (`hyprctl kill`) |
| `Super + Ctrl + R` | Emergency Reload Quickshell Shell |
| `Ctrl + Shift + M` | Toggle Discord / Vesktop Mute in background |
| `Num_Lock` or `Ctrl + Shift + D` | Toggle Discord / Vesktop Deafen in background |
| `Media Keys` | Volume, Brightness, Microphone Mute, Play/Pause |

---

## Installation

### Requirements
- **OS:** Arch Linux or CachyOS
- **GPU:** Intel / AMD / NVIDIA (Hybrid GPU fully supported)
- **Display Server:** Wayland

### One-Line Install (Curl)
Install directly with a single command in your terminal:

```bash
curl -sS https://raw.githubusercontent.com/LinCastr/hollow-wired/main/install.sh | bash
```

The repository is cloned to `~/.local/share/hollow-wired` (your settings live in `~/.config` as usual); `rice-update` pulls new versions from there. Older installs in `~/projetos/hollow-wired` are moved automatically when clean.

---

### Manual Setup
Or clone the repository and run the automated cyberpunk installer locally:

```bash
git clone https://github.com/LinCastr/hollow-wired.git
cd hollow-wired
chmod +x install.sh
./install.sh
```

The installer features an interactive **cyberpunk terminal UI** with animated **Serial Experiments Lain** ASCII transitions via `chafa`. It installs only the necessary ricing components (Hyprland, Quickshell, Wallust, audio, portals, and helpers), completely delegating GPU drivers and gaming packages to CachyOS/Arch Linux for maximum stability.

> **Note for KDE Plasma / GNOME Users:**  
> Testing `hollow-wired` will **not** modify or break your existing desktop configuration. When prompted to configure SDDM/Limine during installation, simply select **N** (default). Afterward, log out of your current session and choose **Hyprland** from your display manager's session menu.

---

## Dotfiles Updater

`hollow-wired` includes a built-in, non-destructive update system:

```bash
rice-update
```

- **Update Detection**: Background checks quietly query the upstream repository for new commits.
- **UI Notifications**: When updates are available, the update badge in the **Energy Sidebar** and **Control Center** highlights the new commit count.
- **Going back**: `rice-update rollback` (or *Go back to the previous version* in Settings) restores the backup taken before an update, keeping the settings you changed since. The current state is saved first, so the rollback can be undone.
- **Optional modules**: the installer asks about screen recording and the "coming from Windows" apps; declined modules are remembered and skipped by updates.
- **Automated Backup**: Applying updates creates an automatic timestamped backup in `~/.config/rice-backup-<timestamp>`, pulls changes, syncs configurations, and hot-reloads Quickshell in place without interrupting open windows.
- **Safe against running binaries**: helpers are installed with `install(1)`, which unlinks before writing. A binary that happens to be running (the wallpaper bridge, the blur watcher) can no longer abort the update halfway and leave the machine half-new, half-old.
- **Resumes an interrupted update**: a marker records the last sync that actually *finished*. If the git tree moved but the marker did not, the next run redoes the sync instead of reporting "already up to date".

### Repair mode

```bash
rice-update fix
```

Also reachable from the update icon in the Energy Sidebar and from the Programs tab. It looks for — and fixes — the problems that have actually been reported by users:

| Check | Symptom it fixes |
|---|---|
| Notification config (`rice-mako-apply doctor`) | Banners that never leave the screen until clicked |
| Stopped background services | Clipboard no longer persists, notifications gone, blur toggle broken |
| Binaries left unwritten by a previous update | Helpers silently stuck on an old version |
| Corrupted JSON state files | Dock, widgets or preferences coming up empty |
| Missing execute bits / `~/.local/bin` off `$PATH` | `rice-*` commands "not found" |
| Missing `colors.conf` | Everything rendering grey |

---

## Repository Structure

```
hollow-wired/
├── dots/
│   ├── hypr/                 # Hyprland configuration (hyprland.lua, hyprlock, hypridle)
│   ├── quickshell/           # Native desktop shell (TopBar, Launcher, Dock, Hub, Widgets)
│   ├── kitty/                # Kitty terminal configuration
│   ├── wallust/              # Dynamic palette templates and color schemes
│   ├── xdg-desktop-portal/   # Wayland portal rules (KDE Breeze Dark file picker)
│   ├── fastfetch/            # System fetch configuration and custom ASCII/GIFs
│   ├── mako/                 # Notification daemon configuration
│   ├── greeter/              # greetd greeter (reuses the lock screen)
│   ├── sddm/                 # Login screen theme (SilentSDDM)
│   ├── applications/         # Desktop shortcut definitions (.desktop)
│   └── bin/                  # Helper CLI utilities (rice-update, rice-record, etc.)
├── packaging/                # Turnkey PKGBUILD & AUR installation recipes
├── quickshell-progress/      # Interface captures and preview media
├── install.sh                # Interactive automated installer
└── README.md                 # Project documentation
```

---

## License

Distributed under the [GPL-3.0 License](LICENSE).
