local frame = 0
local tick = 0
local nextFetch = 0
local framePositions = { 0, 271, 543, 814, 1086, 1357, 1629, 1900 }
local imageWidth = 271
local cropY = 120
local cropHeight = 480
local animationDelay = 250
local animationElapsed = 0
local refreshSeconds = 30
local lastCountdown = -1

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

function Initialize()
  animationDelay = tonumber(SKIN:ReplaceVariables('#AnimationDelay#')) or 250
  if animationDelay < 100 then animationDelay = 100 end
  refreshSeconds = tonumber(SKIN:ReplaceVariables('#UsageRefreshSeconds#')) or 30
  if refreshSeconds < 30 then refreshSeconds = 30 end
  nextFetch = os.time() + refreshSeconds
  lastCountdown = -1
  updateCountdown()
  runUpdate()
end

function RefreshUsage()
  nextFetch = os.time() + refreshSeconds
  lastCountdown = -1
  updateCountdown()
  runUpdate()
end

function Update()
  animationElapsed = animationElapsed + 100
  if animationElapsed >= animationDelay then
    animationElapsed = animationElapsed - animationDelay
    frame = (frame + 1) % 8
    local cropX = framePositions[frame + 1]
    SKIN:Bang('!SetOption', 'MeterMascot', 'ImageCrop', string.format('%d,%d,%d,%d', cropX, cropY, imageWidth, cropHeight))
    SKIN:Bang('!UpdateMeter', 'MeterMascot')
  end

  tick = tick + 1
  if tick % 10 == 0 then loadUsage() end
  if os.time() >= nextFetch then
    nextFetch = os.time() + refreshSeconds
    lastCountdown = -1
    runUpdate()
  end
  updateCountdown()
  return 0
end
