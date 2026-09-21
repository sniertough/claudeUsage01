# KeySwap in AI Usage Widget

Options > Keyboard controls the bundled Smart Thai Layout helper. Save applies the
choice immediately; the widget's existing sign-in option also starts the helper.

- Left Alt + Left Shift: English US / Thai Kedmanee.
- Ctrl+F10: smart conversion of selected text (falls back to selecting all).
- Ctrl+Shift+F10: force English keyboard positions to Thai.
- Ctrl+Alt+F10: force Thai keyboard positions to English.
- Ctrl+Alt+F12: stop the helper until the widget starts it again.

The optional Windows shortcut setting backs up HKCU Keyboard Layout/Toggle values
under Software/AIUsageWidget/KeyboardBackup, changes Alt+Shift assignments (1) to
unassigned (3), then calls SPI_SETLANGTOGGLE. Turning the option or KeySwap off
restores the saved values. Win+Space is unaffected. Changes apply on Save.

The bundled @Resources/smart_layout.exe comes from E:/ownProj/py/keySwap. Build it
there using the project's README and replace the bundled binary before running
Build-Widget.ps1 when updating keyboard behavior. No Python installation is needed
on the target machine. The original project's standalone startup entry is removed
when its exact known executable is migrated to the widget.

Validation: keySwap's 10 unit/native tests; widget's 21 tests; deployed helper
stopped and restarted through the same controller used by Options, confirming
Windows Hotkey restored to 1 when off and changed to 3 when on.
