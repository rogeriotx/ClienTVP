-- Janela de addons do NPC "Addon Items Seller" / "Varkhal".
-- Abre quando o jogador diz "trade" ao NPC. Servidor: data/lib/custom/addon_trade.lua
-- e data/scripts/customs/addons/addon_trade_opcode.lua.
-- Adaptado do modulo game_outfitcollection (Demonic Avengers).

local OPCODE = 113
local MAX_DISTANCE = 3
local PREVIEW_COLORS = { head = 78, body = 69, legs = 58, feet = 76 }

local window
local confirmWindow
local outfits = {}   -- lista na ordem enviada pelo servidor
local byKey = {}
local money = 0
local goldClientId = 3031
local crystalClientId = 3043
local ccValue = 10000
local selectedKey
local selectedAddon = 1
local openPosition
local lastResult     -- { success = bool, message = string } da ultima compra

local function send(action, data)
  local protocol = g_game.getProtocolGame()
  if protocol then
    protocol:sendExtendedOpcode(OPCODE, json.encode({ action = action, data = data or {} }))
  end
end

local function closeConfirm()
  local current = confirmWindow
  confirmWindow = nil
  if current then current:destroy() end
end

local function makeOutfit(lookType, addons)
  return {
    type = lookType,
    head = PREVIEW_COLORS.head, body = PREVIEW_COLORS.body,
    legs = PREVIEW_COLORS.legs, feet = PREVIEW_COLORS.feet,
    addons = addons
  }
end

local function addonName(index)
  return index == 1 and tr('First Addon') or tr('Second Addon')
end

local function canBuy(addon)
  if not addon or addon.owned then return false end
  for _, req in ipairs(addon.items) do
    if req.have < req.count then return false end
  end
  return money >= (addon.cost or 0)
end

local function fillRequirement(card, req)
  card.item:setItemId(req.clientId)
  card.item:setItemCount(math.min(req.count, 100))
  card.name:setText(req.name)
  card.count:setText(string.format("%d / %d", math.min(req.have, req.count), req.count))
  card.count:setColor(req.have >= req.count and "#55ff55" or "#ff7777")
  card:setTooltip(string.format("%s\n%d / %d", req.name, req.have, req.count))
end

-- Texto do preco: "5 crystal coins" quando fecha em cc, senao em gold.
local function costText(cost)
  if cost % ccValue == 0 then
    local cc = cost / ccValue
    return string.format("%d crystal coin%s", cc, cc == 1 and "" or "s")
  end
  return string.format("%d gold coins", cost)
end

local function fillGold(card, cost)
  local inCC = cost % ccValue == 0
  card.item:setItemId(inCC and crystalClientId or goldClientId)
  card.item:setItemCount(inCC and math.min(cost / ccValue, 100) or 100)
  card.name:setText(inCC and tr('Crystal Coins') or tr('Gold'))
  if inCC then
    -- o jogador pode pagar com qualquer moeda; mostra o total que tem convertido em cc
    card.count:setText(string.format("%s / %d", tostring(math.floor(money / ccValue * 10) / 10), cost / ccValue))
  else
    card.count:setText(string.format("%d / %d", math.min(money, cost), cost))
  end
  card.count:setColor(money >= cost and "#55ff55" or "#ff7777")
  card:setTooltip(costText(cost) .. ' - ' .. tr('paid with any coins (gold, platinum or crystal).'))
end

