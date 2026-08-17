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
        Extract("ClaudeUsage.ini", Path.Combine(SkinRoot, IniName), true);
        Extract("Export-RainmeterUsage.ps1", Path.Combine(ResourceRoot, "Export-RainmeterUsage.ps1"), true);
        Extract("AutoTriggerMonitor.ps1", Path.Combine(ResourceRoot, "AutoTriggerMonitor.ps1"), true);
        Extract("codex-usage.ps1", Path.Combine(ResourceRoot, "codex-usage.ps1"), true);
        Extract("animation.lua", Path.Combine(ResourceRoot, "animation.lua"), true);
        Extract("usage.inc", Path.Combine(ResourceRoot, "usage.inc"), false);
        Extract("settings.inc", Path.Combine(ResourceRoot, "settings.inc"), false);
        EnsureSetting("AnimationDelay", "500");
        EnsureSetting("UsageRefreshSeconds", "30");
        EnsureSetting("WindowZPosition", "0");
        EnsureSetting("AutoStartSession", "0");
        Extract("claude-usage.ps1", Path.Combine(ResourceRoot, "claude-usage.ps1"), true);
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

    private static void EnsureSetting(string key, string value)
    {
        string path = Path.Combine(ResourceRoot, "settings.inc");
        foreach (string line in File.ReadAllLines(path))
        {
            if (line.StartsWith(key + "=", StringComparison.OrdinalIgnoreCase)) return;
        }
        File.AppendAllText(path, key + "=" + value + Environment.NewLine);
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
        return LoadSetting("AnimationDelay", 500, 100);
    }

    internal static int LoadUsageRefreshSeconds()
    {
        return LoadSetting("UsageRefreshSeconds", 30, 30);
    }

    internal static bool LoadPinOnTop()
    {
        return LoadSetting("WindowZPosition", 0, -2) == 2;
    }

    internal static bool LoadAutoStartSession()
    {
        return LoadSetting("AutoStartSession", 0, 0) == 1;
    }

    private static int LoadSetting(string key, int fallback, int minimum)
    {
        string path = Path.Combine(ResourceRoot, "settings.inc");
        if (!File.Exists(path)) return fallback;
        foreach (string line in File.ReadAllLines(path))
        {
            if (line.StartsWith(key + "=", StringComparison.OrdinalIgnoreCase))
            {
                int value;
                if (int.TryParse(line.Substring((key + "=").Length), out value) && value >= minimum) return value;
            }
        }
        return fallback;
    }

    internal static void SaveSettings(int delay, int refreshSeconds, bool startup, bool pinOnTop, bool autoStartSession)
    {
        if (!EnsureInstalled(true)) return;
        File.WriteAllText(Path.Combine(ResourceRoot, "settings.inc"), "[Variables]" + Environment.NewLine + "AnimationDelay=" + delay + Environment.NewLine + "UsageRefreshSeconds=" + refreshSeconds + Environment.NewLine + "WindowZPosition=" + (pinOnTop ? "2" : "0") + Environment.NewLine + "AutoStartSession=" + (autoStartSession ? "1" : "0") + Environment.NewLine);
        SetStartup(startup);
        if (autoStartSession) StartAutoTriggerMonitor();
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
        private readonly ComboBox speed = new ComboBox();
        private readonly ComboBox refresh = new ComboBox();
        private readonly CheckBox startup = new CheckBox();
        private readonly CheckBox pinOnTop = new CheckBox();
        private readonly CheckBox autoStartSession = new CheckBox();

        internal OptionsForm()
        {
            Text = "AI Usage Widget";
            ClientSize = new Size(450, 400);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(28, 31, 42);
            ForeColor = Color.FromArgb(245, 247, 252);
            Font = new Font("Segoe UI", 9F);

            Label title = LabelOf("Claude + Codex Usage Widget", 25, 23, 390, 27, 16F, FontStyle.Bold, Color.White);
            Label copy = LabelOf("Claude requests are cached to avoid throttling.\nCodex limits come from the local official app-server.", 25, 55, 390, 39, 9F, FontStyle.Regular, Color.FromArgb(177, 188, 216));
            Label speedLabel = LabelOf("Cartoon story length", 25, 112, 200, 20, 9F, FontStyle.Bold, Color.White);
            speed.Location = new Point(25, 136);
            speed.Size = new Size(265, 28);
            speed.DropDownStyle = ComboBoxStyle.DropDownList;
            speed.Items.Add(new SpeedChoice("Full story - about 5 minutes (recommended)", 500));
            speed.Items.Add(new SpeedChoice("Relaxed story - about 3 minutes", 300));
            speed.Items.Add(new SpeedChoice("Short story - about 2 minutes", 200));
            speed.Items.Add(new SpeedChoice("Fast preview - about 75 seconds", 125));
            int saved = LoadAnimationDelay();
            int selected = 0;
            for (int i = 0; i < speed.Items.Count; i++) if (((SpeedChoice)speed.Items[i]).Delay == saved) selected = i;
            speed.SelectedIndex = selected;

            Label refreshLabel = LabelOf("Usage refresh", 25, 177, 200, 20, 9F, FontStyle.Bold, Color.White);
            refresh.Location = new Point(25, 201);
            refresh.Size = new Size(265, 28);
            refresh.DropDownStyle = ComboBoxStyle.DropDownList;
            refresh.Items.Add(new RefreshChoice("Every 30 seconds (experimental)", 30));
            refresh.Items.Add(new RefreshChoice("Every minute", 60));
            refresh.Items.Add(new RefreshChoice("Every 2 minutes", 120));
            refresh.Items.Add(new RefreshChoice("Every 3 minutes", 180));
            refresh.Items.Add(new RefreshChoice("Every 5 minutes", 300));
            refresh.Items.Add(new RefreshChoice("Every 10 minutes", 600));
            int savedRefresh = LoadUsageRefreshSeconds();
            int refreshSelected = 0;
            for (int i = 0; i < refresh.Items.Count; i++) if (((RefreshChoice)refresh.Items[i]).Seconds == savedRefresh) refreshSelected = i;
            refresh.SelectedIndex = refreshSelected;

            startup.Text = "Open this widget automatically when I sign in";
            startup.Location = new Point(25, 241);
            startup.Size = new Size(350, 24);
            startup.Checked = IsStartupEnabled();
            startup.ForeColor = Color.FromArgb(220, 227, 247);
            startup.BackColor = BackColor;

            pinOnTop.Text = "Pin widget above other windows";
            pinOnTop.Location = new Point(25, 270);
            pinOnTop.Size = new Size(350, 24);
            pinOnTop.Checked = LoadPinOnTop();
            pinOnTop.ForeColor = Color.FromArgb(220, 227, 247);
            pinOnTop.BackColor = BackColor;

            autoStartSession.Text = "After a 5-hour reset, start a tiny Claude Code session (uses quota)";
            autoStartSession.Location = new Point(25, 299);
            autoStartSession.Size = new Size(405, 38);
            autoStartSession.Checked = LoadAutoStartSession();
            autoStartSession.ForeColor = Color.FromArgb(255, 210, 170);
            autoStartSession.BackColor = BackColor;

            Label autoStartHint = LabelOf("Runs once per detected reset only when the new session is still unused.", 43, 330, 375, 18, 8F, FontStyle.Regular, Color.FromArgb(177, 188, 216));

            Button save = ButtonOf("Save and open", 302, 358, 123, true);
            save.Click += delegate
            {
                SaveSettings(((SpeedChoice)speed.SelectedItem).Delay, ((RefreshChoice)refresh.SelectedItem).Seconds, startup.Checked, pinOnTop.Checked, autoStartSession.Checked);
                Close();
            };
            Button cancel = ButtonOf("Close", 205, 358, 84, false);
            cancel.Click += delegate { Close(); };

            Controls.AddRange(new Control[] { title, copy, speedLabel, speed, refreshLabel, refresh, startup, pinOnTop, autoStartSession, autoStartHint, save, cancel });
        }

        private Label LabelOf(string text, int x, int y, int width, int height, float size, FontStyle style, Color color)
        {
            return new Label { Text = text, Location = new Point(x, y), Size = new Size(width, height), Font = new Font("Segoe UI", size, style), ForeColor = color, BackColor = BackColor };
        }

        private Button ButtonOf(string text, int x, int y, int width, bool primary)
        {
            return new Button { Text = text, Location = new Point(x, y), Size = new Size(width, 29), FlatStyle = FlatStyle.Flat, BackColor = primary ? Color.FromArgb(103, 139, 255) : Color.FromArgb(44, 49, 65), ForeColor = Color.White, FlatAppearance = { BorderSize = 0 } };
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
}
