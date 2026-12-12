ForgeSystem = {}
ForgeSystem.__index = ForgeSystem


ForgeSystem.classPrice = {}
ForgeSystem.transferMap = {}
ForgeSystem.fusionPrices = {}
ForgeSystem.transferPrices = {}
ForgeSystem.baseMultipier = 0
ForgeSystem.slivers = 0
ForgeSystem.totalSlivers = 0
ForgeSystem.dustCost = 0
ForgeSystem.dustPrice = 0
ForgeSystem.maxDust = 0
ForgeSystem.dustFusion = 0
ForgeSystem.convergenceDustFusion = 0
ForgeSystem.dustTransfer = 0
ForgeSystem.convergenceDustTransfer = 0
ForgeSystem.success = 0
ForgeSystem.improveRateSuccess = 0
ForgeSystem.tierLoss = 0
ForgeSystem.inForgeFusion = false
ForgeSystem.fusionPrice = 0
ForgeSystem.exaltedCoreCount = 0
ForgeSystem.fusionTier = 0

ForgeSystem.fusionData = {}
ForgeSystem.fusionConvergenceData = {}
ForgeSystem.transferData = {}
ForgeSystem.transferConvergenceData = {}
ForgeSystem.maxPlayerDust = 100
-- 15.30 (Weapon Proficiency Update): cada estagio do limite de po vale 20 de capacidade
ForgeSystem.dustLevelStep = 20

-- 2026-09-27: eventos agendados da animacao de resultado (fusao/transferencia), removidos em terminate/onGameEnd
ForgeSystem.resultEvents = {}
function ForgeSystem.scheduleResultEvent(callback, delay)
	local event = scheduleEvent(callback, delay)
	table.insert(ForgeSystem.resultEvents, event)
	return event
end
function ForgeSystem.cancelResultEvents()
	for _, event in ipairs(ForgeSystem.resultEvents) do
		removeEvent(event)
	end
	ForgeSystem.resultEvents = {}
end

function ForgeSystem.init(classPrice, transferMap, fusionPrices, transferPrices, baseMultipier, slivers, totalSlivers, dustCost, dustPrice, maxDust, dustFusion, convergenceDustFusion, dustTransfer, convergenceDustTransfer, success, improveRateSuccess, tierLoss)
	ForgeSystem.classPrice = classPrice
	ForgeSystem.transferMap = transferMap
	ForgeSystem.fusionPrices = fusionPrices
	ForgeSystem.transferPrices = transferPrices
	ForgeSystem.baseMultipier = baseMultipier
	ForgeSystem.slivers = slivers
	ForgeSystem.totalSlivers = totalSlivers
	ForgeSystem.dustCost = dustCost
	ForgeSystem.dustPrice = dustPrice
	-- Was overwriting maxPlayerDust with dustPrice (the GOLD COST per dust unit, a big number
	-- like 60928) instead of leaving it alone -- the real player dust cap is set correctly by
	-- ForgeSystem.onForgeData()'s own maxPlayerDust parameter below; this line just clobbered
	-- it with the wrong value at init time, showing "0/60928" instead of "0/100" (2026-09-17).
	ForgeSystem.maxDust = maxDust
	ForgeSystem.dustFusion = dustFusion
	ForgeSystem.convergenceDustFusion = convergenceDustFusion
	ForgeSystem.dustTransfer = dustTransfer
	ForgeSystem.convergenceDustTransfer = convergenceDustTransfer
	ForgeSystem.success = success
	ForgeSystem.improveRateSuccess = improveRateSuccess
	ForgeSystem.tierLoss = tierLoss

	ForgeSystem.inForgeFusion = false

	fusionMenu.itemsFusion.dustPanel.item:setItemId(ForgeIds.dust)
	fusionMenu.converFusion.convergencePanel.dustPanel.item:setItemId(ForgeIds.dust)
	fusionMenu.converFusion.convergencePanel.dustCount.dustamount:setText(ForgeSystem.convergenceDustFusion)
	local player = g_game.getLocalPlayer()
	--forgeWindow.dustPanel.dust:setText(forgeResource(ResourceForgeDust) .. '/' ..ForgeSystem.maxDust)
	fusionMenu.itemsFusion.dustCount.dustamount:setText(ForgeSystem.dustFusion)


	fusionMenu.itemsFusion.improveRateSuccessButton:setText('Improve to '.. (ForgeSystem.success + ForgeSystem.improveRateSuccess) ..'%')

	-- configure transfer
	transferMenu.itemsFusion.itemPanel.item:setItemId(0)
	transferMenu.itemsFusion.itemPanel.item.questionMark:setVisible(true)
	transferMenu.itemsFusion.itemCount.value:setText("0 / 1")
	transferMenu.itemsFusion.dustCount.dustamount:setText("0")
	transferMenu.itemsFusion.dustCount.dustamount:setColor("#d33c3c")

	transferMenu.itemsFusion.dustPanel.item:setItemId(ForgeIds.dust)
	transferMenu.itemsFusion.dustCount.dustamount:setText(ForgeSystem.dustTransfer)
	transferMenu.itemsFusion.dustCount.dustamount:setColor("#d33c3c")

	transferMenu.itemsFusion.exaltedPanel.item:setItemId(ForgeIds.core)
	transferMenu.itemsFusion.exaltedCount.amount:setText("???")
	transferMenu.itemsFusion.exaltedCount.amount:setColor("#d33c3c")
	-- configure transfer
	transferMenu.converFusion.itemPanel.item:setItemId(0)
	transferMenu.converFusion.itemCount.value:setText("0 / 1")
	transferMenu.converFusion.dustCount.dustamount:setText("0")
	transferMenu.converFusion.dustCount.dustamount:setColor("#d33c3c")

	transferMenu.converFusion.dustPanel.item:setItemId(ForgeIds.dust)
	transferMenu.converFusion.dustCount.dustamount:setText(ForgeSystem.convergenceDustTransfer)
	transferMenu.converFusion.dustCount.dustamount:setColor("#d33c3c")

	transferMenu.converFusion.exaltedPanel.item:setItemId(ForgeIds.core)
	transferMenu.converFusion.exaltedCount.amount:setText("???")
	transferMenu.converFusion.exaltedCount.amount:setColor("#d33c3c")

	conversionMenu.windowConvertDust.itemPanel.item:setItemId(ForgeIds.dust)
	conversionMenu.windowConvertDust.itemCount.amount:setText(ForgeSystem.slivers * ForgeSystem.baseMultipier)
	conversionMenu.windowConvertDust.itemCount.amount:setColor("#d33c3c")
	conversionMenu.windowConvertDust.dustButton.item:setItemId(ForgeIds.sliver)
	conversionMenu.windowConvertDust.generateSlivers:setText("Generate ".. ForgeSystem.slivers)

	conversionMenu.windowConvertSlivers.itemPanel.item:setItemId(ForgeIds.sliver)
	conversionMenu.windowConvertSlivers.itemCount.amount:setText(ForgeSystem.totalSlivers)
	conversionMenu.windowConvertSlivers.itemCount.amount:setColor("#d33c3c")
	conversionMenu.windowConvertSlivers.sliverButton.item:setItemId(ForgeIds.core)

	-- 2026-09-28: o servidor manda o custo atual do proximo aumento (dustPrice); antes o cliente
	-- calculava 80 + estagios e o servidor cobrava 25 + estagios.
	local totalDustRequired = ForgeSystem.dustPrice
	conversionMenu.windowIncreaseDustLimit.itemPanel.item:setItemId(ForgeIds.dust)
	conversionMenu.windowIncreaseDustLimit.itemCount.amount:setText(totalDustRequired)
	conversionMenu.windowIncreaseDustLimit.itemCount.amount:setColor("#d33c3c")
	conversionMenu.windowIncreaseDustLimit.increaseButton.item:setItemId(ForgeIds.dust)
	conversionMenu.windowIncreaseDustLimit.increaseButton.itemRight:setItemId(ForgeIds.dust)
	conversionMenu.windowIncreaseDustLimit.baseText:setText('Raise limit from')
	conversionMenu.windowIncreaseDustLimit.currentDust:setVisible(true)
	conversionMenu.windowIncreaseDustLimit.img1:setVisible(true)
	conversionMenu.windowIncreaseDustLimit.img2:setVisible(true)
	conversionMenu.windowIncreaseDustLimit.currentDust:setText('100')
	conversionMenu.windowIncreaseDustLimit.nextDust:setVisible(true)
	conversionMenu.windowIncreaseDustLimit.nextDust:setText('to 120')
