local windowExp
local ExpPanel
local lblSession
local lblExpH
local lblExpGained
local lblExpToLvl
local lblTimeToLevel
local lblExpBonus

-- local opcode = 22

-- ExpBonus: % total de bonus de experiencia, enviado pelo servidor
-- (data/lib/custom/exp_bonus.lua + data/scripts/customs/exp_bonus_opcode.lua). JSON {action, data}.
local EXPBONUS_OPCODE = 114

-- submenu do ExpBonus (fonte de cada bonus): clique em ExpBonus abre/fecha
local expBonusDetails
local HEIGHT_COLLAPSED = 177      -- altura da janela (analyserexp.otui)
local DETAILS_HEIGHT = 128        -- painel expBonusDetails (126) + margin-top (2)
local DETAILS_SETTING = 'analyserexp_bonusDetails'

local expSpeedEvent, expSessionEvent
local EXPSESSION = 0
local EXPGAINED = 0


function init()	
  connect(g_game, {
    onGameStart = refresh,
    onGameEnd = offline,
  })

  connect(LocalPlayer, {
    onExperienceChange = onExperienceChange,
    onLevelChange = onLevelChange,
  })
  
  -- ProtocolGame.registerExtendedOpcode(opcode, getAnalyser)
  ProtocolGame.registerExtendedOpcode(EXPBONUS_OPCODE, onExpBonusOpcode)
  
  windowExp = g_ui.loadUI('analyserexp', modules.game_interface.getRightPanel()) 
  windowExp:disableResize()

  -- buttonExp = modules.client_topmenu.addRightGameToggleButton('expAnalyserButton', tr('Experience Analyzer (Ctrl+X)'), '/images/topbuttons/analyzers', toggle, true, 2, tr('Experience Analyzer'))
  -- buttonExp:setWidth(96)
  -- windowExp.topButton = buttonExp


  ExpPanel        = windowExp:recursiveGetChildById('expPanel')
  lblSession      = ExpPanel:getChildById('lblSession')
  lblExpH         = ExpPanel:getChildById('lblExpH')
  lblExpGained    = ExpPanel:getChildById('lblExpGained')
  lblExpToLvl     = ExpPanel:getChildById('lblExpToLvl')
  lblTimeToLevel  = ExpPanel:getChildById('lblTimeToLevel')
  lblExpBonus     = ExpPanel:getChildById('lblExpBonus')
  expBonusDetails = ExpPanel:getChildById('expBonusDetails')
  setExpBonus(nil)

  refresh()
  g_keyboard.bindKeyPress('Ctrl+X', toggle)
  
end

function terminate()

  disconnect(g_game, {
    onGameStart = refresh,
    onGameEnd = offline,
  })
  
  disconnect(LocalPlayer, {
    onExperienceChange = onExperienceChange,
    onLevelChange = onLevelChange,
  })
  
  -- ProtocolGame.unregisterExtendedOpcode(opcode)
  ProtocolGame.unregisterExtendedOpcode(EXPBONUS_OPCODE, onExpBonusOpcode)
  
  offline()
  windowExp:destroy()
  g_keyboard.unbindKeyPress('Ctrl+X')
end

function toggle()
    if windowExp:isVisible() then
        windowExp:close()
    else
        windowExp:open()
    end
end


function refresh()
  windowExp:setup()
  setExpBonusDetailsVisible(g_settings.getBoolean(DETAILS_SETTING, true))
  local player = g_game.getLocalPlayer()
  if not player then return end 
  if expSpeedEvent then expSpeedEvent:cancel() end
  expSpeedEvent = cycleEvent(checkExpSpeed, 30*1000)
  
  if expSessionEvent then expSessionEvent:cancel() end
  expSessionEvent = cycleEvent(refreshSession, 1000)

  resetExpPanel()
  onExperienceChange(player, player:getExperience())
  requestExpBonus()
end

function offline()
  resetExpPanel()
  setExpBonus(nil)
end

-- ExpBonus ------------------------------------------------------------------

function requestExpBonus()
  local protocolGame = g_game.getProtocolGame()
  if protocolGame then
    protocolGame:sendExtendedOpcode(EXPBONUS_OPCODE, json.encode({ action = "request" }))
  end
end

