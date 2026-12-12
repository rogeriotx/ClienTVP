-- pbOT - Codex v3 (colecao estilo MIR4)
-- Servidor: data/scripts/customs/codex/codex.lua (extended opcode 150)
-- Mesmo arquivo no TVP e no old: o botao vai no sidemenu (TVP) ou no topmenu (old).
--
-- Janela: categorias (esquerda, com Favoritos) | entradas (meio, busca + Refresh + filtro de raridade)
--         | bonus acumulados (direita) | contadores no rodape.

local CODEX_OPCODE = 150

local SIDEMENU_ICON = '/images/topbuttons/sidepanel/bestiary' -- TVP (trocar quando houver icone proprio)
local TOPMENU_ICON = '/images/topbuttons/achievements'        -- old
local STAR_ON = '/images/game/prey/prey_star'
local STAR_OFF = '/images/game/prey/prey_nostar'

local RARITY_NAMES = { [1] = 'Common', [2] = 'Rare', [3] = 'Epic', [4] = 'Legendary', [5] = 'Brutal' }
local RARITY_COLORS = { [0] = '#c8c8c8', [1] = '#c8c8c8', [2] = '#4c9aff', [3] = '#c070ff', [4] = '#ffae00', [5] = '#ff4b4b' }
local SCOPE_PLAYER, SCOPE_ACCOUNT, SCOPE_TEMPORARY = 0, 1, 2

-- texto da raridade exigida (Common aceita tambem item sem raridade: quest, mapa)
local function rarityRule(rarity)
  if rarity == 1 then
    return 'Common ou sem raridade'
  end
  return RARITY_NAMES[rarity] or 'qualquer raridade'
end
local FAVORITE = 'Favorite'
local MAX_CARDS = 60 -- limite de cartoes desenhados de uma vez (busca ampla)
local MENU_CATEGORY = 'codex'
local MENU_BLOCK, MENU_UNBLOCK = 'Bloquear Codex', 'Desbloquear Codex'
local LOCK_REFRESH_MS = 1000

local COLOR_DONE, COLOR_READY, COLOR_PROGRESS, COLOR_NONE = '#5ee05e', '#ffd25a', '#5fb0ff', '#b0b0b0'

-- dificuldade de juntar os itens (1..5), calculada pelo tools/gen_codex.py a partir de drops, quests,
-- tasks e NPCs do servidor
local DIFFICULTY_NAMES = { 'Muito facil', 'Facil', 'Medio', 'Dificil', 'Muito dificil' }
local DIFFICULTY_COLORS = { '#5ee05e', '#a8e05e', '#ffd25a', '#ff9a3c', '#ff4b4b' }

codexWindow = nil
codexButton = nil

local defsRetryEvent = nil -- nova tentativa de pedir as definicoes (refresh)
local PREFETCH_DELAY_MS = 3000 -- pre-carga: pede as definicoes logo depois do login, com a janela fechada
local prefetchEvent = nil
local defs = nil          -- { stats = {{key, label, suffix, scale, group}}, entries = {...}, sources = {[clientId] = texto} }
local entriesById = {}
local categories = {}     -- ordem do menu (sem Favorite)
local progress = {}       -- [entryId] = {mask, completed, expiresAt}
local totals = {}         -- [statKey] = valor bruto
local ready = {}          -- [entryId] = mascara dos slots com item na mochila
local favorites = {}      -- [entryId] = true
local serverTimeOffset = 0
local currentCategory = nil
local currentRarity = 0   -- 0 = todas
local searchText = ''
local searchEvent = nil
local timerEvent = nil
local blocked = {}        -- [clientId] = true (tipos de item bloqueados para o Codex)
local hasBlocks = false
local lockEvent = nil
local lockCycle = nil
local unlockedRows = 99   -- linhas de receita liberadas (Codex Tome); servidor antigo nao manda = tudo aberto
local maxRows = 7
local readyEvent = nil    -- pede o progresso de novo quando a mochila muda com a janela aberta
local READY_REFRESH_MS = 1000

-- ------------------------------------------------------------------ util

local function sendServer(data)
  local protocol = g_game.getProtocolGame()
  if protocol then
    protocol:sendExtendedOpcode(CODEX_OPCODE, json.encode(data))
  end
end

local function serverNow()
  return os.time() + serverTimeOffset
end

local function hasBit(mask, slot)
  return math.floor((mask or 0) / (2 ^ slot)) % 2 == 1
end