end

function ForgeSystem.onForgeData(fusionData, fusionConvergenceData, transferData, transferConvergenceData, maxPlayerDust)
	ForgeSystem.fusionData = fusionData
	ForgeSystem.fusionConvergenceData = fusionConvergenceData
	ForgeSystem.transferData = transferData
	ForgeSystem.transferConvergenceData = transferConvergenceData
	ForgeSystem.maxPlayerDust = maxPlayerDust
	-- sideButton (janela so de consulta) e definido em forge.lua (onOpen) a partir do servidor
	-- guarda o limite real para o destaque do botao da Forge (game_mainpanel)
	if modules.game_mainpanel and modules.game_mainpanel.setHighlightSeen then
		modules.game_mainpanel.setHighlightSeen('forgeDustLimit', maxPlayerDust)
	end

	local player = g_game.getLocalPlayer()
	-- update

	forgeWindow.dustPanel.dust:setText(forgeDustText())
    fusionMenu.itemFusionPanel.mindPanel.convergenceCheckBox:setChecked(false)
    transferMenu.itemTransferPanel.mindPanel.convergenceCheckBox:setChecked(false)
	-- O servidor manda a lista nova so depois da animacao do resultado: com a janela do resultado
	-- aberta nao abre a da forja por cima (ela volta no Close); com a da forja aberta, refaz a aba.
	if ForgeSystem.inForgeFusion or (resultWindow and resultWindow:isVisible()) then
		return
	end
	if forgeWindow:isVisible() then
		refreshForgeMenu()
	else
		show()
	end
end

-- ################# FUSION
function ForgeSystem.updateFusion()
	ForgeSystem.clearFusion()
	ForgeSystem.clearTransfer()
	local itemPanel = fusionMenu.itemFusionPanel.itemsPanel
	fusionMenu.itemFusionPanel.itemsPanel:destroyChildren()

	if selectedItemFusionRadio then
		selectedItemFusionRadio:destroy()
	end

	selectedItemFusionRadio = UIRadioGroup.create()

	selectedItemFusionRadio:clearSelected()
	connect(selectedItemFusionRadio, { onSelectionChange = onSelectionChange })

	local data = ForgeSystem.fusionData

	if fusionMenu.converFusion:isVisible() then
		data = ForgeSystem.fusionConvergenceData
	end

	for _, fusion in pairs(data) do
		local widget = g_ui.createWidget('FusionItemBox', itemPanel)

		local itemPtr = Item.create(fusion[1], 1)
		itemPtr:setTier(fusion[2])

		widget.item:setItem(itemPtr)
		widget.item:setItemCount(fusion[3])
		widget.itemPtr = itemPtr
		if forgeShowTier then forgeShowTier(widget.item, fusion[2]) end -- old: marca de tier na lista

		selectedItemFusionRadio:addWidget(widget)
	end
end

-- configure panel conversion
local function ConfigureFusionConversionPanel(selectedWidget)
	local itemPtr = selectedWidget.itemPtr
	local itemCount = tonumber(selectedWidget.item:getItemCount())
	local itemTier = itemPtr:getTier()

	ForgeSystem.fusionItem = itemPtr
	ForgeSystem.fusionItemCount = itemCount

	fusionMenu.itemFusionPanel.nextItem:setItemId(itemPtr:getId())
	fusionMenu.itemFusionPanel.nextItem.questionMark:setVisible(false)
	fusionMenu.itemFusionPanel.nextItem.tierflags:setVisible(true)
	fusionMenu.itemFusionPanel.nextItem.tierflags:setImageClip( itemTier * 18 .." 0 18 16")

	fusionMenu.converFusion.convergencePanel.fusionButton.item:setItemId(itemPtr:getId())
	fusionMenu.converFusion.convergencePanel.fusionButton.item.questionMark:setVisible(false)
	if itemTier > 0 then
		fusionMenu.converFusion.convergencePanel.fusionButton.item.tierflags:setImageClip( (itemTier -1)* 9 .." 0 9 8")
		fusionMenu.converFusion.convergencePanel.fusionButton.item.tierflags:setVisible(true)
	else
		fusionMenu.converFusion.convergencePanel.fusionButton.item.tierflags:setVisible(false)
	end

	fusionMenu.converFusion.convergencePanel.fusionButton.itemTo:setItemId(itemPtr:getId())
	fusionMenu.converFusion.convergencePanel.fusionButton.itemTo.questionMark:setVisible(false)
	fusionMenu.converFusion.convergencePanel.fusionButton.itemTo.tierflags:setVisible(true)
	fusionMenu.converFusion.convergencePanel.fusionButton.itemTo.tierflags:setImageClip( (itemTier) * 9 .." 0 9 8")

	local data = ForgeSystem.fusionConvergenceData
	local itemsConvergencePanel = fusionMenu.converFusion.convergencePanel.itemsConvergencePanel

	itemsConvergencePanel:destroyChildren()

	if selectedItemFusionConvectionRadio then
		selectedItemFusionConvectionRadio:destroy()
	end

	selectedItemFusionConvectionRadio = UIRadioGroup.create()

	ForgeSystem.fusionSelectedItem = 0

	selectedItemFusionConvectionRadio:clearSelected()
	connect(selectedItemFusionConvectionRadio, { onSelectionChange = onSelectionForgeConvection })

	local player = g_game.getLocalPlayer()

	local function createConversionWidget(itemPtr, fusion)
		local firstCategory = getItemCategoryBySlot(fusion[1])
		local secondCategory = getItemCategoryBySlot(itemPtr:getId())

		if (firstCategory == -1 and secondCategory == -1) then
			return false
		end

		if firstCategory ~= secondCategory then
			return false
		end

		if fusion[1] == itemPtr:getId() and fusion[3] == 1 then
			return false
		end

		if fusion[2] ~= itemTier then
			return false
		end

		local showItemCount = fusion[3]

		local widget = g_ui.createWidget('FusionItemBox', itemsConvergencePanel)
		local itemPtr = Item.create(fusion[1], 1)
		itemPtr:setTier(fusion[2])

		widget.item:setItem(itemPtr)
		widget.item:setItemCount(showItemCount)
		widget.itemPtr = itemPtr
		if forgeShowTier then forgeShowTier(widget.item, fusion[2]) end -- old: marca de tier na lista

		selectedItemFusionConvectionRadio:addWidget(widget)
	end

	for i = 1, #ForgeSystem.fusionConvergenceData do
		local fusion = ForgeSystem.fusionConvergenceData[i]
		createConversionWidget(itemPtr, fusion)
	end

	local dust = forgeResource(ResourceForgeDust)
	fusionMenu.converFusion.convergencePanel.dustCount.dustamount:setColor(dust >= ForgeSystem.convergenceDustFusion and "#c0c0c0" or "#d33c3c")

	local classification = forgeClassification(itemPtr:getId())
	local price = ForgeSystem.fusionPrices[itemTier]

	local messageColor = {}
	ForgeSystem.fusionPrice = price
	setStringColor(messageColor, formatMoney(price, ","), ((forgeResource(ResourceBank) + forgeResource(ResourceInventary)) >= ForgeSystem.fusionPrice and "#c0c0c0" or "#d33c3c"))
	setStringColor(messageColor, " $", "#c0c0c0")
	fusionMenu.converFusion.convergencePanel.moneyPanel.gold:setColoredText(buildColoredText(messageColor))

	ForgeSystem.checkFusionConversionButton()
