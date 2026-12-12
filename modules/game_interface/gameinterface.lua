local ticketArea = false
local lastTile = nil
gameRootPanel = nil
gameMapPanel = nil
gameRightPanels = nil
gameLeftPanels = nil
gameBottomPanel = nil
gameLeftActionPanel = nil
gameLeftActions = nil
mouseGrabberWidget = nil
countWindow = nil
logoutWindow = nil
exitWindow = nil
bottomSplitter = nil
gameTopRightPanel = nil
gameTopLeftPanel = nil
limitedZoom = false
hookedMenuOptions = {}
lastDirTime = g_clock.millis()
local events = {}

-- NPC TALK: clique direito no NPC abre a conversa. O servidor manda {action="config"}
-- no opcode 2 ao logar (config.lua: npcRightClickTalk); desligado, o clique abre o menu normal.
local NPC_TALK_OPCODE = 2
local NPC_TALK_DISTANCE = 3
local npcTalkEnabled = false

local function onNpcTalkOpcode(protocol, opcode, buffer)
  local ok, msg = pcall(json.decode, buffer)
  if ok and type(msg) == 'table' and msg.action == 'config' and type(msg.data) == 'table' then
    npcTalkEnabled = msg.data.enabled == true
  end
end

local function npcTalkDistance(player, pos)
  local ppos = player:getPosition()
  if not ppos or ppos.z ~= pos.z then
    return 255
  end
  return math.max(math.abs(pos.x - ppos.x), math.abs(pos.y - ppos.y))
end

local function startNpcTalk(player, npc)
  local pid = player:getId()
  if events[pid] then
    removeEvent(events[pid])
    events[pid] = nil
  end

  local npcId = npc:getId()
  local npcPos = npc:getPosition()
  local distance = npcTalkDistance(player, npcPos)
  if distance > NPC_TALK_DISTANCE and distance < 255 then
    local directions = {}
    local ppos = player:getPosition()
    local dx = npcPos.x > ppos.x and 1 or (npcPos.x < ppos.x and -1 or 0)
    local dy = npcPos.y > ppos.y and 1 or (npcPos.y < ppos.y and -1 or 0)
    local dirMap = {
      [-1] = {[-1] = NorthWest, [0] = West, [1] = SouthWest},
      [0] = {[-1] = North, [1] = South},
      [1] = {[-1] = NorthEast, [0] = East, [1] = SouthEast}
    }
    local direction = dirMap[dx][dy]
    for i = 1, (distance - 1) do
      table.insert(directions, direction)
    end
    g_game.autoWalk(directions, player:getPosition())
  end

  local tries = 0
  local function verify()
    events[pid] = nil
    if not g_game.isOnline() then
      return
    end
    if npcTalkDistance(player, npcPos) <= NPC_TALK_DISTANCE then
      local protocolGame = g_game.getProtocolGame()
      if protocolGame then
        protocolGame:sendExtendedJSONOpcode(NPC_TALK_OPCODE, {action = "NpcConversation", data = {id = npcId}})
      end
      return
    end
    tries = tries + 1
    if tries < 20 then -- ~10s andando ate o NPC
      events[pid] = scheduleEvent(verify, 500)
    end
  end
  verify()
end

function getTopLeftPanel()
  return gameTopLeftPanel
end

function getTopRightPanel()
  return gameTopRightPanel
end

local dummyId = 0

function init()
  g_ui.importStyle('styles/countwindow')

  connect(g_game, {
    onGameStart = onGameStart,
    onGameEnd = onGameEnd,
    onLoginAdvice = onLoginAdvice,
  }, true)

  -- Call load AFTER game window has been created and 
  -- resized to a stable state, otherwise the saved 
  -- settings can get overridden by false onGeometryChange
  -- events
  connect(g_app, {
    onRun = load,
    onExit = save
  })
  
  gameRootPanel = g_ui.displayUI('gameinterface')
  gameRootPanel:hide()
  gameRootPanel:lower()
  gameRootPanel.onGeometryChange = updateStretchShrink

  mouseGrabberWidget = gameRootPanel:getChildById('mouseGrabber')
  mouseGrabberWidget.onMouseRelease = onMouseGrabberRelease
  mouseGrabberWidget.onTouchRelease = mouseGrabberWidget.onMouseRelease

  bottomSplitter = gameRootPanel:getChildById('bottomSplitter')
  gameMapPanel = gameRootPanel:getChildById('gameMapPanel')
  gameTopRightPanel = gameRootPanel.gameTopRightPanelBackground.gameTopRightPanel
  gameTopLeftPanel = gameRootPanel.gameTopLeftPanelBackground.gameTopLeftPanel
  gameRightPanels = gameRootPanel:getChildById('gameRightPanels')
  gameLeftPanels = gameRootPanel:getChildById('gameLeftPanels')
  gameBottomPanel = gameRootPanel:getChildById('gameBottomPanel')
  gameLeftActionPanel = gameRootPanel:getChildById('gameLeftActionPanel')  
  gameLeftActions = gameRootPanel:getChildById('gameLeftActions')
  connect(gameLeftPanel, { onVisibilityChange = onLeftPanelVisibilityChange })

  -- logoutButton = modules.client_topmenu.addLeftButton('logoutButton', tr('Logout (Alt+F4)'), '/images/topbuttons/exit', tryExit, true, nil, "Logout")
  g_keyboard.bindKeyDown('Alt+F4', tryExit)
  local rightPanel1 = g_ui.createWidget('GameSidePanel', gameRightPanels)
  rightPanel1:setId("rightPanel1")
  rightPanel1.isRightPanel = true
  rightPanel1.panelId = 1
 
  setupLeftActions()
  refreshViewMode()

  bindKeys()
  
  connect(gameMapPanel, { onGeometryChange = updateSize, onVisibleDimensionChange = updateSize, onMouseMove = onMouseMove })
  connect(g_game, { onMapChangeAwareRange = updateSize })

  ProtocolGame.registerExtendedOpcode(NPC_TALK_OPCODE, onNpcTalkOpcode)
  ProtocolGame.registerExtendedOpcode(157, function(protocol, code, buffer)
    dummyId = tonumber(buffer)
  end)

  connect(LocalPlayer, {
    onPositionChange = onMouseMove,
    onUpdateAutoloot = onUpdateAutoloot
  })

  if g_game.isOnline() then
    show()
  end
end

function bindKeys()
  gameRootPanel:setAutoRepeatDelay(10)

  local lastAction = 0
  g_keyboard.bindKeyPress('Escape', function() 
    if lastAction + 50 > g_clock.millis() then return end 
    lastAction = g_clock.millis()
    g_game.cancelAttackAndFollow() 
  end, gameRootPanel)
  -- g_keyboard.bindKeyPress('Ctrl+=', function() if g_game.getFeature(GameNoDebug) then return end gameMapPanel:zoomIn() end, gameRootPanel)
  -- g_keyboard.bindKeyPress('Ctrl+-', function() if g_game.getFeature(GameNoDebug) then return end gameMapPanel:zoomOut() end, gameRootPanel)
  g_keyboard.bindKeyDown('Ctrl+Q', function() tryLogout(false) end, gameRootPanel)
  g_keyboard.bindKeyDown('Ctrl+L', function() tryLogout(false) end, gameRootPanel)
  g_keyboard.bindKeyDown('Ctrl+W', function() g_map.cleanTexts() modules.game_textmessage.clearMessages() end, gameRootPanel)
end

