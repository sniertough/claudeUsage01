local M = {}

local numericKeys = {
  nextEyeAt = true,
  nextStretchAt = true,
  focusUntil = true,
  activeUntil = true,
  lastSeenAt = true
}

local function number(value, fallback)
  local result = tonumber(value)
  if result == nil then return fallback end
  return math.floor(result)
end

local function configNumber(config, key, fallback, minimum)
  return math.max(minimum, number(config[key], fallback))
end

local function clearActive(state)
  state.activeType = ''
  state.activeUntil = 0
end

local function resetSchedule(config, state, now)
  state.nextEyeAt = now + configNumber(config, 'eyeIntervalSeconds', 1200, 1)
  state.nextStretchAt = now + configNumber(config, 'stretchIntervalSeconds', 3600, 1)
  state.focusUntil = 0
  clearActive(state)
end

local function normalize(config, state, now)
  state = state or {}
  state.nextEyeAt = number(state.nextEyeAt, 0)
  state.nextStretchAt = number(state.nextStretchAt, 0)
  state.focusUntil = number(state.focusUntil, 0)
  state.activeUntil = number(state.activeUntil, 0)
  state.lastSeenAt = number(state.lastSeenAt, now)
  if state.activeType ~= 'eye' and state.activeType ~= 'stretch' then state.activeType = '' end
  if state.nextEyeAt <= 0 then
    state.nextEyeAt = now + configNumber(config, 'eyeIntervalSeconds', 1200, 1)
  end
  if state.nextStretchAt <= 0 then
    state.nextStretchAt = now + configNumber(config, 'stretchIntervalSeconds', 3600, 1)
  end
  return state
end

function M.new_state(config, now)
  now = number(now, os.time())
  local state = { lastSeenAt = now }
  resetSchedule(config, state, now)
  state.lastSeenAt = now
  return state
end

function M.parse(text, config, now)
  now = number(now, os.time())
  local state = {}
  for line in string.gmatch(text or '', '[^\r\n]+') do
    local key, value = string.match(line, '^([%w_]+)=(.*)$')
    if key and numericKeys[key] then
      state[key] = number(value, 0)
    elseif key == 'activeType' then
      state.activeType = value
    end
  end
  return normalize(config, state, now)
end

function M.serialize(state)
  return table.concat({
    'version=1',
    'nextEyeAt=' .. number(state.nextEyeAt, 0),
    'nextStretchAt=' .. number(state.nextStretchAt, 0),
    'focusUntil=' .. number(state.focusUntil, 0),
    'activeType=' .. (state.activeType or ''),
    'activeUntil=' .. number(state.activeUntil, 0),
    'lastSeenAt=' .. number(state.lastSeenAt, 0),
    ''
  }, '\n')
end

function M.action(config, state, now, name, seconds)
  now = number(now, os.time())
  state = normalize(config, state, now)
  seconds = math.max(0, number(seconds, 0))

  if name == 'done' then
    if state.activeType == 'eye' then
      state.nextEyeAt = now + configNumber(config, 'eyeIntervalSeconds', 1200, 1)
    elseif state.activeType == 'stretch' then
      state.nextStretchAt = now + configNumber(config, 'stretchIntervalSeconds', 3600, 1)
      if state.nextEyeAt <= now then
        state.nextEyeAt = now + configNumber(config, 'eyeIntervalSeconds', 1200, 1)
      end
    end
    clearActive(state)
  elseif name == 'snooze' then
    local deadline = now + math.max(1, seconds)
    if state.activeType == 'eye' then
      state.nextEyeAt = deadline
    elseif state.activeType == 'stretch' then
      state.nextStretchAt = deadline
      if state.nextEyeAt <= now then state.nextEyeAt = deadline end
    end
    clearActive(state)
  elseif name == 'focus' then
    local duration = math.max(1, seconds)
    state.focusUntil = now + duration
    state.nextEyeAt = state.focusUntil + configNumber(config, 'eyeIntervalSeconds', 1200, 1)
    state.nextStretchAt = state.focusUntil + configNumber(config, 'stretchIntervalSeconds', 3600, 1)
    clearActive(state)
  elseif name == 'cancel_focus' then
    resetSchedule(config, state, now)
  elseif name == 'away' then
    clearActive(state)
  elseif name == 'return' then
    local scheduleFrom = math.max(now, state.focusUntil)
    state.nextEyeAt = scheduleFrom + configNumber(config, 'eyeIntervalSeconds', 1200, 1)
    state.nextStretchAt = scheduleFrom + configNumber(config, 'stretchIntervalSeconds', 3600, 1)
    clearActive(state)
  end

  state.lastSeenAt = now
  return state
end

function M.update(config, state, now)
  now = number(now, os.time())
  state = normalize(config, state, now)

  local maxOverdue = configNumber(config, 'maxOverdueSeconds', 300, 1)
  if state.lastSeenAt > 0 and now - state.lastSeenAt > maxOverdue then
    if state.focusUntil > now then
      clearActive(state)
      state.nextEyeAt = state.focusUntil + configNumber(config, 'eyeIntervalSeconds', 1200, 1)
      state.nextStretchAt = state.focusUntil + configNumber(config, 'stretchIntervalSeconds', 3600, 1)
    else
      resetSchedule(config, state, now)
    end
    state.lastSeenAt = now
    return state
  end

  if config.enabled == false or number(config.enabled, 1) == 0 then
    clearActive(state)
    state.lastSeenAt = now
    return state
  end

  if state.focusUntil > now then
    clearActive(state)
    state.lastSeenAt = now
    return state
  elseif state.focusUntil > 0 then
    state.focusUntil = 0
  end

  if state.activeType == 'eye' and now >= state.activeUntil then
    state = M.action(config, state, now, 'done', 0)
  elseif state.activeType == 'stretch' then
    state.lastSeenAt = now
    return state
  end

  if state.activeType == '' then
    if now >= state.nextStretchAt then
      state.activeType = 'stretch'
      state.activeUntil = 0
    elseif now >= state.nextEyeAt then
      state.activeType = 'eye'
      state.activeUntil = now + configNumber(config, 'eyeBreakSeconds', 20, 1)
    end
  end

  state.lastSeenAt = now
  return state
end

return M