local function formatDuration(seconds)
  seconds = math.max(0, math.floor(seconds))
  local d = math.floor(seconds / 86400)
  local h = math.floor(seconds % 86400 / 3600)
  local m = math.floor(seconds % 3600 / 60)
  local s = seconds % 60
  if d > 0 then return string.format('%dd %02dh', d, h) end
  if h > 0 then return string.format('%dh %02dm', h, m) end
  if m > 0 then return string.format('%dm %02ds', m, s) end
  return string.format('%ds', s)
end

-- stat = {key, label, suffix, scale, group}; percentuais chegam em centesimos (scale 100)
local function formatValue(stat, value)
  local number = value / (stat[4] or 1)
  local text
  if stat[3] == '%' then
    text = string.format('%.2f', number) -- como na referencia: +0.20%
  elseif number == math.floor(number) then
    text = string.format('%d', number)
  else
    text = string.format('%.2f', number)
  end
  return (value > 0 and '+' or '') .. text .. (stat[3] or '')
end

local function formatRewards(rewards, separator)
  local lines = {}
  for _, stat in ipairs(defs and defs.stats or {}) do
    local value = rewards[stat[1]]
    if value and value ~= 0 then
      lines[#lines + 1] = stat[2] .. ' ' .. formatValue(stat, value)
    end
  end
  return table.concat(lines, separator or '\n')
end

-- completed, mask (entregues), status ('done' | 'ready' | 'progress' | 'none'), prog
local function getEntryState(entry)
  local prog = progress[entry.id]
  local mask = prog and prog.mask or 0
  local completed = prog and prog.completed or false
  if completed and entry.scope == SCOPE_TEMPORARY and prog.expiresAt > 0 and prog.expiresAt <= serverNow() then
    completed, mask = false, 0
  end
  if completed then
    return true, mask, 'done', prog
  end

  local readyMask = ready[entry.id] or 0
  local registered, missing, missingReady = 0, 0, 0
  for _, req in ipairs(entry.reqs) do
    if hasBit(mask, req[1]) then
      registered = registered + 1
    else
      missing = missing + 1
      if hasBit(readyMask, req[1]) then
        missingReady = missingReady + 1
      end
    end
  end
  if missing > 0 and missingReady == missing then
    return false, mask, 'ready', prog
  elseif registered > 0 then
    return false, mask, 'progress', prog
  end
  return false, mask, 'none', prog
end

local function setStatus(text, color)
  if codexWindow then
    codexWindow.statusLabel:setText(text or '')
    codexWindow.statusLabel:setColor(color or '#ffcc66')
  end
end

local function confirm(message, callback)
  local box
  local function close() if box then box:destroy() box = nil end end
  box = displayGeneralBox(tr('Codex'), message, {
    { text = tr('Sim'), callback = function() close() callback() end },
    { text = tr('Nao'), callback = close },
  }, nil, close)
  if not box then return end
  -- ordem visual [Sim] [Nao] nos dois clients: o displayGeneralBox do TVP poe o primeiro botao a direita
  -- e os seguintes a esquerda dele; o do old_pbOT faz o contrario. Aqui os dois ficam iguais.
  local yes, no
  local holder = box:getChildById('buttonHolder') or box
  for _, child in ipairs(holder:getChildren()) do
    if child:getClassName() == 'UIButton' then
      if child:getText() == tr('Sim') then yes = child elseif child:getText() == tr('Nao') then no = child end
    end
  end
  if yes and no then
    yes:setId('codexConfirmYes')
    no:setId('codexConfirmNo')
    no:breakAnchors()
    no:setMarginLeft(0)
    no:setMarginRight(0)
    no:addAnchor(AnchorBottom, 'parent', AnchorBottom)
    no:addAnchor(AnchorRight, 'parent', AnchorRight)
    yes:breakAnchors()
    yes:setMarginLeft(0)
    yes:setMarginRight(10)
    yes:addAnchor(AnchorBottom, 'codexConfirmNo', AnchorBottom)
    yes:addAnchor(AnchorRight, 'codexConfirmNo', AnchorLeft)
  end
  -- a janela do Codex esta travada (so ela recebe clique): a caixa trava por cima dela;
  -- ao fechar, a trava volta para a janela do Codex
  box:lock()
end

-- Igual a forja: enquanto a janela do Codex estiver aberta, so ela recebe clique e teclado
-- (mochilas, mapa e outras janelas ficam travados). A trava sai ao fechar a janela.
local function lockWhileVisible(window)
  window.onVisibilityChange = function(widget, visible)
    if visible then
      widget:lock()
    else
      widget:unlock()
    end
  end
end

-- ------------------------------------------------------------------ cadeados (itens bloqueados)

local function isBlocked(clientId)
  return clientId and blocked[clientId] == true
end

local function decorateItem(widget)
  local item = widget:getItem()
  local lock = widget:getChildById('codexLock')
  if item and isBlocked(item:getId()) then
    if not lock then
      lock = g_ui.createWidget('CodexLock', widget)
      lock:setId('codexLock')
    end
  elseif lock then
    lock:destroy()
  end
end

local function walkItems(widget)
  for _, child in ipairs(widget:getChildren()) do
    if child:isVisible() then
      if child:getClassName() == 'UIItem' then
        decorateItem(child)
      else
        walkItems(child)
      end
    end
  end
end

function refreshLocks()
  lockEvent = nil
  if rootWidget then
    walkItems(rootWidget)
  end
end

-- varios eventos seguidos (abrir mochila, mover pilha) viram um refresh so
local function scheduleLockRefresh()
  if not lockEvent then
    lockEvent = scheduleEvent(refreshLocks, 50)
  end
end

local function setBlocks(ids)
  blocked = {}
  hasBlocks = false
  for _, id in ipairs(ids or {}) do
    blocked[tonumber(id)] = true
    hasBlocks = true
  end
  if lockCycle then
    removeEvent(lockCycle)
    lockCycle = nil
  end
  if hasBlocks then
    lockCycle = cycleEvent(refreshLocks, LOCK_REFRESH_MS)
  end
  scheduleLockRefresh()
end

local function menuItem(lookThing, useThing)
  local thing = useThing or lookThing
  if thing and thing.isItem and thing:isItem() then
    return thing
  end
  return nil
end

local function onMenuBlock(_, lookThing, useThing)
  local item = menuItem(lookThing, useThing)
  if item then
    sendServer({ action = 'block', clientId = item:getId() })
  end
end

local function onMenuUnblock(_, lookThing, useThing)
  local item = menuItem(lookThing, useThing)
  if item then
    sendServer({ action = 'unblock', clientId = item:getId() })
  end
end

local function canBlock(_, lookThing, useThing)
  local item = menuItem(lookThing, useThing)
  return g_game.isOnline() and item ~= nil and not isBlocked(item:getId())
end

local function canUnblock(_, lookThing, useThing)
  local item = menuItem(lookThing, useThing)
  return g_game.isOnline() and item ~= nil and isBlocked(item:getId())
end

-- ------------------------------------------------------------------ filtros

local function matchesRarity(entry)
  return currentRarity == 0 or entry.rarity == currentRarity
end

local function matchesSearch(entry, text)
  if entry.name:lower():find(text, 1, true) or entry.category:lower():find(text, 1, true) then
    return true
  end
  for _, req in ipairs(entry.reqs) do
    if (req[4] or ''):lower():find(text, 1, true) then
      return true
    end
  end
  return false
end

local function getVisibleEntries()
  local list = {}
  if not defs then return list end
  local text = searchText:lower()
  for _, entry in ipairs(defs.entries) do
    if matchesRarity(entry) then
      local ok
      if text ~= '' then
        ok = matchesSearch(entry, text)
      elseif currentCategory == FAVORITE then
        ok = favorites[entry.id] == true
      else
        ok = entry.category == currentCategory
      end
      if ok then
        list[#list + 1] = entry
      end
    end
  end
  return list
end

-- ------------------------------------------------------------------ cartoes

local function registerSlot(entry, req)
  local count, itemName = req[3] or 1, req[4] or 'item'
  confirm(string.format('Registrar %dx %s (%s) em "%s"?\nO item sera consumido.', count, itemName,
    rarityRule(entry.rarity), entry.name), function()
    setStatus('Registrando...')
    sendServer({ action = 'register', entry = entry.id, slot = req[1] })
  end)
end

local function isRowLocked(entry)
  return (entry.row or 0) > unlockedRows
end

local function updateCard(card, entry)
  local completed, mask, status, prog = getEntryState(entry)
  local readyMask = ready[entry.id] or 0
  -- linha bloqueada (progressao): ja completa continua valendo, o resto fica travado ate o Codex Tome
  local locked = not completed and isRowLocked(entry)
  card:setOpacity(locked and 0.5 or 1)
  card.rarityLabel:setText((card.rarityBase or '') .. (locked and string.format('  [Linha %d bloqueada]', entry.row) or ''))

  card.favButton.starImage:setImageSource(favorites[entry.id] and STAR_ON or STAR_OFF)

  local slots = card.slots:getChildren()
  for i, req in ipairs(entry.reqs) do
    local box = slots[i]
    if box then
      local clientId = req[2]
      local registered = completed or hasBit(mask, req[1])
      box.item:setOpacity(registered and 1 or 0.55)
      box.plusButton:setEnabled(false)
      box.plusButton:setTooltip('')
      if registered then
        box.status:setText('MAX')
        box.status:setColor(COLOR_DONE)
      elseif isBlocked(clientId) then
        box.status:setText('Bloq.')
        box.status:setColor('#ffae00')
        box.plusButton:setTooltip('Item bloqueado para o Codex.\nClique direito no item > Desbloquear Codex.')
      elseif hasBit(readyMask, req[1]) and not locked then
        box.status:setText(string.format('%d/%d', req[3] or 1, req[3] or 1))
        box.status:setColor(COLOR_READY)
        box.plusButton:setEnabled(true)
      else
        box.status:setText(string.format('0/%d', req[3] or 1))
        box.status:setColor('#ff7070')
      end
    end
  end

  local button = card.actionButton
  button.onClick = nil
  button:setTooltip('')
  if locked then
    button:setText('Bloqueado')
    button:setEnabled(false)
    button:setTooltip(string.format('Linha %d bloqueada (%d/%d liberadas).\nUse um Codex Tome (Store ou quest) para liberar a proxima linha.',
      entry.row, math.min(unlockedRows, maxRows), maxRows))
  elseif status == 'done' then
    if entry.scope == SCOPE_TEMPORARY and prog and prog.expiresAt > 0 then
      button:setText('Ativo ' .. formatDuration(prog.expiresAt - serverNow()))
    else
      button:setText(tr('Completed'))
    end
    button:setEnabled(false)
  else
    local anyReady = false
    for _, req in ipairs(entry.reqs) do
      if not hasBit(mask, req[1]) and hasBit(readyMask, req[1]) and not isBlocked(req[2]) then
        anyReady = true
        break
      end
    end
    button:setText(status == 'ready' and tr('Completar') or tr('Registrar'))
    button:setEnabled(anyReady)
    if anyReady then
      button.onClick = function()
        confirm(string.format('Registrar todos os itens disponiveis em "%s"?\nOs itens serao consumidos.', entry.name), function()
          setStatus('Registrando...')
          sendServer({ action = 'register_all', entry = entry.id })
        end)
      end
    end
  end
end

-- moldura da raridade (rarity_frames: 5 quadros de 32px a cada 38px: common, rare, epic, legendary, brutal)
local function setRarityFrame(itemWidget, rarity)
  local frame = itemWidget:getChildById('codexRarity')
  if not frame then return end
  if rarity >= 1 and rarity <= 5 then
    frame:setImageClip(((rarity - 1) * 38) .. ' 0 32 32')
    frame:show()
  else
    frame:hide()
  end
end

local function itemSource(req)
  return defs and defs.sources and defs.sources[tostring(req[2])] or nil
end

-- texto acima do botao + tooltip com a origem de cada item
local function setDifficulty(card, entry)
  local level = entry.difficulty or 0
  if not DIFFICULTY_NAMES[level] then
    card.difficulty:setVisible(false)
    return
  end
  card.difficulty:setText('Dificuldade: ' .. DIFFICULTY_NAMES[level])
  card.difficulty:setColor(DIFFICULTY_COLORS[level])
  local lines = { 'Dificuldade de obter os itens (drops, quests, tasks e NPCs do servidor):' }
  for _, req in ipairs(entry.reqs) do
    local itemLevel = DIFFICULTY_NAMES[req[5] or 0]
    lines[#lines + 1] = string.format('%dx %s%s: %s', req[3] or 1, req[4] or 'item',
      itemLevel and (' [' .. itemLevel .. ']') or '', itemSource(req) or 'origem desconhecida')
  end
  if (entry.rarity or 0) > 1 then
    lines[#lines + 1] = 'Raridade exigida: ' .. rarityRule(entry.rarity) .. ' (so cai de monstro)'
  end
  card.difficulty:setTooltip(table.concat(lines, '\n'))
end

local function createCard(parent, entry)
  local card = g_ui.createWidget('CodexEntryCard', parent)
  card.entryId = entry.id
  card.name:setText(entry.name)
  card.name:setColor(RARITY_COLORS[entry.rarity] or RARITY_COLORS[0])
  card.rarityLabel:setText(RARITY_NAMES[entry.rarity] or '')
  card.rarityLabel:setColor(RARITY_COLORS[entry.rarity] or RARITY_COLORS[0])
  if entry.scope == SCOPE_ACCOUNT then
    card.rarityLabel:setText(card.rarityLabel:getText() .. '  (conta)')
  elseif entry.scope == SCOPE_TEMPORARY then
    card.rarityLabel:setText(card.rarityLabel:getText() .. '  (' .. formatDuration(entry.duration) .. ')')
  end
  card.rarityBase = card.rarityLabel:getText()
  card.reward:setText(formatRewards(entry.rewards, '\n'))
  setDifficulty(card, entry)

  card.favButton.onClick = function()
    local on = not favorites[entry.id]
    favorites[entry.id] = on or nil
    card.favButton.starImage:setImageSource(on and STAR_ON or STAR_OFF)
    sendServer({ action = 'favorite', entry = entry.id, on = on })
  end
  card.favButton:setTooltip('Favoritar')

  for _, req in ipairs(entry.reqs) do
    local box = g_ui.createWidget('CodexSlotBox', card.slots)
    box.item:setItemId(req[2])
    setRarityFrame(box.item, entry.rarity or 0) -- contorno da raridade exigida
    if (req[3] or 1) > 1 then
      box.item:setItemCount(req[3])
    end
    local source = itemSource(req)
    box.item:setTooltip(string.format('%dx %s\n%s%s', req[3] or 1, req[4] or '', rarityRule(entry.rarity),
      source and ('\n' .. source:gsub(' | ', '\n')) or ''))
    box.plusButton.onClick = function() registerSlot(entry, req) end
  end

  updateCard(card, entry)
  return card
end

local function fillEntries()
  if not codexWindow then return end
  local panel = codexWindow.entryPanel
  panel:destroyChildren()
  local list = getVisibleEntries()
  for i, entry in ipairs(list) do
    if i > MAX_CARDS then
      local more = g_ui.createWidget('Label', panel)
      more:setText(string.format('Mostrando %d de %d. Refine a busca ou escolha uma categoria.', MAX_CARDS, #list))
      more:setColor('#aaaaaa')
      break
    end
    createCard(panel, entry)
  end
  if #list == 0 then
    local empty = g_ui.createWidget('Label', panel)
    empty:setText(currentCategory == FAVORITE and searchText == '' and 'Nenhum favorito. Clique na estrela de uma entrada.' or 'Nenhuma entrada encontrada.')
    empty:setColor('#aaaaaa')
  end
  scheduleLockRefresh()
end

local function refreshCards()
  if not codexWindow then return end
  for _, card in ipairs(codexWindow.entryPanel:getChildren()) do
    local entry = card.entryId and entriesById[card.entryId]
    if entry then
      updateCard(card, entry)
    end
  end
end

-- ------------------------------------------------------------------ colunas laterais e rodape

local function updateCategoryCounts()
  if not codexWindow then return end
  local done, total = {}, {}
  for _, entry in ipairs(defs and defs.entries or {}) do
    if matchesRarity(entry) then
      local keys = { entry.category }
      if favorites[entry.id] then keys[2] = FAVORITE end
      local completed = getEntryState(entry)
      for _, key in ipairs(keys) do
        total[key] = (total[key] or 0) + 1
        if completed then done[key] = (done[key] or 0) + 1 end
      end
    end
  end
  for _, row in ipairs(codexWindow.categoryList:getChildren()) do
    local key = row.category
    row.count:setText(string.format('%d/%d', done[key] or 0, total[key] or 0))
    row.count:setColor((total[key] or 0) > 0 and done[key] == total[key] and COLOR_DONE or '#9a9a9a')
  end
end

local function fillBonuses()
  if not codexWindow or not defs then return end
  local panel = codexWindow.bonusPanel
  panel:destroyChildren()
  local rows = {}
  for _, stat in ipairs(defs.stats) do
    local value = totals[stat[1]]
    if value and value ~= 0 then
      rows[#rows + 1] = { stat = stat, value = value }
    end
  end
  table.sort(rows, function(a, b) return a.stat[2] < b.stat[2] end)
  for _, r in ipairs(rows) do
    local row = g_ui.createWidget('CodexBonusRow', panel)
    row.label:setText(r.stat[2])
    row.value:setText(formatValue(r.stat, r.value))
  end
  if #rows == 0 then
    local row = g_ui.createWidget('CodexBonusRow', panel)
    row.label:setText('Nenhum bonus ainda.')
    row.label:setColor('#aaaaaa')
  end
end

local function updateFooter()
  if not codexWindow then return end
  local count = { done = 0, ready = 0, progress = 0, none = 0 }
  local total = 0
  for _, entry in ipairs(defs and defs.entries or {}) do
    if matchesRarity(entry) then
      local _, _, status = getEntryState(entry)
      count[status] = count[status] + 1
      total = total + 1
    end
  end
  local footer = codexWindow.footerPanel
  footer.completedCounter.text:setText(string.format('Completed: %d / %d', count.done, total))
  footer.completedCounter.text:setColor(COLOR_DONE)
  footer.readyCounter.text:setText(string.format('Ready: %d', count.ready))
  footer.readyCounter.text:setColor(COLOR_READY)
  footer.progressCounter.text:setText(string.format('In Progress: %d', count.progress))
  footer.progressCounter.text:setColor(COLOR_PROGRESS)
  footer.notStartedCounter.text:setText(string.format('Not Started: %d', count.none))
  footer.notStartedCounter.text:setColor(COLOR_NONE)
end

local function refreshAll()
  refreshCards()
  updateCategoryCounts()
  fillBonuses()
  updateFooter()
end

local function selectCategory(category)
  currentCategory = category
  if not codexWindow then return end
  fillEntries()
end

local function buildCategories()
  if not codexWindow then return end
  local list = codexWindow.categoryList
  list:destroyChildren()
  local all = { FAVORITE }
  for _, category in ipairs(categories) do
    all[#all + 1] = category
  end
  local focusRow
  for _, category in ipairs(all) do
    local row = g_ui.createWidget('CodexCategoryRow', list)
    row.category = category
    row.name:setText(category)
    row.star:setVisible(category == FAVORITE)
    if category == currentCategory then
      focusRow = row
    end
  end
  list.onChildFocusChange = function(_, focused)
    if focused and focused.category and focused.category ~= currentCategory then
      selectCategory(focused.category)
    end
  end
  if not focusRow then
    focusRow = list:getChildByIndex(math.min(2, list:getChildCount()))
    currentCategory = focusRow and focusRow.category or FAVORITE
  end
  if focusRow then
    list:focusChild(focusRow, KeyboardFocusReason)
  end
  fillEntries()
  updateCategoryCounts()
end

-- ------------------------------------------------------------------ servidor

-- formato compacto do servidor (v = 2, ver buildDefsText em codex.lua do servidor) -> estrutura de sempre:
-- entries = {{id, categoria, raridade, dificuldade, linha, reqs, rewards, scope, duracao, nome}}
local function expandDefs(data)
  if data.v ~= 2 then
    return data
  end
  local cats = data.categories or {}
  local items = data.items or {}
  local entries = {}
  for _, e in ipairs(data.entries or {}) do
    local category = cats[e[2]] or tostring(e[2])
    local reqs = {}
    for _, r in ipairs(e[6] or {}) do
      local info = items[tostring(r[2])] or {}
      reqs[#reqs + 1] = { r[1], r[2], r[3], info[1] or '', info[2] or 0 }
    end
    local name = e[10]
    if type(name) ~= 'string' or name == '' then
      name = string.format('%s %d', category, e[1] % 100)
    end
    entries[#entries + 1] = {
      id = e[1], category = category, rarity = e[3] or 0, difficulty = e[4] or 0, row = e[5] or 0,
      reqs = reqs, rewards = e[7] or {}, scope = e[8] or 0, duration = e[9] or 0, name = name,
    }
  end
  return { stats = data.stats, entries = entries, sources = data.sources, categories = cats }
end

local function onDefs(data)
  data = expandDefs(data)
  defs = { stats = data.stats or {}, entries = data.entries or {}, sources = data.sources or {} }
  if defsRetryEvent then
    removeEvent(defsRetryEvent)
    defsRetryEvent = nil
  end
  setStatus('')
  entriesById = {}
  categories = {}
  local seen = {}
  local present = {}
  for _, entry in ipairs(defs.entries) do
    entry.rewards = entry.rewards or {}
    entry.reqs = entry.reqs or {}
    entry.rarity = entry.rarity or 0
    entriesById[entry.id] = entry
    present[entry.category] = true
  end
  -- ordem do menu: a que o servidor manda (ordem do codex.xml); depois as que faltarem, na ordem dos ids
  local order = {}
  for _, category in ipairs(data.categories or {}) do
    order[#order + 1] = category
  end
  for _, entry in ipairs(defs.entries) do
    order[#order + 1] = entry.category
  end
  for _, category in ipairs(order) do
    if present[category] and not seen[category] then
      seen[category] = true
      categories[#categories + 1] = category
    end
  end
  buildCategories()
end

local function onProgress(data)
  progress = {}
  for _, p in ipairs(data.progress or {}) do
    progress[p[1]] = { mask = p[2] or 0, completed = p[3] and true or false, expiresAt = p[4] or 0 }
  end
  totals = data.stats or {}
  ready = {}
  for _, r in ipairs(data.ready or {}) do
    ready[r[1]] = r[2]
  end
  favorites = {}
  for _, id in ipairs(data.favorites or {}) do
    favorites[id] = true
  end
  if data.now then
    serverTimeOffset = data.now - os.time()
  end
  unlockedRows = data.unlockedRows or 99
  maxRows = data.maxRows or 7
  if codexWindow then
    codexWindow.entriesTitle:setText(data.unlockedRows and
      string.format('%s  (linhas %d/%d)', tr('Codex Entries'), math.min(unlockedRows, maxRows), maxRows) or tr('Codex Entries'))
  end
  if currentCategory == FAVORITE and searchText == '' then
    fillEntries() -- a lista de favoritos pode ter mudado
  end
  refreshAll()
  scheduleLockRefresh()
end

function onExtendedOpcode(protocol, opcode, buffer)
  local ok, data = pcall(function() return json.decode(buffer) end)
  if not ok or type(data) ~= 'table' then
    return
  end

  if data.action == 'defs' then
    onDefs(data)
  elseif data.action == 'progress' then
    onProgress(data)
  elseif data.action == 'result' then
    setStatus(data.message, data.ok and COLOR_DONE or '#ff7070')
  elseif data.action == 'blocks' then
    setBlocks(data.ids)
    if codexWindow and codexWindow:isVisible() then
      refreshCards()
    end
  end
end

-- ------------------------------------------------------------------ janela

local function stopTimer()
  if timerEvent then
    removeEvent(timerEvent)
    timerEvent = nil
  end
end

-- so as temporarias mudam com o tempo
local function startTimer()
  stopTimer()
  timerEvent = cycleEvent(function()
    if not codexWindow or not codexWindow:isVisible() then
      stopTimer()
      return
    end
    for _, card in ipairs(codexWindow.entryPanel:getChildren()) do
      local entry = card.entryId and entriesById[card.entryId]
      if entry and entry.scope == SCOPE_TEMPORARY then
        updateCard(card, entry)
      end
    end
  end, 1000)
end

-- Sem as definicoes (reconexao no mesmo personagem, modulo recarregado, parte perdida) o client pede
-- de novo com force; se nao chegarem em DEFS_RETRY_MS com a janela aberta, pede outra vez.
local DEFS_RETRY_MS = 4000

local function stopDefsRetry()
  if defsRetryEvent then
    removeEvent(defsRetryEvent)
    defsRetryEvent = nil
  end
end

function refresh()
  setStatus('')
  stopDefsRetry()
  if defs then
    sendServer({ action = 'open' })
    return
  end
  setStatus('Carregando o Codex...')
  sendServer({ action = 'open', force = true })
  defsRetryEvent = scheduleEvent(function()
    defsRetryEvent = nil
    if not defs and codexWindow and codexWindow:isVisible() and g_game.isOnline() then
      refresh()
    end
  end, DEFS_RETRY_MS)
end

function show()
  if not codexWindow or not g_game.isOnline() then return end
  codexWindow:show()
  codexWindow:raise()
  codexWindow:focus()
  if codexButton and codexButton.setOn then codexButton:setOn(true) end
  refresh()
  startTimer()
end

function hide()
  if not codexWindow then return end
  codexWindow:hide()
  stopTimer()
  if codexButton and codexButton.setOn then codexButton:setOn(false) end
end

function toggle()
  if codexWindow and codexWindow:isVisible() then
    hide()
  else
    show()
  end
end

local function createButton()
  if codexButton then return end
  local side = modules.game_sidemenu
  if side and side.addModuleButton then
    codexButton = side.addModuleButton('codexButton', tr('Codex'), SIDEMENU_ICON, toggle)
  end
  if not codexButton and modules.client_topmenu then
    codexButton = modules.client_topmenu.addRightGameToggleButton('codexButton', tr('Codex'), TOPMENU_ICON, toggle)
  end
end

local function setupFilters()
  local combo = codexWindow.rarityCombo
  combo:addOption('All', 0)
  for r = 1, 5 do
    combo:addOption(RARITY_NAMES[r], r)
  end
  combo.onOptionChange = function(_, _, data)
    currentRarity = tonumber(data) or 0
    if defs then
      fillEntries()
      updateCategoryCounts()
      updateFooter()
    end
  end

  local edit = codexWindow.searchEdit
  if edit.setPlaceholder then
    edit:setPlaceholder('Search codex or item...')
  end
  edit:setTooltip('Buscar por nome da entrada, categoria ou item')
  edit.onTextChange = function(_, text)
    searchText = text or ''
    if searchEvent then removeEvent(searchEvent) end
    searchEvent = scheduleEvent(function()
      searchEvent = nil
      fillEntries()
    end, 300)
  end
end

local function stopReadyRefresh()
  if readyEvent then
    removeEvent(readyEvent)
    readyEvent = nil
  end
end

-- "Ready" e os contadores vem do servidor (raridade exata so ele sabe): com a janela aberta,
-- mudou a mochila -> pede o progresso de novo (agrupando varias mudancas seguidas)
local function scheduleReadyRefresh()
  if not codexWindow or not codexWindow:isVisible() or not defs then return end
  stopReadyRefresh()
  readyEvent = scheduleEvent(function()
    readyEvent = nil
    if codexWindow and codexWindow:isVisible() and g_game.isOnline() then
      sendServer({ action = 'open' })
    end
  end, READY_REFRESH_MS)
end

local function onGameStart()
  defs = nil
  -- pre-carga: a lista (~77 KB, em partes) chega em segundo plano e a janela abre na hora
  if prefetchEvent then removeEvent(prefetchEvent) end
  prefetchEvent = scheduleEvent(function()
    prefetchEvent = nil
    if g_game.isOnline() and not defs then
      sendServer({ action = 'open', force = true })
    end
  end, PREFETCH_DELAY_MS)
  unlockedRows = 99
  maxRows = 7
  progress = {}
  totals = {}
  ready = {}
  favorites = {}
  currentCategory = nil
  if codexWindow then
    codexWindow.categoryList:destroyChildren()
    codexWindow.entryPanel:destroyChildren()
    codexWindow.bonusPanel:destroyChildren()
  end
end

local function onGameEnd()
  stopReadyRefresh()
  stopDefsRetry()
  if prefetchEvent then
    removeEvent(prefetchEvent)
    prefetchEvent = nil
  end
  hide()
  setBlocks({})
end

local function onContainerChange()
  scheduleLockRefresh()
  scheduleReadyRefresh()
end

function init()
  codexWindow = g_ui.displayUI('codex')
  codexWindow:hide()
  lockWhileVisible(codexWindow)
  setupFilters()

  ProtocolGame.registerExtendedOpcode(CODEX_OPCODE, onExtendedOpcode)
  connect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
  connect(Container, { onOpen = onContainerChange, onAddItem = onContainerChange,
                       onUpdateItem = onContainerChange, onRemoveItem = onContainerChange })
  connect(LocalPlayer, { onInventoryChange = onContainerChange })
  createButton()

  local gameInterface = modules.game_interface
  if gameInterface and gameInterface.addMenuHook then
    gameInterface.addMenuHook(MENU_CATEGORY, MENU_BLOCK, onMenuBlock, canBlock)
    gameInterface.addMenuHook(MENU_CATEGORY, MENU_UNBLOCK, onMenuUnblock, canUnblock)
  end

  if g_game.isOnline() then
    onGameStart()
  end
end

function terminate()
  stopTimer()
  stopDefsRetry()
  if prefetchEvent then
    removeEvent(prefetchEvent)
    prefetchEvent = nil
  end
  stopReadyRefresh()
  if searchEvent then
    removeEvent(searchEvent)
    searchEvent = nil
  end
  setBlocks({})
  if lockEvent then
    removeEvent(lockEvent)
    lockEvent = nil
  end
  refreshLocks() -- tira os cadeados que ficaram nos itens
  local gameInterface = modules.game_interface
  if gameInterface and gameInterface.removeMenuHook then
    gameInterface.removeMenuHook(MENU_CATEGORY)
  end
  disconnect(Container, { onOpen = onContainerChange, onAddItem = onContainerChange,
                          onUpdateItem = onContainerChange, onRemoveItem = onContainerChange })
  disconnect(LocalPlayer, { onInventoryChange = onContainerChange })
  disconnect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
  ProtocolGame.unregisterExtendedOpcode(CODEX_OPCODE, onExtendedOpcode)

  if codexButton then
    codexButton:destroy()
    codexButton = nil
  end
  if codexWindow then
    codexWindow:unlock()
    codexWindow:destroy()
    codexWindow = nil
  end
end