function terminate()
  hide()

  hookedMenuOptions = {}
  markThing = nil
  

  disconnect(g_game, {
    onGameStart = onGameStart,
    onGameEnd = onGameEnd,
    onLoginAdvice = onLoginAdvice
  })

  disconnect(LocalPlayer, {
    onPositionChange = onMouseMove,
    onUpdateAutoloot = onUpdateAutoloot
  })
  closeAutolootWindow()

  disconnect(gameMapPanel, { onGeometryChange = updateSize })
  connect(gameMapPanel, { onGeometryChange = updateSize, onVisibleDimensionChange = updateSize })
  ProtocolGame.unregisterExtendedOpcode(157)
  ProtocolGame.unregisterExtendedOpcode(NPC_TALK_OPCODE)
  gameRootPanel:destroy()
  g_keyboard.unbindKeyDown('Alt+F4')
end

function onGameStart()
  refreshViewMode()
  show()
  
  -- open tibia has delay in auto walking
  if not g_game.isOfficialTibia() then
    g_game.enableFeature(GameForceFirstAutoWalkStep)
  else
    g_game.disableFeature(GameForceFirstAutoWalkStep)
  end
end

function onGameEnd()
  npcTalkEnabled = false
  hide()
  modules.client_topmenu.getTopMenu():setImageColor('white')
end

function show()
  connect(g_app, { onClose = tryExit })
  modules.client_background.hide()
  gameRootPanel:show()
  gameRootPanel:focus()
  gameMapPanel:followCreature(g_game.getLocalPlayer())
    
  updateStretchShrink()
  if modules.game_sidemenu then
    modules.game_sidemenu.getExitButton():setTooltip(tr('Logout (Alt+F4)'))
  end
  addEvent(function()
    if not limitedZoom or g_game.isGM() then
      gameMapPanel:setMaxZoomOut(513)
      gameMapPanel:setLimitVisibleRange(false)
    else
      gameMapPanel:setMaxZoomOut(15)
      gameMapPanel:setLimitVisibleRange(true)
    end
  end)
end

function hide()
  disconnect(g_app, { onClose = tryExit })
  if modules.game_sidemenu then
    modules.game_sidemenu.getExitButton():setTooltip(tr('Exit (Alt+F4)'))
  end

  if logoutWindow then
    logoutWindow:destroy()
    logoutWindow = nil
  end
  if exitWindow then
    exitWindow:destroy()
    exitWindow = nil
  end
  if countWindow then
    countWindow:destroy()
    countWindow = nil
  end
  gameRootPanel:hide()
  gameMapPanel:setShader("")
  modules.client_background.show()
end

function save()
  local settings = {}
  settings.splitterMarginBottom = bottomSplitter:getMarginBottom()
  g_settings.setNode('game_interface', settings)
  modules.client_charactersaving.onLogout()
end

function load()
  local settings = g_settings.getNode('game_interface')
  if settings then
    if settings.splitterMarginBottom then
      bottomSplitter:setMarginBottom(settings.splitterMarginBottom)
    end
  end
end

function onLoginAdvice(message)
  displayInfoBox(tr("For Your Information"), message)
end

function forceExit()
  g_game.cancelLogin()
  scheduleEvent(exit, 10)
  return true
end

function tryExit()
  if exitWindow then
    return true
  end

  local exitFunc = function() scheduleEvent(exit, 10) end
  local logoutFunc = function() 
    exitWindow:destroy() exitWindow = nil 
    tryLogout(true)
  end
  local cancelFunc = function() exitWindow:destroy() exitWindow = nil end

  exitWindow = displayGeneralBox(tr('Warning'), tr("If you shut down the program, your character might stay in the game.\nClick on \"Logout\" to ensure that you character leaves the game properly.\nClick on \"Exit\" if you want to exit the program without logging out your character."),
  { { text=tr('Cancel'), callback=cancelFunc },
    { text=tr('Logout'), callback=logoutFunc },
    { text=tr('Exit'), callback=exitFunc },
    anchor=AnchorHorizontalCenter }, logoutFunc, cancelFunc)

  return true
end

function tryLogout(prompt)
  if type(prompt) ~= "boolean" then
    prompt = true
  end
  if not g_game.isOnline() then
    exit()
    return
  end

  if logoutWindow then
    return
  end

  local msg, yesCallback
  if not g_game.isConnectionOk() then
    msg = 'Your connection is failing, if you logout now your character will be still online, do you want to force logout?'

    yesCallback = function()
      g_game.forceLogout()
      if logoutWindow then
        logoutWindow:destroy()
        logoutWindow=nil
      end
    end
  else
    msg = 'Are you sure you want to leave Ravenor?'

    yesCallback = function()
      g_game.safeLogout()
      if logoutWindow then
        logoutWindow:destroy()
        logoutWindow=nil
      end
    end
  end

  local noCallback = function()
    logoutWindow:destroy()
    logoutWindow=nil
  end

  if prompt then
    logoutWindow = displayGeneralBox(tr('Warning'), tr(msg), {
      { text=tr('No'), callback=noCallback },
      { text=tr('Yes'), callback=yesCallback },
      anchor=AnchorHorizontalCenter}, yesCallback, noCallback)
  else
     yesCallback()
  end
end

function updateStretchShrink()
  if modules.client_options.getOption('dontStretchShrink') and not alternativeView then
    gameMapPanel:setVisibleDimension({ width = 15, height = 11 })

    -- Set gameMapPanel size to height = 11 * 32 + 2
    bottomSplitter:setMarginBottom(bottomSplitter:getMarginBottom() + (gameMapPanel:getHeight() - 32 * 11) - 10)
  end
end

function onMouseGrabberRelease(self, mousePosition, mouseButton)
  
  clean_tile_colors()
  ticketArea = false

  if mouseButton == MouseTouch then return end
  if selectedThing == nil then return false end
  if mouseButton == MouseLeftButton then
    local clickedWidget = gameRootPanel:recursiveGetChildByPos(mousePosition, false)
    if clickedWidget then
      if selectedType == 'use' then
        onUseWith(clickedWidget, mousePosition)
      elseif selectedType == 'trade' then
        onTradeWith(clickedWidget, mousePosition)
      end
    end
  end
  
  selectedThing = nil
  g_mouse.popCursor('target')
  self:ungrabMouse()
  gameMapPanel:blockNextMouseRelease(true)
  return true
end

function onUseWith(clickedWidget, mousePosition)
  if clickedWidget:getClassName() == 'UIGameMap' then
    local tile = clickedWidget:getTile(mousePosition)
    if tile then      
      if selectedThing:isFluidContainer() or selectedThing:isMultiUse() then      
        if selectedThing:getId() == 3180 or selectedThing:getId() == 3156 then
          g_game.useWith(selectedThing, tile:getTopUseThing(), selectedSubtype)
        else
          g_game.useWith(selectedThing, tile:getTopUseThing(), selectedSubtype)
        end
      else
        g_game.useWith(selectedThing, tile:getTopUseThing(), selectedSubtype)
      end
    end
  elseif clickedWidget:getClassName() == 'UIItem' and not clickedWidget:isVirtual() then
    g_game.useWith(selectedThing, clickedWidget:getItem(), selectedSubtype)
  elseif clickedWidget:getClassName() == 'UICreatureButton' then
    local creature = clickedWidget:getCreature()
    if creature then
      if creature:isMonster() then
        g_game.useWith(selectedThing, creature, selectedSubtype)
      else
        modules.game_textmessage.displayFailureMessage(tr("You are not allowed to shoot directly on players."))
      end
    end
  end
end

function onTradeWith(clickedWidget, mousePosition)
  if clickedWidget:getClassName() == 'UIGameMap' then
    local tile = clickedWidget:getTile(mousePosition)
    if tile then
      g_game.requestTrade(selectedThing, tile:getTopCreatureEx(clickedWidget:getPositionOffset(mousePosition)))
    end
  elseif clickedWidget:getClassName() == 'UICreatureButton' then
    local creature = clickedWidget:getCreature()
    if creature then
      g_game.requestTrade(selectedThing, creature)
    end
  end
end

