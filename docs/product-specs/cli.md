# CLI Reference

The CLI shares the same binary as the menubar app. When the `ZeitApp` executable receives command-line arguments, it routes to the ArgumentParser CLI instead of launching the SwiftUI app.

```bash
# These are equivalent:
./dist/Zeit.app/Contents/MacOS/ZeitApp view today
zeit view today   # if aliased or symlinked
```

## Commands

### `zeit version`

Show version information.

```
zeit version 0.2.0 (Swift)
```

### `zeit track`

Run a single tracking iteration (screenshot capture, LLM classification, database save).

```bash
zeit track [--delay N] [--force] [--debug]
```

| Flag | Description |
|------|-------------|
| `--delay N` | Wait N seconds before capturing (default: 0) |
| `--force` | Ignore work hours and stop flag |
| `--debug` | Keep screenshots in `/tmp` and print their paths |

This is the command that the LaunchAgent runs every 60 seconds. See [Recurring Tracking](recurring-tracking.md) for the full pipeline.

### `zeit samples` (debug builds only)

Collect pipeline samples and review their classifications. See [Test Data Sampling](sampling.md).

```bash
zeit samples status                   # collection progress and review counts
zeit samples collect [--goal 200]     # sample every tracked tick until the goal
zeit samples stop
zeit samples review [--port N] [--no-open] [--directory PATH]
```

### `zeit doctor`

Run system diagnostics.

```bash
zeit doctor [--json]
```

Checks:
- Vision and text models downloaded
- Screen Recording and Accessibility permissions granted
- Data directory, database, and log directory exist
- Tracker and menubar LaunchAgent plists installed
- Tracker and menubar services running

Exit code: 0 if all checks pass, 1 if any fail.

Permission checks report what *this* process is allowed to do. Run from a
terminal, that is what the terminal is allowed to do, not Zeit: macOS credits a
command to the app that started it. The menubar app and the tracker both run
from the app bundle, so they share one grant.

After the checks, a readout of the last 20 stored entries: capture time, the gap
since the entry before it, the activity type, and the device that wrote it, with
the median gap across the window. The gap column is what shows whether the
tracker is keeping its configured cadence, since `tracking.interval_seconds` is
a request and the gap is what the tracker managed.

An entry stores only its activity type's ID, so the readout marks a type the
catalog no longer defines — those read as unclassified wherever they are shown.

The readout is evidence, not a check: a thin window or an odd gap never fails
`doctor` or changes its exit code.

With `--json`, outputs machine-readable JSON instead of the formatted table,
including `recent_samples` and `median_gap_seconds`.

---

## View Commands

### `zeit view today` / `zeit view yesterday`

Show activities for today or yesterday.

```bash
zeit view today [--group GROUP]
```

Output: timestamped list of entries with a per-group icon (💼 work, 🚀 personal projects, 🏠 personal, ❓ unclassified, 😴 idle), followed by a summary line.

The group percentages are shares of the entries that were classified. Idle is
reported beside them as a share of every entry, because it answers a different
question — how much of the tracked time nobody was at the machine — so the line
does not add up to 100%.

`--group work|personal_projects|personal` restricts the listing and the summary to that group.

### `zeit view day <YYYY-MM-DD>`

Show activities for a specific date.

```bash
zeit view day <YYYY-MM-DD> [--group GROUP]
```

### `zeit view all`

List all tracked days with activity counts.

### `zeit view summarize`

Generate an AI-powered summary of a day's activities.

```bash
zeit view summarize [YYYY-MM-DD] [-m PROVIDER:MODEL]
```

| Option | Description |
|--------|-------------|
| `YYYY-MM-DD` | Date to summarize (default: today) |
| `-m, --model` | Override model in `provider:model` format (e.g. `openai:gpt-4o-mini`) |

The summary includes time distribution, activity patterns, and a productivity assessment. If day objectives are set, they are referenced in the summary.

### `zeit view objectives`

View objectives for a day.

```bash
zeit view objectives [YYYY-MM-DD]
```

### `zeit view set-objectives`

Set day objectives.

```bash
zeit view set-objectives --main "..." [--opt1 "..."] [--opt2 "..."] [YYYY-MM-DD]
```

| Option | Description |
|--------|-------------|
| `--main` | Main objective (required) |
| `--opt1` | First secondary objective |
| `--opt2` | Second secondary objective |
| `YYYY-MM-DD` | Date (default: today) |