local function refreshDetails()
  local outfit = selectedKey and byKey[selectedKey]
  local details = window.details
  if not outfit then return end

  local addon = outfit.addons[selectedAddon]
  details.preview:setOutfit(makeOutfit(outfit.lookType, selectedAddon))
  details.preview:setAnimate(true)
  details.preview:setCenter(true)
  details.outfitName:setText(outfit.name .. " Outfit")

  for index, tab in ipairs({ details.firstTab, details.secondTab }) do
    local data = outfit.addons[index]
    tab:setOn(index == selectedAddon)
    tab:setText(addonName(index) .. ((data and data.owned) and " (owned)" or ""))
  end

  local list = details.requirements
  list:destroyChildren()
  if addon then
    for _, req in ipairs(addon.items) do
      fillRequirement(g_ui.createWidget('AddonRequirementCard', list), req)
    end
    if (addon.cost or 0) > 0 then
      fillGold(g_ui.createWidget('AddonRequirementCard', list), addon.cost)
    end
  end

  local buyable = canBuy(addon)
  local owned = addon and addon.owned
  if lastResult then
    details.status:setText(lastResult.message)
    details.status:setColor(lastResult.success and "#55ff55" or "#ff7777")
  elseif owned then
    details.status:setText(tr('You already have this addon.'))
    details.status:setColor("#55ff55")
  elseif buyable then
    details.status:setText(tr('Ready to unlock'))
    details.status:setColor("#f0d27a")
  else
    details.status:setText(tr('Missing required items'))
    details.status:setColor("#ff7777")
  end

  details.purchase:setEnabled(buyable)
  details.purchase:setText(owned and tr('Owned') or tr('Purchase'))
end

local function refreshTiles()
  local tiles = window.tiles
  tiles:destroyChildren()
  for _, outfit in ipairs(outfits) do
    local tile = g_ui.createWidget('AddonOutfitTile', tiles)
    local ownedCount = (outfit.addons[1] and outfit.addons[1].owned and 1 or 0)
      + (outfit.addons[2] and outfit.addons[2].owned and 1 or 0)
    tile.outfitKey = outfit.key
    tile.creature:setOutfit(makeOutfit(outfit.lookType, 3))
    tile.creature:setAnimate(false)
    tile.creature:setCenter(true)
    tile.ownedMark:setText(ownedCount == 2 and "2" or (ownedCount == 1 and "1" or ""))
    tile:setTooltip(string.format("%s Outfit\n%d/2 addons", outfit.name, ownedCount))
    tile:setChecked(outfit.key == selectedKey)
    tile.onClick = function() selectOutfit(outfit.key) end
  end
end

-- Pede ao servidor para reler itens e dinheiro. Agrupa cliques seguidos num pedido so.
local refreshEvent
local function cancelRefresh()
  if refreshEvent then
    removeEvent(refreshEvent)
    refreshEvent = nil
  end
end

local function requestRefresh()
  cancelRefresh()
  refreshEvent = scheduleEvent(function()
    refreshEvent = nil
    if window and window:isVisible() and g_game.isOnline() then
      send('refresh')
    end
  end, 150)
end

function selectOutfit(key)
  if not window or not byKey[key] then return end
  requestRefresh()
  if key ~= selectedKey then
    lastResult = nil
    selectedKey = key
    -- abre direto no primeiro addon que falta
    local outfit = byKey[key]
    selectedAddon = (outfit.addons[1] and outfit.addons[1].owned and outfit.addons[2]) and 2 or 1
  end
  for _, tile in ipairs(window.tiles:getChildren()) do
    tile:setChecked(tile.outfitKey == key)
  end
  refreshDetails()
end

function selectAddon(index)
  if not window then return end
  requestRefresh()
  if index ~= selectedAddon then lastResult = nil end
  selectedAddon = index
  refreshDetails()
end

local function rebuild()
  if not selectedKey or not byKey[selectedKey] then
    selectedKey = outfits[1] and outfits[1].key or nil
  end
  refreshTiles()
  if selectedKey then refreshDetails() end
end

