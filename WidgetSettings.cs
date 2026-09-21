using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

internal sealed class WidgetSettingsData
{
    internal int AnimationDelay { get; set; }
    internal int UsageRefreshSeconds { get; set; }
    internal bool PinOnTop { get; set; }
    internal bool KeySwapEnabled { get; set; }
    internal bool DisableWindowsAltShift { get; set; }
    internal bool AutoStartSession { get; set; }
    internal bool BreakRemindersEnabled { get; set; }
    internal int EyeIntervalMinutes { get; set; }
    internal int EyeBreakSeconds { get; set; }
    internal int StretchIntervalMinutes { get; set; }
    internal int IdleResetMinutes { get; set; }
    internal string ReminderLanguage { get; set; }
    internal int FocusDurationMinutes { get; set; }

    internal WidgetSettingsData()
    {
        AnimationDelay = 500;
        UsageRefreshSeconds = 30;
        BreakRemindersEnabled = true;
        EyeIntervalMinutes = 20;
        EyeBreakSeconds = 20;
        StretchIntervalMinutes = 60;
        IdleResetMinutes = 10;
        ReminderLanguage = "th";
        FocusDurationMinutes = 60;
    }
}

internal static class WidgetSettingsStore
{
    internal static void EnsureDefaults(string path)
    {
        if (!File.Exists(path))
        {
            Save(path, new WidgetSettingsData());
            return;
        }

        string text = File.ReadAllText(path);
        HashSet<string> keys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string line in text.Split(new[] { "\r\n", "\n" }, StringSplitOptions.None))
        {
            int separator = line.IndexOf('=');
            if (separator > 0) keys.Add(line.Substring(0, separator).Trim());
        }

        StringBuilder merged = new StringBuilder(text);
        if (merged.Length == 0) merged.Append("[Variables]").Append(Environment.NewLine);
        foreach (string line in Serialize(new WidgetSettingsData()).Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries))
        {
            int separator = line.IndexOf('=');
            if (separator <= 0) continue;
            string key = line.Substring(0, separator);
            if (keys.Contains(key)) continue;
            if (merged.Length > 0 && merged[merged.Length - 1] != '\n') merged.Append(Environment.NewLine);
            merged.Append(line).Append(Environment.NewLine);
            keys.Add(key);
        }
        File.WriteAllText(path, merged.ToString(), new UTF8Encoding(false));
    }

    internal static WidgetSettingsData Load(string path)
    {
        WidgetSettingsData result = new WidgetSettingsData();
        if (!File.Exists(path)) return result;

        Dictionary<string, string> values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (string line in File.ReadAllLines(path))
        {
            int separator = line.IndexOf('=');
            if (separator <= 0) continue;
            values[line.Substring(0, separator).Trim()] = line.Substring(separator + 1).Trim();
        }

        result.AnimationDelay = ReadInt(values, "AnimationDelay", result.AnimationDelay, 100);
        result.UsageRefreshSeconds = ReadInt(values, "UsageRefreshSeconds", result.UsageRefreshSeconds, 30);
        result.PinOnTop = ReadInt(values, "WindowZPosition", 0, -2) == 2;
        result.KeySwapEnabled = ReadInt(values, "KeySwapEnabled", 0, 0) == 1;
        result.DisableWindowsAltShift = ReadInt(values, "DisableWindowsAltShift", 0, 0) == 1;
        result.AutoStartSession = ReadInt(values, "AutoStartSession", 0, 0) == 1;
        result.BreakRemindersEnabled = ReadInt(values, "BreakRemindersEnabled", 1, 0) == 1;
        result.EyeIntervalMinutes = ReadInt(values, "EyeIntervalMinutes", result.EyeIntervalMinutes, 1);
        result.EyeBreakSeconds = ReadInt(values, "EyeBreakSeconds", result.EyeBreakSeconds, 1);
        result.StretchIntervalMinutes = ReadInt(values, "StretchIntervalMinutes", result.StretchIntervalMinutes, 1);
        result.IdleResetMinutes = ReadInt(values, "IdleResetMinutes", result.IdleResetMinutes, 0);
        result.FocusDurationMinutes = ReadInt(values, "FocusDurationMinutes", result.FocusDurationMinutes, -1);
        string language;
        if (values.TryGetValue("ReminderLanguage", out language) && string.Equals(language, "en", StringComparison.OrdinalIgnoreCase))
            result.ReminderLanguage = "en";
        return result;
    }

    internal static void Save(string path, WidgetSettingsData value)
    {
        string directory = Path.GetDirectoryName(path);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
        File.WriteAllText(path, Serialize(value), new UTF8Encoding(false));
    }

    internal static string Serialize(WidgetSettingsData value)
    {
        string language = string.Equals(value.ReminderLanguage, "en", StringComparison.OrdinalIgnoreCase) ? "en" : "th";
        StringBuilder output = new StringBuilder();
        output.AppendLine("[Variables]");
        Append(output, "AnimationDelay", Math.Max(100, value.AnimationDelay));
        Append(output, "UsageRefreshSeconds", Math.Max(30, value.UsageRefreshSeconds));
        Append(output, "WindowZPosition", value.PinOnTop ? 2 : 0);
        Append(output, "KeySwapEnabled", value.KeySwapEnabled ? 1 : 0);
        Append(output, "DisableWindowsAltShift", value.DisableWindowsAltShift ? 1 : 0);
        Append(output, "AutoStartSession", value.AutoStartSession ? 1 : 0);
        Append(output, "BreakRemindersEnabled", value.BreakRemindersEnabled ? 1 : 0);
        Append(output, "EyeIntervalMinutes", Math.Max(1, value.EyeIntervalMinutes));
        Append(output, "EyeBreakSeconds", Math.Max(1, value.EyeBreakSeconds));
        Append(output, "StretchIntervalMinutes", Math.Max(1, value.StretchIntervalMinutes));
        Append(output, "IdleResetMinutes", Math.Max(0, value.IdleResetMinutes));
        output.Append("ReminderLanguage=").AppendLine(language);
        Append(output, "FocusDurationMinutes", Math.Max(-1, value.FocusDurationMinutes));
        return output.ToString();
    }

    private static int ReadInt(Dictionary<string, string> values, string key, int fallback, int minimum)
    {
        string text;
        int parsed;
        if (values.TryGetValue(key, out text) && int.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out parsed) && parsed >= minimum)
            return parsed;
        return fallback;
    }

    private static void Append(StringBuilder output, string key, int value)
    {
        output.Append(key).Append('=').AppendLine(value.ToString(CultureInfo.InvariantCulture));
    }
}