function startUseWith(thing, subType)
  gameMapPanel:blockNextMouseRelease()
  if not thing then return end
  if g_ui.isMouseGrabbed() then
    if selectedThing then
      selectedThing = thing
      selectedType = 'use'
    end
    return
  end
  selectedType = 'use'
  selectedThing = thing
  selectedSubtype = subType or 0
  mouseGrabberWidget:grabMouse()
  g_mouse.pushCursor('target')

  -- Dummy Ticket (server ID 7650 = client ID 7648): mostra em azul a area onde o dummy pode ser invocado
  if thing:getId() == 7648 then
    ticketArea = true
  end

end

function clean_tile_colors()
    if not lastTile then return end

    -- Define o tamanho da área (9x9)
  local areaSize = 4 -- 4 tiles em cada direção a partir do tile central

  -- Obtém a posição do tile central
  local centerX, centerY = lastTile.x, lastTile.y

  -- Remove a cor de todas as áreas anteriores
  for x = centerX - areaSize, centerX + areaSize do
    for y = centerY - areaSize, centerY + areaSize do
      local currentTile = g_map.getTile({x = x, y = y, z = lastTile.z})
      if currentTile then
        g_map.removeThingColor(currentTile:getThing())
        for _, item in pairs(currentTile:getItems()) do
          g_map.removeThingColor(item)
        end
      end
    end
  end

end

function onMouseMove()
  if not ticketArea then
    return
  end

  local mousePos = g_window.getMousePosition()
  
  -- Obtém o tile em que o mouse está
  local clickedWidget = gameRootPanel:recursiveGetChildByPos(mousePos, false)
  if not clickedWidget or clickedWidget:getClassName() ~= 'UIGameMap' then
    return
  end

  local tile = clickedWidget:getTile(mousePos)
  if not tile then return end

  local position = tile:getPosition()
  -- Verifica se o novo tile é o mesmo que o último tile
  if lastTile and position.x == lastTile.x and position.y == lastTile.y then
    -- O mouse não se moveu para um novo tile, não é necessário recalcular
    return
  end

  -- Define o tamanho da área (9x9)
  local areaSize = 1 -- 4 tiles em cada direção a partir do tile central

  clean_tile_colors()

  local playerPosition = g_game.getLocalPlayer():getPosition()

  local centerX, centerY = position.x, position.y
  -- Pinta a nova área
  for x = centerX - areaSize, centerX + areaSize do
    for y = centerY - areaSize, centerY + areaSize do
      local currentTile = g_map.getTile({x = x, y = y, z = position.z})
      if currentTile then
        local color = "#40E0D0"

        local creatures = currentTile:getCreatures()
        local blockCreatures = #creatures > 0
        local allow = false
        if #creatures == 1 then
          local creature = creatures[1]
          if creature:getId() == g_game.getLocalPlayer():getId() then
            blockCreatures = false
          elseif creature:getId() == dummyId then
            allow = true
          end
        end
        if allow then
        elseif x == centerX and y == centerY and x == playerPosition.x and y == playerPosition.y or not currentTile:isWalkable() or currentTile:isBlockingProjectile() or currentTile:isBlocking() or not currentTile:canShoot() or blockCreatures then
          color = "#E25822"
        end
        g_map.colorizeThing(currentTile:getThing(), color)
        for _, item in pairs(currentTile:getItems()) do
          g_map.colorizeThing(item, color)
        end
      end
    end
  end

  -- Atualiza o último tile processado
  lastTile = position
end

function startTradeWith(thing)
  if not thing then return end
  if g_ui.isMouseGrabbed() then
    if selectedThing then
      selectedThing = thing
      selectedType = 'trade'
    end
    return
  end
  selectedType = 'trade'
  selectedThing = thing
  mouseGrabberWidget:grabMouse()
  g_mouse.pushCursor('target')
end

function isMenuHookCategoryEmpty(category)
  if category then
    for _,opt in pairs(category) do
      if opt then return false end
    end
  end
  return true
end

function addMenuHook(category, name, callback, condition, shortcut)
  if not hookedMenuOptions[category] then
    hookedMenuOptions[category] = {}
  end
  hookedMenuOptions[category][name] = {
    callback = callback,
    condition = condition,
    shortcut = shortcut
  }
end

function removeMenuHook(category, name)
  if not name then
    hookedMenuOptions[category] = {}
  else
    hookedMenuOptions[category][name] = nil
  end
end

