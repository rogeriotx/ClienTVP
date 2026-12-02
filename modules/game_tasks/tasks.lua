local OPCODE = 92

local openTasksButton = nil
local trackerButton = nil
local trackerWindow = nil
local tasksWindow = nil

local jsonData = ""
local config = {}
local tasks = {}
local activeTasks = {}
local playerLevel = 0

local RewardType = {
  Points = 1,
  Ranking = 2,
  Experience = 3,
  Gold = 4,
  Item = 5,
  Storage = 6,
  Teleport = 7,
}

function init()
  connect(g_game, {
    onGameStart = create,
    onGameEnd = destroy
  })

  ProtocolGame.registerExtendedOpcode(OPCODE, onExtendedOpcode)

  if g_game.isOnline() then
    create()
  end
end

function terminate()
  disconnect(g_game, {
    onGameStart = create,
    onGameEnd = destroy
  })

  ProtocolGame.unregisterExtendedOpcode(OPCODE, onExtendedOpcode)

  destroy()
end

function create()
  if tasksWindow then
    return
  end

  -- pbOT/TVP: botoes ficam no sidemenu (fallback: topmenu)
  local side = modules.game_sidemenu
  openTasksButton = side and side.getTasksButton and side.getTasksButton()
    or modules.client_topmenu.addLeftGameToggleButton("openTasksButton", tr("Open Tasks Panel"), "/images/topbuttons/ancestraltask", toggleTasksPanel)
  trackerButton = side and side.getTasksTrackerButton and side.getTasksTrackerButton()
    or modules.client_topmenu.addLeftGameToggleButton("trackerButton", tr("Tasks Tracker"), "/images/topbuttons/ancestraltasktracker", toggleTracker)

  trackerWindow = g_ui.loadUI("tasks_tracker", modules.game_interface.getRightPanel())
  trackerWindow.miniwindowScrollBar:mergeStyle({["$!on"] = {}})
  trackerWindow:setContentMinimumHeight(120)
  trackerWindow:setup()

  tasksWindow = g_ui.displayUI("tasks")
  tasksWindow:hide()
  tasksWindow.info.kills.bar.scroll.onValueChange = onKillsValueChange
  tasksWindow.tasksList.onChildFocusChange = onTaskSelected

  openTasksButton:setOn(false)
  -- estado real do tracker (&save/&autoOpen decidem se ele abre)
  trackerButton:setOn(trackerWindow:isVisible())

  -- O servidor nao envia nada no onLogin (e a reconexao nem passa por ele):
  -- o cliente pede tudo aqui, no onGameStart ou ao recarregar o modulo.
  requestTasksData()
end

function destroy()
  -- botoes pertencem ao sidemenu: so desliga
  if trackerButton then trackerButton:setOn(false) end
  if openTasksButton then openTasksButton:setOn(false) end
  trackerButton = nil
  openTasksButton = nil

  if trackerWindow then
    trackerWindow:destroy()
    trackerWindow = nil
  end
  if tasksWindow then
    tasksWindow:destroy()
    tasksWindow = nil
  end

  config = {}
  tasks = {}
  activeTasks = {}
  playerLevel = 0
  jsonData = ""
end

function requestTasksData()
  local protocolGame = g_game.getProtocolGame()
  if protocolGame then
    protocolGame:sendExtendedOpcode(OPCODE, json.encode({action = "refresh"}))
  end
end

local function sendAction(action, data)
  local protocolGame = g_game.getProtocolGame()
  if protocolGame then
    protocolGame:sendExtendedOpcode(OPCODE, json.encode({action = action, data = data}))
  end
end

-- ===================== recepcao =====================

