using MoonSharp.Interpreter;
using System.Reflection.Metadata;
using System.Data;

internal static class Program
{
    private static Script script = null!;
    private static Table engine = null!;
    private static int passed;

    private static int Main()
    {
        try
        {
            LoadEngine();
            Run("initial schedule uses configured intervals", InitialSchedule);
            Run("eye reminder completes after its rest countdown", EyeReminderCountdown);
            Run("stretch reminder consumes an overlapping eye reminder", StretchPriority);
            Run("snooze moves both overlapping reminders", SnoozeOverlap);
            Run("focus pauses reminders and resumes with fresh intervals", FocusMode);
            Run("long downtime resets schedules without catch-up spam", LongDowntime);
            Run("returning after idle starts fresh reminder clocks", IdleReturnResetsSchedule);
            Run("serialized state round-trips without changing values", SerializationRoundTrip);
            Run("Rainmeter adapter shows a due reminder without refreshing usage", RainmeterReminderPresentation);
            Run("Rainmeter adapter suppresses reminders while away and resets them on return", RainmeterIdleReset);
            Run("Rainmeter 4.5 Lua adapter uses UTF-16LE Unicode encoding", RainmeterLuaEncoding);
            Run("reminder message is readable beside the mascot and stays inside its bubble", ReminderMessageLayout);
            Run("tomorrow focus ignores the current daylight-saving hint", TomorrowFocusClearsDstHint);
            Run("legacy settings receive safe reminder defaults", LegacySettingsDefaults);
            Run("all widget settings survive save and load", SettingsRoundTrip);
            Run("settings defaults merge after a file without trailing newline", SettingsMergeWithoutTrailingNewline);
            Run("Claude usage reader follows the current OAuth request contract", ClaudeUsageOAuthContract);
            Run("Claude status-line bridge captures plan usage without an API call", ClaudeStatusLineBridge);
            Run("build script packages the complete widget executable", WidgetBuild);
            Run("PowerShell installer preserves mutable user files", InstallerPreservesMutableFiles);
            Run("build fails when a required story sheet is missing", BuildRejectsMissingStory);
            Console.WriteLine($"PASS {passed} reminder engine tests");
            return 0;
        }
        catch (Exception exception)
        {
            Console.Error.WriteLine(exception);
            return 1;
        }
    }

    private static void LoadEngine()
    {
        string root = Directory.GetCurrentDirectory();
        string path = Path.Combine(root, "Rainmeter", "ClaudeUsage", "@Resources", "reminder-engine.lua");
        if (!File.Exists(path)) throw new FileNotFoundException("The production reminder engine is missing.", path);
        script = new Script(CoreModules.Preset_Complete);
        DynValue module = script.DoFile(path);
        engine = module.Table ?? throw new InvalidOperationException("reminder-engine.lua must return a table.");
    }

    private static Table Config()
    {
        Table config = new Table(script);
        config["enabled"] = DynValue.NewBoolean(true);
        config["eyeIntervalSeconds"] = DynValue.NewNumber(1200);
        config["eyeBreakSeconds"] = DynValue.NewNumber(20);
        config["stretchIntervalSeconds"] = DynValue.NewNumber(3600);
        config["maxOverdueSeconds"] = DynValue.NewNumber(300);
        return config;
    }

    private static Table NewState(long now)
    {
        return Call("new_state", DynValue.NewTable(Config()), DynValue.NewNumber(now)).Table;
    }

    private static Table Update(Table state, long now)
    {
        return Call("update", DynValue.NewTable(Config()), DynValue.NewTable(state), DynValue.NewNumber(now)).Table;
    }

    private static Table Action(Table state, long now, string name, long seconds)
    {
        return Call("action", DynValue.NewTable(Config()), DynValue.NewTable(state), DynValue.NewNumber(now), DynValue.NewString(name), DynValue.NewNumber(seconds)).Table;
    }

    private static DynValue Call(string function, params DynValue[] arguments)
    {
        DynValue value = engine.Get(function);
        if (value.Type != DataType.Function) throw new InvalidOperationException($"Missing Lua function: {function}");
        return script.Call(value, arguments);
    }

    private static void InitialSchedule()
    {
        Table state = NewState(1000);
        Equal(2200, Number(state, "nextEyeAt"), "next eye timestamp");
        Equal(4600, Number(state, "nextStretchAt"), "next stretch timestamp");
        Equal("", Text(state, "activeType"), "active reminder");
    }

    private static void EyeReminderCountdown()
    {
        Table state = NewState(0);
        state["nextEyeAt"] = DynValue.NewNumber(1200);
        state["nextStretchAt"] = DynValue.NewNumber(5000);
        state["lastSeenAt"] = DynValue.NewNumber(1199);

        state = Update(state, 1200);
        Equal("eye", Text(state, "activeType"), "eye reminder type");
        Equal(1220, Number(state, "activeUntil"), "eye countdown deadline");

        state = Update(state, 1220);
        Equal("", Text(state, "activeType"), "completed eye reminder");
        Equal(2420, Number(state, "nextEyeAt"), "next eye timestamp after rest");
    }

    private static void StretchPriority()
    {
        Table state = NewState(0);
        state["nextEyeAt"] = DynValue.NewNumber(1000);
        state["nextStretchAt"] = DynValue.NewNumber(1000);
        state["lastSeenAt"] = DynValue.NewNumber(999);

        state = Update(state, 1000);
        Equal("stretch", Text(state, "activeType"), "overlap priority");

        state = Action(state, 1000, "done", 0);
        Equal(2200, Number(state, "nextEyeAt"), "stretch completion consumes due eye reminder");
        Equal(4600, Number(state, "nextStretchAt"), "next stretch timestamp");
    }