function createThingMenu(menuPosition, lookThing, useThing, creatureThing, uiitem)
  if not g_game.isOnline() then return end

  local menu = g_ui.createWidget('PopupMenu')
  menu:setGameMenu(true)

  local classic = modules.client_options.getOption('classicControl')
  local shortcut = nil

  if not classic and not g_app.isMobile() then shortcut = '(Shift)' else shortcut = nil end
  if lookThing then
    menu:addOption(tr('Look'), function() g_game.look(lookThing) end, shortcut)
  end

  if not classic and not g_app.isMobile() then shortcut = '(Ctrl)' else shortcut = nil end
  if useThing then
    if useThing:isContainer() then
      if useThing:getParentContainer() then
        menu:addOption(tr('Open'), function() g_game.open(useThing, useThing:getParentContainer()) end, shortcut)
        menu:addOption(tr('Open in new window'), function() 
          g_game.open(useThing)
          modules.game_containers.setPreviousContainerWhenOpenNewContainer(useThing:getParentContainer())
          scheduleEvent(function() modules.game_containers.setPreviousContainerWhenOpenNewContainer(nil) end, 80)
        end)
      else
        menu:addOption(tr('Open'), function() g_game.open(useThing) end, shortcut)
      end
    else
      if useThing:isMultiUse() then
        menu:addOption(tr('Use with ...'), function() startUseWith(useThing) end, shortcut)
      else
        menu:addOption(tr('Use'), function() g_game.use(useThing) end, shortcut)
      end
    end

    -- pbOT: loot category (containers) e autoloot
    local localPlayer = g_game.getLocalPlayer()
    if useThing:isContainer() and not useThing:isNotMoveable() and useThing:isPickupable() then
      menu:addSeparator()
      if useThing:getLootCategory() ~= 0 then
        menu:addOption(tr('Edit loot category'), function() modules.game_containers.onLootCategory(useThing) end)
        menu:addOption(tr('Remove loot category'), function() modules.game_containers.onRemoveLootCategory(useThing) end)
        menu:addOption(tr('Pass loot category'), function() g_game.addLootCategory(useThing, LOOT_CATEGORY_COPY) end)
      else
        menu:addOption(tr('Add loot category'), function() modules.game_containers.onLootCategory(useThing) end)
      end
    end
    if localPlayer and useThing:isPickupable() then
      menu:addSeparator()
      if localPlayer:isInAutoLootList(useThing:getId()) then
        menu:addOption(tr('Remove from auto loot list'), function() localPlayer:removeAutoLoot(useThing:getId(), "") end)
      else
        menu:addOption(tr('Add to auto loot list'), function() localPlayer:addAutoLoot(useThing:getId(), "") end)
      end
      menu:addOption(tr('Open auto loot list'), function() openAutolootWindow() end)
    end

    if useThing:isRotateable() then
      menu:addOption(tr('Rotate'), function() g_game.rotate(useThing) end)
    end
    if useThing:isWrapable() then
      menu:addOption(tr('Wrap'), function() g_game.wrap(useThing) end)
    end
    if useThing:isUnwrapable() then
      menu:addOption(tr('Unwrap'), function() g_game.wrap(useThing) end)
    end

    if g_game.getFeature(GameBrowseField) and useThing:getPosition().x ~= 0xffff then
      menu:addOption(tr('Browse Field'), function() g_game.browseField(useThing:getPosition()) end)
    end
  end

  if lookThing and not lookThing:isCreature() and not lookThing:isNotMoveable() and lookThing:isPickupable() then
    menu:addSeparator()
    menu:addOption(tr('Trade with ...'), function() startTradeWith(lookThing) end)
  end

  -- pbOT: marketplace (mods/game_marketplace)
  if modules.game_marketplace and lookThing and not lookThing:isCreature() and not lookThing:isNotMoveable() and lookThing:isPickupable() then
    menu:addOption(tr('Add Market ...'), function() modules.game_marketplace.selectItemToSell(lookThing) end)
  end
  if uiitem and modules.game_itemtooltip then -- link de item depende do servidor TVP
    uiitem = gameRootPanel:recursiveGetChildByPos(menuPosition, false)
    menu:addOption(tr('Get item link'), function() modules.game_itemtooltip.requestLinked(uiitem) end)
  end
  if lookThing then
    local parentContainer = lookThing:getParentContainer()
    if parentContainer and parentContainer:hasParent() then
      menu:addOption(tr('Move up'), function() g_game.moveToParentContainer(lookThing, lookThing:getCount()) end)
    end
  end

  if creatureThing then
    local localPlayer = g_game.getLocalPlayer()
    menu:addSeparator()

    if creatureThing:isLocalPlayer() then
      menu:addOption(tr('Set Outfit'), function() g_game.requestOutfit() end)

      if g_game.getFeature(GamePlayerMounts) then
        if not localPlayer:isMounted() then
          menu:addOption(tr('Mount'), function() localPlayer:mount() end)
        else
          menu:addOption(tr('Dismount'), function() localPlayer:dismount() end)
        end
      end
      
      if g_game.getFeature(GamePrey) and modules.game_prey then
        menu:addOption(tr('Open Prey Dialog'), function() modules.game_prey.show() end)
      end
      
      if creatureThing:isPartyMember() then
        if creatureThing:isPartyLeader() then
          if creatureThing:isPartySharedExperienceActive() then
            menu:addOption(tr('Disable Shared Experience'), function() g_game.partyShareExperience(false) end)
          else
            menu:addOption(tr('Enable Shared Experience'), function() g_game.partyShareExperience(true) end)
          end
        end
        menu:addOption(tr('Leave Party'), function() g_game.partyLeave() end)
      end

    else
      local localPosition = localPlayer:getPosition()
      if not classic and not g_app.isMobile() then shortcut = '(Alt)' else shortcut = nil end
      if creatureThing:getPosition().z == localPosition.z then
        if g_game.getAttackingCreature() ~= creatureThing then
          menu:addOption(tr('Attack'), function() g_game.attack(creatureThing) end, shortcut)
        else
          menu:addOption(tr('Stop Attack'), function() g_game.cancelAttack() end, shortcut)
        end

        if g_game.getFollowingCreature() ~= creatureThing then
          menu:addOption(tr('Follow'), function() g_game.follow(creatureThing) end)
        else
          menu:addOption(tr('Stop Follow'), function() g_game.cancelFollow() end)
        end
      end

      if creatureThing:isPlayer() then
        menu:addSeparator()
        local creatureName = creatureThing:getName()
        menu:addOption(tr('Message to %s', creatureName), function() g_game.openPrivateChannel(creatureName) end)
        if modules.game_console.getOwnPrivateTab() then
          menu:addOption(tr('Invite to private chat'), function() g_game.inviteToOwnChannel(creatureName) end)
          menu:addOption(tr('Exclude from private chat'), function() g_game.excludeFromOwnChannel(creatureName) end) -- [TODO] must be removed after message's popup labels been implemented
        end
        if not localPlayer:hasVip(creatureName) then
          menu:addOption(tr('Add to VIP list'), function() g_game.addVip(creatureName) end)
        end

        if modules.game_console.isIgnored(creatureName) then
          menu:addOption(tr('Unignore') .. ' ' .. creatureName, function() modules.game_console.removeIgnoredPlayer(creatureName) end)
        else
          menu:addOption(tr('Ignore') .. ' ' .. creatureName, function() modules.game_console.addIgnoredPlayer(creatureName) end)
        end

        local localPlayerShield = localPlayer:getShield()
        local creatureShield = creatureThing:getShield()

        if localPlayerShield == ShieldNone or localPlayerShield == ShieldWhiteBlue then
          if creatureShield == ShieldWhiteYellow then
            menu:addOption(tr('Join %s\'s Party', creatureThing:getName()), function() g_game.partyJoin(creatureThing:getId()) end)
          else
            menu:addOption(tr('Invite to Party'), function() g_game.partyInvite(creatureThing:getId()) end)
          end
        elseif localPlayerShield == ShieldWhiteYellow then
          if creatureShield == ShieldWhiteBlue then
            menu:addOption(tr('Revoke %s\'s Invitation', creatureThing:getName()), function() g_game.partyRevokeInvitation(creatureThing:getId()) end)
          end
        elseif localPlayerShield == ShieldYellow or localPlayerShield == ShieldYellowSharedExp or localPlayerShield == ShieldYellowNoSharedExpBlink or localPlayerShield == ShieldYellowNoSharedExp then
          if creatureShield == ShieldWhiteBlue then
            menu:addOption(tr('Revoke %s\'s Invitation', creatureThing:getName()), function() g_game.partyRevokeInvitation(creatureThing:getId()) end)
          elseif creatureShield == ShieldBlue or creatureShield == ShieldBlueSharedExp or creatureShield == ShieldBlueNoSharedExpBlink or creatureShield == ShieldBlueNoSharedExp then
            menu:addOption(tr('Pass Leadership to %s', creatureThing:getName()), function() g_game.partyPassLeadership(creatureThing:getId()) end)
          else
            menu:addOption(tr('Invite to Party'), function() g_game.partyInvite(creatureThing:getId()) end)
          end
        end
      end
    end

	local function getDistanceBetweenRange(p1, p2)
		return math.max(math.abs(p1.x - p2.x), math.abs(p1.y - p2.y))
	end

	if getDistanceBetweenRange(g_game.getLocalPlayer():getPosition(), creatureThing:getPosition()) <= 1 then
		player_market = g_game.getLocalPlayer()
		market_area = modules.game_marketing.market_area
		local inMarketArea = false
		for _, area in pairs(market_area) do
			if player_market:getPosition().x >= area["init"].x and player_market:getPosition().x <= area["end"].x
			and player_market:getPosition().y >= area["init"].y and player_market:getPosition().y <= area["end"].y
			and player_market:getPosition().z >= area["init"].z and player_market:getPosition().z <= area["end"].z then
				inMarketArea = true
				break
			end
		end
		if inMarketArea then
			if creatureThing:isMonster() or creatureThing:getId() == player_market:getId() then
				menu:addSeparator()
				menu:addOption(tr('Open Market'), function() modules.game_marketing.sendMarket(creatureThing:getName()) end)
			end
		end
	end


    if modules.game_ruleviolation.hasWindowAccess() and creatureThing:isPlayer() then
      menu:addSeparator()
      menu:addOption(tr('Rule Violation'), function() modules.game_ruleviolation.show(creatureThing:getName()) end)
    end

    menu:addSeparator()
    menu:addOption(tr('Copy Name'), function() g_window.setClipboardText(creatureThing:getName()) end)
	if (creatureThing:getName() == "Dummy") then
      menu:addSeparator()
      menu:addOption(tr('Change Dummy Skin'), function() modules.game_dummy.toggle() end)
    end
	
  end

  -- hooked menu options
  for _,category in pairs(hookedMenuOptions) do
    if not isMenuHookCategoryEmpty(category) then
      menu:addSeparator()
      for name,opt in pairs(category) do
        if opt and opt.condition(menuPosition, lookThing, useThing, creatureThing) then
          menu:addOption(name, function() opt.callback(menuPosition, 
            lookThing, useThing, creatureThing) end, opt.shortcut)
        end
      end
    end
  end

  if g_game.getFeature(GameBot) and useThing and useThing:isItem() then
    menu:addSeparator()
    local useThingId = useThing:getId()
    if useThing:getSubType() > 1 then
      menu:addOption("ID: " .. useThingId .. " SubType: " .. useThing:getSubType(), function() end)    
    else
      menu:addOption("ID: " .. useThingId, function() g_game.setClipboardText(useThingId) end)
    end
  end

  menu:display(menuPosition)
