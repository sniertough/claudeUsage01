local tick = 0
local nextFetch = 0
local animationDelay = 500
local animationElapsed = 0
local refreshSeconds = 30
local lastCountdown = -1
local reminderEngine = nil
local reminderConfig = nil
local reminderState = nil
local reminderStatePath = ''
local lastReminderSecond = -1
local lastReminderSaveAt = 0
local lastReminderMode = ''

-- Six hundred animation beats are distributed across 128 unique frames.
-- At the recommended 500 ms pace the whole story runs for exactly 5 minutes
-- before returning to scene 1.
local storyFrame = 0
local storyFrameTick = 0
local totalStoryTicks = 600
local framesPerScene = 8
local currentStoryImage = ''
local story = {
  { file = '01-capy-music.png', sheetWidth = 2073, sheetHeight = 758 },
  { file = '02-capy-coffee.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '03-capy-meets-duck.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '04-capy-duck-dance.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '05-kitten-bunny-meet.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '06-kitten-bunny-mix.png', sheetWidth = 2079, sheetHeight = 756 },
  { file = '07-kitten-bunny-shape.png', sheetWidth = 2175, sheetHeight = 723 },
  { file = '08-kitten-bunny-cookies.png', sheetWidth = 2079, sheetHeight = 756 },
  { file = '09-penguin-otter-rain.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '10-penguin-otter-fold.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '11-penguin-otter-boat.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '12-penguin-otter-rainbow.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '13-dragon-fox-meet.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '14-dragon-fox-fireflies.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '15-dragon-fox-stars.png', sheetWidth = 2172, sheetHeight = 724 },
  { file = '16-dragon-fox-sleep.png', sheetWidth = 2206, sheetHeight = 713 }
}

local totalStoryFrames = #story * framesPerScene

local function holdTicksForFrame(index)
  local base = math.floor(totalStoryTicks / totalStoryFrames)
  local remainder = totalStoryTicks % totalStoryFrames
  local before = math.floor(index * remainder / totalStoryFrames)
  local after = math.floor((index + 1) * remainder / totalStoryFrames)
  if after > before then return base + 1 end
  return base
end

local function applyStoryFrame()
  local sceneIndex = math.floor(storyFrame / framesPerScene) + 1
  local frameIndex = storyFrame % framesPerScene
  local scene = story[sceneIndex]
  local imagePath = SKIN:ReplaceVariables('#@#Images\\Story\\' .. scene.file)

  local file = io.open(imagePath, 'rb')
  if not file then return end
  file:close()

  if imagePath ~= currentStoryImage then
    currentStoryImage = imagePath
    SKIN:Bang('!SetOption', 'MeterMascot', 'ImageName', imagePath)
  end
  local cropX = math.floor((frameIndex * scene.sheetWidth / framesPerScene) + 0.5)
  local cropEnd = math.floor(((frameIndex + 1) * scene.sheetWidth / framesPerScene) + 0.5)
  local frameWidth = cropEnd - cropX
  local cropHeight = math.floor((frameWidth * 191 / 108) + 0.5)
  local cropY = math.floor((scene.sheetHeight - cropHeight) / 2)
  SKIN:Bang('!SetOption', 'MeterMascot', 'ImageCrop', string.format('%d,%d,%d,%d', cropX, cropY, frameWidth, cropHeight))
  SKIN:Bang('!UpdateMeter', 'MeterMascot')
  SKIN:Bang('!Redraw')
end

local function runUpdate()
  SKIN:Bang('!CommandMeasure', 'MeasureUpdate', 'Run')
end

local function updateCountdown()
  local remaining = math.max(0, nextFetch - os.time())
  if remaining == lastCountdown then return end
  lastCountdown = remaining
  local minutes = math.floor(remaining / 60)
  local seconds = remaining % 60
  SKIN:Bang('!SetOption', 'MeterNextUpdate', 'Text', string.format('NEXT %d:%02d', minutes, seconds))
  SKIN:Bang('!UpdateMeter', 'MeterNextUpdate')
  SKIN:Bang('!Redraw')
end

local function loadUsage()
  local path = SKIN:ReplaceVariables('#@#usage.inc')
  local file = io.open(path, 'r')
  if not file then return end
  for line in file:lines() do
    local key, value = line:match('^([%w_]+)=(.*)$')
    if key and value then SKIN:Bang('!SetVariable', key, value) end
  end
  file:close()
  SKIN:Bang('!UpdateMeasure', 'MeasureSessionValue')
  SKIN:Bang('!UpdateMeasure', 'MeasureWeekValue')
  SKIN:Bang('!UpdateMeasure', 'MeasureModelValue')
  SKIN:Bang('!UpdateMeasure', 'MeasureCodexPrimaryValue')
  SKIN:Bang('!UpdateMeasure', 'MeasureCodexSecondaryValue')
  SKIN:Bang('!UpdateMeter', '*')
  SKIN:Bang('!Redraw')