end

-- configure normal panel
local function ConfigureFusionPanel(selectedWidget)
	local itemPtr = selectedWidget.itemPtr
	local itemCount = tonumber(selectedWidget.item:getItemCountOrSubType())
	local itemTier = itemPtr:getTier()

	ForgeSystem.fusionItem = itemPtr
	ForgeSystem.fusionItemCount = itemCount

	fusionMenu.itemFusionPanel.nextItem:setItemId(itemPtr:getId())
	fusionMenu.itemFusionPanel.nextItem.questionMark:setVisible(false)
	fusionMenu.itemFusionPanel.nextItem.tierflags:setVisible(true)
	fusionMenu.itemFusionPanel.nextItem.tierflags:setImageClip( itemTier * 18 .." 0 18 16")

	fusionMenu.itemsFusion.itemPanel.item:setItemId(itemPtr:getId())
	fusionMenu.itemsFusion.itemPanel.questionMark:setVisible(false)
	fusionMenu.itemsFusion.itemCount.value:setText(itemCount.." / 1")
	fusionMenu.itemsFusion.itemCount.value:setColor(itemCount > 1 and "#c0c0c0" or "#d33c3c")

	fusionMenu.itemsFusion.fusionButton.item:setItemId(itemPtr:getId())
	fusionMenu.itemsFusion.fusionButton.item.questionMark:setVisible(false)
	if itemTier > 0 then
		fusionMenu.itemsFusion.fusionButton.item.tierflags:setImageClip( (itemTier - 1) * 9 .." 0 9 8")
		fusionMenu.itemsFusion.fusionButton.item.tierflags:setVisible(true)
	else
		fusionMenu.itemsFusion.fusionButton.item.tierflags:setVisible(false)
	end

	local player = g_game.getLocalPlayer()
	local dust = forgeResource(ResourceForgeDust)
	fusionMenu.itemsFusion.dustCount.dustamount:setColor(dust >= ForgeSystem.dustFusion and "#c0c0c0" or "#d33c3c")


	fusionMenu.itemsFusion.fusionButton.itemTo:setItemId(itemPtr:getId())
	fusionMenu.itemsFusion.fusionButton.itemTo.questionMark:setVisible(false)
	fusionMenu.itemsFusion.fusionButton.itemTo.tierflags:setImageClip( itemTier * 9 .." 0 9 8")
	fusionMenu.itemsFusion.fusionButton.itemTo.tierflags:setVisible(true)

	local classification = forgeClassification(itemPtr:getId())
	local price = ForgeSystem.classPrice[classification][2][itemTier]

	ForgeSystem.fusionPrice = price
	local messageColor = {}
	setStringColor(messageColor, formatMoney(price, ","), ((forgeResource(ResourceBank) + forgeResource(ResourceInventary)) >= ForgeSystem.fusionPrice and "#c0c0c0" or "#d33c3c"))
	setStringColor(messageColor, " $", "#c0c0c0")
	fusionMenu.itemsFusion.moneyPanel.gold:setColoredText(buildColoredText(messageColor))

	ForgeSystem.checkFusionButton()

	ForgeSystem.checkFusionButtons()
	ForgeSystem.checkFusionLabels()
end

-- check if ok buttons is enabled
function ForgeSystem.checkFusionButton()
	fusionMenu.itemsFusion.fusionButton.locked:setVisible(not ForgeSystem.checkFusionState())
	fusionMenu.itemsFusion.fusionButton:setEnabled(ForgeSystem.checkFusionState())
end

-- check if ok buttons is enabled
function ForgeSystem.checkFusionConversionButton()
	fusionMenu.converFusion.convergencePanel.fusionButton.locked:setVisible(not ForgeSystem.checkFusionConversionState())
	fusionMenu.converFusion.convergencePanel.fusionButton:setEnabled(ForgeSystem.checkFusionConversionState())
end

-- check core buttons
function ForgeSystem.checkFusionButtons()
	local player = g_game.getLocalPlayer()
	if not player then
		return
	end

	local exaltedCore = forgeResource(ResourceForgeExaltedCore)
	if ForgeSystem.rateSuccessActive then
		exaltedCore = exaltedCore - 1
		fusionMenu.itemsFusion.improveRateSuccessButton:setEnabled(true)
		fusionMenu.itemsFusion.improveRateSuccessPanel.exaltedcoreamount:setColor("#c0c0c0")
	end
	if ForgeSystem.tierLossActive then
		exaltedCore = exaltedCore - 1
		fusionMenu.itemsFusion.tierLossButton:setEnabled(true)
		fusionMenu.itemsFusion.tierLossPanel.exaltedcoreamount:setColor("#c0c0c0")
	end

	if exaltedCore < 1 then
		if not ForgeSystem.rateSuccessActive then
			fusionMenu.itemsFusion.improveRateSuccessButton:setEnabled(false)
			fusionMenu.itemsFusion.improveRateSuccessPanel.exaltedcoreamount:setColor("#d33c3c")
		end
		if not ForgeSystem.tierLossActive then
			fusionMenu.itemsFusion.tierLossButton:setEnabled(false)
			fusionMenu.itemsFusion.tierLossPanel.exaltedcoreamount:setColor("#d33c3c")
		end
	else
		if not ForgeSystem.rateSuccessActive then
			fusionMenu.itemsFusion.improveRateSuccessButton:setEnabled(true)
			fusionMenu.itemsFusion.improveRateSuccessPanel.exaltedcoreamount:setColor("#c0c0c0")
		end
		if not ForgeSystem.tierLossActive then
			fusionMenu.itemsFusion.tierLossButton:setEnabled(true)
			fusionMenu.itemsFusion.tierLossPanel.exaltedcoreamount:setColor("#c0c0c0")
		end
	end
end

-- check if has condition
function ForgeSystem.checkFusionConversionState()
	local player = g_game.getLocalPlayer()
	if not player then
		return false
	end

	local hasDust = forgeResource(ResourceForgeDust) >= ForgeSystem.convergenceDustFusion
	local hasMoney = (forgeResource(ResourceBank) + forgeResource(ResourceInventary)) >= ForgeSystem.fusionPrice

	return hasDust and hasMoney and ForgeSystem.fusionSelectedItem ~= 0 and not ForgeSystem.sideButton
end

-- check if has condition
function ForgeSystem.checkFusionState()
	local player = g_game.getLocalPlayer()
	if not player then
		return false
	end
	local hasItemCount = ForgeSystem.fusionItemCount >= 2
	local hasDust = forgeResource(ResourceForgeDust) >= ForgeSystem.dustFusion
	local hasMoney = (forgeResource(ResourceBank) + forgeResource(ResourceInventary)) >= ForgeSystem.fusionPrice

	return hasItemCount and hasDust and hasMoney and not ForgeSystem.sideButton
end

-- check color label (core)
function ForgeSystem.checkFusionLabels()
	local tier = ForgeSystem.fusionItem and ForgeSystem.fusionItem:getTier() or 0
	local base = forgeFusionChance(tier)
	local improved = math.min(100, base + ForgeSystem.improveRateSuccess)
	fusionMenu.itemsFusion.improveRateSuccessButton:setText('Improve to ' .. improved .. '%')

	fusionMenu.itemsFusion.successLabel:setText((ForgeSystem.rateSuccessActive and improved or base) .. "%")
	fusionMenu.itemsFusion.successLabel:setColor(ForgeSystem.rateSuccessActive and "#44ad25" or "#d33c3c")

	fusionMenu.itemsFusion.tierLossLabel:setText((ForgeSystem.tierLossActive and ForgeSystem.tierLoss or ForgeSystem.tierLossBase) .. "%")
	fusionMenu.itemsFusion.tierLossLabel:setColor(ForgeSystem.tierLossActive and "#44ad25" or "#d33c3c")
