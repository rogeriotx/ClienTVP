-- Exaltation Forge: janela do TibinOT (classes/Forge.lua + styles/*) ligada ao servidor
-- pelo extended opcode 93 em JSON. O TibinOT usava pacotes nativos de forja (12.x) que o
-- TVP nao tem; este arquivo faz essa ponte.
--
-- cliente -> servidor: open | fusion | transfer | convert | history
-- servidor -> cliente: config | open | resources | result | history | error
--                      carriers | carrier_add | carrier_remove (icone nos monstros com dust)

local FORGE_OPCODE = 93

forgeButton = nil
forgeWindow = nil
mainPanel = nil
fusionMenu = nil
transferMenu = nil
conversionMenu = nil
historyMenu = nil
resultWindow = nil

selectedItemFusionRadio = nil
selectedConvergenceFusionRadio = nil
selectedItemFusionConvectionRadio = nil

-- tipos de recurso (so existem neste modulo)
ResourceBank = 0
ResourceInventary = 1
ResourceForgeDust = 2
ResourceForgeSlivers = 3
ResourceForgeExaltedCore = 4

-- client ids dos itens da forja, enviados pelo servidor no 'config'
ForgeIds = { dust = 0, sliver = 0, core = 0, gold = 0 }

local resources = {}
local itemInfo = {}       -- [clientId] = { cls = classificacao, cat = categoria de slot }
local fusionChances = {}  -- [tier] = chance %
local transferCosts = {}  -- [classe][tier destino] = { gold, cores }

-- ---------------------------------------------------------------- helpers usados por classes/Forge.lua
function forgeResource(resourceType)
  return resources[resourceType] or 0
end

function forgeDustText()
  return forgeResource(ResourceForgeDust) .. '/' .. (ForgeSystem.maxPlayerDust or 100)
end

function forgeClassification(clientId)
  local info = itemInfo[clientId]
  return info and info.cls or 0
end

function getItemCategoryBySlot(clientId)
  local info = itemInfo[clientId]
  return info and info.cat or -1
end

function forgeFusionChance(tier)
  return fusionChances[tier] or 0
end

function forgeTransferCost(classification, tier)
  local costs = transferCosts[classification] and transferCosts[classification][tier]
  if not costs then
    return 0, 0
  end
  return costs.gold or 0, costs.cores or 0
end

-- setColoredText deste client recebe a lista {texto, cor, texto, cor}
function buildColoredText(list)
  return list
end

function setStringColor(t, text, color)
  table.insert(t, text)
  table.insert(t, color)
end

function formatMoney(value, separator)
  value = math.floor(tonumber(value) or 0)
  separator = separator or ","
  local s = tostring(math.abs(value))
  local out = s:reverse():gsub("(%d%d%d)", "%1" .. separator):reverse()
  if out:sub(1, 1) == separator then
    out = out:sub(2)
  end
  return (value < 0 and "-" or "") .. out
end

-- ---------------------------------------------------------------- envio
local function sendAction(action, data)
  local protocol = g_game.getProtocolGame()
  if not protocol then
    return
  end
  protocol:sendExtendedOpcode(FORGE_OPCODE, json.encode({ action = action, data = data or {} }))
end

function sendForgeFusion(convergence, itemId, tier, otherItemId, improveChance, reduceLoss)
  sendAction("fusion", {
    convergence = convergence and true or false,
    itemId = itemId,
    tier = tier,
    otherItemId = otherItemId or 0,
    improveChance = improveChance and true or false,
    reduceLoss = reduceLoss and true or false,
  })
end

function sendForgeTransfer(convergence, itemId, tier, otherItemId)
  sendAction("transfer", {
    convergence = convergence and true or false,
    itemId = itemId,
    tier = tier,
    otherItemId = otherItemId or 0,
  })
end

-- 2 = dust -> slivers, 3 = slivers -> exalted core, 4 = aumentar limite de dust
function sendForgeConverter(conversionType)
  sendAction("convert", { type = conversionType })
end

function requestForgeHistory()
  sendAction("history", { page = 1 })
end


-- ---------------------------------------------------------------- criaturas influenciadas e diabolicas
-- Servidor: data/scripts/customs/Exalted Forge/forge_creatures.lua
-- Influenciadas: estrelas em piramide (1 a 5) ao lado da barra de vida.
-- Diabolicas: piramide de 5 estrelas com "!" laranja.
-- As duas recebem um shader no outfit, com a cor conforme as estrelas (STAR_SHADERS).
local STAR_PATH = '/modules/game_forge/img/stars/pyramid_%d'
local FIEND_PATH = '/modules/game_forge/img/stars/pyramid_fiend'
-- cor do shader por quantidade de estrelas (diabolica = 5 estrelas)
local STAR_SHADERS = {
  [1] = 'White Energizer',
  [2] = 'Green Energizer',
  [3] = 'Blue Energizer',
  [4] = 'Purple Energizer',
  [5] = 'Orange Energizer',
}

local function markShader(entry)
  local stars = entry.fiend and 5 or math.max(1, math.min(5, entry.stars or 1))
  return STAR_SHADERS[stars]
end
local INFLUENCED_STAR = 200 -- valor que o gamelib nao conhece (1-3 trocam imagem e shader)
local dustCarriers = {} -- [id] = { stars = n } ou { fiend = true }

-- setOutfit chama onOutfitChange; a trava impede que o nosso proprio setOutfit dispare a
-- reaplicacao (laco infinito quando o outfit e um item: o client ignora o shader e o valor nao fica)
local applyingShader = false

local function setShader(creature, shader)
  if applyingShader then
    return
  end
  local outfit = creature:getOutfit()
  if (outfit.shader or '') ~= shader then
    outfit.shader = shader
    applyingShader = true
    pcall(function() creature:setOutfit(outfit) end)
    applyingShader = false
  end
end

local function clearMark(creature)
  creature:setStar(0)
  creature:setEmblem(0)
  setShader(creature, '')
end

local applyingMark = false

local function applyMark(creature, entry)
  if applyingMark then
    return
  end
  applyingMark = true
  local texture
  if entry.fiend then
    texture = FIEND_PATH
  elseif entry.stars and entry.stars > 0 then
    texture = string.format(STAR_PATH, math.min(5, entry.stars))
  end
  if texture then
    creature:setStar(INFLUENCED_STAR)
    creature:setStarTexture(texture)
    setShader(creature, markShader(entry))
  else
    clearMark(creature)
  end
  applyingMark = false
end

-- servidor manda [id, estrelas] (0 = diabolica); o formato antigo {id, stars/fiend} tambem vale
local function normalizeCarrier(entry)
  if type(entry) ~= 'table' then
    return nil
  end
  if entry.id then
    return entry
  end
  local id, stars = tonumber(entry[1]), tonumber(entry[2]) or 0
  if not id then
    return nil
  end
  if stars <= 0 then
    return { id = id, fiend = true }
  end
  return { id = id, stars = stars }
end

local function addDustCarriers(entries)
  for _, raw in ipairs(entries or {}) do
    local entry = normalizeCarrier(raw)
    if entry then
      dustCarriers[entry.id] = entry
      local creature = g_map.getCreatureById(entry.id)
      if creature then
        applyMark(creature, entry)
      end
    end
  end
end

local function removeDustCarriers(ids)
  for _, id in ipairs(ids or {}) do
    dustCarriers[id] = nil
    local creature = g_map.getCreatureById(id)
    if creature then
      clearMark(creature)
    end
  end
end

local function onCreatureAppear(creature)
  local entry = dustCarriers[creature:getId()]
  if entry then
    applyMark(creature, entry)
  end
end

-- O client zera a estrela toda vez que o servidor reenvia uma criatura que ja conhece
-- (teleporte, voltar para a tela, troca de andar) e nesse caso nao chama onAppear: reaplica aqui.
local function onCreatureStarChange(creature, star)
  if applyingMark or star == INFLUENCED_STAR then
    return
  end
  local entry = dustCarriers[creature:getId()]
  if entry then
    applyMark(creature, entry)
  end
end

-- o servidor reenvia o outfit (ex.: troca de aparencia) sem o shader: aplica de novo
local function onCreatureOutfitChange(creature, outfit)
  if applyingShader then
    return
  end
  local entry = dustCarriers[creature:getId()]
  if entry and (outfit.shader or '') ~= markShader(entry) then
    setShader(creature, markShader(entry))
  end
end

-- ---------------------------------------------------------------- janela
local function updateResourceLabels()
  if not forgeWindow then
    return
  end
  forgeWindow.sliversPanel.slivers:setText(forgeResource(ResourceForgeSlivers))
  forgeWindow.exaltedcorePanel.exaltedcore:setText(forgeResource(ResourceForgeExaltedCore))
  forgeWindow.dustPanel.dust:setText(forgeDustText())
  forgeWindow.moneyPanel.gold:setText(formatMoney(forgeResource(ResourceBank) + forgeResource(ResourceInventary), ","))
end

local function setButtonOn(state)
  if forgeButton and forgeButton.setOn then
    forgeButton:setOn(state)
  end
end

-- Enquanto a janela da forja (ou a do resultado) estiver aberta, so ela recebe clique e teclado:
-- mochilas e mapa ficam travados. O bau com o item chega na mochila antes de a animacao do
-- resultado terminar; a trava so sai ao fechar a janela.
local function lockWhileVisible(window)
  window.onVisibilityChange = function(widget, visible)
    if visible then
      widget:lock()
    else
      widget:unlock()
    end
  end
end

function init()
  ForgeSystem.tierLossBase = 10 -- substituido pelo 'config' do servidor
  g_ui.importStyle('styles/base')

  forgeWindow = g_ui.displayUI('forge')
  mainPanel = forgeWindow:getChildById('contentPanel')

  fusionMenu = g_ui.loadUI('styles/fusion', mainPanel)
  fusionMenu:hide()

  transferMenu = g_ui.loadUI('styles/transfer', mainPanel)
  transferMenu:hide()

  conversionMenu = g_ui.loadUI('styles/conversion', mainPanel)
  conversionMenu:hide()

  historyMenu = g_ui.loadUI('styles/history', mainPanel)
  historyMenu:hide()

  resultWindow = g_ui.displayUI('styles/result')
  resultWindow:hide()

  lockWhileVisible(forgeWindow)
  lockWhileVisible(resultWindow)

  -- recurso que o servidor nao tem: convergence transfer
  transferMenu.itemTransferPanel.mindPanel.convergenceCheckBox:hide()

  loadMenu('fusionMenu')
  forgeWindow:hide()

  ProtocolGame.registerExtendedOpcode(FORGE_OPCODE, onExtendedOpcode)
  connect(g_game, { onGameStart = onGameStart, onGameEnd = offlineForge })
  connect(Creature, { onAppear = onCreatureAppear, onOutfitChange = onCreatureOutfitChange, onStarChange = onCreatureStarChange })
  if g_game.isOnline() then
    onGameStart()
  end
end

function terminate()
  ForgeSystem.cancelResultEvents()
  ProtocolGame.unregisterExtendedOpcode(FORGE_OPCODE, onExtendedOpcode)
  disconnect(g_game, { onGameStart = onGameStart, onGameEnd = offlineForge })
  disconnect(Creature, { onAppear = onCreatureAppear, onOutfitChange = onCreatureOutfitChange, onStarChange = onCreatureStarChange })

  if selectedItemFusionRadio then selectedItemFusionRadio:destroy() end
  if selectedConvergenceFusionRadio then selectedConvergenceFusionRadio:destroy() end
  if selectedItemFusionConvectionRadio then selectedItemFusionConvectionRadio:destroy() end
  selectedItemFusionRadio, selectedConvergenceFusionRadio, selectedItemFusionConvectionRadio = nil, nil, nil

  if forgeWindow then
    forgeWindow:unlock()
    forgeWindow:destroy()
    forgeWindow = nil
  end
  if resultWindow then
    resultWindow:unlock()
    resultWindow:destroy()
    resultWindow = nil
  end
  forgeButton = nil
end

function onGameStart()
  if not forgeButton then
    local side = modules.game_sidemenu
    forgeButton = side and side.getForgeButton and side.getForgeButton()
      or modules.client_topmenu.addLeftGameToggleButton('forgeButton', tr('Exaltation Forge'), '/images/topbuttons/exaltation_forge', toggle)
  end
  dustCarriers = {}
  sendAction("carriers", {})
end

function toggle()
  if forgeWindow:isVisible() then
    hideForge()
  else
    sendAction("open", {})
  end
end

function hideForge()
  forgeWindow:hide()
  setButtonOn(false)
end

function show()
  if not forgeWindow:isVisible() then
    forgeWindow:show()
    forgeWindow:raise()
    forgeWindow:focus()
    loadMenu('fusionMenu')
  end
  setButtonOn(true)
  updateResourceLabels()
end

function loadMenu(menuId)
  fusionMenu:hide()
  transferMenu:hide()
  conversionMenu:hide()
  historyMenu:hide()

  local buttons = forgeWindow.panelButtons
  buttons:getChildById('fusionButton'):setChecked(menuId == 'fusionMenu')
  buttons:getChildById('transferButton'):setChecked(menuId == 'transferMenu')
  buttons:getChildById('conversionButton'):setChecked(menuId == 'conversionMenu')
  buttons:getChildById('historyButton'):setChecked(menuId == 'historyMenu')

  if menuId == 'fusionMenu' then
    fusionMenu:show()
    ForgeSystem.updateFusion()
  elseif menuId == 'transferMenu' then
    transferMenu:show()
    ForgeSystem.updateTransfer()
  elseif menuId == 'conversionMenu' then
    conversionMenu:show()
    ForgeSystem.updateConversion()
  elseif menuId == 'historyMenu' then
    historyMenu:show()
    requestForgeHistory()
  end

  updateResourceLabels()
end

-- dados novos do servidor com a janela aberta: refaz a aba que esta visivel
function refreshForgeMenu()
  if transferMenu:isVisible() then
    loadMenu('transferMenu')
  elseif conversionMenu:isVisible() then
    loadMenu('conversionMenu')
  elseif historyMenu:isVisible() then
    updateResourceLabels()
  else
    loadMenu('fusionMenu')
  end
end

function offlineForge()
  ForgeSystem.cancelResultEvents()
  if forgeWindow then
    forgeWindow:hide()
  end
  if resultWindow then
    resultWindow:hide()
  end
  setButtonOn(false)
  forgeButton = nil -- o botao pertence ao sidemenu e e recriado no proximo login
  ForgeSystem.inForgeFusion = false
  ForgeSystem.clearFusion()
  ForgeSystem.clearTransfer()

  ForgeSystem.fusionData = {}
  ForgeSystem.fusionConvergenceData = {}
  ForgeSystem.transferData = {}
  ForgeSystem.transferConvergenceData = {}
end

local function onResourcesChanged()
  if not forgeWindow then
    return
  end
  updateResourceLabels()
  ForgeSystem.checkFusionButton()
  ForgeSystem.updateConversion()
end

-- ---------------------------------------------------------------- recebimento
local function setResources(r)
  if type(r) ~= "table" then
    return
  end
  resources[ResourceBank] = r.bank or 0
  resources[ResourceInventary] = r.money or 0
  resources[ResourceForgeDust] = r.dust or 0
  resources[ResourceForgeSlivers] = r.slivers or 0
  resources[ResourceForgeExaltedCore] = r.cores or 0
  if r.dustLimit then
    ForgeSystem.maxPlayerDust = r.dustLimit
  end
  if r.dustRaiseCost then
    ForgeSystem.dustPrice = r.dustRaiseCost
    ForgeSystem.dustCost = r.dustRaiseCost
  end
end

local function onConfig(cfg)
  ForgeIds.dust = cfg.ids and cfg.ids.dust or 0
  ForgeIds.sliver = cfg.ids and cfg.ids.sliver or 0
  ForgeIds.core = cfg.ids and cfg.ids.core or 0
  ForgeIds.gold = cfg.ids and cfg.ids.gold or 0

  local classPrice = {}
  for _, entry in ipairs(cfg.classPrices or {}) do
    local tiers = {}
    for _, t in ipairs(entry.tiers or {}) do
      tiers[t.tier] = t.price
    end
    classPrice[entry.classId] = { entry.classId, tiers }
  end

  fusionChances = {}
  for _, t in ipairs(cfg.fusionChances or {}) do
    fusionChances[t.tier] = t.chance
  end

  transferCosts = {}
  for _, t in ipairs(cfg.transferCosts or {}) do
    transferCosts[t.classId] = transferCosts[t.classId] or {}
    transferCosts[t.classId][t.tier] = { gold = t.gold, cores = t.cores }
  end

  local convergencePrices = {}
  for _, t in ipairs(cfg.convergencePrices or {}) do
    convergencePrices[t.tier] = t.price
  end

  local sliversPerConversion = cfg.sliversPerConversion or 3
  ForgeSystem.init(classPrice, {}, convergencePrices, {},
    math.floor((cfg.dustPerConversion or 60) / sliversPerConversion), -- dust por sliver
    sliversPerConversion,
    cfg.sliversPerCore or 50,
    0, 0,                             -- custo do proximo aumento: vem em 'resources'
    cfg.dustMaxLimit or 300,          -- teto do limite de dust
    cfg.dustFusion or 100,
    cfg.dustConvergence or 130,
    cfg.dustTransfer or 100,
    0,                                -- convergence transfer: desativado
    0,                                -- chance base: varia por tier (forgeFusionChance)
    cfg.improveBonus or 15,
    cfg.tierLossReduced or 5)
  ForgeSystem.tierLossBase = cfg.tierLossBase or 10
  ForgeSystem.dustLevelStep = cfg.dustLimitStep or 20
end

local function onOpen(data)
  setResources(data.resources)

  itemInfo = {}
  for _, info in ipairs(data.itemInfo or {}) do
    itemInfo[info.id] = { cls = info.cls, cat = info.cat }
  end

  local fusionData = {}
  for _, item in ipairs(data.fusionItems or {}) do
    table.insert(fusionData, { item.id, item.tier, item.count })
  end

  local convergenceData = {}
  for _, item in ipairs(data.convergenceItems or {}) do
    table.insert(convergenceData, { item.id, item.tier, item.count })
  end

  -- atForge = false: janela aberta pelo botao, so consulta (o servidor tambem recusa as acoes)
  ForgeSystem.sideButton = not data.atForge
  forgeWindow:setText(data.atForge and tr('Exaltation Forge') or tr('Exaltation Forge (view only)'))

  local transferData = {}
  for _, donor in ipairs(data.transfers or {}) do
    local receivers = {}
    for _, receiver in ipairs(donor.receivers or {}) do
      receivers[receiver.id] = receiver.count
    end
    table.insert(transferData, { donor.id, donor.tier, donor.count, receivers })
  end

  ForgeSystem.onForgeData(fusionData, convergenceData, transferData, {}, ForgeSystem.maxPlayerDust or 100)
  updateResourceLabels()
end

local function onResult(r)
  setResources(r.resources)
  if r.actionType == 1 then
    ForgeSystem.onForgeTransfer(false, r.success, r.leftItemId, r.leftTier, r.rightItemId, r.rightTier)
  else
    ForgeSystem.onForgeFusion(r.convergence, r.success, r.leftItemId, r.leftTier, r.rightItemId, r.rightTier,
      r.bonus or 0, r.itemResult or 0, r.tierResult or 0, r.coreCount or 0)
  end
end

local function onHistory(data)
  local history = {}
  for _, h in ipairs(data.entries or {}) do
    table.insert(history, { h.createdAt, h.actionType, h.description })
  end
  ForgeSystem.onForgeHistory(history)
end

-- Mensagens grandes chegam em partes: "S" inicio, "P" meio, "E" fim (data/lib/core/player.lua no servidor).
local pendingBuffer = nil

function onExtendedOpcode(protocol, opcode, buffer)
  local status = buffer:sub(1, 1)
  if status == "S" then
    pendingBuffer = buffer:sub(2)
    return
  elseif status == "P" or status == "E" then
    if not pendingBuffer then
      return -- parte sem inicio (perdeu o S)
    end
    pendingBuffer = pendingBuffer .. buffer:sub(2)
    if status == "P" then
      return
    end
    buffer = pendingBuffer
    pendingBuffer = nil
  end

  local ok, decoded = pcall(json.decode, buffer)
  if not ok or type(decoded) ~= "table" then
    g_logger.error("[Forge] JSON invalido: " .. tostring(decoded))
    return
  end

  local action, data = decoded.action, decoded.data or {}
  if action == "config" then
    onConfig(data)
  elseif action == "open" then
    onOpen(data)
  elseif action == "resources" then
    setResources(data)
    onResourcesChanged()
  elseif action == "result" then
    onResult(data)
  elseif action == "history" then
    onHistory(data)
  elseif action == "carriers" then
    dustCarriers = {}
    addDustCarriers(data.entries)
  elseif action == "carrier_add" then
    addDustCarriers(data.entries)
  elseif action == "carrier_remove" then
    removeDustCarriers(data.ids)
  elseif action == "error" then
    ForgeSystem.inForgeFusion = false
    if data.resources then
      setResources(data.resources)
      onResourcesChanged()
    end
    local box = displayErrorBox(tr('Exaltation Forge'), data.message or tr('Action not possible.'))
    -- a janela da forja esta travada (so ela recebe clique): a caixa trava por cima dela;
    -- ao fechar, a trava volta para a janela da forja
    if box then
      box:lock()
    end
  end
end
