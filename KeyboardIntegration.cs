using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32;

internal static class KeyboardIntegration
{
    private const string BackupKey = @"Software\AIUsageWidget\KeyboardBackup";
    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SystemParametersInfo(uint action, uint parameter, IntPtr value, uint flags);

    internal static void Apply(string resources, WidgetSettingsData settings)
    {
        string executable = Path.Combine(resources, "smart_layout.exe");
        bool running = false;
        foreach (Process process in Process.GetProcessesByName("smart_layout"))
        {
            using (process)
            {
                string path;
                try { path = process.MainModule.FileName; }
                catch { continue; }
                // Only manage our packaged helper and the user's original KeySwap copy.
                if (!string.Equals(path, executable, StringComparison.OrdinalIgnoreCase) &&
                    !string.Equals(path, @"E:\ownProj\py\keySwap\smart_layout.exe", StringComparison.OrdinalIgnoreCase)) continue;
                if (settings.KeySwapEnabled && string.Equals(path, executable, StringComparison.OrdinalIgnoreCase))
                    running = true;
                else
                {
                    try { process.Kill(); process.WaitForExit(3000); }
                    catch (InvalidOperationException) { }
                }
            }
        }
        if (settings.KeySwapEnabled && !running)
        {
            using (Process child = Process.Start(new ProcessStartInfo(executable, "--hotkey")
                { UseShellExecute = false, CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden }))
            {
                if (child == null || child.WaitForExit(1200))
                    throw new InvalidOperationException("KeySwap could not start. Check whether another keyboard helper owns Ctrl+F10.");
            }
        }
        SetWindowsShortcut(settings.KeySwapEnabled && settings.DisableWindowsAltShift);
        // Startup is now owned by the widget's existing startup option.
        using (RegistryKey run = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true))
        {
            if (run != null && Convert.ToString(run.GetValue("SmartThaiLayout")).IndexOf(@"E:\ownProj\py\keySwap\smart_layout.exe", StringComparison.OrdinalIgnoreCase) >= 0)
                run.DeleteValue("SmartThaiLayout", false);
        }
    }

    private static void SetWindowsShortcut(bool disable)
    {
        using (RegistryKey toggle = Registry.CurrentUser.CreateSubKey(@"Keyboard Layout\Toggle"))
        using (RegistryKey backup = Registry.CurrentUser.CreateSubKey(BackupKey))
        {
            string[] names = { "Hotkey", "Language Hotkey", "Layout Hotkey" };
            bool saved = (int)backup.GetValue("Saved", 0) == 1;
            if (disable)
            {
                if (!saved)
                {
                    foreach (string name in names)
                    {
                        object original = toggle.GetValue(name);
                        backup.SetValue(name + "Exists", original == null ? 0 : 1);
                        if (original != null) backup.SetValue(name, original, toggle.GetValueKind(name));
                    }
                    backup.SetValue("Saved", 1);
                    backup.Flush();
                }
                foreach (string name in names)
                    if (Convert.ToString(toggle.GetValue(name)) == "1") toggle.SetValue(name, "3", RegistryValueKind.String);
            }
            else if (saved)
            {
                foreach (string name in names)
                {
                    if ((int)backup.GetValue(name + "Exists", 0) == 1)
                        toggle.SetValue(name, backup.GetValue(name), backup.GetValueKind(name));
                    else toggle.DeleteValue(name, false);
                }
                backup.DeleteValue("Saved", false);
            }
            else return;
            if (!SystemParametersInfo(0x005B, 0, IntPtr.Zero, 2))
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "Windows could not reload its language shortcut settings.");
        }
    }
}
