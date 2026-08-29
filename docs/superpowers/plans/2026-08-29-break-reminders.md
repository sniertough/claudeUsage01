# Break Reminders Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add persistent, configurable eye-rest and movement reminders inside the existing Rainmeter usage widget and ship them in the Windows options EXE.

**Architecture:** A pure Lua reminder engine owns scheduling and state transitions, while `animation.lua` adapts it to Rainmeter meters and persists absolute timestamps. A small C# settings model keeps the WinForms options code testable and backward-compatible. The usage API refresh and reset-trigger monitor remain unchanged.

**Tech Stack:** Rainmeter INI, Rainmeter Lua, C# WinForms/.NET Framework compiler, .NET 8 test harness with MoonSharp, PowerShell build script.

**Spec:** `docs/superpowers/specs/2026-08-29-break-reminders-design.md`

## Global Constraints

- Keep all reminder data local to `@Resources`.
- Do not couple reminder timing to usage refresh or Claude auto-trigger timing.
- Preserve existing settings when upgrading from a legacy `settings.inc`.
- Do not show stacked catch-up reminders after sleep, lock, or extended downtime.
- Preserve the existing five-minute story and pause it only while a reminder bubble is active.

---

### Task 1: Pure reminder scheduling engine

**Files:**
- Create: `Rainmeter/ClaudeUsage/@Resources/reminder-engine.lua`
- Create: `tests/ReminderEngineTests/ReminderEngineTests.csproj`
- Create: `tests/ReminderEngineTests/Program.cs`

**Interfaces:**
- Produces: Lua module functions `new_state(config, now)`, `parse(text, config, now)`, `serialize(state)`, `update(config, state, now)`, and `action(config, state, now, name, seconds)`.

- [ ] **Step 1: Write failing behavior tests**

Create a console test harness that loads the real Lua module through MoonSharp and asserts literal outcomes for initial scheduling, eye countdown, stretch priority, snooze, focus, long-gap recovery, and serialization round-trip.

- [ ] **Step 2: Verify the tests fail because the Lua module is absent**

Run: `dotnet run --project tests/ReminderEngineTests/ReminderEngineTests.csproj`

Expected: non-zero exit with the missing `reminder-engine.lua` path.

- [ ] **Step 3: Implement the minimal pure Lua engine**

Store `nextEyeAt`, `nextStretchAt`, `focusUntil`, `activeType`, `activeUntil`, and `lastSeenAt`. Normalize malformed state to safe defaults and apply the transitions specified in the design.

- [ ] **Step 4: Verify all scheduler tests pass**

Run: `dotnet run --project tests/ReminderEngineTests/ReminderEngineTests.csproj`

Expected: all named scheduler tests pass with exit code 0.

### Task 2: Rainmeter presentation and actions

**Files:**
- Modify: `Rainmeter/ClaudeUsage/@Resources/animation.lua`
- Modify: `Rainmeter/ClaudeUsage/ClaudeUsage.ini`
- Create: `Rainmeter/ClaudeUsage/@Resources/reminder-state.inc`
- Modify: `Rainmeter/ClaudeUsage/@Resources/settings.inc`

**Interfaces:**
- Consumes: Task 1 Lua engine functions.
- Produces: Rainmeter command functions `CompleteReminder()`, `SnoozeReminder()`, `StartReminderFocus()`, and `CancelReminderFocus()`.

- [ ] **Step 1: Add a failing Rainmeter contract test to the console harness**

Load `animation.lua` with a fake `SKIN` object, call `Initialize()` and `Update()`, and assert that due reminder state changes cause visible reminder meter commands without invoking `MeasureUpdate`.

- [ ] **Step 2: Verify the integration contract fails before presentation exists**

Run: `dotnet run --project tests/ReminderEngineTests/ReminderEngineTests.csproj`

Expected: failure identifying absent reminder display commands.

- [ ] **Step 3: Add bubble, action buttons, focus badge, and Lua adapter**

Place the hidden reminder meters in the existing space left of the mascot. Load/persist state, update the countdown once per second, pause story advancement while active, and map settings to localized Thai/English copy.

- [ ] **Step 4: Verify scheduler and Rainmeter contract tests pass**

Run: `dotnet run --project tests/ReminderEngineTests/ReminderEngineTests.csproj`

Expected: all tests pass with exit code 0.

### Task 3: Persistent settings and tabbed options UI

**Files:**
- Create: `WidgetSettings.cs`
- Modify: `WidgetManager.cs`
- Modify: `tests/ReminderEngineTests/ReminderEngineTests.csproj`
- Modify: `tests/ReminderEngineTests/Program.cs`

**Interfaces:**
- Produces: `WidgetSettingsData`, `WidgetSettingsStore.Load(string)`, and `WidgetSettingsStore.Save(string, WidgetSettingsData)`.

- [ ] **Step 1: Add failing tests for legacy defaults and full round-trip**

Link `WidgetSettings.cs` into the test project and verify a four-key legacy file receives reminder defaults while a complete save/load preserves every choice.

- [ ] **Step 2: Verify the settings tests fail because the model is absent**

Run: `dotnet run --project tests/ReminderEngineTests/ReminderEngineTests.csproj`

Expected: compilation failure for missing settings types.

- [ ] **Step 3: Implement settings model and tabbed options form**

Add new defaults during installation, serialize all settings, and expose Widget, Break reminders, and Automation tabs with the choices from the design.

- [ ] **Step 4: Verify all automated tests pass**

Run: `dotnet run --project tests/ReminderEngineTests/ReminderEngineTests.csproj`

Expected: all scheduler, integration, and settings tests pass.

### Task 4: Reproducible packaging, documentation, and live verification

**Files:**
- Create: `Build-Widget.ps1`
- Modify: `README.md`
- Modify: `.gitignore`
- Rebuild: `ClaudeUsageWidget.exe`

**Interfaces:**
- Consumes: all production sources/resources from Tasks 1-3.
- Produces: an EXE embedding every runtime file under the resource names expected by `WidgetManager.ResourceName`.

- [ ] **Step 1: Add deterministic build command**

Compile `WidgetManager.cs` and `WidgetSettings.cs` with the .NET Framework C# compiler, embed the skin, scripts, settings, state template, mascot, and all story sheets, and fail if any required input is missing.

- [ ] **Step 2: Build the release EXE**

Run: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-Widget.ps1`

Expected: exit code 0 and a newly written `ClaudeUsageWidget.exe`.

- [ ] **Step 3: Install and visually verify the skin**

Run the new EXE once, save settings, use accelerated reminder intervals in a disposable state file, and confirm bubble actions, focus badge, story pause/resume, and usage refresh independence in Rainmeter.

- [ ] **Step 4: Run final verification**

Run automated tests, build again, inspect `git diff --check`, and inspect the resulting diff against every requirement in the design spec.