end

-- reset variables
function ForgeSystem.clearFusion()
	ForgeSystem.fusionItem = nil
	ForgeSystem.fusionItemCount = 0
	ForgeSystem.exaltedCoreCount = 0
	-- ForgeSystem.fusionPrice = 0
	ForgeSystem.fusionSelectedItem = 0
	ForgeSystem.rateSuccessActive = false
	ForgeSystem.tierLossActive = false
	ForgeSystem.fusionTier = 0

	-- fusion convergence
	fusionMenu.converFusion.convergencePanel.itemsConvergencePanel:destroyChildren()
	fusionMenu.converFusion.convergencePanel.dustCount.dustamount:setColor("#d33c3c")
	fusionMenu.converFusion.convergencePanel.fusionButton:setEnabled(false)
	fusionMenu.converFusion.convergencePanel.fusionButton.locked:setVisible(true)
	fusionMenu.converFusion.convergencePanel.fusionButton.item:setItemId(0)
	fusionMenu.converFusion.convergencePanel.fusionButton.item.tierflags:setVisible(false)
	fusionMenu.converFusion.convergencePanel.fusionButton.item.questionMark:setVisible(true)
	fusionMenu.converFusion.convergencePanel.fusionButton.itemTo:setItemId(0)
	fusionMenu.converFusion.convergencePanel.fusionButton.itemTo.tierflags:setVisible(false)
	fusionMenu.converFusion.convergencePanel.fusionButton.itemTo.questionMark:setVisible(true)


	local messageColor = {}
	setStringColor(messageColor, "???", "#d33c3c")
	setStringColor(messageColor, " $", "#c0c0c0")
	fusionMenu.converFusion.convergencePanel.moneyPanel.gold:setColoredText(buildColoredText(messageColor))


	-- fusion normal
	fusionMenu.itemFusionPanel.nextItem:setItemId(0)
	fusionMenu.itemFusionPanel.nextItem.tierflags:setVisible(false)
	fusionMenu.itemFusionPanel.nextItem.questionMark:setVisible(true)

	fusionMenu.itemsFusion.itemPanel.item:setItemId(0)
	fusionMenu.itemsFusion.itemPanel.questionMark:setVisible(true)
	fusionMenu.itemsFusion.itemCount.value:setText("0 / 1")
	fusionMenu.itemsFusion.itemCount.value:setColor("#d33c3c")

	fusionMenu.itemsFusion.fusionButton.item:setItemId(0)
	fusionMenu.itemsFusion.fusionButton.item.tierflags:setVisible(false)
	fusionMenu.itemsFusion.fusionButton.item.questionMark:setVisible(true)
	fusionMenu.itemsFusion.dustCount.dustamount:setColor("#d33c3c")

	fusionMenu.itemsFusion.fusionButton.itemTo:setItemId(0)
	fusionMenu.itemsFusion.fusionButton.itemTo.tierflags:setVisible(false)
	fusionMenu.itemsFusion.fusionButton.itemTo.questionMark:setVisible(true)


	local messageColor = {}
	setStringColor(messageColor, "???", "#d33c3c")
	setStringColor(messageColor, " $", "#c0c0c0")
	fusionMenu.itemsFusion.moneyPanel.gold:setColoredText(buildColoredText(messageColor))

	fusionMenu.itemsFusion.fusionButton.locked:setVisible(true)
	fusionMenu.itemsFusion.fusionButton:setEnabled(false)
	ForgeSystem.checkFusionButtons()
	ForgeSystem.checkFusionLabels()

	ForgeSystem.checkFusionConversionButton()
end

function ForgeSystem.clearTransfer()
	ForgeSystem.fusionItem = nil
	ForgeSystem.fusionItemCount = 0
	-- ForgeSystem.fusionPrice = 0
	ForgeSystem.fusionSelectedItem = 0
	ForgeSystem.exaltedCoreCount = 0
	ForgeSystem.rateSuccessActive = false
	ForgeSystem.tierLossActive = false
	ForgeSystem.fusionTier = 0

	transferMenu.itemTransferPanel.itemsTransferPanel:destroyChildren()

	transferMenu.itemsFusion.itemPanel.item:setItemId(0)
	transferMenu.itemsFusion.itemPanel.item.questionMark:setVisible(true)
	transferMenu.itemsFusion.itemCount.value:setText("0 / 1")
	transferMenu.itemsFusion.itemCount.value:setColor("#d33c3c")
	transferMenu.itemsFusion.itemPanel.item:setItemId(0)
	transferMenu.itemsFusion.itemPanel.item.tierflags:setVisible(false)

	transferMenu.itemsFusion.dustCount.dustamount:setColor("#d33c3c")

	transferMenu.itemsFusion.exaltedCount.amount:setText("???")
	transferMenu.itemsFusion.exaltedCount.amount:setColor("#d33c3c")

	transferMenu.itemsFusion.transferButton.item:setItemId(0)
	transferMenu.itemsFusion.transferButton.item.questionMark:setVisible(true)
	transferMenu.itemsFusion.transferButton.item.tierflags:setVisible(false)

	transferMenu.itemsFusion.transferButton.itemTo:setItemId(0)
	transferMenu.itemsFusion.transferButton.itemTo.questionMark:setVisible(true)
	transferMenu.itemsFusion.transferButton.itemTo.tierflags:setVisible(false)

	local messageColor = {}
	setStringColor(messageColor, "???", "#d33c3c")
	setStringColor(messageColor, " $", "#c0c0c0")
	transferMenu.itemsFusion.moneyPanel.gold:setColoredText(buildColoredText(messageColor))

	transferMenu.converFusion.itemPanel.item:setItemId(0)
	transferMenu.converFusion.itemPanel.item.questionMark:setVisible(true)
	transferMenu.converFusion.itemCount.value:setText("0 / 1")
	transferMenu.converFusion.itemCount.value:setColor("#d33c3c")
	transferMenu.converFusion.itemPanel.item:setItemId(0)
	transferMenu.converFusion.itemPanel.item.tierflags:setVisible(false)

	transferMenu.converFusion.dustCount.dustamount:setColor("#d33c3c")

	transferMenu.converFusion.exaltedCount.amount:setText("???")
	transferMenu.converFusion.exaltedCount.amount:setColor("#d33c3c")

	transferMenu.converFusion.transferButton.item:setItemId(0)
	transferMenu.converFusion.transferButton.item.questionMark:setVisible(true)
	transferMenu.converFusion.transferButton.item.tierflags:setVisible(false)

	transferMenu.converFusion.transferButton.itemTo:setItemId(0)
	transferMenu.converFusion.transferButton.itemTo.questionMark:setVisible(true)
	transferMenu.converFusion.transferButton.itemTo.tierflags:setVisible(false)

	local messageColor = {}
	setStringColor(messageColor, "???", "#d33c3c")
	setStringColor(messageColor, " $", "#c0c0c0")
	transferMenu.converFusion.moneyPanel.gold:setColoredText(buildColoredText(messageColor))

	ForgeSystem.checkTransferConvergenceButton()
end


function onSelectionForgeConvection(widget, selectedWidget)
	if not selectedWidget then return end
	local itemPtr = selectedWidget.itemPtr

	ForgeSystem.fusionSelectedItem = itemPtr:getId()

	ForgeSystem.checkFusionConversionButton()