function onExpBonusOpcode(protocol, code, buffer)
  local ok, payload = pcall(function() return json.decode(buffer) end)
  if not ok or type(payload) ~= 'table' or payload.action ~= 'bonus' or type(payload.data) ~= 'table' then
    return
  end
  setExpBonus(payload.data)
end

-- ate 2 casas (o Codex da valores como 0,2%), sem zeros sobrando: 1.50 -> 1.5, 2.00 -> 2
local function formatPercent(value)
  local text = string.format('%.2f', value):gsub('0+$', ''):gsub('%.$', '')
  return text == '-0' and '0' or text
end

local function signedPercent(value)
  value = tonumber(value) or 0
  if value > 0 then
    return '+' .. formatPercent(value) .. '%'
  end
  return formatPercent(value) .. '%'
end

local function percentColor(value)
  value = tonumber(value) or 0
  if value > 0 then
    return '#00DC50'
  elseif value < 0 then
    return '#E05050'
  end
  return '#AFAFAF'
end

-- fontes do bonus: id da linha no submenu -> campo enviado pelo servidor
local BONUS_ROWS = {
  { id = 'bonusStamina', field = 'stamina' },
  { id = 'bonusPotion',  field = 'potion' },
  { id = 'bonusClan',    field = 'clan' },
  { id = 'bonusRing',    field = 'ring' },
  { id = 'bonusRarity',  field = 'rarity' },
  { id = 'bonusCast',    field = 'cast' },
  { id = 'bonusCodex',   field = 'codex' },
}

function toggleExpBonusDetails()
  if not expBonusDetails then return end
  setExpBonusDetailsVisible(not expBonusDetails:isVisible())
end

function setExpBonusDetailsVisible(visible)
  if not expBonusDetails or not lblExpBonus then return end
  g_settings.set(DETAILS_SETTING, visible)
  expBonusDetails:setVisible(visible)
  lblExpBonus:setText((visible and '- ' or '+ ') .. 'ExpBonus')

  local height = HEIGHT_COLLAPSED + (visible and DETAILS_HEIGHT or 0)
  if windowExp:isOn() then
    -- janela minimizada: aplica a altura quando ela for maximizada
    windowExp.maximizedHeight = height
  else
    windowExp:setHeight(height)
  end
end

function setExpBonus(data)
  -- XP Gain Rate da janela de skills usa o mesmo dado (o opcode 114 so pode ter um dono)
  if modules.game_skills and modules.game_skills.setXpGainRate then
    modules.game_skills.setXpGainRate(data)
  end
  if not lblExpBonus then return end
  local value = lblExpBonus:getChildById('value')

  if not data then
    value:setText('-')
    value:setColor('#F0C850')
    lblExpBonus:setTooltip(tr('Bonus de experiencia total no momento. Clique para ver a fonte de cada bonus.'))
    if expBonusDetails then
      for _, row in ipairs(BONUS_ROWS) do
        local rowValue = expBonusDetails:getChildById(row.id):getChildById('value')
        rowValue:setText('-')
        rowValue:setColor('#AFAFAF')
      end
      local stageValue = expBonusDetails:getChildById('bonusStage'):getChildById('value')
      stageValue:setText('-')
      stageValue:setColor('#AFAFAF')
    end
    return
  end

  local total = tonumber(data.total) or 0
  value:setText(signedPercent(total))
  value:setColor(percentColor(total))
  lblExpBonus:setTooltip(tr('Bonus de experiencia total no momento (sem o stage). Clique para abrir/fechar a fonte de cada bonus.'))

  if expBonusDetails then
    for _, row in ipairs(BONUS_ROWS) do
      local rowValue = expBonusDetails:getChildById(row.id):getChildById('value')
      rowValue:setText(signedPercent(data[row.field]))
      rowValue:setColor(percentColor(data[row.field]))
    end
    -- stage do level: multiplicador base, nao entra no total
    local stageValue = expBonusDetails:getChildById('bonusStage'):getChildById('value')
    stageValue:setText('x' .. tostring(data.stage or 1))
    stageValue:setColor('#F0C850')
  end
end