local function onExtendedOpcode(protocol, code, buffer)
  local ok, payload = pcall(function() return json.decode(buffer) end)
  if not ok or type(payload) ~= 'table' then return end
  local data = type(payload.data) == 'table' and payload.data or {}

  if payload.action == 'clear' then
    outfits, byKey = {}, {}
  elseif payload.action == 'outfit' then
    local outfit = {
      key = tostring(data.key or ""),
      name = tostring(data.name or ""),
      lookType = tonumber(data.lookType) or 128,
      addons = {}
    }
    for index, addon in ipairs(data.addons or {}) do
      local items = {}
      for _, req in ipairs(addon.items or {}) do
        items[#items + 1] = {
          id = tonumber(req.id) or 0,
          clientId = tonumber(req.clientId) or 0,
          count = tonumber(req.count) or 0,
          have = tonumber(req.have) or 0,
          name = tostring(req.name or "Item")
        }
      end
      outfit.addons[index] = { owned = addon.owned == true, cost = tonumber(addon.cost) or 0, items = items }
    end
    outfits[#outfits + 1] = outfit
    byKey[outfit.key] = outfit
  elseif payload.action == 'done' then
    money = tonumber(data.money) or 0
    goldClientId = tonumber(data.goldClientId) or goldClientId
    crystalClientId = tonumber(data.crystalClientId) or crystalClientId
    ccValue = tonumber(data.ccValue) or ccValue
    if data.show then
      lastResult = nil
      local player = g_game.getLocalPlayer()
      openPosition = player and player:getPosition() or nil
    end
    if not window then return end
    rebuild()
    if data.show then
      window:show()
      window:raise()
      window:focus()
    end
  elseif payload.action == 'result' then
    lastResult = { success = data.success == true, message = tostring(data.message or "") }
    if window and window:isVisible() then refreshDetails() end
  end
end

function purchase()
  local outfit = selectedKey and byKey[selectedKey]
  local addon = outfit and outfit.addons[selectedAddon]
  if not canBuy(addon) then return end
  closeConfirm()

  local lines = {}
  for _, req in ipairs(addon.items) do
    lines[#lines + 1] = string.format("%d %s", req.count, req.name)
  end
  if addon.cost > 0 then
    lines[#lines + 1] = costText(addon.cost)
  end

  local key, index = outfit.key, selectedAddon
  local function confirm()
    closeConfirm()
    send('purchase', { key = key, addon = index })
  end
  confirmWindow = displayGeneralBox(
    tr('Unlock addon'),
    string.format("%s - %s\n\nThe following will be removed:\n%s\n\nUnlock this addon?",
      outfit.name, addonName(index), table.concat(lines, "\n")),
    {
      { text = tr('Purchase'), callback = confirm },
      { text = tr('Cancel'), callback = closeConfirm }
    },
    confirm,
    closeConfirm
  )
end

function close()
  cancelRefresh()
  closeConfirm()
  if window and window:isVisible() then
    window:hide()
    if g_game.isOnline() then send('close') end
  end
  openPosition = nil
  lastResult = nil
end

local function onPositionChange(player, position)
  if not window or not window:isVisible() or not openPosition or not position then return end
  if position.z ~= openPosition.z
    or math.abs(position.x - openPosition.x) > MAX_DISTANCE
    or math.abs(position.y - openPosition.y) > MAX_DISTANCE then
    close()
  end
end

local function onGameEnd()
  cancelRefresh()
  closeConfirm()
  if window then window:hide() end
  openPosition = nil
  lastResult = nil
end

function init()
  ProtocolGame.registerExtendedOpcode(OPCODE, onExtendedOpcode)
  window = g_ui.displayUI('addontrade')
  if not window then
    print("ERROR: game_addontrade UI could not be loaded.")
    return
  end
  window:hide()
  connect(g_game, { onGameEnd = onGameEnd })
  connect(LocalPlayer, { onPositionChange = onPositionChange })
end

function terminate()
  cancelRefresh()
  ProtocolGame.unregisterExtendedOpcode(OPCODE, onExtendedOpcode)
  disconnect(g_game, { onGameEnd = onGameEnd })
  disconnect(LocalPlayer, { onPositionChange = onPositionChange })
  closeConfirm()
  if window then
    window:destroy()
    window = nil
  end
end