end

function processMouseAction(menuPosition, mouseButton, autoWalkPos, lookThing, useThing, creatureThing, attackCreature, marking, uiitem)
  local keyboardModifiers = g_keyboard.getModifiers()
  local player = g_game.getLocalPlayer()

  --NPC TALK:
  -- O NPC pode vir em creatureThing (criatura do tile clicado) ou so em attackCreature (NPC andando:
  -- a animacao o desenha fora do tile). Sem olhar os dois, o clique caia no controle classico,
  -- que manda atacar o NPC, e o servidor respondia "You may not attack this creature."
  local clickedNpc = (creatureThing and creatureThing:isNpc() and creatureThing)
    or (attackCreature and attackCreature:isNpc() and attackCreature)
  if npcTalkEnabled and clickedNpc and mouseButton == MouseRightButton then
    startNpcTalk(player, clickedNpc)
    return true
  end

  if g_app.isMobile() then
    if mouseButton == MouseRightButton then
      createThingMenu(menuPosition, lookThing, useThing, creatureThing, uiitem)
      return true      
    end
    if mouseButton ~= MouseLeftButton and mouseButton ~= MouseTouch2 and mouseButton ~= MouseTouch3 then
      return false
    end
    local action = getLeftAction()
    if action == "look" then
      if lookThing then
        resetLeftActions()
        g_game.look(lookThing)
        return true    
      end
      return true    
    elseif action == "use" then
      if useThing then
        resetLeftActions()
        if useThing:isContainer() then
          if useThing:getParentContainer() then
            g_game.open(useThing, useThing:getParentContainer())
          else
            g_game.open(useThing)
          end
          return true
        elseif useThing:isMultiUse() then
          startUseWith(useThing)
          return true
        else
          g_game.use(useThing)
          return true
        end
      end
      return true
    elseif action == "attack" then
      if attackCreature and attackCreature ~= player then
        resetLeftActions()
        g_game.attack(attackCreature)
        return true
      elseif creatureThing and creatureThing ~= player and creatureThing:getPosition().z == autoWalkPos.z then
        resetLeftActions()
        g_game.attack(creatureThing)
        return true
      end
      return true
    elseif action == "follow" then
      if attackCreature and attackCreature ~= player then
        resetLeftActions()
        g_game.follow(attackCreature)
        return true
      elseif creatureThing and creatureThing ~= player and creatureThing:getPosition().z == autoWalkPos.z then
        resetLeftActions()
        g_game.follow(creatureThing)
        return true
      end
      return true
    elseif not autoWalkPos and useThing then
      createThingMenu(menuPosition, lookThing, useThing, creatureThing, uiitem)      
      return true
    end
  elseif not modules.client_options.getOption('classicControl') then
    if keyboardModifiers == KeyboardNoModifier and mouseButton == MouseRightButton then
      createThingMenu(menuPosition, lookThing, useThing, creatureThing, uiitem)
      return true
    elseif lookThing and keyboardModifiers == KeyboardShiftModifier and (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
      g_game.look(lookThing)
      return true
    elseif useThing and keyboardModifiers == KeyboardCtrlModifier and (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
      if useThing:isContainer() then
        if useThing:getParentContainer() then
          g_game.open(useThing, useThing:getParentContainer())
        else
          g_game.open(useThing)
        end
        return true
      elseif useThing:isMultiUse() then
        startUseWith(useThing)
        return true
      else
        g_game.use(useThing)
        return true
      end
      return true
    elseif attackCreature and g_keyboard.isAltPressed() and (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
      g_game.attack(attackCreature)
      return true
    elseif creatureThing and creatureThing:getPosition().z == autoWalkPos.z and g_keyboard.isAltPressed() and (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
      g_game.attack(creatureThing)
      return true
    end
  else -- classic control
    if useThing and keyboardModifiers == KeyboardNoModifier and mouseButton == MouseRightButton and not g_mouse.isPressed(MouseLeftButton) then
      local player = g_game.getLocalPlayer()
      if attackCreature and attackCreature ~= player then
        g_game.attack(attackCreature)
        return true
      elseif creatureThing and creatureThing ~= player and creatureThing:getPosition().z == autoWalkPos.z then
        g_game.attack(creatureThing)
        return true
      elseif useThing:isContainer() then
        if useThing:getParentContainer() then
          g_game.open(useThing, useThing:getParentContainer())
          return true
        else
          g_game.open(useThing)
          return true
        end
      elseif useThing:isMultiUse() then
        startUseWith(useThing)
        return true
      else
        g_game.use(useThing)
        return true
      end
      return true
    elseif useThing and keyboardModifiers == KeyboardShiftModifier and mouseButton == MouseRightButton and useThing:isContainer() then
      if modules.client_options.getOption('openContainerInNewWindow') then
        g_game.open(useThing)
        modules.game_containers.setOpenWideNextContainer(true)
        scheduleEvent(function() modules.game_containers.setOpenWideNextContainer(false) end, 80)
      else
        g_game.open(useThing, useThing:getParentContainer())
      end
      return true
    elseif creatureThing and creatureThing ~= g_game.getLocalPlayer() and keyboardModifiers == KeyboardShiftModifier and mouseButton == MouseRightButton and modules.client_options.getOption('shiftRighClickFollowCreature') then
      g_game.follow(creatureThing)
      return true
    elseif lookThing and keyboardModifiers == KeyboardShiftModifier and (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
      g_game.look(lookThing) 
      return true
    elseif lookThing and ((g_mouse.isPressed(MouseLeftButton) and mouseButton == MouseRightButton) or (g_mouse.isPressed(MouseRightButton) and mouseButton == MouseLeftButton)) then
      g_game.look(lookThing) 
      return true
    elseif useThing and keyboardModifiers == KeyboardCtrlModifier and (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
      createThingMenu(menuPosition, lookThing, useThing, creatureThing, uiitem)
      return true
    elseif attackCreature and g_keyboard.isAltPressed() and (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
      g_game.attack(attackCreature)
      return true
    elseif creatureThing and creatureThing:getPosition().z == autoWalkPos.z and g_keyboard.isAltPressed() and (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
      g_game.attack(creatureThing)
      return true
    end
  end

  local player = g_game.getLocalPlayer()
  player:stopAutoWalk()  

  if autoWalkPos and keyboardModifiers == KeyboardNoModifier and (mouseButton == MouseLeftButton or mouseButton == MouseTouch2 or mouseButton == MouseTouch3) then
    local autoWalkTile = g_map.getTile(autoWalkPos)
    local playerTile = player:getTile()
    if autoWalkTile and not autoWalkTile:isWalkable(true) or playerTile and not elevationStep(playerTile, autoWalkTile) then
      modules.game_textmessage.displayFailureMessage(tr('Sorry, not possible.'))
      return false
    end
    player:autoWalk(autoWalkPos)
    return true
  end

  return false
end

function moveStackableItem(item, toPos)
  if countWindow then
    return
  end
  local swapCtrl = modules.client_options.getOption('swapCtrlBehavior')
  if g_keyboard.isShiftPressed() then
    g_game.move(item, toPos, 1)
    return
  elseif g_keyboard.isCtrlPressed() and not swapCtrl or swapCtrl and not g_keyboard.isCtrlPressed() then
    g_game.move(item, toPos, item:getCount())
    return
  end
  local count = item:getCount()

  countWindow = g_ui.createWidget('CountWindow', rootWidget)
  local itembox = countWindow:getChildById('item')
  local scrollbar = countWindow:getChildById('countScrollBar')
  itembox:setItemId(item:getId())
  itembox:setItemCount(count)
  scrollbar:setMaximum(count)
  scrollbar:setMinimum(1)
  scrollbar:setValue(count)

  local spinbox = countWindow:getChildById('spinBox')
  spinbox:setMaximum(count)
  spinbox:setMinimum(0)
  spinbox:setValue(0)
  spinbox:hideButtons()
  spinbox:focus()
  spinbox.firstEdit = true

  local spinBoxValueChange = function(self, value)
    spinbox.firstEdit = false
    scrollbar:setValue(value)
  end
  spinbox.onValueChange = spinBoxValueChange

  local check = function()
    if spinbox.firstEdit then
      spinbox:setValue(spinbox:getMaximum())
      spinbox.firstEdit = false
    end
  end
  local okButton = countWindow:getChildById('buttonOk')
  local moveFunc = function()
    g_game.move(item, toPos, itembox:getItemCount())
    okButton:getParent():destroy()
    countWindow = nil
  end
  local cancelButton = countWindow:getChildById('buttonCancel')
  local cancelFunc = function()
    cancelButton:getParent():destroy()
    countWindow = nil
  end
  local nuncaDigitou = true
  local function addNumber(digit)
    local value = spinbox:getValue()
    local newValue
    if (nuncaDigitou or value > 10) and digit > 0 then
      newValue = digit
      nuncaDigitou = false
    else
      newValue = tonumber(tostring(value) .. digit)
    end
    spinbox:setValue(newValue)
  end
  
  
  g_keyboard.bindKeyPress("1", function() check() addNumber(1) end, countWindow)
  g_keyboard.bindKeyPress("2", function() check() addNumber(2) end, countWindow)
  g_keyboard.bindKeyPress("3", function() check() addNumber(3) end, countWindow)
  g_keyboard.bindKeyPress("4", function() check() addNumber(4) end, countWindow)
  g_keyboard.bindKeyPress("5", function() check() addNumber(5) end, countWindow)
  g_keyboard.bindKeyPress("6", function() check() addNumber(6) end, countWindow)
  g_keyboard.bindKeyPress("7", function() check() addNumber(7) end, countWindow)
  g_keyboard.bindKeyPress("8", function() check() addNumber(8) end, countWindow)
  g_keyboard.bindKeyPress("9", function() check() addNumber(9) end, countWindow)
  g_keyboard.bindKeyPress("0", function() check() addNumber(0) end, countWindow)

  g_keyboard.bindKeyPress("Up", function() check() spinbox:up() end, countWindow)
  g_keyboard.bindKeyPress("Down", function() check() spinbox:down() end, countWindow)
  g_keyboard.bindKeyPress("Right", function() check() spinbox:up() end, countWindow)
  g_keyboard.bindKeyPress("Left", function() check() spinbox:down() end, countWindow)
  g_keyboard.bindKeyPress("PageUp", function() check() spinbox:setValue(spinbox:getValue()+10) end, countWindow)
  g_keyboard.bindKeyPress("PageDown", function() check() spinbox:setValue(spinbox:getValue()-10) end, countWindow)
  g_keyboard.bindKeyPress("Enter", function() moveFunc() end, countWindow)

  scrollbar.onValueChange = function(self, value)
    itembox:setItemCount(value)
    spinbox.onValueChange = nil
    spinbox:setValue(value)
    spinbox.onValueChange = spinBoxValueChange
  end
  countWindow.onEnter = moveFunc
  countWindow.onEscape = cancelFunc

  okButton.onClick = moveFunc
  cancelButton.onClick = cancelFunc
end

function getRootPanel()
  return gameRootPanel
end

function getMapPanel()
  return gameMapPanel
end

function getRightPanels()
  return gameRightPanels
end

function getLeftPanels()
  return gameLeftPanels
end

function getRightPanel()
  if gameRightPanels:getChildCount() == 0 then
    addRightPanel()
  end
  return gameRightPanels:getChildByIndex(-1)
end

function getLeftPanel()
  if gameLeftPanels:getChildCount() >= 1 then
    return gameLeftPanels:getChildByIndex(-1)
  end
  return getRightPanel()
end

function getContainerPanel()
  local containerPanel = g_settings.getNumber("containerPanel")
  if containerPanel >= 5 then
    containerPanel = containerPanel - 4
    return gameRightPanels["rightPanel"..math.min(containerPanel, gameRightPanels:getChildCount())]
  end
  if gameLeftPanels:getChildCount() == 0 then
    return getRightPanel()
  end
  return gameLeftPanels:getChildByIndex(math.min(containerPanel, gameLeftPanels:getChildCount()))
end

function openPanelLeft(button)
  local options = modules.client_options
  local value   = options.getOption('leftPanels')
  if ( button:getId() == "frontLeft" ) then
    value = value <= 4 and value + 1 or value
  elseif ( button:getId() == "backLeft" ) then
    value = value >= 0 and value - 1 or value
  end
  options.setOption('leftPanels', value, false, true)
  refreshViewMode()
end

function openPanelRight(button)
  local options = modules.client_options
  local value   = options.getOption('rightPanels')
  if ( button:getId() == "frontRight" ) then
    value = value <= 4 and value + 1 or value
  elseif ( button:getId() == "backRight" ) then
    value = value >= 0 and value - 1 or value
  end
  value = math.max(1, value)
  options.setOption('rightPanels', value, false, true)
  refreshViewMode()
end

function getLeftPanelList()
  local panels = {}
  for i = 1, gameLeftPanels:getChildCount() do
    table.insert(panels, gameLeftPanels["leftPanel"..i])
  end
  return panels
end

function getRightPanelList()
  local panels = {}
  for i = 1, gameRightPanels:getChildCount() do
    table.insert(panels, gameRightPanels["rightPanel"..i])
  end
  return panels
end

function getPanelList()
  local panels = {}
  for i = 1, gameLeftPanels:getChildCount() do
    table.insert(panels, gameLeftPanels["leftPanel"..i])
  end
  for i = 1, gameRightPanels:getChildCount() do
    table.insert(panels, gameRightPanels["rightPanel"..i])
  end
  return panels
end

function getAllPanelList()
  local panels = {}
  for i = 1, gameLeftPanels:getChildCount() do
  table.insert(panels, gameLeftPanels["leftPanel"..i])
  end
  for i = 1, gameRightPanels:getChildCount() do
    table.insert(panels, gameRightPanels["rightPanel"..i])
  end
  table.insert(panels, gameTopLeftPanel)
  table.insert(panels, gameTopRightPanel)
  return panels
end

function updatePanels()
  for _, panel in pairs(getAllPanelList()) do
      addEvent(function()
          panel:fitAll()
      end)
  end
end

local function addRightPanel()
  if gameRightPanels:getChildCount() >= 4 then
    return
  end
  local panel = g_ui.createWidget('GameSidePanel')
  gameRightPanels:insertChild(1, panel)
  panel:setId("rightPanel" .. (gameRightPanels:getChildCount()))
  panel.isRightPanel = true
  panel.panelId = gameRightPanels:getChildCount()
  refreshViewMode()
end

local function addLeftPanel()
  if gameLeftPanels:getChildCount() >= 4 then
    return
  end
  local panel = g_ui.createWidget('GameSidePanel')
  gameLeftPanels:addChild(panel)
  panel:setId("leftPanel" .. (gameLeftPanels:getChildCount()))
  panel.isLeftPanel = true
  panel.panelId = gameLeftPanels:getChildCount()
  refreshViewMode()
end

local function removeRightPanel()
  if gameRightPanels:getChildCount() <= 1 then
    return
  end
  local panel = gameRightPanels:getChildByIndex(1)
  panel:moveTo(gameRightPanels:getChildByIndex(2))
  gameRightPanels:removeChild(panel)
  refreshViewMode()
end

local function removeLeftPanel()
  if gameLeftPanels:getChildCount() == 0 then
    return
  end
  local panel = gameLeftPanels:getChildByIndex(-1)
  if gameLeftPanels:getChildCount() >= 2 then
    panel:moveTo(gameLeftPanels:getChildByIndex(-2))
  else
    panel:moveTo(gameRightPanels:getChildByIndex(1))
  end
  gameLeftPanels:removeChild(panel)
  refreshViewMode()
end

function getBottomPanel()
  return gameBottomPanel
end

function getLeftActionPanel()
  return gameLeftActionPanel
end

function refreshViewMode()  
  local classic = g_settings.getBoolean("classicView") and not g_app.isMobile()
  local rightPanels = g_settings.getNumber("rightPanels") - gameRightPanels:getChildCount()
  local leftPanels = g_settings.getNumber("leftPanels") - gameLeftPanels:getChildCount()

  while rightPanels ~= 0 do
    if rightPanels > 0 then
      addRightPanel()
      rightPanels = rightPanels - 1
    else
      removeRightPanel()
      rightPanels = rightPanels + 1
    end
  end
  while leftPanels ~= 0 do
    if leftPanels > 0 then
      addLeftPanel()
      leftPanels = leftPanels - 1
    else
      removeLeftPanel()
      leftPanels = leftPanels + 1
    end
  end
  
  local showTopLeftPanel = g_settings.getBoolean("showTopLeftPanel")
  local showTopRightPanel = g_settings.getBoolean("showTopRightPanel")
  
  local leftPanelCount = g_settings.getNumber("leftPanels")
  
  if showTopLeftPanel and leftPanelCount < 2 then
    showTopLeftPanel = false
    modules.client_options.setOption("showTopLeftPanel", false)
  end

  local TopLeftPanel = getTopLeftPanel()
  local TopLeftPanelParent = TopLeftPanel:getParent()
  if showTopLeftPanel then

    local height = tonumber(g_settings.get(TopLeftPanel:getId() .. 'Height'))
    if height and TopLeftPanel:getHeight() ~= height then
      TopLeftPanelParent:setHeight(height)
    end
    if TopLeftPanelParent:getHeight() < 1 then
      TopLeftPanelParent:setHeight(200)
    end
    
    TopLeftPanel:setOn(true)
    TopLeftPanelParent:setWidth(leftPanelCount * 176)
    TopLeftPanelParent:setMarginTop(1)
  else
    -- remove
    if gameLeftPanels:getChildCount() >= 2 then
      TopLeftPanel:moveTo(gameLeftPanels:getChildByIndex(-2))
    else
      TopLeftPanel:moveTo(gameRightPanels:getChildByIndex(1))
    end
    TopLeftPanel:setOn(false)
    TopLeftPanelParent:setHeight(0)
    TopLeftPanelParent:setMarginTop(2)
  end

  local rightPanelCount = g_settings.getNumber("rightPanels")

  if showTopRightPanel and rightPanelCount < 2 then
    showTopRightPanel = false
    modules.client_options.setOption("showTopRightPanel", false)
  end

  local TopRightPanel = getTopRightPanel()
  local TopRightPanelParent = TopRightPanel:getParent()
  if showTopRightPanel then

    local height = tonumber(g_settings.get(TopRightPanel:getId() .. 'Height'))
    if height and TopRightPanel:getHeight() ~= height then
      TopRightPanelParent:setHeight(height)
    end
    if TopRightPanelParent:getHeight() < 1 then
      TopRightPanelParent:setHeight(200)
    end

    TopRightPanel:setOn(true)
    TopRightPanelParent:setWidth(rightPanelCount * 176)
    TopRightPanelParent:setMarginTop(1)
  else
    -- remove
    if gameRightPanels:getChildCount() >= 2 then
      TopRightPanel:moveTo(gameRightPanels:getChildByIndex(2))
    else
      TopRightPanel:moveTo(gameRightPanels:getChildByIndex(1))
    end
    TopRightPanel:setOn(false)
    TopRightPanelParent:setHeight(0)
    TopRightPanelParent:setMarginTop(2)
  end

  -- leftPanelCount, rightPanelCount

  if leftPanelCount == 0 then
    gameRootPanel.backLeft:setOn(false)
  else
    gameRootPanel.backLeft:setOn(true)
  end
  
  if rightPanelCount == 1 then
    gameRootPanel.backRight:setOn(false)
  else
    gameRootPanel.backRight:setOn(true)
  end


  updatePanels()
  
  if not g_game.isOnline() then
    return
  end

  local minimumWidth = (g_settings.getNumber("rightPanels") + g_settings.getNumber("leftPanels") - 1) * 200 + 200
  minimumWidth = math.max(minimumWidth, g_resources.getLayout() == "mobile" and 640 or 800)
  g_window.setMinimumSize({ width = minimumWidth, height = (g_resources.getLayout() == "mobile" and 360 or 600)})
  if g_window.getWidth() < minimumWidth then
    local oldPos = g_window.getPosition()
    local size = { width = minimumWidth, height = g_window.getHeight() }
    g_window.resize(size)
    g_window.move(oldPos)
  end

  for i=1,gameRightPanels:getChildCount()+gameLeftPanels:getChildCount() do
    local panel
    if i > gameRightPanels:getChildCount() then
      panel = gameLeftPanels:getChildByIndex(i - gameRightPanels:getChildCount())
    else
      panel = gameRightPanels:getChildByIndex(i)
    end
    if classic then
      panel:setImageColor('white')
    else
      panel:setImageColor('alpha')
    end
  end
  
  if classic then
    gameRightPanels:setMarginTop(0)
    gameLeftPanels:setMarginTop(0)
    gameMapPanel:setMarginLeft(0)
    gameMapPanel:setMarginRight(0)
    gameMapPanel:setMarginTop(0)
  end

  gameMapPanel:setVisibleDimension({ width = 15, height = 11 })
  
  if classic then  
    g_game.changeMapAwareRange(19, 15)
    gameMapPanel:addAnchor(AnchorLeft, 'gameLeftActionPanel', AnchorRight)
    gameMapPanel:addAnchor(AnchorRight, 'gameRightPanels', AnchorLeft)
    gameMapPanel:addAnchor(AnchorBottom, 'gameBottomPanel', AnchorTop)
    gameMapPanel:addAnchor(AnchorTop, 'parent', AnchorTop)
    gameMapPanel:setKeepAspectRatio(true)
    gameMapPanel:setLimitVisibleRange(false)
    gameMapPanel:setZoom(11)
    gameMapPanel:setOn(false) -- frame

    modules.client_topmenu.getTopMenu():setImageColor('white')
  
    if modules.game_console then
      modules.game_console.switchMode(false)
    end
  else
    g_game.changeMapAwareRange(31, 21)
    gameMapPanel:fill('parent')
    gameMapPanel:setKeepAspectRatio(false)
    gameMapPanel:setLimitVisibleRange(false)
    gameMapPanel:setOn(true)
    if g_app.isMobile() then
      gameMapPanel:setZoom(11)
    else
      gameMapPanel:setZoom(15)
    end
               
    modules.client_topmenu.getTopMenu():setImageColor('#ffffff66')  
    if g_app.isMobile() then
      gameMapPanel:setMarginTop(-32)   
    end
    if modules.game_console then
      modules.game_console.switchMode(true)
    end
  end
--  if modules.game_actionbar then
--    modules.game_actionbar.switchMode(not classic)    
--  end
  
  if g_settings.getBoolean("cacheMap") then
    g_game.enableFeature(GameBiggerMapCache)
  end
  
  updateSize()
end

function limitZoom()
  limitedZoom = true
end

function updateSize()
  if g_app.isMobile() then return end

  local classic = g_settings.getBoolean("classicView")
  local height = gameMapPanel:getHeight()
  local width = gameMapPanel:getWidth()
     
  if not classic then
    local rheight = gameRootPanel:getHeight()
    local rwidth = gameRootPanel:getWidth()

    local dimenstion = gameMapPanel:getVisibleDimension()  
    local zoom = gameMapPanel:getZoom()  
    local awareRange = g_map.getAwareRange()
    local dheight = dimenstion.height
    local dwidth = dimenstion.width
    local tileSize = rheight / dheight
    local maxWidth = tileSize * (awareRange.width + 1)
    if g_game.getFeature(GameChangeMapAwareRange) and g_game.getFeature(GameNewWalking) then
      maxWidth = tileSize * (awareRange.width - 1)
    end
    gameMapPanel:setMarginTop(-tileSize)
    if modules.game_stats then
      modules.game_stats.ui:setMarginTop(tileSize)
    end
    if g_settings.getBoolean("cacheMap") then
      gameMapPanel:setMarginLeft(0)
      gameMapPanel:setMarginRight(0)    
    else
      local margin = math.max(0, math.floor((rwidth - maxWidth) / 2))
      gameMapPanel:setMarginLeft(margin)
      gameMapPanel:setMarginRight(margin)
    end
  else
    if modules.game_stats then
      modules.game_stats.ui:setMarginTop(0)
    end  
  end
  --[[
    local maxWidth = math.floor(height * 2)
    local extraMargin = 0
    if width >= maxWidth then
      extraMargin = math.ceil((width - maxWidth) / 2)
    end
    local bottomMaxWidth = 1200  -- something broken, it's not pixels
    local bottomMargin = 0
    if width > bottomMaxWidth then
      bottomMargin = math.ceil((width - bottomMaxWidth) / 2)
    end
    gameMapPanel:setMarginLeft(extraMargin)
    gameMapPanel:setMarginRight(extraMargin) 
  ]]
end

function setupLeftActions()
  if not g_app.isMobile() then return end
  for _, widget in ipairs(gameLeftActions:getChildren()) do
    widget.image:setChecked(false)
    widget.lastClicked = 0
    widget.onClick = function()
      if widget.image:isChecked() then
        widget.image:setChecked(false)
        if widget.doubleClickAction and widget.lastClicked + 200 > g_clock.millis() then
          widget.doubleClickAction()
        end
        return
      end
      resetLeftActions()
      widget.image:setChecked(true)
      widget.lastClicked = g_clock.millis()
    end
  end
  if gameLeftActions.use then
    gameLeftActions.use.doubleClickAction = function()
      local player = g_game.getLocalPlayer()
      local dir = player:getDirection()
      local usePos = player:getPrewalkingPosition(true)
      if dir == North then
        usePos.y = usePos.y - 1
      elseif dir == East then
        usePos.x = usePos.x + 1
      elseif dir == South then
        usePos.y = usePos.y + 1
      elseif dir == West then
        usePos.x = usePos.x - 1
      end
      local tile = g_map.getTile(usePos)
      if not tile then return end
      local thing = tile:getTopUseThing()
      if thing then
        g_game.use(thing)
      end
    end
  end
  if gameLeftActions.attack then
    gameLeftActions.attack.doubleClickAction = function()
      local battlePanel = modules.game_battle.battlePanel
      local attackedCreature = g_game.getAttackingCreature()
      local child = battlePanel:getFirstChild()
      if child and (not child.creature or not child:isOn()) then
        child = nil
      end
      if child then
        g_game.attack(child.creature)
      else
        g_game.attack(nil)
      end
    end
  end
  if gameLeftActions.follow then
    gameLeftActions.follow.doubleClickAction = function()
      local battlePanel = modules.game_battle.battlePanel
      local attackedCreature = g_game.getAttackingCreature()
      local child = battlePanel:getFirstChild()
      if child and (not child.creature or not child:isOn()) then
        child = nil
      end
      if child then
        g_game.follow(child.creature)
      else
        g_game.follow(nil)
      end
    end
  end
  if gameLeftActions.look then
    gameLeftActions.look.doubleClickAction = function()
      local battlePanel = modules.game_battle.battlePanel
      local attackedCreature = g_game.getAttackingCreature()
      local child = battlePanel:getFirstChild()
      if child and (not child.creature or child:isHidden()) then
        child = nil
      end
      if child then
        g_game.look(child.creature)
      end
    end
  end  
  if not gameLeftActions.chat then return end
  gameLeftActions.chat.onClick = function()
    if gameBottomPanel:getHeight() <= 5 then
      gameBottomPanel:setHeight(90)
    else
      gameBottomPanel:setHeight(0)    
    end
  end
end

function resetLeftActions()
  for _, widget in ipairs(gameLeftActions:getChildren()) do
    widget.image:setChecked(false)
    widget.lastClicked = 0
  end
end

function getLeftAction()
  for _, widget in ipairs(gameLeftActions:getChildren()) do
    if widget.image:isChecked() then
      return widget:getId()
    end
  end
  return ""
end

function isChatVisible()
  return gameBottomPanel:getHeight() >= 5
end

-- ===== pbOT: janela de autoloot (portado do old_pbOT_Client) =====
local autolootWindow, autolootItemsList, autolootAcceptButton, autolootTextEdit = nil, nil, nil, nil

function onUpdateAutoloot(localPlayer, id, name, remove)
  if not autolootItemsList then return end
  local widget = autolootItemsList:getChildById(tostring(id))
  if remove then
    if widget then widget:destroy() end
  elseif not widget then
    widget = g_ui.createWidget('AutolootItem', autolootItemsList)
    widget.name = name
    widget:setId(tostring(id))
    widget:getChildById('item'):setItemId(id)
    widget:getChildById('name'):setText(name)
  end
  if autolootTextEdit then autolootTextEdit:clearText() end
end

function openAutolootWindow()
  if autolootWindow then autolootWindow:raise() autolootWindow:focus() return end
  autolootWindow = g_ui.displayUI('auto_loot_window')
  autolootItemsList = autolootWindow:getChildById('itemsList')
  autolootAcceptButton = autolootWindow:getChildById('addButton')
  autolootTextEdit = autolootWindow:getChildById('textEdit')
  local localPlayer = g_game.getLocalPlayer()
  if localPlayer then
    for id, name in pairs(localPlayer:getAutolootItems()) do
      onUpdateAutoloot(localPlayer, id, name, false)
    end
  end
  autolootTextEdit:focus()
end

function closeAutolootWindow()
  if not autolootWindow then return end
  autolootWindow:destroy()
  autolootWindow, autolootItemsList, autolootAcceptButton, autolootTextEdit = nil, nil, nil, nil
end

function updateAutolootTextEdit(self)
  if autolootAcceptButton then autolootAcceptButton:setEnabled(self:getText() ~= '') end
end

function updateAutolootSearch(self)
  if not autolootItemsList then return end
  local text = self:getText():lower()
  for _, widget in pairs(autolootItemsList:getChildren()) do
    widget:setVisible(text == '' or (widget.name or ''):lower():find(text, 1, true) ~= nil)
  end
end

function addToAutolootList()
  if not autolootWindow then return end
  local localPlayer = g_game.getLocalPlayer()
  local text = autolootTextEdit:getText()
  if text == '' or not localPlayer then return end
  if tonumber(text) then
    localPlayer:addAutoLoot(tonumber(text), '') -- client id
  else
    localPlayer:addAutoLoot(0, text) -- nome do item
  end
end

function removeFromAutolootList(widget)
  local localPlayer = g_game.getLocalPlayer()
  if localPlayer then localPlayer:removeAutoLoot(tonumber(widget:getId()), '') end
end
