# In-Widget Break Reminders Design

## Goal

Add gentle eye-rest and movement reminders directly to the existing Rainmeter Claude + Codex widget. The feature must stay local, avoid browser extensions and Windows popups, and remain independent from usage refresh and Claude reset automation.

## Experience

- The existing story continues normally when no reminder is active.
- Every 20 minutes by default, a bubble appears to the left of the mascot and counts down a 20-second eye break.
- Every 60 minutes by default, the bubble asks the user to stand, stretch, walk, or drink water.
- The bubble fits in the existing transparent area above the usage card and never covers usage bars.
- The bubble offers Done, Snooze 5m, and Focus actions.
- Focus duration is configurable: 30 minutes, 1 hour, 2 hours, or until 8:00 AM tomorrow.
- While a reminder is visible, the mascot story pauses and resumes from the same frame afterward.
- A small focus badge remains visible while reminders are paused.
- Reminder copy supports Thai and English.

## Scheduling

- Reminder timestamps are independent from `UsageRefreshSeconds` and `AutoTriggerMonitor.ps1`.
- State is stored locally in `@Resources/reminder-state.inc` using absolute Unix timestamps.
- Rainmeter refreshes and ordinary process restarts restore the existing schedule.
- A gap longer than five minutes is treated as sleep, lock, or extended downtime: active reminders are cleared and both schedules restart from the current time, preventing catch-up spam.
- If eye and stretch reminders are due together, stretch takes priority and completion or snooze also consumes the due eye reminder.
- Eye reminders complete automatically when their rest countdown reaches zero.
- Focus mode clears an active reminder and schedules the next reminders after focus ends.

## Settings

The options application uses three tabs:

- Widget: story length, usage refresh, pin on top.
- Break reminders: enabled, eye interval, rest duration, movement interval, language, focus duration.
- Automation: open at sign-in and Claude session auto-trigger.

Legacy `settings.inc` files receive defaults for all new settings without losing existing values.

## Packaging and verification

- `reminder-engine.lua` contains scheduler/state logic without Rainmeter APIs so it can be exercised by automated tests.
- `animation.lua` owns Rainmeter presentation and file persistence.
- A reproducible `Build-Widget.ps1` builds the embedded-resource EXE.
- Tests cover first schedule, due reminders, overlap priority, snooze, focus, persistence parsing, and long-gap recovery.

