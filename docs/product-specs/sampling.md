# Test Data Sampling

Captures the full inputs and outputs of the two-stage LLM pipeline (vision + classification), and lets a person mark each final classification right or wrong. The reviewed samples are the evaluation set for prompt, model and pipeline changes.

## Availability

Sampling is gated behind the compile-time `DEBUG` flag, like the rest of the menubar's debug section. `swift build` and `./build.sh` define it; `swift build -c release` and `./build.sh --release` compile it out. There is no runtime toggle.

A collection is carried out by the tracker that launchd runs, which is the installed app's binary. Collecting therefore needs a debug build installed (`./build.sh --install`).

## What a Sample Holds

One directory per sample under `~/.local/share/zeit/samples/`, named after the moment the screenshots were taken:

- the screenshots, one per screen, in screen order
- the vision stage: model, prompt, thinking, response, active screen, frontmost app
- the classification stage: model, the exact text the model was given (schema hint included), the activity types it could choose from, thinking, raw response, parsed activity and reasoning
- for each stage, how long the model took to load and how long to generate
- once reviewed, the verdict

`SampleStore` (`Sources/ZeitApp/Samples/SampleStore.swift`) owns the layout and the file format. Fields added after the first samples were taken are optional, so older samples still read.

Samples are never deleted automatically. They come from explicit actions or from a bounded collection, and a reviewed set is worth keeping for as long as it is used. The review page deletes a sample on request, for good.

## Taking Samples

### One at a time

- `zeit track --sample [--delay N]`: runs one tracking iteration, ignoring the schedule and the stop flag, and writes a sample.
- Menubar debug section: **Force Track & Sample**, and **Force Track & Sample with Delay**.

### A collection

A collection makes the tracker sample every tick it records, until a goal is reached.

- The goal counts the samples on disk, not the samples taken since it was set. A collection therefore resumes where it left off, and it ends by itself when the goal is reached.
- It never forces a tick. The schedule, the stop flag, the battery rule, the cadence and idle detection all still apply, so the samples reflect normal use.
- Start and stop it from the menubar (**Collect 200 Samples** / **Stop Collecting Samples (n/goal)**), or from the CLI:

```bash
zeit samples collect [--goal 200]
zeit samples stop
zeit samples status
```

## Reviewing Samples

`zeit samples review` serves the review page on this machine and opens it in the browser. The menubar's **Review Samples** does the same from inside the app.

```bash
zeit samples review [--port N] [--no-open] [--directory PATH]
```

The page lists the samples oldest first and shows, for each one: the screenshots (the active screen outlined), the vision description, the final classification and its reasoning, and the prompts, thinking and timings behind them. For each sample the reviewer marks:

- **Correct**: the final classification is right, or
- **Incorrect**: with a note saying why (required), and optionally the type that should have been chosen.

**Delete sample** removes one, after a confirmation, when it is not worth keeping: a sample that shows something private, or one taken by mistake. A running collection takes another in its place.

A verdict saves at once and moves to the next sample that has none. Keys: `C` correct, `X` incorrect, `⌘↵` save the note, `J`/`K` next and previous, `U` remove the verdict, `D` delete the sample. The sidebar filters by verdict, and the page shows overall accuracy and accuracy per predicted type. New samples appear as a running collection takes them.

The server listens on the loopback interface only, and it answers only requests addressed to its own host and port.