end

function onConvergenceFusionChange(_, isChecked)
	ForgeSystem.clearFusion()
	fusionMenu.itemsFusion:setVisible(not isChecked)
	fusionMenu.converFusion:setVisible(isChecked)
	ForgeSystem.updateFusion()
end

function ForgeSystem.onForgeFusion(convergence, success, otherItem, otherTier, itemId, tier, resultType, itemResult, tierResult, count)
	hideForge()
	resultWindow:show(true)

	resultWindow:setText('Fusion Result')

	resultWindow.contentPanel.resultWindow:setVisible(false)
	resultWindow.contentPanel.bonusWindow:setVisible(false)

	local resultWindowPanel = resultWindow.contentPanel.resultWindow
	ForgeSystem.inForgeFusion = true
	resultWindowPanel:setVisible(true)
	resultWindowPanel.resultLabel:setText('')

	resultWindowPanel.transferItem:setItemId(otherItem)
	resultWindowPanel.transferItem:setItemShader("item_print_white")
	resultWindowPanel.transferItem.tierflags:setImageClip((otherTier -1) * 18 .. " 0 18 16")
	resultWindowPanel.transferItem.tierflags:setVisible(false)

	resultWindowPanel.recvItem:setItemId(itemId)
	resultWindowPanel.recvItem:setItemShader("item_black_white")
	resultWindowPanel.recvItem.tierflags:setImageClip((tier - 1) * 18 .. " 0 18 16")
	resultWindowPanel.recvItem.tierflags:setVisible(false)

	resultWindowPanel.finishButton:setEnabled(false)
	resultWindowPanel.finishButton:setText("Close")
	resultWindowPanel.finishButton.locked:setVisible(true)
	if resultType == 0 then
		resultWindowPanel.finishButton.onClick = function() modules.game_forge.ForgeSystem.closeFinish() end
	else
		resultWindowPanel.finishButton.onClick = function() modules.game_forge.ForgeSystem.openBonusFinish(convergence, ForgeSystem.fusionPrice, resultType, itemResult, tierResult, count) end
		ForgeSystem.scheduleResultEvent(function() resultWindowPanel.finishButton:setText("Next") end, 3550)
	end

	ForgeSystem.scheduleResultEvent(function() ForgeSystemEventFusionColor(false, success, otherItem, otherTier, itemId, tier, resultType, itemResult, tierResult, count, 1) end, 750)
end

function ForgeSystem.onForgeTransfer(convergence, success, otherItem, otherTier, itemId, tier)
	hideForge()
	resultWindow:show(true)

	resultWindow:setText('Transfer Result')

	resultWindow.contentPanel.resultWindow:setVisible(false)
	resultWindow.contentPanel.bonusWindow:setVisible(false)

	local resultWindowPanel = resultWindow.contentPanel.resultWindow
	ForgeSystem.inForgeFusion = true
	resultWindowPanel:setVisible(true)
	resultWindowPanel.resultLabel:setText('')

	resultWindowPanel.transferItem:setItemId(otherItem)
	resultWindowPanel.transferItem:setItemShader("item_print_white")
	resultWindowPanel.transferItem.tierflags:setImageClip((otherTier - 1) * 18 .. " 0 18 16")
	resultWindowPanel.transferItem.tierflags:setVisible(true)

	resultWindowPanel.recvItem:setItemId(itemId)
	resultWindowPanel.recvItem:setItemShader("item_black_white")
	resultWindowPanel.recvItem.tierflags:setImageClip((tier - 1) * 18 .. " 0 18 16")
	resultWindowPanel.recvItem.tierflags:setVisible(false)

	resultWindowPanel.finishButton:setEnabled(false)
	resultWindowPanel.finishButton:setText("Close")
	resultWindowPanel.finishButton.locked:setVisible(true)
	resultWindowPanel.finishButton.onClick = function() modules.game_forge.ForgeSystem.closeFinish() end

	ForgeSystem.scheduleResultEvent(function() ForgeSystemEventFusionColor(true, success, otherItem, otherTier, itemId, tier, 0, 0, 0, 0, 1) end, 750)
end

function ForgeSystem.sendForgeFusion(convergence)
	ForgeSystem.inForgeFusion = false
	if not convergence then
		sendForgeFusion(false, ForgeSystem.fusionItem:getId(), ForgeSystem.fusionItem:getTier(), ForgeSystem.fusionItem:getId(), ForgeSystem.rateSuccessActive, ForgeSystem.tierLossActive)
	else
		sendForgeFusion(true, ForgeSystem.fusionItem:getId(), ForgeSystem.fusionItem:getTier(), ForgeSystem.fusionSelectedItem, false, false)
	end
end

-- ################# FUSION
-- ################# TRANSFER
function ForgeSystem.updateTransfer()
	ForgeSystem.clearFusion()
	ForgeSystem.clearTransfer()

	local itemPanel = transferMenu.itemTransferPanel.itemsPanel
	transferMenu.itemTransferPanel.itemsPanel:destroyChildren()

	if selectedItemFusionRadio then
		selectedItemFusionRadio:destroy()
	end

	selectedItemFusionRadio = UIRadioGroup.create()

	selectedItemFusionRadio:clearSelected()
	connect(selectedItemFusionRadio, { onSelectionChange = onSelectionChange })

	local data = ForgeSystem.transferData

	if transferMenu.converFusion:isVisible() then
		data = ForgeSystem.transferConvergenceData
	end

	local itemsVec = {}
	for _, fusion in pairs(data) do
		if not itemsVec[fusion[1] .. "." ..fusion[2]] then
			local widget = g_ui.createWidget('FusionItemBox', itemPanel)

			local itemPtr = Item.create(fusion[1], 1)
			itemPtr:setTier(fusion[2])

			widget.item:setItem(itemPtr)
			widget.item:setItemCount(fusion[3])
			widget.itemPtr = itemPtr
			widget.subItems = fusion[4]
			if forgeShowTier then forgeShowTier(widget.item, fusion[2]) end -- old: marca de tier na lista

			selectedItemFusionRadio:addWidget(widget)

			itemsVec[fusion[1] .. "." ..fusion[2]] = true
		end
	end
end