end

local function settingNumber(name, fallback, minimum)
  local value = tonumber(SKIN:ReplaceVariables('#' .. name .. '#')) or fallback
  return math.max(minimum, math.floor(value))
end

local function readFile(path)
  local file = io.open(path, 'r')
  if not file then return '' end
  local text = file:read('*a') or ''
  file:close()
  return text
end

local function saveReminderState(force)
  if not reminderEngine or not reminderState or reminderStatePath == '' then return end
  local now = os.time()
  if not force and now - lastReminderSaveAt < 30 then return end
  local file = io.open(reminderStatePath, 'w')
  if not file then
    SKIN:Bang('!Log', 'ClaudeUsage could not save reminder state.', 'Warning')
    return
  end
  file:write(reminderEngine.serialize(reminderState))
  file:close()
  lastReminderSaveAt = now
end

local function reminderCopy(kind)
  local thai = reminderConfig.language ~= 'en'
  if kind == 'eye' then
    if thai then return 'พักสายตา', 'มองไกล ๆ แล้วหายใจสบาย ๆ' end
    return 'Rest your eyes', 'Look far away and breathe slowly'
  end
  if thai then return 'ได้เวลาขยับตัว', 'ลุกยืดเส้น เดินเล่น หรือดื่มน้ำ' end
  return 'Time to move', 'Stand, stretch, walk, or drink water'
end

local function focusRemainingText(remaining)
  local thai = reminderConfig.language ~= 'en'
  if remaining >= 3600 then
    local hours = math.floor(remaining / 3600)
    local minutes = math.floor((remaining % 3600) / 60)
    if thai then return string.format('FOCUS %dชม. %02dน.', hours, minutes) end
    return string.format('FOCUS %dh %02dm', hours, minutes)
  end
  local minutes = math.max(1, math.ceil(remaining / 60))
  if thai then return string.format('FOCUS %d นาที', minutes) end
  return string.format('FOCUS %d min', minutes)
end

local function renderReminder(now)
  if not reminderEngine or not reminderState or not reminderConfig.enabled then
    if lastReminderMode ~= 'off' then
      SKIN:Bang('!HideMeterGroup', 'Reminder')
      SKIN:Bang('!HideMeterGroup', 'ReminderFocus')
      SKIN:Bang('!Redraw')
      lastReminderMode = 'off'
    end
    return
  end

  local mode = reminderState.activeType or ''
  if mode == 'eye' or mode == 'stretch' then
    local title, body = reminderCopy(mode)
    local actionText = reminderConfig.language == 'en' and 'DONE' or 'เสร็จแล้ว'
    local snoozeText = reminderConfig.language == 'en' and '+5 MIN' or 'เลื่อน 5น.'
    SKIN:Bang('!SetOption', 'MeterReminderTitle', 'Text', title)
    SKIN:Bang('!SetOption', 'MeterReminderBody', 'Text', body)
    SKIN:Bang('!SetOption', 'MeterReminderDone', 'Text', actionText)
    SKIN:Bang('!SetOption', 'MeterReminderSnooze', 'Text', snoozeText)
    if mode == 'eye' then
      local remaining = math.max(0, reminderState.activeUntil - now)
      local countdown = reminderConfig.language == 'en' and string.format('%d sec', remaining) or string.format('%d วิ', remaining)
      SKIN:Bang('!SetOption', 'MeterReminderCountdown', 'Text', countdown)
    else
      SKIN:Bang('!SetOption', 'MeterReminderCountdown', 'Text', '')
    end
    SKIN:Bang('!HideMeterGroup', 'ReminderFocus')
    SKIN:Bang('!ShowMeterGroup', 'Reminder')
    SKIN:Bang('!UpdateMeterGroup', 'Reminder')
    lastReminderMode = mode
  elseif reminderState.focusUntil > now then
    SKIN:Bang('!HideMeterGroup', 'Reminder')
    SKIN:Bang('!SetOption', 'MeterReminderFocus', 'Text', focusRemainingText(reminderState.focusUntil - now))
    SKIN:Bang('!ShowMeterGroup', 'ReminderFocus')
    SKIN:Bang('!UpdateMeterGroup', 'ReminderFocus')
    lastReminderMode = 'focus'
  elseif lastReminderMode ~= 'idle' then
    SKIN:Bang('!HideMeterGroup', 'Reminder')
    SKIN:Bang('!HideMeterGroup', 'ReminderFocus')
    lastReminderMode = 'idle'
  end
  SKIN:Bang('!Redraw')