### `zeit view delete-objectives`

Delete objectives for a day.

```bash
zeit view delete-objectives <YYYY-MM-DD> [--force]
```

`--force` skips the confirmation prompt.

---

## Stats Commands

### `zeit stats`

Show activity statistics for a day.

```bash
zeit stats [YYYY-MM-DD] [--json] [--group GROUP]
```

| Flag | Description |
|------|-------------|
| `YYYY-MM-DD` | Date (default: today) |
| `--json` | Output as JSON |
| `--group GROUP` | Only count activities in `work`, `personal_projects` or `personal` |

Output includes the classified sample count, one percentage per group plus
unclassified, the idle share of the day, and a per-activity breakdown with bar
chart visualization.

Idle never appears in the breakdown: an idle tick observed no activity, so it
has no row and no share of one. There is no flag to put it in — the question it
answers is reported on its own line, over every entry in the day rather than
over the selection the breakdown covers.

---

## Database Commands

### `zeit db info`

Show database path, file size, modification date, days tracked, and total activity count.

### `zeit db delete-today`

Delete all activities for today.

```bash
zeit db delete-today [--force]
```

### `zeit db delete-day`

Delete all activities for a specific day.

```bash
zeit db delete-day <YYYY-MM-DD> [--force]
```

### `zeit db delete-objectives`

Delete objectives for a specific day.

```bash
zeit db delete-objectives <YYYY-MM-DD> [--force]
```

All delete commands prompt for confirmation unless `--force` is used.

---

## Service Commands

Manage the LaunchAgent services that power background tracking and the menubar app.

### `zeit service status`

Show installation and running status of both services (tracker and menubar), plus tracking active state and work hours.

### `zeit service start`

Resume tracking by removing the `.zeit_stop` flag file.

### `zeit service stop`

Pause tracking by creating the `.zeit_stop` flag file. The LaunchAgent still fires every 60 seconds, but `zeit track` exits immediately when it sees the flag.

### `zeit service install`

Install LaunchAgent plists to `~/Library/LaunchAgents/`.

```bash
zeit service install [--cli PATH] [--app PATH]
```

| Option | Description |
|--------|-------------|
| `--cli PATH` | Path to CLI binary (auto-detected if omitted) |
| `--app PATH` | Path to menubar app (auto-detected if omitted) |

Installs two LaunchAgents:
- `co.invariante.zeit` - runs `zeit track` every 60 seconds
- `co.invariante.zeit.menubar` - runs the menubar app, kept alive by launchd

Both run the executable inside the app bundle, so launchd owns the process and
restarts the menubar app when something else kills it — System Settings does,
after a Screen Recording grant. Launching it through `open` instead would leave
launchd watching `open`, which exits as soon as the app is up.

### `zeit service uninstall`

Unload and remove both LaunchAgent plists.

### `zeit service restart`

Restart the tracker service immediately using `launchctl kickstart`.

---

## Configuration Commands

### `zeit set-work-hours`

```bash
zeit set-work-hours --start HH:MM --end HH:MM [--days DAYS]
```

| Option | Description |
|--------|-------------|
| `--start` | Start time (e.g. `9:00`, `09:00`) |
| `--end` | End time (e.g. `17:30`) |
| `--days` | Comma-separated work days (e.g. `mon,tue,wed,thu,fri`) |

### `zeit list-activity-types`

List all configured activity types, one section per group.

### `zeit set-activity-types`

```bash
zeit set-activity-types --group GROUP --types TYPES [--group GROUP --types TYPES ...]
```

`--group` and `--types` are repeatable and paired by position. Types are semicolon-separated `Name: Description` pairs:

```bash
zeit set-activity-types \
  --group work --types "Coding: Writing code; Design: UI work" \
  --group personal_projects --types "Project Coding: Code in ~/repos/me"
```

A group named on the command line is replaced; a group not named keeps the types it has.

---

## Data Locations

| Path | Purpose |
|------|---------|
| `~/.local/share/zeit/zeit.db` | SQLite database |
| `~/.local/share/zeit/conf.yml` | YAML configuration |
| `~/.local/share/zeit/.zeit_stop` | Tracking pause flag |
| `~/Library/LaunchAgents/co.invariante.zeit.plist` | Tracker LaunchAgent |
| `~/Library/LaunchAgents/co.invariante.zeit.menubar.plist` | Menubar LaunchAgent |
| `~/Library/Logs/zeit/` | Log files |
