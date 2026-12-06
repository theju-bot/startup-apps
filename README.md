# Startup Apps for Omarchy

An Omarchy bar widget and popup panel to manage Hyprland startup applications from your status bar without manually editing `~/.config/hypr/autostart.lua`.

## Overview

**Startup Apps** (`io.github.theju-bot.startup-apps`) lets you add, organize, enable/disable, test-launch, and configure startup applications and where they open on Hyprland. It manages a dedicated block inside `~/.config/hypr/autostart.lua` while keeping all of your existing manual entries intact, and lets you inspect, test, adopt, or remove manual entries directly from the panel.

## Features

- **Installed App & Custom Command Support**: Search installed desktop applications (`DesktopEntries`) with icons and terminal-app awareness, or enter any custom command.
- **Per-App Placement Rules**:
  - Target workspace: `Default`, workspaces `1`–`10`, or `Scratchpad` (`special:scratchpad`).
  - Target monitor: `Auto` or any active monitor detected via `hyprctl monitors -j`.
  - **Silent** launch option (open on the target workspace in the background without switching focus).
  - **Floating window** option.
- **Safe `autostart.lua` Management**:
  - Managed entries are written inside `-- >>> startup-apps >>>` and `-- <<< startup-apps <<<` markers in `~/.config/hypr/autostart.lua`.
  - Validates changes with `hyprctl reload` and `hyprctl configerrors`, automatically rolling back if Hyprland reports configuration errors.
- **Existing Entry Discovery**: Displays manual `o.launch_on_start(...)`, `o.exec_on_start(...)`, and `hl.exec_cmd(...)` entries from `~/.config/hypr/autostart.lua` with one-click **Test Launch**, **Adopt to Managed**, and **Remove** actions.
- **Quick Controls**: Enable/disable toggle switch per managed app, **Test Launch** (via `hyprctl eval` `hl.exec_cmd(...)`), **Edit**, **Delete** with inline **Undo**, and live **Refresh**.
- **Horizontal & Vertical Bar Support**: Adapts cleanly to top, bottom, left, and right bars, respects `underFullscreen`, `barHidden`, and `sessionLocked`, and supports an optional active count badge.
- **Live Translations & RTL**: Ships `i18n/en.json` via `Commons.Translations` with `Commons.I18n.formatNumber` formatting and RTL layout/icon mirroring.

## Dependencies

- **Omarchy** (4.5 / 4.6+ shell with `PluginBarApi`, `qs.Ui`, `qs.Commons`)
- **Hyprland** (`hyprctl` available in `PATH` for monitor/workspace discovery, config validation, and `hyprctl eval` test launches)
- **Python 3** (`python3` for `bin/startup-apps-ctl`)
- A Nerd Font (such as Omarchy's default `JetBrainsMono Nerd Font`) for bar and panel icons

## Installation

### Recommended (`omarchy plugin add`)

```sh
omarchy plugin add https://github.com/theju-bot/startup-apps.git --enable
```

Update it later with:

```sh
omarchy plugin update io.github.theju-bot.startup-apps
```

### Manual Copy & Enable

1. Copy the plugin directory to your Omarchy plugins folder:

   ```sh
   mkdir -p ~/.config/omarchy/plugins
   cp -r io.github.theju-bot.startup-apps ~/.config/omarchy/plugins/io.github.theju-bot.startup-apps
   ```

2. Ensure the backend helper is executable:

   ```sh
   chmod +x ~/.config/omarchy/plugins/io.github.theju-bot.startup-apps/bin/startup-apps-ctl
   ```

3. Enable the plugin on your bar:

   ```sh
   omarchy plugin enable io.github.theju-bot.startup-apps
   ```

   To place it in a specific bar section:

   ```sh
   omarchy plugin enable io.github.theju-bot.startup-apps --section right
   ```

## Usage

1. Click the rocket icon in the bar to open the **Startup Apps** panel.
2. Click **+ Add App** to add a new startup entry:
   - Choose **Installed App** to search and pick from installed desktop applications, or **Custom Command** to specify a custom name and command.
   - Optionally select a **Workspace** (`Default`, `1`–`10`, `Scratchpad`), **Monitor** (`Auto` or a detected monitor), **Silent**, and **Floating window**.
   - Click **Save** to persist and sync `~/.config/hypr/autostart.lua`.
3. Use row controls to toggle an app on or off, **Test launch** it immediately, **Edit** its settings, or **Delete** it (with an inline **Undo** banner).
4. Any manual startup lines already in `~/.config/hypr/autostart.lua` appear under **EXISTING IN AUTOSTART.LUA** where you can test, adopt into managed apps, or remove them.
5. Press `R` in the panel (when not typing in a text field) to refresh, or `Esc` to go back / close.

## Configuration

### Widget Settings

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `showCount` | `boolean` | `false` | Display the number of active startup apps next to the bar icon. |

Enable the active count badge in the bar:

```sh
omarchy bar set io.github.theju-bot.startup-apps showCount true
```

### Storage Paths

- **Managed app list**: `~/.local/share/omarchy-startup-apps/apps.json` (directory `0700`, file `0600`)
- **Hyprland autostart script**: `~/.config/hypr/autostart.lua` (managed lines live exclusively between `-- >>> startup-apps >>>` and `-- <<< startup-apps <<<`)

## Removal

To disable the widget from the bar while keeping your files and `autostart.lua` entries:

```sh
omarchy plugin disable io.github.theju-bot.startup-apps
```

To disable and remove the plugin completely:

```sh
omarchy plugin remove io.github.theju-bot.startup-apps
```

If you also want to delete the stored managed app database:

```sh
rm -rf ~/.local/share/omarchy-startup-apps
```

## License

MIT — see [LICENSE](LICENSE).
