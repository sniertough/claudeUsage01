local tick = 0
local nextFetch = 0
local animationDelay = 500
local animationElapsed = 0
local refreshSeconds = 30
local lastCountdown = -1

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
    storyFrameTick = storyFrameTick + 1
    if storyFrameTick >= holdTicksForFrame(storyFrame) then
      storyFrameTick = 0
      storyFrame = (storyFrame + 1) % totalStoryFrames
      applyStoryFrame()
    end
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