    private static void SnoozeOverlap()
    {
        Table state = NewState(0);
        state["nextEyeAt"] = DynValue.NewNumber(1000);
        state["nextStretchAt"] = DynValue.NewNumber(1000);
        state["lastSeenAt"] = DynValue.NewNumber(999);
        state = Update(state, 1000);

        state = Action(state, 1000, "snooze", 300);
        Equal("", Text(state, "activeType"), "snooze clears reminder");
        Equal(1300, Number(state, "nextEyeAt"), "snoozed eye timestamp");
        Equal(1300, Number(state, "nextStretchAt"), "snoozed stretch timestamp");
    }

    private static void FocusMode()
    {
        Table state = NewState(1000);
        state = Action(state, 1000, "focus", 3600);
        Equal(4600, Number(state, "focusUntil"), "focus deadline");
        Equal(5800, Number(state, "nextEyeAt"), "eye schedule after focus");
        Equal(8200, Number(state, "nextStretchAt"), "stretch schedule after focus");

        state = Update(state, 4599);
        Equal("", Text(state, "activeType"), "no reminder during focus");
        state = Update(state, 4600);
        Equal("", Text(state, "activeType"), "no catch-up at focus end");
    }

    private static void LongDowntime()
    {
        Table state = NewState(1000);
        state["nextEyeAt"] = DynValue.NewNumber(1200);
        state["nextStretchAt"] = DynValue.NewNumber(1800);
        state["activeType"] = DynValue.NewString("stretch");
        state["lastSeenAt"] = DynValue.NewNumber(1000);

        state = Update(state, 2000);
        Equal("", Text(state, "activeType"), "stale active reminder");
        Equal(3200, Number(state, "nextEyeAt"), "fresh eye schedule");
        Equal(5600, Number(state, "nextStretchAt"), "fresh stretch schedule");
    }

    private static void IdleReturnResetsSchedule()
    {
        Table state = NewState(1000);
        state["activeType"] = DynValue.NewString("stretch");
        state["activeUntil"] = DynValue.NewNumber(0);
        state = Action(state, 1600, "away", 0);
        Equal("", Text(state, "activeType"), "away clears a visible reminder");

        state = Action(state, 2000, "return", 0);
        Equal(3200, Number(state, "nextEyeAt"), "fresh eye clock after return");
        Equal(5600, Number(state, "nextStretchAt"), "fresh stretch clock after return");
        Equal("", Text(state, "activeType"), "return does not show a reminder immediately");
    }

    private static void SerializationRoundTrip()
    {
        Table state = NewState(1000);
        state["activeType"] = DynValue.NewString("eye");
        state["activeUntil"] = DynValue.NewNumber(1015);
        string serialized = Call("serialize", DynValue.NewTable(state)).String;
        Table parsed = Call("parse", DynValue.NewString(serialized), DynValue.NewTable(Config()), DynValue.NewNumber(1001)).Table;

        Equal(2200, Number(parsed, "nextEyeAt"), "parsed next eye timestamp");
        Equal(4600, Number(parsed, "nextStretchAt"), "parsed next stretch timestamp");
        Equal("eye", Text(parsed, "activeType"), "parsed active reminder");
        Equal(1015, Number(parsed, "activeUntil"), "parsed active deadline");
    }