end

local function loadReminder(now)
  local enginePath = SKIN:ReplaceVariables('#@#reminder-engine.lua')
  local ok, loaded = pcall(dofile, enginePath)
  if not ok or type(loaded) ~= 'table' then
    SKIN:Bang('!Log', 'ClaudeUsage reminder engine could not load.', 'Error')
    return
  end
  reminderEngine = loaded
  reminderConfig = {
    enabled = settingNumber('BreakRemindersEnabled', 1, 0) == 1,
    eyeIntervalSeconds = settingNumber('EyeIntervalMinutes', 20, 1) * 60,
    eyeBreakSeconds = settingNumber('EyeBreakSeconds', 20, 1),
    stretchIntervalSeconds = settingNumber('StretchIntervalMinutes', 60, 1) * 60,
    maxOverdueSeconds = 300,
    language = SKIN:ReplaceVariables('#ReminderLanguage#'),
    focusDurationMinutes = settingNumber('FocusDurationMinutes', 60, -1)
  }
  if reminderConfig.language ~= 'en' then reminderConfig.language = 'th' end
  reminderStatePath = SKIN:ReplaceVariables('#@#reminder-state.inc')
  reminderState = reminderEngine.parse(readFile(reminderStatePath), reminderConfig, now)
  lastReminderSecond = now
  lastReminderSaveAt = now
  lastReminderMode = ''
  renderReminder(now)
  saveReminderState(true)
end

local function updateReminder(now)
  if not reminderEngine or not reminderState or now == lastReminderSecond then return end
  lastReminderSecond = now
  local previousMode = reminderState.activeType or ''
  local previousFocus = reminderState.focusUntil or 0
  reminderState = reminderEngine.update(reminderConfig, reminderState, now)
  renderReminder(now)
  if previousMode ~= reminderState.activeType or previousFocus ~= reminderState.focusUntil then
    saveReminderState(true)
  else
    saveReminderState(false)
  end
end

local function focusDurationSeconds(now)
  if reminderConfig.focusDurationMinutes >= 0 then
    return reminderConfig.focusDurationMinutes * 60
  end
  local tomorrow = os.date('*t', now)
  tomorrow.day = tomorrow.day + 1
  tomorrow.hour = 8
  tomorrow.min = 0
  tomorrow.sec = 0
  tomorrow.isdst = nil
  return math.max(60, os.time(tomorrow) - now)
end

local function reminderAction(name, seconds)
  if not reminderEngine or not reminderState then return end
  local now = os.time()
  reminderState = reminderEngine.action(reminderConfig, reminderState, now, name, seconds or 0)
  renderReminder(now)
  saveReminderState(true)
end

function CompleteReminder()
  reminderAction('done', 0)
end

function SnoozeReminder()
  reminderAction('snooze', 300)
end

function StartReminderFocus()
  if not reminderConfig then return end
  reminderAction('focus', focusDurationSeconds(os.time()))
end

function CancelReminderFocus()
  reminderAction('cancel_focus', 0)
end

function Initialize()
  animationDelay = tonumber(SKIN:ReplaceVariables('#AnimationDelay#')) or 500
  if animationDelay < 100 then animationDelay = 100 end
  refreshSeconds = tonumber(SKIN:ReplaceVariables('#UsageRefreshSeconds#')) or 30
  if refreshSeconds < 30 then refreshSeconds = 30 end
  nextFetch = os.time() + refreshSeconds
  lastCountdown = -1
  storyFrame = 0
  storyFrameTick = 0
  currentStoryImage = ''
  applyStoryFrame()
  updateCountdown()
  loadReminder(os.time())
  runUpdate()
end

function RefreshUsage()
  nextFetch = os.time() + refreshSeconds
  lastCountdown = -1
  updateCountdown()
  runUpdate()
end

function Update()
  local now = os.time()
  updateReminder(now)

  local reminderActive = reminderState and reminderState.activeType and reminderState.activeType ~= ''
  if not reminderActive then
    animationElapsed = animationElapsed + 100
    if animationElapsed >= animationDelay then
      animationElapsed = animationElapsed - animationDelay
      storyFrameTick = storyFrameTick + 1
      if storyFrameTick >= holdTicksForFrame(storyFrame) then
        storyFrameTick = 0
        storyFrame = (storyFrame + 1) % totalStoryFrames
        applyStoryFrame()
      end
    end
  end

  tick = tick + 1
  if tick % 10 == 0 then loadUsage() end
  if now >= nextFetch then
    nextFetch = now + refreshSeconds
    lastCountdown = -1
    runUpdate()
  end
  updateCountdown()
  return 0
end