local function ConfigureTransferPanel(selectedWidget)
	ForgeSystem.fusionSelectedItem = 0

	local itemPtr = selectedWidget.itemPtr
	local itemCount = tonumber(selectedWidget.item:getItemCount())
	local itemTier = itemPtr:getTier()
	local subItems = selectedWidget.subItems

	ForgeSystem.fusionItem = itemPtr
	ForgeSystem.fusionItemCount = itemCount
	ForgeSystem.fusionTier = itemTier

	transferMenu.itemTransferPanel.itemsTransferPanel:destroyChildren()
	local itemsTransferPanel = transferMenu.itemTransferPanel.itemsTransferPanel

	-- 2026-09-27: destruir o grupo anterior antes de recriar (como em ConfigureFusionConversionPanel)
	if selectedItemFusionConvectionRadio then
		selectedItemFusionConvectionRadio:destroy()
	end
	selectedItemFusionConvectionRadio = UIRadioGroup.create()

	ForgeSystem.fusionSelectedItem = 0

	selectedItemFusionConvectionRadio:clearSelected()
	connect(selectedItemFusionConvectionRadio, { onSelectionChange = onSelectionForgeTransfer })


	for item, count in pairs(subItems) do
		if item == itemPtr:getId() then
			goto continue
		end
		local widget = g_ui.createWidget('FusionItemBox', itemsTransferPanel)

		local itemPtr = Item.create(item, 1)

		widget.item:setItem(itemPtr)
		widget.item:setItemCount(count)
		widget.itemPtr = itemPtr
		selectedItemFusionConvectionRadio:addWidget(widget)
		::continue::
	end

	transferMenu.itemsFusion.itemPanel.item:setItemId(itemPtr:getId())
	transferMenu.itemsFusion.itemPanel.item.questionMark:setVisible(false)
	transferMenu.itemsFusion.itemCount.value:setText(itemCount.." / 1")
	transferMenu.itemsFusion.itemCount.value:setColor("#c0c0c0")

	transferMenu.itemsFusion.itemPanel.item:setItemId(itemPtr:getId())
	if itemTier > 0 then
		transferMenu.itemsFusion.itemPanel.item.tierflags:setImageClip( (itemTier - 1) * 18 .." 0 18 16")
		transferMenu.itemsFusion.itemPanel.item.tierflags:setVisible(true)
	else
		transferMenu.itemsFusion.itemPanel.item.tierflags:setVisible(false)
	end

	local player = g_game.getLocalPlayer()
	local dust = forgeResource(ResourceForgeDust)
	transferMenu.itemsFusion.dustCount.dustamount:setColor((dust >= ForgeSystem.dustTransfer and "#c0c0c0" or "#d33c3c"))
	forgeWindow.dustPanel.dust:setText(forgeDustText())

	local transferGold, exaltedCoreCount = forgeTransferCost(forgeClassification(itemPtr:getId()), itemTier - 1)
	transferMenu.itemsFusion.exaltedCount.amount:setText(exaltedCoreCount)
	local exaltedCore = forgeResource(ResourceForgeExaltedCore)
	transferMenu.itemsFusion.exaltedCount.amount:setColor((exaltedCore >= exaltedCoreCount and "#c0c0c0" or "#d33c3c"))

	ForgeSystem.exaltedCoreCount = exaltedCoreCount

	transferMenu.itemsFusion.transferButton.item:setItemId(itemPtr:getId())
	transferMenu.itemsFusion.transferButton.item.questionMark:setVisible(false)
	transferMenu.itemsFusion.transferButton.item.tierflags:setVisible(true)
	transferMenu.itemsFusion.transferButton.item.tierflags:setImageClip( (itemTier - 1) * 9 .." 0 9 8")

	local price = transferGold
	ForgeSystem.fusionPrice = price

	local messageColor = {}
	setStringColor(messageColor, formatMoney(price, ","), (forgeResource(ResourceBank) + forgeResource(ResourceInventary)) >= ForgeSystem.fusionPrice and "#c0c0c0" or "#d33c3c")
	setStringColor(messageColor, " $", "#c0c0c0")
	transferMenu.itemsFusion.moneyPanel.gold:setColoredText(buildColoredText(messageColor))


	ForgeSystem.checkTransferButton()
end

local function ConfigureTransferConvergencePanel(selectedWidget)
	ForgeSystem.fusionSelectedItem = 0

	local itemPtr = selectedWidget.itemPtr
	local itemCount = tonumber(selectedWidget.item:getItemCount())
	local itemTier = itemPtr:getTier()
	local subItems = selectedWidget.subItems

	ForgeSystem.fusionItem = itemPtr
	ForgeSystem.fusionItemCount = itemCount
	ForgeSystem.fusionTier = itemTier

	transferMenu.itemTransferPanel.itemsTransferPanel:destroyChildren()
	local itemsTransferPanel = transferMenu.itemTransferPanel.itemsTransferPanel

	-- 2026-09-27: destruir o grupo anterior antes de recriar
	if selectedItemFusionConvectionRadio then
		selectedItemFusionConvectionRadio:destroy()
	end
	selectedItemFusionConvectionRadio = UIRadioGroup.create()

	ForgeSystem.fusionSelectedItem = 0

	selectedItemFusionConvectionRadio:clearSelected()
	connect(selectedItemFusionConvectionRadio, { onSelectionChange = onSelectionForgeConversionTransfer })

	for item, count in pairs(subItems) do
		if item == itemPtr:getId() then
			goto continue
		end
		local widget = g_ui.createWidget('FusionItemBox', itemsTransferPanel)

		local itemPtr = Item.create(item, 1)

		widget.item:setItem(itemPtr)
		widget.item:setItemCount(count)
		widget.itemPtr = itemPtr
		selectedItemFusionConvectionRadio:addWidget(widget)
		::continue::
	end

	transferMenu.converFusion.itemPanel.item:setItemId(itemPtr:getId())
	transferMenu.converFusion.itemPanel.item.questionMark:setVisible(false)
	transferMenu.converFusion.itemCount.value:setText(itemCount.." / 1")
	transferMenu.converFusion.itemCount.value:setColor("#c0c0c0")

	transferMenu.converFusion.itemPanel.item:setItemId(itemPtr:getId())
	if itemTier > 0 then
		transferMenu.converFusion.itemPanel.item.tierflags:setImageClip( (itemTier - 1) * 18 .." 0 18 16")
		transferMenu.converFusion.itemPanel.item.tierflags:setVisible(true)
	else
		transferMenu.converFusion.itemPanel.item.tierflags:setVisible(false)
	end

	local player = g_game.getLocalPlayer()
	local dust = forgeResource(ResourceForgeDust)
	transferMenu.converFusion.dustCount.dustamount:setColor((dust >= ForgeSystem.convergenceDustTransfer and "#c0c0c0" or "#d33c3c"))
	forgeWindow.dustPanel.dust:setText(forgeDustText())

	local exaltedCoreCount = ForgeSystem.transferMap[itemTier]
	transferMenu.converFusion.exaltedCount.amount:setText(exaltedCoreCount)
	local exaltedCore = forgeResource(ResourceForgeExaltedCore)
	transferMenu.converFusion.exaltedCount.amount:setColor((exaltedCore >= exaltedCoreCount and "#c0c0c0" or "#d33c3c"))

	ForgeSystem.exaltedCoreCount = exaltedCoreCount

	transferMenu.converFusion.transferButton.item:setItemId(itemPtr:getId())
	transferMenu.converFusion.transferButton.item.questionMark:setVisible(false)
	transferMenu.converFusion.transferButton.item.tierflags:setVisible(true)
	transferMenu.converFusion.transferButton.item.tierflags:setImageClip( (itemTier - 1) * 9 .." 0 9 8")

	local price = ForgeSystem.transferPrices[itemTier]
	ForgeSystem.fusionPrice = price

	local messageColor = {}
	setStringColor(messageColor, formatMoney(price, ","), (forgeResource(ResourceBank) + forgeResource(ResourceInventary)) >= ForgeSystem.fusionPrice and "#c0c0c0" or "#d33c3c")
	setStringColor(messageColor, " $", "#c0c0c0")
	transferMenu.converFusion.moneyPanel.gold:setColoredText(buildColoredText(messageColor))


	ForgeSystem.checkTransferButton()
end

function ForgeSystem.checkTransferConvergenceButton()
	transferMenu.converFusion.transferButton.locked:setVisible(not ForgeSystem.checkTransferState())
	transferMenu.converFusion.transferButton:setEnabled(ForgeSystem.checkTransferState())
end

function ForgeSystem.checkTransferButton()
	transferMenu.itemsFusion.transferButton.locked:setVisible(not ForgeSystem.checkTransferState())
	transferMenu.itemsFusion.transferButton:setEnabled(ForgeSystem.checkTransferState())
end

function ForgeSystem.checkTransferState()
	local player = g_game.getLocalPlayer()
	if not player then
		return false
	end
	local hasItemCount = ForgeSystem.fusionSelectedItem ~= 0
	local hasDust = false
	if not transferMenu.converFusion:isVisible() then
		hasDust = forgeResource(ResourceForgeDust) >= ForgeSystem.dustTransfer
	else
		hasDust = forgeResource(ResourceForgeDust) >= ForgeSystem.convergenceDustTransfer
	end

	local hasExalted = forgeResource(ResourceForgeExaltedCore) >= ForgeSystem.exaltedCoreCount
	local hasMoney = (forgeResource(ResourceBank) + forgeResource(ResourceInventary)) >= ForgeSystem.fusionPrice

	return hasItemCount and hasDust and hasMoney and hasExalted and not ForgeSystem.sideButton
