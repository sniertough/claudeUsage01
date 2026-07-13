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
        Extract("animation.lua", Path.Combine(ResourceRoot, "animation.lua"), true);
        Extract("usage.inc", Path.Combine(ResourceRoot, "usage.inc"), false);
        Extract("settings.inc", Path.Combine(ResourceRoot, "settings.inc"), false);
        Extract("claude-usage.ps1", Path.Combine(ResourceRoot, "claude-usage.ps1"), true);
        Extract("capy-sprite.png", Path.Combine(ResourceRoot, "Images", "capy-sprite.png"), false);
        string deployedManager = Path.Combine(ResourceRoot, "ClaudeUsageWidget.exe");
        if (!string.Equals(Path.GetFullPath(Application.ExecutablePath), Path.GetFullPath(deployedManager), StringComparison.OrdinalIgnoreCase))
        {
            File.Copy(Application.ExecutablePath, deployedManager, true);
        }

        RefreshRainmeter(rainmeter);
        return true;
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
        string path = Path.Combine(ResourceRoot, "settings.inc");
        if (!File.Exists(path)) return 250;
        foreach (string line in File.ReadAllLines(path))
        {
            if (line.StartsWith("AnimationDelay=", StringComparison.OrdinalIgnoreCase))
            {
                int value;
                if (int.TryParse(line.Substring("AnimationDelay=".Length), out value) && value >= 100) return value;
            }
        }
        return 250;
    }

    internal static void SaveSettings(int delay, bool startup)
    {
        if (!EnsureInstalled(true)) return;
        File.WriteAllText(Path.Combine(ResourceRoot, "settings.inc"), "[Variables]" + Environment.NewLine + "AnimationDelay=" + delay + Environment.NewLine);
        SetStartup(startup);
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
        private readonly CheckBox startup = new CheckBox();

        internal OptionsForm()
        {
            Text = "Claude Usage Widget";
            ClientSize = new Size(450, 250);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(28, 31, 42);
            ForeColor = Color.FromArgb(245, 247, 252);
            Font = new Font("Segoe UI", 9F);

            Label title = LabelOf("Claude Usage Widget", 25, 23, 390, 27, 16F, FontStyle.Bold, Color.White);
            Label copy = LabelOf("The mascot animation runs inside Rainmeter.\nUsage refresh remains capped separately.", 25, 55, 390, 39, 9F, FontStyle.Regular, Color.FromArgb(177, 188, 216));
            Label speedLabel = LabelOf("Mascot animation", 25, 112, 200, 20, 9F, FontStyle.Bold, Color.White);
            speed.Location = new Point(25, 136);
            speed.Size = new Size(265, 28);
            speed.DropDownStyle = ComboBoxStyle.DropDownList;
            speed.Items.Add(new SpeedChoice("Sleepy - 2 fps", 500));
            speed.Items.Add(new SpeedChoice("Calm - 4 fps (recommended)", 250));
            speed.Items.Add(new SpeedChoice("Lively - 6 fps", 167));
            speed.Items.Add(new SpeedChoice("Fast - 8 fps", 125));
            int saved = LoadAnimationDelay();
            int selected = 1;
            for (int i = 0; i < speed.Items.Count; i++) if (((SpeedChoice)speed.Items[i]).Delay == saved) selected = i;
            speed.SelectedIndex = selected;

            startup.Text = "Open this widget automatically when I sign in";
            startup.Location = new Point(25, 176);
            startup.Size = new Size(350, 24);
            startup.Checked = IsStartupEnabled();
            startup.ForeColor = Color.FromArgb(220, 227, 247);
            startup.BackColor = BackColor;

            Button save = ButtonOf("Save and open", 302, 207, 123, true);
            save.Click += delegate
            {
                SaveSettings(((SpeedChoice)speed.SelectedItem).Delay, startup.Checked);
                Close();
            };
            Button cancel = ButtonOf("Close", 205, 207, 84, false);
            cancel.Click += delegate { Close(); };

            Controls.AddRange(new Control[] { title, copy, speedLabel, speed, startup, save, cancel });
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
}