function onExtendedOpcode(protocol, code, buffer)
  local char = buffer:sub(1, 1)

  -- JSON grande chega em pedacos: S (inicio), P (meio), E (fim)
  if char == "S" then
    jsonData = buffer:sub(2) -- descarta sobra de um envio interrompido
    return
  elseif char == "P" then
    jsonData = jsonData .. buffer:sub(2)
    return
  elseif char == "E" then
    buffer = jsonData .. buffer:sub(2)
    jsonData = ""
  end

  local ok, json_data = pcall(json.decode, buffer)
  if not ok or type(json_data) ~= "table" then
    g_logger.error("[Tasks] JSON error: " .. tostring(json_data) .. " (" .. #buffer .. " bytes)")
    return
  end

  if not tasksWindow then
    if not g_game.isOnline() then
      return
    end
    create()
  end

  local action = json_data.action
  local data = json_data.data

  if action == "config" then
    onTasksConfig(data)
  elseif action == "tasks" then
    onTasksList(data)
  elseif action == "active" then
    onTasksActive(data)
  elseif action == "update" then
    onTaskUpdate(data)
  elseif action == "points" then
    onTasksPoints(data)
  elseif action == "ranking" then
    onTasksRanking(data)
  elseif action == "open" then
    show()
  elseif action == "close" then
    hide()
  end
end

local function isRecommended(task, level)
  local range = config.range or 0
  return task.lvl ~= nil and task.lvl >= level - range and task.lvl <= level + range
end

local function updateRecommended()
  local player = g_game.getLocalPlayer()
  if not player then
    return
  end
  local level = player:getLevel()
  for _, child in ipairs(tasksWindow.tasksList:getChildren()) do
    local task = tasks[tonumber(child:getId())]
    child.info.bonus:setVisible(task ~= nil and isRecommended(task, level))
  end
  playerLevel = level
end

function onTasksConfig(data)
  if type(data) ~= "table" or not data.kills then
    return
  end
  config = data

  local bar = tasksWindow.info.kills.bar
  bar.min:setText(config.kills.Min)
  bar.max:setText(config.kills.Max)
  bar.scroll:setRange(config.kills.Min, config.kills.Max)
  bar.scroll:setValue(config.kills.Min)
  bar.value:setText(config.kills.Min)
  if next(tasks) then
    updateRecommended()
  end
end

function onTasksList(data)
  if type(data) ~= "table" then
    return
  end

  local list = tasksWindow.tasksList
  local focused = list:getFocusedChild()
  local focusedId = focused and focused:getId()

  -- lista chega mais de uma vez (login + refresh): recria do zero.
  -- O estado de conclusao volta em seguida pelo "active"/"update".
  list.onChildFocusChange = nil
  list:destroyChildren()
  tasks = data

  for taskId, task in ipairs(data) do
    local widget = g_ui.createWidget("TaskMenuEntry", list)
    widget:setId(taskId)

    if task.outfits and task.outfits[1] then
      widget.preview:setOutfit(task.outfits[1])
      widget.preview:setCenter(true)
    end

    widget.info.title:setText(task.name or "?")
    widget.info.level:setText("Level " .. (task.lvl or 0))
  end
  updateRecommended()

  list.onChildFocusChange = onTaskSelected
  local toFocus = (focusedId and list:getChildById(focusedId)) or list:getChildByIndex(1)
  if toFocus then
    list:focusChild(toFocus, KeyboardFocusReason)
  end
  onTaskSelected(list, toFocus)

  -- reaplica o filtro de busca, se houver
  applySearch()
end

-- ===================== tracker =====================

local function setBarPercent(widget, percent)
  if not widget then
    return
  end
  if percent ~= percent then -- NaN
    percent = 0
  end
  percent = math.max(0, math.min(100, percent))

  if percent > 92 then
    widget.killsBar:setBackgroundColor("#00BC00")
  elseif percent > 60 then
    widget.killsBar:setBackgroundColor("#50A150")
  elseif percent > 30 then
    widget.killsBar:setBackgroundColor("#A1A100")
  elseif percent > 8 then
    widget.killsBar:setBackgroundColor("#BF0A0A")
  elseif percent > 3 then
    widget.killsBar:setBackgroundColor("#910F0F")
  else
    widget.killsBar:setBackgroundColor("#850C0C")
  end
  widget.killsBar:setPercent(percent)
end

local function getTrackerWidget(taskId)
  return trackerWindow.contentsPanel.trackerPanel:getChildById(tostring(taskId))
end

local function getOrCreateTrackerWidget(taskId)
  local widget = getTrackerWidget(taskId)
  if widget then
    return widget
  end

  widget = g_ui.createWidget("TrackerButton", trackerWindow.contentsPanel.trackerPanel)
  widget:setId(taskId)
  widget.onMouseRelease = onTrackerClick

  local task = tasks[taskId]
  if task then
    if task.outfits and task.outfits[1] then
      widget.creature:setOutfit(task.outfits[1])
      widget.creature:setCenter(true)
    end
    local name = task.name or "?"
    if name:len() > 12 then
      name = name:sub(1, 9) .. "..."
    end
    widget.label:setText(name)
  end
  return widget
end

local function setTrackerCompleted(widget)
  setBarPercent(widget, 100)
  widget.kills:setText("Complete")
end

local function setTrackerProgress(widget, kills, required)
  kills = tonumber(kills) or 0
  required = tonumber(required) or 0
  widget.kills:setText(kills .. "/" .. required)
  setBarPercent(widget, required > 0 and kills * 100 / required or 0)
end

local function setCompleted(taskId, completed)
  if tasks[taskId] then
    tasks[taskId].isCompleted = completed
  end
end

function onTasksActive(data)
  if type(data) ~= "table" then
    return
  end

  -- lista completa das ativas: recria o tracker do zero
  trackerWindow.contentsPanel.trackerPanel:destroyChildren()
  activeTasks = {}
  for _, task in pairs(tasks) do
    task.isCompleted = false
  end

  for _, active in ipairs(data) do
    local taskId = active.taskId
    if taskId and tasks[taskId] then
      local widget = getOrCreateTrackerWidget(taskId)
      activeTasks[taskId] = true
      -- servidor zera os storages ao concluir: required 0 = concluida
      if (tonumber(active.required) or 0) <= 0 then
        setCompleted(taskId, true)
        setTrackerCompleted(widget)
      else
        setTrackerProgress(widget, active.kills, active.required)
      end
    end
  end

  refreshSelectedButtons()
end

function onTaskUpdate(data)
  if type(data) ~= "table" or not data.taskId then
    return
  end
  local taskId = data.taskId

  if data.status == 1 then -- em progresso
    local widget = getOrCreateTrackerWidget(taskId)
    activeTasks[taskId] = true
    setCompleted(taskId, false)
    setTrackerProgress(widget, data.kills, data.required)
  elseif data.status == 2 then -- abandonada ou recompensa coletada
    activeTasks[taskId] = nil
    setCompleted(taskId, false)
    local widget = getTrackerWidget(taskId)
    if widget then
      widget:destroy()
    end
  elseif data.status == 3 then -- concluida, aguardando coleta
    local widget = getOrCreateTrackerWidget(taskId)
    activeTasks[taskId] = true
    setCompleted(taskId, true)
    setTrackerCompleted(widget)
  end

  refreshSelectedButtons()
end

function onTasksPoints(points)
  tasksWindow.points:setText("Current Ancestral Tasks Points: " .. tostring(points or 0))
end

function onTasksRanking(data)
  -- servidor manda rank nil quando o player tem 0 pontos de ranking
  local rank = type(data) == "table" and data.rank or nil
  tasksWindow.ranking:setText("Current Ancestral Ranking: " .. tostring(rank or "None"))
end

function onTrackerClick(widget, mousePosition, mouseButton)
  if mouseButton ~= MouseRightButton and mouseButton ~= MouseLeftButton then
    return false
  end

  local taskId = tonumber(widget:getId())
  local task = tasks[taskId]
  local menu = g_ui.createWidget("PopupMenu")
  menu:setGameMenu(true)

  if task and task.isCompleted then
    menu:addOption("Collect Reward", function() collectReward(taskId) end)
  else
    menu:addOption("Abandon this task", function() cancel(taskId) end)
  end

  menu:display(mousePosition)
  return true
end

-- ===================== janela =====================

local function getFocusedTaskId()
  if not tasksWindow then
    return nil
  end
  local focused = tasksWindow.tasksList:getFocusedChild()
  return focused and tonumber(focused:getId())
end

function refreshSelectedButtons()
  if not tasksWindow then
    return
  end
  local taskId = getFocusedTaskId()
  local task = taskId and tasks[taskId]

  local state = "none"
  if task and task.isCompleted then
    state = "collect"
  elseif task and activeTasks[taskId] then
    state = "cancel"
  elseif task then
    state = "start"
  end

  tasksWindow.start:setVisible(state == "start")
  tasksWindow.cancel:setVisible(state == "cancel")
  tasksWindow.collect:setVisible(state == "collect")
end

function onTaskSelected(parent, child, reason)
  if not child then
    refreshSelectedButtons()
    return
  end

  local task = tasks[tonumber(child:getId())]

  tasksWindow.info.rewards:destroyChildren()
  if task and task.rewards then
    for _, reward in ipairs(task.rewards) do
      local text
      if reward.type == RewardType.Points then
        text = "Tasks Points: " .. tostring(reward.value)
      elseif reward.type == RewardType.Ranking then
        text = "Ranking Points: " .. tostring(reward.value)
      elseif reward.type == RewardType.Experience then
        text = "Experience: " .. tostring(reward.value)
      elseif reward.type == RewardType.Gold then
        text = "Gold: " .. tostring(reward.value)
      elseif reward.type == RewardType.Item then
        text = tostring(reward.amount) .. "x " .. tostring(reward.name)
      elseif reward.type == RewardType.Storage then
        text = tostring(reward.desc)
      elseif reward.type == RewardType.Teleport then
        text = "Teleport to " .. tostring(reward.desc)
      end
      if text then
        local widget = g_ui.createWidget("Label", tasksWindow.info.rewards)
        widget:setTextAlign(AlignCenter)
        widget:setText(text)
      end
    end
  end

  tasksWindow.info.monsters:destroyChildren()
  if task and task.mobs then
    for id, monster in ipairs(task.mobs) do
      local widget = g_ui.createWidget("UICreature", tasksWindow.info.monsters)
      if task.outfits and task.outfits[id] then
        widget:setOutfit(task.outfits[id])
        widget:setCenter(true)
      end
      widget:setPhantom(false)
      widget:setTooltip(monster)
    end
  end

  -- bonus depende da task selecionada
  local scroll = tasksWindow.info.kills.bar.scroll
  onKillsValueChange(scroll, scroll:getValue())
  refreshSelectedButtons()
end

function onKillsValueChange(widget, value, delta)
  if not tasksWindow then
    return
  end
  local bonuses = tasksWindow.info.kills.bonuses
  tasksWindow.info.kills.bar.value:setText(value)

  bonuses.none:show()
  bonuses.points:hide()
  bonuses.exp:hide()
  bonuses.gold:hide()

  local taskId = getFocusedTaskId()
  local task = taskId and tasks[taskId]
  local step = tonumber(config.bonus)
  if not task or not task.rewards or not step or step <= 0 then
    return
  end

  -- mesma formula do servidor (Player:addTaskReward)
  local bonus = math.floor((math.max(0, value - step) / step) + 0.5)
  if bonus == 0 then
    return
  end

  for _, reward in ipairs(task.rewards) do
    if reward.type == RewardType.Points and config.points then
      bonuses.points:setText("+" .. (bonus * config.points) .. "% Tasks Points")
      bonuses.points:show()
      bonuses.none:hide()
    elseif reward.type == RewardType.Experience and config.exp then
      bonuses.exp:setText("+" .. (bonus * config.exp) .. "% Exp")
      bonuses.exp:show()
      bonuses.none:hide()
    elseif reward.type == RewardType.Gold and config.gold then
      bonuses.gold:setText("+" .. (bonus * config.gold) .. "% Gold")
      bonuses.gold:show()
      bonuses.none:hide()
    end
  end
end

function applySearch()
  if not tasksWindow then
    return
  end
  local text = tasksWindow.searchInput:getText():lower()

  for _, child in ipairs(tasksWindow.tasksList:getChildren()) do
    local found = text:len() == 0
    local task = tasks[tonumber(child:getId())]
    if not found and task then
      found = task.name ~= nil and task.name:lower():find(text, 1, true) ~= nil
      if not found and task.mobs then
        for _, mob in ipairs(task.mobs) do
          if mob:lower():find(text, 1, true) then
            found = true
            break
          end
        end
      end
    end
    child:setVisible(found)
  end
end

function onSearch()
  -- onKeyPress roda antes do texto mudar
  scheduleEvent(applySearch, 50)
end

function start()
  local taskId = getFocusedTaskId()
  if not taskId then
    return
  end
  local kills = tasksWindow.info.kills.bar.scroll:getValue()
  sendAction("start", {taskId = taskId, kills = kills})
end

function cancel(taskId)
  taskId = taskId or getFocusedTaskId()
  if taskId then
    sendAction("cancel", taskId)
  end
end

function collectReward(taskId)
  taskId = taskId or getFocusedTaskId()
  if taskId then
    sendAction("collect", {taskId = taskId})
  end
end

function onTrackerClose()
  if trackerButton then
    trackerButton:setOn(false)
  end
end

function toggleTracker()
  if not trackerWindow then
    return
  end

  if trackerWindow:isVisible() then
    trackerWindow:close()
  else
    trackerWindow:open()
  end
  if trackerButton then
    trackerButton:setOn(trackerWindow:isVisible())
  end
end

function show()
  if not tasksWindow then
    return
  end

  local player = g_game.getLocalPlayer()
  if player and player:getLevel() ~= playerLevel then
    updateRecommended()
  end
  refreshSelectedButtons()

  tasksWindow:show()
  tasksWindow:raise()
  tasksWindow:focus()
  if openTasksButton then openTasksButton:setOn(true) end
end

function hide()
  if not tasksWindow then
    return
  end
  tasksWindow:hide()
  if openTasksButton then openTasksButton:setOn(false) end
end

function toggle()
  if not tasksWindow then
    return
  end
  if tasksWindow:isVisible() then
    hide()
  else
    show()
  end
end

-- usado pelo botao do sidemenu
function toggleTasksPanel()
  toggle()
end