end

function ForgeSystem.addSecondTransferItem()
	transferMenu.itemsFusion.transferButton.itemTo:setItemId(ForgeSystem.fusionSelectedItem)
	transferMenu.itemsFusion.transferButton.itemTo.questionMark:setVisible(false)
	transferMenu.itemsFusion.transferButton.itemTo.tierflags:setVisible(true)
	transferMenu.itemsFusion.transferButton.itemTo.tierflags:setImageClip( (ForgeSystem.fusionTier - 2) * 9 .." 0 9 8")
end

function ForgeSystem.addSecondTransferConvergenceItem()
	transferMenu.converFusion.transferButton.itemTo:setItemId(ForgeSystem.fusionSelectedItem)
	transferMenu.converFusion.transferButton.itemTo.questionMark:setVisible(false)
	transferMenu.converFusion.transferButton.itemTo.tierflags:setVisible(true)
	transferMenu.converFusion.transferButton.itemTo.tierflags:setImageClip( (ForgeSystem.fusionTier - 1) * 9 .." 0 9 8")
end

function onSelectionForgeTransfer(widget, selectedWidget)
	if not selectedWidget then return end
	local itemPtr = selectedWidget.itemPtr
	local itemCount = tonumber(selectedWidget.item:getItemCount())
	local itemTier = itemPtr:getTier()

	ForgeSystem.fusionSelectedItem = itemPtr:getId()

	ForgeSystem.addSecondTransferItem()
	ForgeSystem.checkTransferButton()
end

function onSelectionForgeConversionTransfer(widget, selectedWidget)
	if not selectedWidget then return end
	local itemPtr = selectedWidget.itemPtr
	local itemCount = tonumber(selectedWidget.item:getItemCount())
	local itemTier = itemPtr:getTier()

	ForgeSystem.fusionSelectedItem = itemPtr:getId()

	ForgeSystem.addSecondTransferConvergenceItem()
	ForgeSystem.checkTransferConvergenceButton()
end

---
function ForgeSystemEventFusionColor(transfer, success, otherItem, otherTier, itemId, tier, resultType, itemResult, tierResult, count, eventCount)
	if not g_game.isOnline() then
		ForgeSystem.inForgeFusion = false
		return
	end

	local resultWindowPanel = resultWindow.contentPanel.resultWindow

	if eventCount == 1 then
		resultWindowPanel.panel.tick1:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge-filled")
		resultWindowPanel.panel.tick2:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge")
		resultWindowPanel.panel.tick3:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge")
	elseif eventCount == 2 then
		resultWindowPanel.panel.tick1:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge-filled")
		resultWindowPanel.panel.tick2:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge-filled")
		resultWindowPanel.panel.tick3:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge")
	elseif eventCount == 3 then
		resultWindowPanel.panel.tick1:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge")
		resultWindowPanel.panel.tick2:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge-filled")
		resultWindowPanel.panel.tick3:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge-filled")
	elseif eventCount == 4 then
		resultWindowPanel.panel.tick1:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge")
		resultWindowPanel.panel.tick2:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge")
		resultWindowPanel.panel.tick3:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge-filled")
	elseif eventCount == 5 then
		resultWindowPanel.panel.tick1:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge-filled")
		resultWindowPanel.panel.tick2:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge-filled")
		resultWindowPanel.panel.tick3:setImageSource("/modules/game_forge/img/images/arrows/icon-arrow-rightlarge-filled")
		ForgeSystem.inForgeFusion = false

		resultWindowPanel.transferItem:setItemShader("")
		if not success then
			resultWindowPanel.recvItem:setItemShader("item_red")
			ForgeSystem.scheduleResultEvent(function()
				resultWindowPanel.recvItem:setItemId(0)
			end, 500)
		else
			resultWindowPanel.transferItem:setItemId(0)
			resultWindowPanel.recvItem:setItemShader("")
			resultWindowPanel.recvItem.tierflags:setVisible(true)
		end

		-- message
		local message = {}
		setStringColor(message, "Your ".. (transfer and "transfer" or "fusion") .." attempt was ", "#909090")
		if not success then
			setStringColor(message, "failed", "#d33c3c")
		else
			setStringColor(message, "successful", "#44ad25")
		end
		setStringColor(message, ".", "#909090")

		-- 2026-10-01: setColoredText espera string "{texto, cor}...", nao a tabela (dava erro e o texto sumia)
		resultWindowPanel.resultLabel:setColoredText(buildColoredText(message))

		resultWindowPanel.finishButton:setEnabled(true)
		resultWindowPanel.finishButton.locked:setVisible(false)

		return
	end

	ForgeSystem.scheduleResultEvent(function() ForgeSystemEventFusionColor(transfer, success, otherItem, otherTier, itemId, tier, resultType, itemResult, tierResult, count, eventCount + 1) end, 750)
end

function ForgeSystem.openBonusFinish(convergence, price, resultType, itemResult, tierResult, count)
	resultWindow.contentPanel.resultWindow:setVisible(false)
	resultWindow.contentPanel.bonusWindow:setVisible(true)

	local bonusResult = resultWindow.contentPanel.bonusWindow

	bonusResult.bonusItem.tierflags:setVisible(false)
	bonusResult.bonusItem:setItemShader("")
	if resultType == 1 then
		bonusResult.bonusItem:setItemId(ForgeIds.dust)
		bonusResult.resultLabel:setText("Near! The used ".. (not convergence and ForgeSystem.dustFusion or ForgeSystem.convergenceDustFusion) .." dust were not consumed.")
	elseif resultType == 2 then
		bonusResult.bonusItem:setItemId(ForgeIds.core)
		bonusResult.resultLabel:setText("Fantastic! The used ".. count .." where not consumed.")
	elseif resultType == 3 then
		bonusResult.bonusItem:setItemId(ForgeIds.gold)
		bonusResult.resultLabel:setText("Awesome! The used ".. formatMoney(price, ",") .." where not consumed.")
	elseif resultType == 4 then
		bonusResult.bonusItem:setItemId(itemResult)
		bonusResult.bonusItem.tierflags:setImageClip((tierResult - 1) * 18 .. " 0 18 16")
		bonusResult.bonusItem.tierflags:setVisible(true)
		bonusResult.resultLabel:setText("What luck! Your item only lost one tier instead of being\n                                     consumed.")
	-- 2026-09-28: os bonus 5 a 8 existem no servidor mas a janela (inclusive no RubinOT) ficava vazia
	elseif resultType == 5 then
		bonusResult.bonusItem:setItemId(itemResult)
		bonusResult.bonusItem.tierflags:setImageClip((tierResult - 1) * 18 .. " 0 18 16")
		bonusResult.bonusItem.tierflags:setVisible(tierResult > 0)
		bonusResult.resultLabel:setText("Excellent! Your second item was not consumed and kept its tier.")
	elseif resultType == 6 then
		bonusResult.bonusItem:setItemId(itemResult)
		bonusResult.bonusItem.tierflags:setImageClip((tierResult - 1) * 18 .. " 0 18 16")
		bonusResult.bonusItem.tierflags:setVisible(tierResult > 0)
		bonusResult.resultLabel:setText("Incredible! Your second item was not consumed and even gained a tier.")
	elseif resultType == 7 then
		bonusResult.bonusItem:setItemId(itemResult)
		bonusResult.bonusItem.tierflags:setImageClip((tierResult - 1) * 18 .. " 0 18 16")
		bonusResult.bonusItem.tierflags:setVisible(tierResult > 0)
		bonusResult.resultLabel:setText("Amazing! Your item gained two tiers instead of one.")
	elseif resultType == 8 then
		bonusResult.bonusItem:setItemId(itemResult)
		bonusResult.bonusItem.tierflags:setImageClip((tierResult - 1) * 18 .. " 0 18 16")
		bonusResult.bonusItem.tierflags:setVisible(tierResult > 0)
		bonusResult.resultLabel:setText("Lucky! The fusion failed but your second item kept its tier.")
	elseif resultType == 9 then
		bonusResult.bonusItem:setItemId(ForgeIds.dust)
		bonusResult.resultLabel:setText("Incredible! Your dust was refilled to the maximum limit.")
	end