    private static void RainmeterReminderPresentation()
    {
        string root = Directory.GetCurrentDirectory();
        string resources = Path.Combine(root, "Rainmeter", "ClaudeUsage", "@Resources");
        string temporary = Path.Combine(Path.GetTempPath(), "ClaudeUsageReminderTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temporary);
        try
        {
            File.Copy(Path.Combine(resources, "reminder-engine.lua"), Path.Combine(temporary, "reminder-engine.lua"));
            File.WriteAllText(Path.Combine(temporary, "usage.inc"), string.Empty);
            File.WriteAllText(Path.Combine(temporary, "reminder-state.inc"), "nextEyeAt=1000\nnextStretchAt=5000\nfocusUntil=0\nactiveType=\nactiveUntil=0\nlastSeenAt=999\n");

            Script rainmeter = new Script(CoreModules.Preset_Complete);
            string luaRoot = temporary.Replace('\\', '/').Replace("'", "\\'") + "/";
            rainmeter.DoString($$"""
                RESOURCE_ROOT = '{{luaRoot}}'
                NOW = 999
                commands = {}
                local variables = {
                  ['#AnimationDelay#'] = '500',
                  ['#UsageRefreshSeconds#'] = '30',
                  ['#BreakRemindersEnabled#'] = '1',
                  ['#EyeIntervalMinutes#'] = '20',
                  ['#EyeBreakSeconds#'] = '20',
                  ['#StretchIntervalMinutes#'] = '60',
                  ['#ReminderLanguage#'] = 'th',
                  ['#FocusDurationMinutes#'] = '60',
                  ['#MascotCenterX#'] = '286',
                  ['#MascotReminderX#'] = '28',
                  ['#MascotCenterY#'] = '100',
                  ['#MascotReminderY#'] = '8'
                }
                os.time = function() return NOW end
                SKIN = {}
                function SKIN:ReplaceVariables(value)
                  if variables[value] then return variables[value] end
                  if string.sub(value, 1, 3) == '#@#' then
                    return RESOURCE_ROOT .. string.gsub(string.sub(value, 4), '\\', '/')
                  end
                  return value
                end
                function SKIN:Bang(...)
                  table.insert(commands, {...})
                end
                """);
            rainmeter.DoFile(Path.Combine(resources, "animation.lua"));
            rainmeter.Call(rainmeter.Globals.Get("Initialize"));
            rainmeter.DoString("commands = {}; NOW = 1000");
            for (int index = 0; index < 10; index++) rainmeter.Call(rainmeter.Globals.Get("Update"));

            Table commands = rainmeter.Globals.Get("commands").Table;
            True(ContainsCommand(commands, "!ShowMeterGroup", "Reminder"), "due reminder is shown");
            True(ContainsCommand(commands, "!SetOption", "MeterReminderTitle", "Text", "พักตากันสักนิด"), "Thai eye reminder headline motivates action");
            True(ContainsCommand(commands, "!SetOption", "MeterReminderBody", "Text", "มองไกล ๆ ปล่อยไหล่ แล้วหายใจลึก ๆ สักครู่"), "Thai eye reminder gives a clear action");
            True(ContainsCommand(commands, "!SetOption", "MeterReminderTitle", "FontColor", "125,211,252,255"), "eye reminder uses a calming blue headline");
            True(!ContainsCommand(commands, "!CommandMeasure", "MeasureUpdate", "Run"), "reminder does not refresh usage");
            True(ContainsCommand(commands, "!SetOption", "MeterMascot", "X", "28"), "mascot slides left for a reminder");
            True(ContainsCommand(commands, "!SetOption", "MeterMascot", "Y", "8"), "mascot slides up into the expanded reminder");

            rainmeter.DoString("commands = {}");
            rainmeter.Call(rainmeter.Globals.Get("CompleteReminder"));
            for (int index = 0; index < 10; index++) rainmeter.Call(rainmeter.Globals.Get("Update"));
            commands = rainmeter.Globals.Get("commands").Table;
            True(ContainsCommand(commands, "!SetOption", "MeterMascot", "X", "286"), "mascot returns to center after the reminder");
            True(ContainsCommand(commands, "!SetOption", "MeterMascot", "Y", "100"), "mascot returns to its idle height after the reminder");
        }
        finally
        {
            Directory.Delete(temporary, true);
        }
    }

    private static void RainmeterIdleReset()
    {
        string root = Directory.GetCurrentDirectory();
        string resources = Path.Combine(root, "Rainmeter", "ClaudeUsage", "@Resources");
        string temporary = Path.Combine(Path.GetTempPath(), "ClaudeUsageIdleTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temporary);
        try
        {
            File.Copy(Path.Combine(resources, "reminder-engine.lua"), Path.Combine(temporary, "reminder-engine.lua"));
            File.WriteAllText(Path.Combine(temporary, "usage.inc"), string.Empty);
            File.WriteAllText(Path.Combine(temporary, "reminder-state.inc"), "nextEyeAt=1000\nnextStretchAt=5000\nfocusUntil=0\nactiveType=\nactiveUntil=0\nlastSeenAt=999\n");

            Script rainmeter = new Script(CoreModules.Preset_Complete);
            string luaRoot = temporary.Replace('\\', '/').Replace("'", "\\'") + "/";
            rainmeter.DoString($$"""
                RESOURCE_ROOT = '{{luaRoot}}'
                NOW = 1000
                IDLE_SECONDS = 600
                commands = {}
                local variables = {
                  ['#AnimationDelay#'] = '500',
                  ['#UsageRefreshSeconds#'] = '30',
                  ['#BreakRemindersEnabled#'] = '1',
                  ['#EyeIntervalMinutes#'] = '20',
                  ['#EyeBreakSeconds#'] = '20',
                  ['#StretchIntervalMinutes#'] = '60',
                  ['#IdleResetMinutes#'] = '10',
                  ['#ReminderLanguage#'] = 'th',
                  ['#FocusDurationMinutes#'] = '60',
                  ['#MascotCenterX#'] = '286',
                  ['#MascotReminderX#'] = '28',
                  ['#MascotCenterY#'] = '100',
                  ['#MascotReminderY#'] = '8'
                }
                os.time = function() return NOW end
                idleMeasure = {}
                function idleMeasure:GetValue() return IDLE_SECONDS end
                SKIN = {}
                function SKIN:ReplaceVariables(value)
                  if variables[value] then return variables[value] end
                  if string.sub(value, 1, 3) == '#@#' then
                    return RESOURCE_ROOT .. string.gsub(string.sub(value, 4), '\\', '/')
                  end
                  return value
                end
                function SKIN:GetMeasure(name)
                  if name == 'MeasureIdle' then return idleMeasure end
                  return nil
                end
                function SKIN:Bang(...)
                  table.insert(commands, {...})
                end
                """);
            rainmeter.DoFile(Path.Combine(resources, "animation.lua"));
            rainmeter.Call(rainmeter.Globals.Get("Initialize"));

            string awayState = File.ReadAllText(Path.Combine(temporary, "reminder-state.inc"));
            True(awayState.Contains("activeType=\n", StringComparison.Ordinal), "away state clears any due reminder");

            rainmeter.DoString("commands = {}; NOW = 1001; IDLE_SECONDS = 0");
            rainmeter.Call(rainmeter.Globals.Get("Update"));
            string returnedState = File.ReadAllText(Path.Combine(temporary, "reminder-state.inc"));
            True(returnedState.Contains("nextEyeAt=2201", StringComparison.Ordinal), "return starts a fresh eye clock");
            True(returnedState.Contains("nextStretchAt=4601", StringComparison.Ordinal), "return starts a fresh movement clock");
            True(returnedState.Contains("activeType=\n", StringComparison.Ordinal), "return does not show an immediate reminder");
            Table commands = rainmeter.Globals.Get("commands").Table;
            True(!ContainsCommand(commands, "!ShowMeterGroup", "Reminder"), "return keeps reminder bubble hidden");
        }
        finally
        {
            Directory.Delete(temporary, true);
        }
    }

    private static void RainmeterLuaEncoding()
    {
        string path = Path.Combine(Directory.GetCurrentDirectory(), "Rainmeter", "ClaudeUsage", "@Resources", "animation.lua");
        byte[] bytes = File.ReadAllBytes(path);
        True(bytes.Length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE, "Rainmeter 4.5 detects the Lua script as Unicode");
        string text = System.Text.Encoding.Unicode.GetString(bytes, 2, bytes.Length - 2);
        True(text.Contains("พักตากันสักนิด", StringComparison.Ordinal), "Unicode script preserves Thai reminder copy");
    }

    private static void ReminderMessageLayout()
    {
        string path = Path.Combine(Directory.GetCurrentDirectory(), "Rainmeter", "ClaudeUsage", "ClaudeUsage.ini");
        Dictionary<string, Dictionary<string, string>> ini = ReadIni(path);
        Dictionary<string, double> variables = ini["Variables"]
            .Where(pair => double.TryParse(pair.Value, out _))
            .ToDictionary(pair => pair.Key, pair => double.Parse(pair.Value), StringComparer.OrdinalIgnoreCase);

        (double bubbleX, double bubbleY, double bubbleWidth, double bubbleHeight) = ShapeBounds(ini["MeterReminderBubble"], variables);
        (double mascotX, double mascotY, double mascotWidth, double mascotHeight) = MeterBounds(ini["MeterMascot"], variables);
        double cardX = variables["CardX"];
        double cardY = variables["CardY"];
        double cardRight = cardX + variables["CardWidth"];

        True(mascotX == 286, "mascot stays centered while idle");
        True(mascotY == 100, "idle mascot keeps the original screen height");
        True(bubbleX >= 28 + mascotWidth + 8, "reminder bubble sits to the right of the shifted mascot");
        True(bubbleWidth >= 500, "reminder bubble uses the panel width beside the shifted mascot");
        True(bubbleHeight >= 190, "reminder bubble uses the empty space above the widget");
        True(8 >= bubbleY && 8 + mascotHeight <= bubbleY + bubbleHeight, "shifted mascot fills the expanded reminder height");
        True(bubbleX + bubbleWidth <= cardRight, "reminder bubble stays inside the widget width");
        True(bubbleY + bubbleHeight < cardY, "reminder bubble does not cover the usage card");

        string[] messageMeters = {
            "MeterReminderTitle", "MeterReminderBody", "MeterReminderCountdown",
            "MeterReminderDone", "MeterReminderSnooze", "MeterReminderFocusButton", "MeterReminderFocus"
        };
        foreach (string name in messageMeters)
        {
            (double x, double y, double width, double height) = MeterBounds(ini[name], variables);
            True(x >= bubbleX && x + width <= bubbleX + bubbleWidth, name + " stays inside the bubble horizontally");
            True(y >= bubbleY && y + height <= bubbleY + bubbleHeight, name + " stays inside the bubble vertically");
        }

        Equal("Noto Sans Thai", ini["MeterReminderTitle"]["FontFace"], "reminder title uses the bundled Thai font");
        True(NumberOption(ini["MeterReminderTitle"], "FontSize") >= 30, "reminder title is visually prominent");
        True(NumberOption(ini["MeterReminderBody"], "FontSize") >= 19, "reminder body is readable at a glance");
        True(NumberOption(ini["MeterReminderCountdown"], "FontSize") >= 18, "reminder countdown is readable at a glance");
        foreach (string name in new[] { "MeterReminderDone", "MeterReminderSnooze", "MeterReminderFocusButton", "MeterReminderFocus" })
            True(NumberOption(ini[name], "FontSize") >= 15, name + " font is readable");
    }

    private static Dictionary<string, Dictionary<string, string>> ReadIni(string path)
    {
        Dictionary<string, Dictionary<string, string>> result = new(StringComparer.OrdinalIgnoreCase);
        Dictionary<string, string> current = null;
        foreach (string rawLine in File.ReadLines(path))
        {
            string line = rawLine.Trim();
            if (line.StartsWith('[') && line.EndsWith(']'))
            {
                current = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
                result[line[1..^1]] = current;
                continue;
            }
            int separator = line.IndexOf('=');
            if (current != null && separator > 0)
                current[line[..separator].Trim()] = line[(separator + 1)..].Trim();
        }
        return result;
    }

    private static (double X, double Y, double Width, double Height) ShapeBounds(
        Dictionary<string, string> section, Dictionary<string, double> variables)
    {
        double x = Evaluate(section["X"], variables);
        double y = Evaluate(section["Y"], variables);
        string[] rectangle = section["Shape"].Split('|')[0].Trim().Split(',');
        double width = double.Parse(rectangle[2]);
        double height = double.Parse(rectangle[3]);
        return (x, y, width, height);
    }

    private static (double X, double Y, double Width, double Height) MeterBounds(
        Dictionary<string, string> section, Dictionary<string, double> variables)
    {
        double x = Evaluate(section["X"], variables);
        double y = Evaluate(section["Y"], variables);
        double width = NumberOption(section, "W");
        double height = NumberOption(section, "H");
        string alignment = section.GetValueOrDefault("StringAlign", string.Empty);
        if (alignment.StartsWith("Center", StringComparison.OrdinalIgnoreCase)) x -= width / 2;
        else if (alignment.StartsWith("Right", StringComparison.OrdinalIgnoreCase)) x -= width;
        if (alignment.EndsWith("Center", StringComparison.OrdinalIgnoreCase)) y -= height / 2;
        else if (alignment.EndsWith("Bottom", StringComparison.OrdinalIgnoreCase)) y -= height;
        return (x, y, width, height);
    }

    private static double NumberOption(Dictionary<string, string> section, string name)
    {
        return section.TryGetValue(name, out string value) ? double.Parse(value) : 0;
    }

    private static double Evaluate(string expression, Dictionary<string, double> variables)
    {
        foreach ((string name, double value) in variables)
            expression = expression.Replace("#" + name + "#", value.ToString(System.Globalization.CultureInfo.InvariantCulture), StringComparison.OrdinalIgnoreCase);
        return Convert.ToDouble(new DataTable().Compute(expression, string.Empty), System.Globalization.CultureInfo.InvariantCulture);
    }

    private static bool ContainsCommand(Table commands, params string[] expected)
    {
        foreach (DynValue value in commands.Values)
        {
            if (value.Type != DataType.Table) continue;
            bool match = true;
            for (int index = 0; index < expected.Length; index++)
            {
                DynValue item = value.Table.Get(index + 1);
                if (!string.Equals(item.CastToString(), expected[index], StringComparison.Ordinal))
                {
                    match = false;
                    break;
                }
            }
            if (match) return true;
        }
        return false;
    }

    private static void TomorrowFocusClearsDstHint()
    {
        string root = Directory.GetCurrentDirectory();
        string resources = Path.Combine(root, "Rainmeter", "ClaudeUsage", "@Resources");
        string temporary = Path.Combine(Path.GetTempPath(), "ClaudeUsageFocusTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temporary);
        try
        {
            File.Copy(Path.Combine(resources, "reminder-engine.lua"), Path.Combine(temporary, "reminder-engine.lua"));
            File.WriteAllText(Path.Combine(temporary, "usage.inc"), string.Empty);
            File.WriteAllText(Path.Combine(temporary, "reminder-state.inc"), "nextEyeAt=2200\nnextStretchAt=4600\nfocusUntil=0\nactiveType=\nactiveUntil=0\nlastSeenAt=1000\n");

            Script rainmeter = new Script(CoreModules.Preset_Complete);
            string luaRoot = temporary.Replace('\\', '/').Replace("'", "\\'") + "/";
            rainmeter.DoString($$"""
                RESOURCE_ROOT = '{{luaRoot}}'
                NOW = 1000
                local variables = {
                  ['#AnimationDelay#'] = '500', ['#UsageRefreshSeconds#'] = '30',
                  ['#BreakRemindersEnabled#'] = '1', ['#EyeIntervalMinutes#'] = '20',
                  ['#EyeBreakSeconds#'] = '20', ['#StretchIntervalMinutes#'] = '60',
                  ['#ReminderLanguage#'] = 'en', ['#FocusDurationMinutes#'] = '-1'
                }
                os.date = function() return { year=2026, month=11, day=1, hour=1, min=30, sec=0, isdst=true } end
                os.time = function(value)
                  if value == nil then return NOW end
                  if value.isdst ~= nil then return 9000 end
                  return 5000
                end
                SKIN = {}
                function SKIN:ReplaceVariables(value)
                  if variables[value] then return variables[value] end
                  if string.sub(value, 1, 3) == '#@#' then return RESOURCE_ROOT .. string.gsub(string.sub(value, 4), '\\', '/') end
                  return value
                end
                function SKIN:Bang(...) end
                """);
            rainmeter.DoFile(Path.Combine(resources, "animation.lua"));
            rainmeter.Call(rainmeter.Globals.Get("Initialize"));
            rainmeter.Call(rainmeter.Globals.Get("StartReminderFocus"));
            string state = File.ReadAllText(Path.Combine(temporary, "reminder-state.inc"));
            True(state.Contains("focusUntil=5000", StringComparison.Ordinal), "tomorrow focus target ignores stale isdst");
        }
        finally
        {
            Directory.Delete(temporary, true);
        }
    }

    private static void LegacySettingsDefaults()
    {
        string path = Path.Combine(Path.GetTempPath(), "claude-usage-settings-" + Guid.NewGuid().ToString("N") + ".inc");
        try
        {
            File.WriteAllText(path, "[Variables]\nAnimationDelay=300\nUsageRefreshSeconds=180\nWindowZPosition=2\nAutoStartSession=1\n");
            WidgetSettingsData value = WidgetSettingsStore.Load(path);
            Equal(300, value.AnimationDelay, "legacy animation delay");
            Equal(180, value.UsageRefreshSeconds, "legacy refresh interval");
            True(value.PinOnTop, "legacy pin on top");
            True(value.AutoStartSession, "legacy reset auto-start");
            True(value.BreakRemindersEnabled, "break reminder default");
            Equal(20, value.EyeIntervalMinutes, "eye interval default");
            Equal(20, value.EyeBreakSeconds, "eye duration default");
            Equal(60, value.StretchIntervalMinutes, "movement interval default");
            Equal(10, value.IdleResetMinutes, "idle reset default");
            Equal("th", value.ReminderLanguage, "language default");
            Equal(60, value.FocusDurationMinutes, "focus duration default");
        }
        finally
        {
            if (File.Exists(path)) File.Delete(path);
        }
    }

    private static void SettingsRoundTrip()
    {
        string path = Path.Combine(Path.GetTempPath(), "claude-usage-settings-" + Guid.NewGuid().ToString("N") + ".inc");
        try
        {
            WidgetSettingsData expected = new WidgetSettingsData
            {
                AnimationDelay = 125,
                UsageRefreshSeconds = 300,
                PinOnTop = true,
                KeySwapEnabled = true,
                DisableWindowsAltShift = true,
                AutoStartSession = true,
                BreakRemindersEnabled = false,
                EyeIntervalMinutes = 30,
                EyeBreakSeconds = 60,
                StretchIntervalMinutes = 90,
                IdleResetMinutes = 15,
                ReminderLanguage = "en",
                FocusDurationMinutes = -1
            };
            WidgetSettingsStore.Save(path, expected);
            WidgetSettingsData actual = WidgetSettingsStore.Load(path);
            Equal(expected.AnimationDelay, actual.AnimationDelay, "round-trip animation delay");
            Equal(expected.UsageRefreshSeconds, actual.UsageRefreshSeconds, "round-trip refresh interval");
            Equal(expected.PinOnTop, actual.PinOnTop, "round-trip pin on top");
            Equal(expected.KeySwapEnabled, actual.KeySwapEnabled, "round-trip KeySwap");
            Equal(expected.DisableWindowsAltShift, actual.DisableWindowsAltShift, "round-trip Windows shortcut");
            Equal(expected.AutoStartSession, actual.AutoStartSession, "round-trip reset auto-start");
            Equal(expected.BreakRemindersEnabled, actual.BreakRemindersEnabled, "round-trip reminder enabled");
            Equal(expected.EyeIntervalMinutes, actual.EyeIntervalMinutes, "round-trip eye interval");
            Equal(expected.EyeBreakSeconds, actual.EyeBreakSeconds, "round-trip eye duration");
            Equal(expected.StretchIntervalMinutes, actual.StretchIntervalMinutes, "round-trip movement interval");
            Equal(expected.IdleResetMinutes, actual.IdleResetMinutes, "round-trip idle reset");
            Equal(expected.ReminderLanguage, actual.ReminderLanguage, "round-trip language");
            Equal(expected.FocusDurationMinutes, actual.FocusDurationMinutes, "round-trip focus duration");
        }
        finally
        {
            if (File.Exists(path)) File.Delete(path);
        }
    }

    private static void SettingsMergeWithoutTrailingNewline()
    {
        string path = Path.Combine(Path.GetTempPath(), "claude-usage-settings-" + Guid.NewGuid().ToString("N") + ".inc");
        try
        {
            File.WriteAllText(path, "[Variables]\nAutoStartSession=1");
            WidgetSettingsStore.EnsureDefaults(path);
            string text = File.ReadAllText(path);
            True(!text.Contains("AutoStartSession=1BreakRemindersEnabled", StringComparison.Ordinal), "settings are separated by a newline");
            WidgetSettingsData loaded = WidgetSettingsStore.Load(path);
            True(loaded.AutoStartSession, "existing final setting remains readable");
            True(loaded.BreakRemindersEnabled, "new reminder default is readable");
            Equal(10, loaded.IdleResetMinutes, "idle reset default is readable");
        }
        finally
        {
            if (File.Exists(path)) File.Delete(path);
        }
    }

    private static void WidgetBuild()
    {
        string root = Directory.GetCurrentDirectory();
        string scriptPath = Path.Combine(root, "Build-Widget.ps1");
        if (!File.Exists(scriptPath)) throw new FileNotFoundException("The widget build script is missing.", scriptPath);
        string outputPath = Path.Combine(Path.GetTempPath(), "ClaudeUsageWidget-build-" + Guid.NewGuid().ToString("N") + ".exe");
        try
        {
            System.Diagnostics.ProcessStartInfo start = new System.Diagnostics.ProcessStartInfo
            {
                FileName = "powershell.exe",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            };
            start.ArgumentList.Add("-NoProfile");
            start.ArgumentList.Add("-ExecutionPolicy");
            start.ArgumentList.Add("Bypass");
            start.ArgumentList.Add("-File");
            start.ArgumentList.Add(scriptPath);
            start.ArgumentList.Add("-OutputPath");
            start.ArgumentList.Add(outputPath);
            using System.Diagnostics.Process process = System.Diagnostics.Process.Start(start) ?? throw new InvalidOperationException("PowerShell did not start.");
            string stdout = process.StandardOutput.ReadToEnd();
            string stderr = process.StandardError.ReadToEnd();
            process.WaitForExit();
            if (process.ExitCode != 0) throw new InvalidOperationException("Widget build failed:\n" + stdout + "\n" + stderr);
            True(File.Exists(outputPath), "build output exists");
            True(new FileInfo(outputPath).Length > 10_000_000, "story images are embedded in build output");
            using FileStream stream = File.OpenRead(outputPath);
            using System.Reflection.PortableExecutable.PEReader reader = new System.Reflection.PortableExecutable.PEReader(stream);
            System.Reflection.Metadata.MetadataReader metadata = reader.GetMetadataReader();
            HashSet<string> resources = metadata.ManifestResources.Select(handle => metadata.GetString(metadata.GetManifestResource(handle).Name)).ToHashSet(StringComparer.Ordinal);
            string[] required = {
                "ClaudeUsageWidget.Resources.reminder-engine.lua",
                "ClaudeUsageWidget.Resources.Capture-ClaudeUsageStatus.ps1",
                "ClaudeUsageWidget.Resources.Ensure-ClaudeStatusLineBridge.ps1",
                "ClaudeUsageWidget.Resources.reminder-state.inc",
                "ClaudeUsageWidget.Resources.settings.inc",
                "ClaudeUsageWidget.Resources.NotoSansThai-Variable.ttf",
                "ClaudeUsageWidget.Resources.OFL-NotoSansThai.txt",
                "ClaudeUsageWidget.Resources.01-capy-music.png",
                "ClaudeUsageWidget.Resources.16-dragon-fox-sleep.png"
            };
            foreach (string name in required) True(resources.Contains(name), "manifest contains " + name);
        }
        finally
        {
            if (File.Exists(outputPath)) File.Delete(outputPath);
        }
    }

    private static void ClaudeUsageOAuthContract()
    {
        string path = Path.Combine(Directory.GetCurrentDirectory(), "claude-usage.ps1");
        string text = File.ReadAllText(path);
        True(text.Contains("anthropic-beta", StringComparison.Ordinal), "OAuth beta header is sent");
        True(text.Contains("oauth-2025-04-20", StringComparison.Ordinal), "current OAuth beta version is used");
        True(text.Contains("at_wall=1&skip_spend=1", StringComparison.Ordinal), "current usage endpoint parameters are used");
        True(text.Contains("Get-ClaudeCodeVersion", StringComparison.Ordinal), "installed Claude Code version is detected");
        True(text.Contains("Retry-After", StringComparison.Ordinal), "server retry guidance is honored");
    }

    private static void ClaudeStatusLineBridge()
    {
        string root = Directory.GetCurrentDirectory();
        string resources = Path.Combine(root, "Rainmeter", "ClaudeUsage", "@Resources");
        string temporary = Path.Combine(Path.GetTempPath(), "ClaudeUsageStatusLineTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temporary);
        try
        {
            string output = Path.Combine(temporary, "statusline-usage.json");
            System.Diagnostics.ProcessStartInfo capture = new System.Diagnostics.ProcessStartInfo
            {
                FileName = "powershell.exe",
                UseShellExecute = false,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            };
            capture.ArgumentList.Add("-NoProfile");
            capture.ArgumentList.Add("-ExecutionPolicy");
            capture.ArgumentList.Add("Bypass");
            capture.ArgumentList.Add("-File");
            capture.ArgumentList.Add(Path.Combine(resources, "Capture-ClaudeUsageStatus.ps1"));
            capture.ArgumentList.Add("-OutputPath");
            capture.ArgumentList.Add(output);
            using (System.Diagnostics.Process process = System.Diagnostics.Process.Start(capture) ?? throw new InvalidOperationException("PowerShell did not start."))
            {
                process.StandardInput.Write("{\"rate_limits\":{\"five_hour\":{\"used_percentage\":37.5,\"resets_at\":2000000000},\"seven_day\":{\"used_percentage\":62,\"resets_at\":2000100000}}}");
                process.StandardInput.Close();
                string stderr = process.StandardError.ReadToEnd();
                process.WaitForExit();
                if (process.ExitCode != 0) throw new InvalidOperationException("Status-line capture failed: " + stderr);
            }
            string captured = File.ReadAllText(output);
            True(captured.Contains("\"utilization\":37.5", StringComparison.Ordinal), "five-hour usage is captured");
            True(captured.Contains("\"utilization\":62", StringComparison.Ordinal), "weekly usage is captured");

            string settings = Path.Combine(temporary, "settings.json");
            File.WriteAllText(settings, "{\"model\":\"opus\"}");
            System.Diagnostics.ProcessStartInfo ensure = new System.Diagnostics.ProcessStartInfo
            {
                FileName = "powershell.exe",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            };
            ensure.ArgumentList.Add("-NoProfile");
            ensure.ArgumentList.Add("-ExecutionPolicy");
            ensure.ArgumentList.Add("Bypass");
            ensure.ArgumentList.Add("-File");
            ensure.ArgumentList.Add(Path.Combine(resources, "Ensure-ClaudeStatusLineBridge.ps1"));
            ensure.ArgumentList.Add("-CaptureScript");
            ensure.ArgumentList.Add(Path.Combine(resources, "Capture-ClaudeUsageStatus.ps1"));
            ensure.ArgumentList.Add("-SettingsPath");
            ensure.ArgumentList.Add(settings);
            using (System.Diagnostics.Process process = System.Diagnostics.Process.Start(ensure) ?? throw new InvalidOperationException("PowerShell did not start."))
            {
                string stderr = process.StandardError.ReadToEnd();
                process.WaitForExit();
                if (process.ExitCode != 0) throw new InvalidOperationException("Status-line setup failed: " + stderr);
            }
            string configured = File.ReadAllText(settings);
            using System.Text.Json.JsonDocument configuredJson = System.Text.Json.JsonDocument.Parse(configured);
            True(configuredJson.RootElement.GetProperty("model").GetString() == "opus", "existing Claude setting is preserved");
            True(configuredJson.RootElement.GetProperty("statusLine").GetProperty("command").GetString()?.Contains("Capture-ClaudeUsageStatus.ps1", StringComparison.Ordinal) == true, "status-line bridge is configured");
        }
        finally
        {
            Directory.Delete(temporary, true);
        }
    }

    private static void InstallerPreservesMutableFiles()
    {
        string root = Directory.GetCurrentDirectory();
        string temporary = Path.Combine(Path.GetTempPath(), "ClaudeUsageInstallerTests", Guid.NewGuid().ToString("N"));
        string resources = Path.Combine(temporary, "ClaudeUsage", "@Resources");
        Directory.CreateDirectory(resources);
        string settings = "[Variables]\nAnimationDelay=300\nCustomSetting=keep\n";
        string state = "nextEyeAt=12345\n";
        string usage = "SessionPercent=77\n";
        File.WriteAllText(Path.Combine(resources, "settings.inc"), settings);
        File.WriteAllText(Path.Combine(resources, "reminder-state.inc"), state);
        File.WriteAllText(Path.Combine(resources, "usage.inc"), usage);
        try
        {
            System.Diagnostics.ProcessStartInfo start = new System.Diagnostics.ProcessStartInfo
            {
                FileName = "powershell.exe",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            };
            start.ArgumentList.Add("-NoProfile");
            start.ArgumentList.Add("-ExecutionPolicy");
            start.ArgumentList.Add("Bypass");
            start.ArgumentList.Add("-File");
            start.ArgumentList.Add(Path.Combine(root, "Install-RainmeterWidget.ps1"));
            start.ArgumentList.Add("-RainmeterSkinsPath");
            start.ArgumentList.Add(temporary);
            start.ArgumentList.Add("-SkipRainmeterRefresh");
            using System.Diagnostics.Process process = System.Diagnostics.Process.Start(start) ?? throw new InvalidOperationException("PowerShell did not start.");
            string stdout = process.StandardOutput.ReadToEnd();
            string stderr = process.StandardError.ReadToEnd();
            process.WaitForExit();
            if (process.ExitCode != 0) throw new InvalidOperationException("Widget install failed:\n" + stdout + "\n" + stderr);

            string installedSettings = File.ReadAllText(Path.Combine(resources, "settings.inc"));
            True(installedSettings.Contains("AnimationDelay=300", StringComparison.Ordinal), "preserved animation setting");
            True(installedSettings.Contains("CustomSetting=keep", StringComparison.Ordinal), "preserved custom setting");
            True(installedSettings.Contains("BreakRemindersEnabled=1", StringComparison.Ordinal), "merged reminder default");
            True(installedSettings.Contains("IdleResetMinutes=10", StringComparison.Ordinal), "merged idle reset default");
            Equal(state, File.ReadAllText(Path.Combine(resources, "reminder-state.inc")), "preserved reminder state");
            Equal(usage, File.ReadAllText(Path.Combine(resources, "usage.inc")), "preserved usage cache");
            True(File.Exists(Path.Combine(resources, "reminder-engine.lua")), "immutable reminder engine installed");
        }
        finally
        {
            Directory.Delete(temporary, true);
        }
    }

    private static void BuildRejectsMissingStory()
    {
        string root = Directory.GetCurrentDirectory();
        string temporary = Path.Combine(Path.GetTempPath(), "ClaudeUsageMissingStoryTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temporary);
        try
        {
            foreach (string name in new[] { "WidgetManager.cs", "WidgetSettings.cs", "KeyboardIntegration.cs", "claude-usage.ps1" })
                File.Copy(Path.Combine(root, name), Path.Combine(temporary, name));
            CopyDirectory(Path.Combine(root, "Rainmeter"), Path.Combine(temporary, "Rainmeter"), "16-dragon-fox-sleep.png");
            string outputPath = Path.Combine(temporary, "missing-story.exe");
            System.Diagnostics.ProcessStartInfo start = new System.Diagnostics.ProcessStartInfo
            {
                FileName = "powershell.exe",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            };
            start.ArgumentList.Add("-NoProfile");
            start.ArgumentList.Add("-ExecutionPolicy");
            start.ArgumentList.Add("Bypass");
            start.ArgumentList.Add("-File");
            start.ArgumentList.Add(Path.Combine(root, "Build-Widget.ps1"));
            start.ArgumentList.Add("-SourceRoot");
            start.ArgumentList.Add(temporary);
            start.ArgumentList.Add("-OutputPath");
            start.ArgumentList.Add(outputPath);
            using System.Diagnostics.Process process = System.Diagnostics.Process.Start(start) ?? throw new InvalidOperationException("PowerShell did not start.");
            string output = process.StandardOutput.ReadToEnd() + process.StandardError.ReadToEnd();
            process.WaitForExit();
            True(process.ExitCode != 0, "missing story makes build fail");
            True(output.Contains("16-dragon-fox-sleep.png", StringComparison.Ordinal), "missing story is named in build error");
        }
        finally
        {
            Directory.Delete(temporary, true);
        }
    }

    private static void CopyDirectory(string source, string destination, string excludedFileName)
    {
        Directory.CreateDirectory(destination);
        foreach (string file in Directory.GetFiles(source))
        {
            if (string.Equals(Path.GetFileName(file), excludedFileName, StringComparison.OrdinalIgnoreCase)) continue;
            File.Copy(file, Path.Combine(destination, Path.GetFileName(file)));
        }
        foreach (string directory in Directory.GetDirectories(source))
            CopyDirectory(directory, Path.Combine(destination, Path.GetFileName(directory)), excludedFileName);
    }

    private static long Number(Table table, string key) => checked((long)table.Get(key).Number);
    private static string Text(Table table, string key) => table.Get(key).String ?? string.Empty;

    private static void Equal<T>(T expected, T actual, string label) where T : notnull
    {
        if (!EqualityComparer<T>.Default.Equals(expected, actual))
            throw new InvalidOperationException($"{label}: expected {expected}, got {actual}");
    }

    private static void True(bool condition, string label)
    {
        if (!condition) throw new InvalidOperationException(label);
    }

    private static void Run(string name, Action test)
    {
        test();
        passed++;
        Console.WriteLine($"  ok - {name}");
    }
}