function resetExpPanel(restart)
  if expSpeedEvent then expSpeedEvent:cancel() expSpeedEvent = nil end
  if expSessionEvent then expSessionEvent:cancel() expSessionEvent = nil end
  lblSession:getChildById('value'):setText("00:00:00")
  lblExpGained:getChildById('value'):setText(0)
  lblExpToLvl:getChildById('value'):setText(0)
  lblExpH:getChildById('value'):setText(0)
  lblTimeToLevel:getChildById('value'):setText("00:00:00")
  EXPSESSION = 0
  EXPGAINED = 0
  local player = g_game.getLocalPlayer()
  if player then
    player.analyserLastExps = nil
    player.analyserExpSpeed = nil
  end
end

function refreshSession()
  local player = g_game.getLocalPlayer()
  if not player then return offline() end
  EXPSESSION = EXPSESSION + 1
  local sT = convertSeconds(EXPSESSION)
  lblSession:getChildById('value'):setText((sT.hours < 10 and "0"..sT.hours or sT.hours)..":"..(sT.minutes < 10 and "0"..sT.minutes or sT.minutes)..":"..(sT.seconds < 10 and "0"..sT.seconds or sT.seconds))
end


function checkExpSpeed()
  local player = g_game.getLocalPlayer()
  if not player then return end

  local currentExp = player:getExperience()
  local currentTime = g_clock.seconds()
  if player.analyserLastExps ~= nil then
    player.analyserExpSpeed = (currentExp - player.analyserLastExps[1][1])/(currentTime - player.analyserLastExps[1][2])
    onLevelChange(player, player:getLevel(), player:getLevelPercent())
  else
    player.analyserLastExps = {}
  end
  table.insert(player.analyserLastExps, {currentExp, currentTime})
  if #player.analyserLastExps > 30 then
    table.remove(player.analyserLastExps, 1)
  end
end

function onExperienceChange(localPlayer, value, oldValue)
  if not expSpeedEvent then expSpeedEvent = cycleEvent(checkExpSpeed, 30*1000) end
  if not expSessionEvent then expSessionEvent = cycleEvent(refreshSession, 1000) end
  if (oldValue and oldValue > 0) then
    EXPGAINED = EXPGAINED + (value - oldValue)
  end
  lblExpGained:getChildById('value'):setText(formatNumbers(EXPGAINED))
end

function onLevelChange(localPlayer, value, percent)
  lblExpToLvl:getChildById('value'):setText(formatNumbers(expToAdvance(localPlayer:getLevel(), localPlayer:getExperience())))

  if localPlayer.analyserExpSpeed ~= nil then
    local expPerHour = math.floor(localPlayer.analyserExpSpeed * 3600)
    if expPerHour > 0 then
      local nextLevelExp = expForLevel(localPlayer:getLevel()+1)
      local hoursLeft = (nextLevelExp - localPlayer:getExperience()) / expPerHour
      local minutesLeft = math.floor((hoursLeft - math.floor(hoursLeft))*60)
      hoursLeft = math.floor(hoursLeft)
      lblExpH:getChildById('value'):setText(formatNumbers(expPerHour))
      lblTimeToLevel:getChildById('value'):setText((hoursLeft < 10 and "0"..hoursLeft or hoursLeft)..":"..(minutesLeft < 10 and "0"..minutesLeft or minutesLeft))
    end
  end
end

function expForLevel(level)
  return math.floor((50*level*level*level)/3 - 100*level*level + (850*level)/3 - 200)
end

function expToAdvance(currentLevel, currentExp)
  return expForLevel(currentLevel+1) - currentExp
end

function formatNumbers(number)
  local ret = number
  while true do  
    ret, k = string.gsub(ret, "^(-?%d+)(%d%d%d)", '%1,%2')
    if k == 0 then
      break
    end
  end
  return ret
end

function convertSeconds(seconds)
  local hours = 0
  local minutes = 0
  repeat
    if seconds >= 60 then
	  minutes = minutes + 1; seconds = seconds - 60
	elseif minutes >= 60 then
	  hours = hours + 1; minutes = minutes - 60
	end
  until seconds < 60 and minutes < 60
  return {hours = hours, seconds = seconds, minutes = minutes}
end

-- function getAnalyser(protocol, opcode, buffer)
  -- if not g_game.getLocalPlayer() then return end
  -- print('teste')
  -- modules.game_analyserloot.getAnalyser(protocol, opcode, buffer)
-- end