end

function ForgeSystem.closeFinish()
	resultWindow:hide()
	show()
end

function onSelectionChange(widget, selectedWidget)
	if not selectedWidget then return end
	if fusionMenu.itemsFusion:isVisible() then
		ConfigureFusionPanel(selectedWidget)
	elseif fusionMenu.converFusion:isVisible() then
		ConfigureFusionConversionPanel(selectedWidget)
	elseif transferMenu.itemsFusion:isVisible() then
		ConfigureTransferPanel(selectedWidget)
	elseif transferMenu.converFusion:isVisible() then
		ConfigureTransferConvergencePanel(selectedWidget)
	end
end

function ForgeSystem.sendForgeTransfer(convergence)
	ForgeSystem.inForgeFusion = false
	if not convergence then
		sendForgeTransfer(false, ForgeSystem.fusionItem:getId(), ForgeSystem.fusionItem:getTier(), ForgeSystem.fusionSelectedItem)
	else
		sendForgeTransfer(true, ForgeSystem.fusionItem:getId(), ForgeSystem.fusionItem:getTier(), ForgeSystem.fusionSelectedItem)
	end

end

-- transfer convergence
function onConvergenceTransferChange(widget, isChecked)
	ForgeSystem.clearTransfer()
	if isChecked then
		transferMenu.itemsFusion:setVisible(false)
		transferMenu.converFusion:setVisible(true)
	else
		transferMenu.itemsFusion:setVisible(true)
		transferMenu.converFusion:setVisible(false)
	end
	ForgeSystem.updateTransfer()
end

function ForgeSystem.updateConversion()
	local player = g_game.getLocalPlayer()
	if not player then
		return false
	end

	local dust = forgeResource(ResourceForgeDust)
	local canUse = not ForgeSystem.sideButton -- janela aberta pelo botao: so consulta

	local price1 = ForgeSystem.slivers * ForgeSystem.baseMultipier
	conversionMenu.windowConvertDust.itemCount.amount:setColor(dust >= price1 and "#c0c0c0" or "#d33c3c")

	conversionMenu.windowConvertDust.dustButton:setEnabled(canUse and dust >= price1)
	conversionMenu.windowConvertDust.dustButton.locked:setVisible(not (canUse and dust >= price1))

	conversionMenu.windowConvertSlivers.itemCount.amount:setText(ForgeSystem.totalSlivers)
	conversionMenu.windowConvertSlivers.itemCount.amount:setColor(forgeResource(ResourceForgeSlivers) >= ForgeSystem.totalSlivers and "#c0c0c0" or "#d33c3c")
	local hasSlivers = forgeResource(ResourceForgeSlivers) >= ForgeSystem.totalSlivers
	conversionMenu.windowConvertSlivers.sliverButton:setEnabled(canUse and hasSlivers)
	conversionMenu.windowConvertSlivers.sliverButton.locked:setVisible(not (canUse and hasSlivers))

	-- 2026-09-28: o servidor manda o custo atual do proximo aumento (dustPrice); antes o cliente
	-- calculava 80 + estagios e o servidor cobrava 25 + estagios.
	local totalDustRequired = ForgeSystem.dustPrice
	conversionMenu.windowIncreaseDustLimit.itemCount.amount:setText(totalDustRequired)
	conversionMenu.windowIncreaseDustLimit.itemCount.amount:setColor(dust >= totalDustRequired and "#c0c0c0" or "#d33c3c")
	conversionMenu.windowIncreaseDustLimit.currentDust:setText(ForgeSystem.maxPlayerDust)
	conversionMenu.windowIncreaseDustLimit.nextDust:setText('to ' .. math.min(ForgeSystem.maxPlayerDust + ForgeSystem.dustLevelStep, ForgeSystem.maxDust))

	if ForgeSystem.maxPlayerDust >= ForgeSystem.maxDust then
		conversionMenu.windowIncreaseDustLimit.baseText:setText('Maximum Reached')
		conversionMenu.windowIncreaseDustLimit.currentDust:setVisible(false)
		conversionMenu.windowIncreaseDustLimit.img1:setVisible(false)
		conversionMenu.windowIncreaseDustLimit.img2:setVisible(false)
		conversionMenu.windowIncreaseDustLimit.nextDust:setVisible(false)
	else
		conversionMenu.windowIncreaseDustLimit.baseText:setText('Raise limit from')
		conversionMenu.windowIncreaseDustLimit.currentDust:setVisible(true)
		conversionMenu.windowIncreaseDustLimit.img1:setVisible(true)
		conversionMenu.windowIncreaseDustLimit.img2:setVisible(true)
		conversionMenu.windowIncreaseDustLimit.nextDust:setVisible(true)
	end

	local canRaise = canUse and dust >= totalDustRequired and ForgeSystem.maxPlayerDust < ForgeSystem.maxDust
	conversionMenu.windowIncreaseDustLimit.increaseButton:setEnabled(canRaise)
	conversionMenu.windowIncreaseDustLimit.increaseButton.locked:setVisible(not canRaise)
end

function ForgeSystem.onForgeHistory(history)
    historyMenu.historyList:destroyChildren()
    local colors = { '#414141', '#484848' }

    for id, info in ipairs(history) do
        local widget = g_ui.createWidget('HistoryForgePanel', historyMenu.historyList)
		local backgroundColor = colors[((id-1) % #colors) + 1]
        widget:setHeight(30)

		if id == 1 then
            widget:setMarginTop(16)
        end
        widget:setBackgroundColor(backgroundColor)
        widget.date:setText(os.date("%Y-%m-%d, %X", info[1]))
        widget.date:setColor("#c0c0c0")
        local actionText
        local actionColor
        if info[2] == 0 then
            actionText = 'Fusion'
            actionColor = "#c0c0c0"
        elseif info[2] == 1 then
            actionText = 'Transfer'
            actionColor = "#c0c0c0"
        else
            actionText = 'Conversion'
            actionColor = "#3fbbca"
        end
        widget.action:setText(actionText)
        widget.action:setColor(actionColor)
        -- 2026-11-15: o servidor manda o detalhe com tags HTML (<br>, <ul>, <li>) e o rotulo mostrava as tags cruas; vira texto corrido
        local detalhe = tostring(info[3] or '')
        detalhe = detalhe:gsub('&lt;', '<'):gsub('&gt;', '>')
        detalhe = detalhe:gsub('%s*<br%s*/?>%s*', ' '):gsub('<ul>%s*', ' '):gsub('%s*</ul>', ''):gsub('<li>', ''):gsub('</li>', '; ')
        detalhe = detalhe:gsub(';%s*%.', '.'):gsub('%s%s+', ' '):gsub(';%s*$', ''):gsub(';%s+([A-Z])', '. %1')
        widget.details:setText(detalhe)
        -- a linha tem altura fixa: mostra o comeco do texto (antes centralizava e cortava as duas pontas) e o texto inteiro na dica
        widget.details:setTextAlign(AlignTopLeft)
        widget.details:setTooltip(detalhe)
        widget.details:setColor("#c0c0c0")
    end
end