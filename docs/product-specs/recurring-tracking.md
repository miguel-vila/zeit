# Recurring Tracking

The core of Zeit is a tracking process that runs every 60 seconds, captures screenshots, and classifies the user's current activity using AI.

## Scheduling

A LaunchAgent (`co.invariante.zeit`) triggers `zeit track` every 60 seconds. The plist is installed to `~/Library/LaunchAgents/co.invariante.zeit.plist` with `StartInterval: 60` and `RunAtLoad: true`.

Logs are written to:
- `~/Library/Logs/zeit/tracker.out.log`
- `~/Library/Logs/zeit/tracker.err.log`

## Pipeline

Each tracking iteration runs these steps in order:

### 1. Gate Checks

`TrackingTick.decide` is the single gate. In order, cheapest first:

- **Schedule** - Is now inside a configured tracking window? `always` is a
  window that never closes.
- **Stop flag** - Does `~/.local/share/zeit/.zeit_stop` exist? If so, tracking
  is paused. The menubar creates and removes this file via the pause/resume
  button.
- **Battery** - Is the machine on battery with `tracking.skip_on_battery` set?
- **Cadence** - Has `tracking.interval_seconds` elapsed since the newest stored
  entry? This is the only gate that reads the database, which is why the
  menubar asks for the other three on their own
  (`TrackingTick.decideWithoutCadence`).

A held tick writes its reason to the tracker log, `zeit doctor` reports the same
decision without acting on it, and the menubar shows the schedule, stop-flag and
battery holds as [tracking status](menubar.md#tracking-status). One decision,
one wording, four places.

The gate is bypassed when running `zeit track --force`.

After the gate, **idle detection**: has input been idle for longer than the
threshold? Uses IOKit's `HIDIdleTime` property. If so, the tick records an idle
observation with the reading and stops without capturing screenshots.

An entry therefore carries one of two observations, never both: a
classification, or an idle reading. Idle is not an activity type, so it takes
no part in any breakdown and the classifier is never offered it as an answer.

### 2. Screenshot Capture

Captures all connected monitors using CoreGraphics (`CGDisplayCreateImage`):

- Iterates through `NSScreen.screens` and maps each to a display ID
- Saves PNG files to a temporary directory (on macOS: `/var/folders/.../zeit_screenshots/` via `FileManager.default.temporaryDirectory`)
- Returns a dictionary of `[screenNumber: fileURL]` (1-based screen numbers)
- Retina images are auto-downscaled to max 1280px for the LLM payload
- Temporary files are deleted after processing (kept if `--debug` flag is used)

### 3. Active Window Detection

Uses AppleScript via System Events to determine:

- **Active screen number** - which monitor has the focused window (based on window bounds and screen geometry, with coordinate system conversion between AppleScript's top-left origin and NSScreen's bottom-left origin)
- **Frontmost app name** - the name of the application that currently has focus

Both are used as hints in the vision prompt.

### 4. Vision Model (Stage 1)

The vision model receives the screenshots and produces a text description of what's on screen.

**Prompt construction** (`Prompts.visionDescription`):
- Tells the model which screen is active (for multi-monitor setups)
- Mentions the frontmost app name as a hint
- Asks for a description of the main activity, noting visual cues like mouse cursor position, focus rings, and text input carets

**Model:** Configured in `conf.yml` under `models.vision` (default: `qwen3-vl:4b`). Runs on-device via MLX Swift.

### 5. Activity Classification (Stage 2)

The text model receives the vision description and classifies it into an activity category.

**Prompt construction** (`Prompts.activityClassification`):
- Lists all configured activity types, separated by work and personal categories
- Each type includes its name and description (as configured by the user)
- Includes the vision model's description from stage 1
- Requests a structured JSON response

**Structured output schema:**
```json
{
  "thinking": "<internal reasoning for the classification>",
  "main_activity": "<activity_type_id>",
  "reasoning": "<explanation of why this activity was chosen>",
  "secondary_context": "<optional context from non-active screens>"
}
```

The text model runs with `temperature=0` for deterministic classification.

**Model:** Configured in `conf.yml` under `models.text.model` (default: `qwen3:8b`). Provider configured under `models.text.provider` (`mlx` or `openai`).

### 6. Storage

The classified activity is saved as an `ActivityEntry`:

```swift
struct ActivityEntry {
    let timestamp: String      // ISO8601
    let activity: Activity     // e.g. Activity(rawValue: "work_coding")
    let reasoning: String?     // LLM's explanation
    let description: String?   // Vision model's description
}
```

Entries are appended to a JSON array in the `daily_activities` table, keyed by date (`YYYY-MM-DD`). If a record for today already exists, the new entry is appended; otherwise a new record is created.

## Configuration

### Work Hours

```yaml
# ~/.local/share/zeit/conf.yml
work_hours:
  start_hour: 9
  start_minute: 0
  end_hour: 17
  end_minute: 30
  work_days: ['mon', 'tue', 'wed', 'thu', 'fri']
```

Configurable via: Settings > Work Hours tab, onboarding step 4, or `zeit set-work-hours` CLI command.

### Models

```yaml
models:
  vision: 'qwen3-vl:4b'
  text:
    provider: 'mlx'
    model: 'qwen3:8b'
```

Provider options:
- `mlx` - On-device Apple Silicon inference via MLX Swift (default, fully private)
- `openai` - Remote inference via OpenAI API (requires `OPENAI_API_KEY` environment variable)

### Activity Types

Stored in the `activity_types` database table. Each type has an ID, name, description, and group (work, personal projects or personal). Configurable via Settings > Activity Types tab or `zeit set-activity-types` CLI command.

The activity types directly shape the classification prompt: the LLM is given the list of types with descriptions and must pick one.

### Idle Threshold

Five minutes, held in one place as `IdleDetection.thresholdSeconds`. Not
configurable.

## Controlling the Tracker

| Action | How |
|--------|-----|
| Pause tracking | `zeit service stop` or menubar pause button (creates `.zeit_stop` flag) |
| Hold off while unplugged | `tracking.skip_on_battery: true`, shown in the menubar as "Paused — on battery" |
| Resume tracking | `zeit service start` or menubar resume button (removes `.zeit_stop` flag) |
| Force a single capture | `zeit track --force` or "Force Track" button in menubar (debug builds only) |
| Restart the service | `zeit service restart` |
| Uninstall completely | `zeit service uninstall` |
