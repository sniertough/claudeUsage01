# AI Usage Widget handoff

Windows desktop widget using Rainmeter, a C# options/installer executable, and
PowerShell usage readers. Build from this repository with `powershell.exe
-NoProfile -ExecutionPolicy Bypass -File .\Build-Widget.ps1`.

## Current capabilities

- Claude subscription usage via local OAuth credentials, with account-change cache invalidation.
- Codex subscription usage via `codex app-server`.
- Animated characters, break reminders, idle reset, pin-on-top and startup options.
- Optional KeySwap keyboard helper and reversible Windows Alt+Shift configuration.

## API-key support: next work

API billing/usage monitoring is NOT implemented. The existing Codex reader queries
subscription rate limits, not API costs. Add a separate provider/data model for
API token counts and daily/monthly spend, plus configuration and secure local
credential storage. OpenAI organization Usage/Costs endpoints require appropriate
administrative credentials; an ordinary model API key is not sufficient by itself.
If the user connects OpenClaw using subscription OAuth, investigate that auth path
separately. Never commit tokens or runtime caches.

## KeySwap source and builds

`KeySwap/` includes the Python sources and tests matching the bundled helper.
Run `python -m unittest -v` inside that directory. Build using its README, then
copy `dist/smart_layout.exe` into `Rainmeter/ClaudeUsage/@Resources/` and rebuild
the widget EXE. Python is not required on users' machines.

The keyboard controller still has a legacy migration path specific to the original
developer's E:/ownProj/py/keySwap/smart_layout.exe; generalize that detection for
other installations. Existing installed helper files are currently preserved by
the installer, so helper upgrades require replacing the stopped helper explicitly.

Latest keyboard fix targets the focused child window rather than only the main
window (Teams failures were captured in logs), and coalesces pending switches.
Native tests passed; the exact Teams interaction still needs user confirmation.
Diagnostics are local at %LOCALAPPDATA%/SmartThaiLayout/switch.log and omit typed text.

## Verification

From the repository root: `dotnet run --project tests/ReminderEngineTests/ReminderEngineTests.csproj`.
The C# build uses the Windows .NET Framework compiler. The test project requires
.NET 8. Existing user settings are stored in the installed Rainmeter resources.
