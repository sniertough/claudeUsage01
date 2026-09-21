using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

internal static class WidgetManager
{
    private const string SkinName = "ClaudeUsage";
    private const string IniName = "ClaudeUsage.ini";
    private static readonly string Documents = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
    private static readonly string SkinRoot = Path.Combine(Documents, "Rainmeter", "Skins", SkinName);
    private static readonly string ResourceRoot = Path.Combine(SkinRoot, "@Resources");

    [STAThread]
    private static void Main(string[] args)
    {
        bool startup = args.Length == 1 && string.Equals(args[0], "--startup", StringComparison.OrdinalIgnoreCase);
        if (startup)
        {
            EnsureInstalled(false);
            StartAutoTriggerMonitor();
            KeyboardIntegration.Apply(ResourceRoot, LoadSettings());
            return;
        }

        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new OptionsForm());
    }

    private static string ResourceName(string name)
    {
        return "ClaudeUsageWidget.Resources." + name;
    }

    private static void Extract(string name, string destination, bool overwrite)
    {
        if (!overwrite && File.Exists(destination)) return;
        string directory = Path.GetDirectoryName(destination);
        if (!Directory.Exists(directory)) Directory.CreateDirectory(directory);
        using (Stream input = Assembly.GetExecutingAssembly().GetManifestResourceStream(ResourceName(name)))
        {
            if (input == null) throw new InvalidOperationException("Missing embedded widget resource: " + name);
            using (FileStream output = new FileStream(destination, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                input.CopyTo(output);
            }
        }
    }

    internal static bool EnsureInstalled(bool showError)
    {
        string rainmeter = FindRainmeter();
        if (rainmeter == null)
        {
            if (showError) MessageBox.Show("Rainmeter is required for the desktop widget. Install and open Rainmeter once, then run this app again.", "Claude Usage Widget", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return false;
        }

        Directory.CreateDirectory(ResourceRoot);
        Extract("smart_layout.exe", Path.Combine(ResourceRoot, "smart_layout.exe"), false);
        Extract("ClaudeUsage.ini", Path.Combine(SkinRoot, IniName), true);
        Extract("Export-RainmeterUsage.ps1", Path.Combine(ResourceRoot, "Export-RainmeterUsage.ps1"), true);
        Extract("AutoTriggerMonitor.ps1", Path.Combine(ResourceRoot, "AutoTriggerMonitor.ps1"), true);
        Extract("Capture-ClaudeUsageStatus.ps1", Path.Combine(ResourceRoot, "Capture-ClaudeUsageStatus.ps1"), true);
        Extract("Ensure-ClaudeStatusLineBridge.ps1", Path.Combine(ResourceRoot, "Ensure-ClaudeStatusLineBridge.ps1"), true);
        Extract("codex-usage.ps1", Path.Combine(ResourceRoot, "codex-usage.ps1"), true);
        Extract("animation.lua", Path.Combine(ResourceRoot, "animation.lua"), true);
        Extract("reminder-engine.lua", Path.Combine(ResourceRoot, "reminder-engine.lua"), true);
        Extract("usage.inc", Path.Combine(ResourceRoot, "usage.inc"), false);
        Extract("settings.inc", Path.Combine(ResourceRoot, "settings.inc"), false);
        Extract("reminder-state.inc", Path.Combine(ResourceRoot, "reminder-state.inc"), false);
        // Rainmeter keeps the loaded local font open while the skin is active.
        // The bundled font is versioned with the app, so an existing copy is safe to reuse.
        Extract("NotoSansThai-Variable.ttf", Path.Combine(ResourceRoot, "Fonts", "NotoSansThai-Variable.ttf"), false);
        Extract("OFL-NotoSansThai.txt", Path.Combine(ResourceRoot, "Fonts", "OFL-NotoSansThai.txt"), false);
        WidgetSettingsStore.EnsureDefaults(Path.Combine(ResourceRoot, "settings.inc"));
        Extract("claude-usage.ps1", Path.Combine(ResourceRoot, "claude-usage.ps1"), true);
        EnsureClaudeStatusLineBridge();
        Extract("capy-sprite.png", Path.Combine(ResourceRoot, "Images", "capy-sprite.png"), false);
        string[] storyImages = new string[]
        {
            "01-capy-music.png", "02-capy-coffee.png", "03-capy-meets-duck.png", "04-capy-duck-dance.png",
            "05-kitten-bunny-meet.png", "06-kitten-bunny-mix.png", "07-kitten-bunny-shape.png", "08-kitten-bunny-cookies.png",
            "09-penguin-otter-rain.png", "10-penguin-otter-fold.png", "11-penguin-otter-boat.png", "12-penguin-otter-rainbow.png",
            "13-dragon-fox-meet.png", "14-dragon-fox-fireflies.png", "15-dragon-fox-stars.png", "16-dragon-fox-sleep.png"
        };
        foreach (string storyImage in storyImages)
        {
            Extract(storyImage, Path.Combine(ResourceRoot, "Images", "Story", storyImage), true);
        }
        string deployedManager = Path.Combine(ResourceRoot, "ClaudeUsageWidget.exe");
        if (!string.Equals(Path.GetFullPath(Application.ExecutablePath), Path.GetFullPath(deployedManager), StringComparison.OrdinalIgnoreCase))
        {
            File.Copy(Application.ExecutablePath, deployedManager, true);
        }

        RefreshRainmeter(rainmeter);
        return true;
    }

    private static void EnsureClaudeStatusLineBridge()
    {
        try
        {
            string installer = Path.Combine(ResourceRoot, "Ensure-ClaudeStatusLineBridge.ps1");
            string capture = Path.Combine(ResourceRoot, "Capture-ClaudeUsageStatus.ps1");
            if (!File.Exists(installer) || !File.Exists(capture)) return;
            string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "WindowsPowerShell", "v1.0", "powershell.exe");
            if (!File.Exists(powershell)) powershell = "powershell.exe";
            string arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + installer + "\" -CaptureScript \"" + capture + "\"";
            using (Process process = Process.Start(new ProcessStartInfo(powershell, arguments) { UseShellExecute = false, CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden }))
            {
                if (process != null) process.WaitForExit(5000);
            }
        }
        catch { }
    }

    private static string FindRainmeter()
    {
        string[] candidates = new string[]
        {
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Rainmeter", "Rainmeter.exe"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "Rainmeter", "Rainmeter.exe")
        };
        foreach (string candidate in candidates)
        {
            if (File.Exists(candidate)) return candidate;
        }
        return null;
    }

    internal static int LoadAnimationDelay()
    {
        return LoadSettings().AnimationDelay;
    }

    internal static int LoadUsageRefreshSeconds()
    {
        return LoadSettings().UsageRefreshSeconds;
    }

    internal static bool LoadPinOnTop()
    {
        return LoadSettings().PinOnTop;
    }

    internal static bool LoadAutoStartSession()
    {
        return LoadSettings().AutoStartSession;
    }

    private static WidgetSettingsData LoadSettings()
    {
        return WidgetSettingsStore.Load(Path.Combine(ResourceRoot, "settings.inc"));
    }

    internal static void SaveSettings(WidgetSettingsData settings, bool startup)
    {
        if (!EnsureInstalled(true)) return;
        WidgetSettingsStore.Save(Path.Combine(ResourceRoot, "settings.inc"), settings);
        SetStartup(startup);
        KeyboardIntegration.Apply(ResourceRoot, settings);
        if (settings.AutoStartSession) StartAutoTriggerMonitor();
        string rainmeter = FindRainmeter();
        if (rainmeter != null) RefreshRainmeter(rainmeter);
    }

    internal static bool IsStartupEnabled()
    {
        return File.Exists(StartupShortcutPath());
    }

    private static string StartupShortcutPath()
    {
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup), "Claude Usage Widget.lnk");
    }

    private static void SetStartup(bool enabled)
    {
        string shortcutPath = StartupShortcutPath();
        if (!enabled)
        {
            if (File.Exists(shortcutPath)) File.Delete(shortcutPath);
            return;
        }

        Type type = Type.GetTypeFromProgID("WScript.Shell");
        object shell = Activator.CreateInstance(type);
        object shortcut = type.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { shortcutPath });
        Type shortcutType = shortcut.GetType();
        shortcutType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, shortcut, new object[] { Application.ExecutablePath });
        shortcutType.InvokeMember("Arguments", BindingFlags.SetProperty, null, shortcut, new object[] { "--startup" });
        shortcutType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, shortcut, new object[] { Path.GetDirectoryName(Application.ExecutablePath) });
        shortcutType.InvokeMember("Save", BindingFlags.InvokeMethod, null, shortcut, null);
    }

    private static void StartAutoTriggerMonitor()
    {
        if (!LoadAutoStartSession()) return;
        string monitor = Path.Combine(ResourceRoot, "AutoTriggerMonitor.ps1");
        if (!File.Exists(monitor)) return;
        string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "WindowsPowerShell", "v1.0", "powershell.exe");
        if (!File.Exists(powershell)) powershell = "powershell.exe";
        string arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + monitor + "\" -ResourceRoot \"" + ResourceRoot + "\"";
        Process.Start(new ProcessStartInfo(powershell, arguments) { UseShellExecute = false, CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden });
    }

    private static void RefreshRainmeter(string executable)
    {
        if (Process.GetProcessesByName("Rainmeter").Length == 0)
        {
            Process.Start(new ProcessStartInfo(executable) { UseShellExecute = false, CreateNoWindow = true });
            Thread.Sleep(800);
        }
        Process.Start(new ProcessStartInfo(executable, "!RefreshApp") { UseShellExecute = false, CreateNoWindow = true });
        Process.Start(new ProcessStartInfo(executable, "!ActivateConfig \"ClaudeUsage\" \"ClaudeUsage.ini\"") { UseShellExecute = false, CreateNoWindow = true });
    }

    private sealed class OptionsForm : Form
    {
        private readonly ComboBox speed = DropDown();
        private readonly ComboBox refresh = DropDown();
        private readonly ComboBox eyeInterval = DropDown();
        private readonly ComboBox eyeDuration = DropDown();
        private readonly ComboBox stretchInterval = DropDown();
        private readonly ComboBox idleReset = DropDown();
        private readonly ComboBox language = DropDown();
        private readonly ComboBox focusDuration = DropDown();
        private readonly CheckBox startup = CheckBoxOf("Open this widget automatically when I sign in");
        private readonly CheckBox pinOnTop = CheckBoxOf("Pin widget above other windows");
        private readonly CheckBox autoStartSession = CheckBoxOf("After a 5-hour reset, start a tiny Claude Code session (uses quota)");
        private readonly CheckBox remindersEnabled = CheckBoxOf("Enable gentle break reminders inside the widget");
        private readonly CheckBox keySwap = CheckBoxOf("Enable KeySwap (Thai / English keyboard helper)");
        private readonly CheckBox disableAltShift = CheckBoxOf("Disable Windows Alt+Shift while KeySwap is enabled");
        private readonly WidgetSettingsData loaded;

        internal OptionsForm()
        {
            loaded = LoadSettings();
            Text = "AI Usage Widget";
            ClientSize = new Size(500, 500);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(28, 31, 42);
            ForeColor = Color.FromArgb(245, 247, 252);
            Font = new Font("Segoe UI", 9F);

            Label title = LabelOf("Claude + Codex Usage Widget", 22, 18, 440, 28, 16F, FontStyle.Bold, Color.White);
            Label copy = LabelOf("Usage, the five-minute cartoon story, and local break reminders in one desktop widget.", 22, 49, 450, 22, 9F, FontStyle.Regular, Color.FromArgb(177, 188, 216));

            TabControl tabs = new TabControl { Location = new Point(20, 82), Size = new Size(460, 348) };
            TabPage widgetTab = Tab("Widget");
            TabPage reminderTab = Tab("Break reminders");
            TabPage automationTab = Tab("Automation");
            BuildWidgetTab(widgetTab);
            BuildReminderTab(reminderTab);
            BuildAutomationTab(automationTab);
            tabs.TabPages.AddRange(new TabPage[] { widgetTab, reminderTab, automationTab });
            TabPage keyboardTab = Tab("Keyboard");
            keySwap.Location = new Point(20, 24);
            keySwap.Checked = loaded.KeySwapEnabled;
            disableAltShift.Location = new Point(20, 64);
            disableAltShift.Checked = loaded.DisableWindowsAltShift;
            disableAltShift.Enabled = keySwap.Checked;
            keySwap.CheckedChanged += delegate { disableAltShift.Enabled = keySwap.Checked; };
            Label keyboardHelp = PageLabel(keyboardTab, "Left Alt + Left Shift: switch Thai / English\n\nCtrl+F10: smart text correction\nCtrl+Shift+F10: force English keys to Thai\nCtrl+Alt+F10: force Thai keys to English\n\nSave applies changes immediately. Starts with the widget.\nTurning KeySwap off restores the Windows shortcut.\nWin+Space remains available.", 20, 112, 410, FontStyle.Regular);
            keyboardHelp.Size = new Size(410, 195);
            keyboardTab.Controls.AddRange(new Control[] { keySwap, disableAltShift, keyboardHelp });
            tabs.TabPages.Add(keyboardTab);

            Button save = ButtonOf("Save and open", 352, 452, 126, true);
            save.Click += delegate
            {
                WidgetSettingsData value = new WidgetSettingsData
                {
                    AnimationDelay = ((SpeedChoice)speed.SelectedItem).Delay,
                    UsageRefreshSeconds = ((RefreshChoice)refresh.SelectedItem).Seconds,
                    PinOnTop = pinOnTop.Checked,
                    KeySwapEnabled = keySwap.Checked,
                    DisableWindowsAltShift = disableAltShift.Checked,
                    AutoStartSession = autoStartSession.Checked,
                    BreakRemindersEnabled = remindersEnabled.Checked,
                    EyeIntervalMinutes = ((IntChoice)eyeInterval.SelectedItem).Value,
                    EyeBreakSeconds = ((IntChoice)eyeDuration.SelectedItem).Value,
                    StretchIntervalMinutes = ((IntChoice)stretchInterval.SelectedItem).Value,
                    IdleResetMinutes = ((IntChoice)idleReset.SelectedItem).Value,
                    ReminderLanguage = ((LanguageChoice)language.SelectedItem).Code,
                    FocusDurationMinutes = ((IntChoice)focusDuration.SelectedItem).Value
                };
                try { SaveSettings(value, startup.Checked); Close(); }
                catch (Exception error) { MessageBox.Show(error.Message, "Could not apply settings", MessageBoxButtons.OK, MessageBoxIcon.Error); }
            };
            Button cancel = ButtonOf("Close", 256, 452, 84, false);
            cancel.Click += delegate { Close(); };

            Controls.AddRange(new Control[] { title, copy, tabs, save, cancel });
        }

        private void BuildWidgetTab(TabPage page)
        {
            Label speedLabel = PageLabel(page, "Cartoon story length", 20, 24, 200, FontStyle.Bold);
            speed.Location = new Point(20, 48);
            speed.Size = new Size(390, 28);
            speed.Items.Add(new SpeedChoice("Full story - about 5 minutes (recommended)", 500));
            speed.Items.Add(new SpeedChoice("Relaxed story - about 3 minutes", 300));
            speed.Items.Add(new SpeedChoice("Short story - about 2 minutes", 200));
            speed.Items.Add(new SpeedChoice("Fast preview - about 75 seconds", 125));
            SelectSpeed(loaded.AnimationDelay);

            Label refreshLabel = PageLabel(page, "Usage refresh", 20, 94, 200, FontStyle.Bold);
            refresh.Location = new Point(20, 118);
            refresh.Size = new Size(390, 28);
            refresh.Items.Add(new RefreshChoice("Every 30 seconds (experimental)", 30));
            refresh.Items.Add(new RefreshChoice("Every minute", 60));
            refresh.Items.Add(new RefreshChoice("Every 2 minutes", 120));
            refresh.Items.Add(new RefreshChoice("Every 3 minutes", 180));
            refresh.Items.Add(new RefreshChoice("Every 5 minutes", 300));
            refresh.Items.Add(new RefreshChoice("Every 10 minutes", 600));
            SelectRefresh(loaded.UsageRefreshSeconds);

            pinOnTop.Location = new Point(20, 168);
            pinOnTop.Checked = loaded.PinOnTop;
            Label hint = PageLabel(page, "The NEXT countdown and reminder clocks run independently.", 20, 205, 400, FontStyle.Regular);
            hint.ForeColor = Color.FromArgb(177, 188, 216);
            page.Controls.AddRange(new Control[] { speedLabel, speed, refreshLabel, refresh, pinOnTop, hint });
        }

        private void BuildReminderTab(TabPage page)
        {
            remindersEnabled.Location = new Point(20, 20);
            remindersEnabled.Checked = loaded.BreakRemindersEnabled;

            Label eyeLabel = PageLabel(page, "Eye reminder", 20, 62, 180, FontStyle.Bold);
            eyeInterval.Location = new Point(20, 86);
            eyeInterval.Size = new Size(185, 28);
            AddChoices(eyeInterval, new IntChoice("Every 10 minutes", 10), new IntChoice("Every 20 minutes", 20), new IntChoice("Every 30 minutes", 30), new IntChoice("Every 45 minutes", 45));
            SelectInt(eyeInterval, loaded.EyeIntervalMinutes);

            Label durationLabel = PageLabel(page, "Eye-rest countdown", 225, 62, 185, FontStyle.Bold);
            eyeDuration.Location = new Point(225, 86);
            eyeDuration.Size = new Size(185, 28);
            AddChoices(eyeDuration, new IntChoice("20 seconds", 20), new IntChoice("30 seconds", 30), new IntChoice("60 seconds", 60));
            SelectInt(eyeDuration, loaded.EyeBreakSeconds);

            Label movementLabel = PageLabel(page, "Movement reminder", 20, 132, 185, FontStyle.Bold);
            stretchInterval.Location = new Point(20, 156);
            stretchInterval.Size = new Size(185, 28);
            AddChoices(stretchInterval, new IntChoice("Every 45 minutes", 45), new IntChoice("Every 60 minutes", 60), new IntChoice("Every 90 minutes", 90), new IntChoice("Every 2 hours", 120));
            SelectInt(stretchInterval, loaded.StretchIntervalMinutes);

            Label languageLabel = PageLabel(page, "Reminder language", 225, 132, 185, FontStyle.Bold);
            language.Location = new Point(225, 156);
            language.Size = new Size(185, 28);
            language.Items.Add(new LanguageChoice("ไทย", "th"));
            language.Items.Add(new LanguageChoice("English", "en"));
            SelectLanguage(loaded.ReminderLanguage);

            Label focusLabel = PageLabel(page, "Focus button duration", 20, 202, 185, FontStyle.Bold);
            focusDuration.Location = new Point(20, 226);
            focusDuration.Size = new Size(185, 28);
            AddChoices(focusDuration, new IntChoice("30 minutes", 30), new IntChoice("1 hour", 60), new IntChoice("2 hours", 120), new IntChoice("Tomorrow at 8:00 AM", -1));
            SelectInt(focusDuration, loaded.FocusDurationMinutes);

            Label idleLabel = PageLabel(page, "Reset after no input", 225, 202, 185, FontStyle.Bold);
            idleReset.Location = new Point(225, 226);
            idleReset.Size = new Size(185, 28);
            AddChoices(idleReset, new IntChoice("Off", 0), new IntChoice("5 minutes", 5), new IntChoice("10 minutes", 10), new IntChoice("15 minutes", 15), new IntChoice("30 minutes", 30));
            SelectInt(idleReset, loaded.IdleResetMinutes);

            Label hint = PageLabel(page, "After you return, both reminder clocks start fresh instead of firing immediately.", 20, 272, 405, FontStyle.Regular);
            hint.Size = new Size(405, 40);
            hint.ForeColor = Color.FromArgb(177, 188, 216);
            page.Controls.AddRange(new Control[] { remindersEnabled, eyeLabel, eyeInterval, durationLabel, eyeDuration, movementLabel, stretchInterval, languageLabel, language, focusLabel, focusDuration, idleLabel, idleReset, hint });
        }

        private void BuildAutomationTab(TabPage page)
        {
            startup.Location = new Point(20, 28);
            startup.Checked = IsStartupEnabled();
            autoStartSession.Location = new Point(20, 75);
            autoStartSession.Size = new Size(410, 40);
            autoStartSession.Checked = loaded.AutoStartSession;
            autoStartSession.ForeColor = Color.FromArgb(255, 210, 170);
            Label hint = PageLabel(page, "Runs once per detected reset only when the new session is still unused.", 38, 118, 380, FontStyle.Regular);
            hint.ForeColor = Color.FromArgb(177, 188, 216);
            page.Controls.AddRange(new Control[] { startup, autoStartSession, hint });
        }

        private static ComboBox DropDown()
        {
            return new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
        }

        private static CheckBox CheckBoxOf(string text)
        {
            return new CheckBox { Text = text, Size = new Size(410, 26), ForeColor = Color.FromArgb(220, 227, 247), BackColor = Color.FromArgb(28, 31, 42) };
        }

        private TabPage Tab(string text)
        {
            return new TabPage { Text = text, BackColor = BackColor, ForeColor = ForeColor, Padding = new Padding(3) };
        }

        private Label LabelOf(string text, int x, int y, int width, int height, float size, FontStyle style, Color color)
        {
            return new Label { Text = text, Location = new Point(x, y), Size = new Size(width, height), Font = new Font("Segoe UI", size, style), ForeColor = color, BackColor = BackColor };
        }

        private Label PageLabel(TabPage page, string text, int x, int y, int width, FontStyle style)
        {
            return new Label { Text = text, Location = new Point(x, y), Size = new Size(width, 20), Font = new Font("Segoe UI", 9F, style), ForeColor = Color.White, BackColor = page.BackColor };
        }

        private Button ButtonOf(string text, int x, int y, int width, bool primary)
        {
            return new Button { Text = text, Location = new Point(x, y), Size = new Size(width, 30), FlatStyle = FlatStyle.Flat, BackColor = primary ? Color.FromArgb(103, 139, 255) : Color.FromArgb(44, 49, 65), ForeColor = Color.White, FlatAppearance = { BorderSize = 0 } };
        }

        private static void AddChoices(ComboBox combo, params IntChoice[] choices)
        {
            combo.Items.AddRange(choices);
        }

        private static void SelectInt(ComboBox combo, int value)
        {
            combo.SelectedIndex = 0;
            for (int index = 0; index < combo.Items.Count; index++)
                if (((IntChoice)combo.Items[index]).Value == value) combo.SelectedIndex = index;
        }

        private void SelectSpeed(int value)
        {
            speed.SelectedIndex = 0;
            for (int index = 0; index < speed.Items.Count; index++)
                if (((SpeedChoice)speed.Items[index]).Delay == value) speed.SelectedIndex = index;
        }

        private void SelectRefresh(int value)
        {
            refresh.SelectedIndex = 0;
            for (int index = 0; index < refresh.Items.Count; index++)
                if (((RefreshChoice)refresh.Items[index]).Seconds == value) refresh.SelectedIndex = index;
        }

        private void SelectLanguage(string value)
        {
            language.SelectedIndex = 0;
            for (int index = 0; index < language.Items.Count; index++)
                if (((LanguageChoice)language.Items[index]).Code == value) language.SelectedIndex = index;
        }
    }

    private sealed class SpeedChoice
    {
        internal readonly int Delay;
        private readonly string label;
        internal SpeedChoice(string label, int delay) { this.label = label; Delay = delay; }
        public override string ToString() { return label; }
    }

    private sealed class RefreshChoice
    {
        internal readonly int Seconds;
        private readonly string label;
        internal RefreshChoice(string label, int seconds) { this.label = label; Seconds = seconds; }
        public override string ToString() { return label; }
    }

    private sealed class IntChoice
    {
        internal readonly int Value;
        private readonly string label;
        internal IntChoice(string label, int value) { this.label = label; Value = value; }
        public override string ToString() { return label; }
    }

    private sealed class LanguageChoice
    {
        internal readonly string Code;
        private readonly string label;
        internal LanguageChoice(string label, string code) { this.label = label; Code = code; }
        public override string ToString() { return label; }
    }
}
