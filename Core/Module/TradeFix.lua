if BG.IsBlackListPlayer then return end
local AddonName, ns = ...

local L = ns.L
local GetItemID = ns.GetItemID or (BG and BG.GetItemID)
local GetClassRGB = ns.GetClassRGB or (BG and BG.GetClassRGB)
local SetClassCFF = ns.SetClassCFF or (BG and BG.SetClassCFF)
local AddTexture = ns.AddTexture or (BG and BG.AddTexture) or function() return "" end
local Maxb = ns.Maxb

local function InitTradeFix()
    if not (BG and BG.trade and BG.TradeUpdate) then return end
    if ns.hasInitializedTradeFix then return end
    ns.hasInitializedTradeFix = true

    local origTradeUpdate = BG.TradeUpdate
    local closeCleanupTimer = nil

    local function CancelCloseCleanupTimer()
        if closeCleanupTimer then
            closeCleanupTimer:Cancel()
            closeCleanupTimer = nil
        end
    end

    local function ClearTradeSnapshots()
        CancelCloseCleanupTimer()
        BG.trade.isAccepted = nil
        BG.trade.autoAuctionSnapshot = nil
        BG.trade.snapshot = nil
        BG.trade._filledBeforeSave = nil
        BG.trade._tradedLogBeforeSave = nil
    end

    -- 增量合并当前非空交易数据到快照（绝不用空数据覆盖已捕获的有效快照）
    local function MergeSnapshotFromLive()
        BG.trade.snapshot = BG.trade.snapshot or {
            target = "",
            player = BG.playerName or "",
            targetmoney = 0,
            playermoney = 0,
            targetitems = {},
            playeritems = {},
            targetinfo = {},
            playerinfo = {},
            qiankuan = 0,
        }
        local s = BG.trade.snapshot

        if BG.trade.target and BG.trade.target ~= "" then
            s.target = BG.trade.target
        elseif (not s.target or s.target == "") and BG.GN and UnitExists("NPC") then
            local npcName = BG.GN("NPC")
            if npcName and npcName ~= "" then
                s.target = npcName
            end
        end

        if BG.trade.player and BG.trade.player ~= "" then
            s.player = BG.trade.player
        end

        if BG.trade.targetmoney and BG.trade.targetmoney > 0 then
            s.targetmoney = BG.trade.targetmoney
        end
        if BG.trade.playermoney and BG.trade.playermoney > 0 then
            s.playermoney = BG.trade.playermoney
        end

        if BG.trade.targetitems and next(BG.trade.targetitems) then
            s.targetitems = CopyTable(BG.trade.targetitems)
        end
        if BG.trade.playeritems and next(BG.trade.playeritems) then
            s.playeritems = CopyTable(BG.trade.playeritems)
        end
        if BG.trade.targetinfo and next(BG.trade.targetinfo) then
            s.targetinfo = CopyTable(BG.trade.targetinfo)
        end
        if BG.trade.playerinfo and next(BG.trade.playerinfo) then
            s.playerinfo = CopyTable(BG.trade.playerinfo)
        end

        if BG.tradeQianKuanEdit and BG.tradeQianKuanEdit.GetText then
            local qk = tonumber(BG.tradeQianKuanEdit:GetText())
            if qk and qk > 0 then
                s.qiankuan = qk
            end
        end

        if BG.trade.autoAuction and next(BG.trade.autoAuction) then
            BG.trade.autoAuctionSnapshot = CopyTable(BG.trade.autoAuction)
        end
    end

    -- 强制同步刷新一次交易槽位数据并合并快照（消除 BG.After(0, BG.TradeUpdate) 异步滞后）
    local function SyncAndCaptureSnapshot()
        MergeSnapshotFromLive()
        if TradeFrame and TradeFrame:IsVisible() then
            local prevAccepted = BG.trade.isAccepted
            BG.trade.isAccepted = nil
            pcall(origTradeUpdate)
            BG.trade.isAccepted = prevAccepted
            MergeSnapshotFromLive()
        end
    end

    -- 将快照无损回填至 BG.trade（供 SaveTradeMoney / SaveMoney / SetItemTradeState 消费）
    local function RestoreSnapshotToBGTrade()
        if BG.trade.autoAuctionSnapshot and next(BG.trade.autoAuctionSnapshot) then
            if not BG.trade.autoAuction or not next(BG.trade.autoAuction) then
                BG.trade.autoAuction = CopyTable(BG.trade.autoAuctionSnapshot)
            end
        end
        local s = BG.trade.snapshot
        if not s then return end

        if (not BG.trade.targetmoney or BG.trade.targetmoney == 0) and s.targetmoney and s.targetmoney > 0 then
            BG.trade.targetmoney = s.targetmoney
        end
        if (not BG.trade.playermoney or BG.trade.playermoney == 0) and s.playermoney and s.playermoney > 0 then
            BG.trade.playermoney = s.playermoney
        end
        if (not BG.trade.target or BG.trade.target == "") and s.target and s.target ~= "" then
            BG.trade.target = s.target
        end
        if (not BG.trade.player or BG.trade.player == "") and s.player and s.player ~= "" then
            BG.trade.player = s.player
        end
        if (not BG.trade.targetitems or not next(BG.trade.targetitems)) and s.targetitems and next(s.targetitems) then
            BG.trade.targetitems = CopyTable(s.targetitems)
        end
        if (not BG.trade.playeritems or not next(BG.trade.playeritems)) and s.playeritems and next(s.playeritems) then
            BG.trade.playeritems = CopyTable(s.playeritems)
        end
        if (not BG.trade.targetinfo or not next(BG.trade.targetinfo)) and s.targetinfo and next(s.targetinfo) then
            BG.trade.targetinfo = CopyTable(s.targetinfo)
        end
        if (not BG.trade.playerinfo or not next(BG.trade.playerinfo)) and s.playerinfo and next(s.playerinfo) then
            BG.trade.playerinfo = CopyTable(s.playerinfo)
        end
    end

    -- 统计当前表格中指定 itemID 已经填写买家或金额的格子数
    local function CountFilledSlotsForItem(FB, itemID)
        if not (FB and itemID and BiaoGe and BiaoGe[FB] and BG.Frame and BG.Frame[FB]) then return 0 end
        local count = 0
        local maxb = (Maxb and Maxb[FB]) or 20
        for b = 1, maxb do
            local maxi = (BG.GetMaxi and BG.GetMaxi(FB, b)) or 20
            for i = 1, maxi do
                local bossFrame = BG.Frame[FB]["boss" .. b]
                local zb = bossFrame and bossFrame["zhuangbei" .. i]
                if zb and GetItemID(zb:GetText()) == itemID then
                    local mj = bossFrame["maijia" .. i] and bossFrame["maijia" .. i]:GetText() or ""
                    local je = bossFrame["jine" .. i] and bossFrame["jine" .. i]:GetText() or ""
                    if mj ~= "" or je ~= "" then
                        count = count + 1
                    end
                end
            end
        end
        return count
    end

    -- 统计拍卖记录中某买家指定 itemID 已标记为已交易 (v.trade == true) 的条数
    local function CountTradedLogForItem(FB, buyerName, itemID)
        if not (FB and buyerName and itemID and BiaoGe and BiaoGe[FB] and BiaoGe[FB].auctionLog) then return 0 end
        local count = 0
        for _, v in ipairs(BiaoGe[FB].auctionLog) do
            if v.type == 1 and v.trade and v.maijia == buyerName and GetItemID(v.zhuangbei) == itemID then
                count = count + 1
            end
        end
        return count
    end

    local function CaptureFilledCountsBeforeSave()
        local FB = BG.FB1
        if not FB then return end
        local counts = {}
        local logCounts = {}
        local pItems = BG.trade.playeritems or {}
        local tItems = BG.trade.targetitems or {}
        local buyerName = (#pItems > 0 and #tItems == 0) and BG.trade.target
            or (#tItems > 0 and #pItems == 0) and BG.trade.player
            or nil
        local logFB = BG.FB2 or BG.FB1

        for _, list in ipairs({ pItems, tItems }) do
            for _, item in ipairs(list) do
                local id = item and item.link and GetItemID(item.link)
                if id and counts[id] == nil then
                    counts[id] = CountFilledSlotsForItem(FB, id)
                    if buyerName and logFB then
                        logCounts[id] = CountTradedLogForItem(logFB, buyerName, id)
                    end
                end
            end
        end
        BG.trade._filledBeforeSave = counts
        BG.trade._tradedLogBeforeSave = logCounts
    end

    -- 增强 BG.TradeIsAutoAuction：解决因链接后缀差异或 moneyText 未刷新导致 autoAuction 被清空的问题
    if BG.TradeIsAutoAuction then
        local origTradeIsAutoAuction = BG.TradeIsAutoAuction
        BG.TradeIsAutoAuction = function(...)
            local FB = BG.FB1
            if TradeFrame and TradeFrame:IsVisible() and BG.GetTargetAuctionTradeItems then
                local tradeName = (BG.ImMLorLeader and BG.ImMLorLeader()) and (BG.GN and BG.GN("NPC")) or BG.playerName
                if tradeName and tradeName ~= "" and (not BG.auctionTrade or not BG.auctionTrade[tradeName] or not next(BG.auctionTrade[tradeName])) then
                    pcall(BG.GetTargetAuctionTradeItems, tradeName)
                end
            end

            origTradeIsAutoAuction(...)

            if not next(BG.trade.autoAuction) and FB and BiaoGe and BiaoGe[FB] and BiaoGe[FB].auctionLog and BG.Frame and BG.Frame[FB] then
                local isGiving = false
                local hasPlayerItems, hasTargetItems = false, false
                for i = 1, 6 do
                    if GetTradePlayerItemLink(i) then hasPlayerItems = true end
                    if GetTradeTargetItemLink(i) then hasTargetItems = true end
                end
                if hasPlayerItems and not hasTargetItems then
                    isGiving = true
                elseif hasTargetItems and not hasPlayerItems then
                    isGiving = false
                else
                    return
                end

                local buyer = isGiving and (BG.GN and BG.GN("NPC")) or BG.playerName
                if not buyer or buyer == "" then return end

                local rawMoney = isGiving and (GetTargetTradeMoney() or 0) or (GetPlayerTradeMoney() or 0)
                local tradedGold = math.modf(rawMoney / 10000)
                local sumqiankuan = (BG.tradeQianKuanEdit and tonumber(BG.tradeQianKuanEdit:GetText())) or 0

                local matchedItems = {}
                local usedLogIndices = {}
                local expectedSum = 0

                for slot = 1, 6 do
                    local link = isGiving and GetTradePlayerItemLink(slot) or GetTradeTargetItemLink(slot)
                    if link then
                        local itemID = GetItemID(link)
                        local foundLog
                        for idx, v in ipairs(BiaoGe[FB].auctionLog) do
                            if not usedLogIndices[idx] and v.type == 1 and not v.trade and v.maijia == buyer and GetItemID(v.zhuangbei) == itemID then
                                usedLogIndices[idx] = true
                                foundLog = v
                                break
                            end
                        end
                        if not foundLog then
                            return
                        end
                        local itemMoney = tonumber(foundLog.jine) or 0
                        expectedSum = expectedSum + itemMoney
                        tinsert(matchedItems, { link = link, itemID = itemID, money = itemMoney })
                    end
                end

                if #matchedItems > 0 and expectedSum > 0 and expectedSum == tradedGold + sumqiankuan then
                    local same = {}
                    local qkLeft = sumqiankuan
                    local candidateAuto = {}
                    local maxb = (Maxb and Maxb[FB]) or 20

                    for _, item in ipairs(matchedItems) do
                        local done = false
                        for b = 1, maxb do
                            local maxi = (BG.GetMaxi and BG.GetMaxi(FB, b)) or 20
                            for i = 1, maxi do
                                if not same[b .. "-" .. i] then
                                    local bossFrame = BG.Frame[FB]["boss" .. b]
                                    local bt = bossFrame and bossFrame["zhuangbei" .. i]
                                    if bt and GetItemID(bt:GetText()) == item.itemID and
                                        bossFrame["maijia" .. i]:GetText() == "" and
                                        bossFrame["jine" .. i]:GetText() == "" and
                                        not BiaoGe[FB]["boss" .. b]["qiankuan" .. i]
                                    then
                                        local qk = 0
                                        if qkLeft > 0 then
                                            if qkLeft > item.money then
                                                qk = item.money
                                                qkLeft = qkLeft - qk
                                            else
                                                qk = qkLeft
                                                qkLeft = 0
                                            end
                                        end
                                        tinsert(candidateAuto, {
                                            link = item.link,
                                            player = buyer,
                                            money = item.money,
                                            qiankuan = qk,
                                            b = b,
                                            i = i,
                                        })
                                        same[b .. "-" .. i] = true
                                        done = true
                                        break
                                    end
                                end
                            end
                            if done then break end
                        end
                        if not done then
                            return
                        end
                    end

                    if qkLeft > 0 and candidateAuto[#candidateAuto] then
                        candidateAuto[#candidateAuto].qiankuan = candidateAuto[#candidateAuto].qiankuan + qkLeft
                    end
                    for _, entry in ipairs(candidateAuto) do
                        tinsert(BG.trade.autoAuction, entry)
                    end
                end
            end
        end
    end

    hooksecurefunc("AcceptTrade", function()
        SyncAndCaptureSnapshot()
        BG.trade.isAccepted = true
    end)

    BG.TradeUpdate = function(...)
        if BG.trade.isAccepted then
            return
        end
        local res = origTradeUpdate(...)
        if TradeFrame and TradeFrame:IsVisible() then
            MergeSnapshotFromLive()
        end
        return res
    end

    BG.RegisterEvent("TRADE_SHOW", function()
        ClearTradeSnapshots()
    end)

    -- 延迟 1.5 秒清理快照，防止 TRADE_CLOSED 早于服务端 UI_INFO_MESSAGE (ERR_TRADE_COMPLETE) 到达导致快照被提前清空
    BG.RegisterEvent("TRADE_CLOSED", function()
        CancelCloseCleanupTimer()
        closeCleanupTimer = C_Timer.NewTimer(1.5, function()
            closeCleanupTimer = nil
            ClearTradeSnapshots()
        end)
    end)

    local tradeAcceptFrame = CreateFrame("Frame")
    tradeAcceptFrame:RegisterEvent("TRADE_ACCEPT_UPDATE")
    tradeAcceptFrame:SetScript("OnEvent", function(self, event, playerAccepted, targetAccepted)
        if playerAccepted == 1 or targetAccepted == 1 then
            SyncAndCaptureSnapshot()
            if playerAccepted == 1 then
                BG.trade.isAccepted = true
            end
        elseif BG.trade.isAccepted and playerAccepted == 0 then
            BG.trade.isAccepted = nil
            if TradeFrame and TradeFrame:IsVisible() then
                C_Timer.After(0, function()
                    if not BG.trade.isAccepted then
                        origTradeUpdate()
                        MergeSnapshotFromLive()
                    end
                end)
            end
        end
    end)

    if BG.tradeSameMoney and BG.tradeSameMoney.SaveTradeMoney then
        local origSaveTradeMoney = BG.tradeSameMoney.SaveTradeMoney
        BG.tradeSameMoney.SaveTradeMoney = function(self, ...)
            RestoreSnapshotToBGTrade()
            return origSaveTradeMoney(self, ...)
        end
    end

    if BG.tradeSeeFrame and BG.tradeSeeFrame.frame and BG.tradeSeeFrame.frame.SaveMoney then
        local origSaveMoney = BG.tradeSeeFrame.frame.SaveMoney
        BG.tradeSeeFrame.frame.SaveMoney = function(self, ...)
            RestoreSnapshotToBGTrade()
            CaptureFilledCountsBeforeSave()
            return origSaveMoney(self, ...)
        end
    end

    local origGetTradeSeeText = BG.GetTradeSeeText
    if origGetTradeSeeText then
        BG.GetTradeSeeText = function(saved, ...)
            if saved then
                RestoreSnapshotToBGTrade()
                if not BG.trade._filledBeforeSave then
                    CaptureFilledCountsBeforeSave()
                end
            end
            return origGetTradeSeeText(saved, ...)
        end
    end

    -- 终极兜底对账：当交易完成 (ERR_TRADE_COMPLETE) 后，校验并补齐【拍卖记录已交易状态】与【主表买家/金额】
    local function ReconcileCompletedTrade(completed)
        if not completed then return end

        local playeritems = completed.playeritems or {}
        local targetitems = completed.targetitems or {}
        local buyerName, tradedItems, tradedGold, buyerInfo

        if #playeritems > 0 and #targetitems == 0 then
            buyerName = completed.target
            tradedItems = playeritems
            tradedGold = completed.targetmoney or 0
            buyerInfo = completed.targetinfo or {}
        elseif #targetitems > 0 and #playeritems == 0 then
            buyerName = completed.player
            tradedItems = targetitems
            tradedGold = completed.playermoney or 0
            buyerInfo = completed.playerinfo or {}
        else
            return
        end

        if not buyerName or buyerName == "" or #tradedItems == 0 then return end
        if completed.isRefund or completed.isFakuan then return end

        -- 1. 强校验并同步 BiaoGe[FB].auctionLog 的已交易状态 (消除【未交易】残留)
        local fbList = {}
        local seenFB = {}
        for _, fb in ipairs({ BG.FB2, BG.FB1 }) do
            if fb and not seenFB[fb] then
                seenFB[fb] = true
                tinsert(fbList, fb)
            end
        end

        local matchedAuctionPrices = {}
        local anyAuctionLogUpdated = false
        local logFB = BG.FB2 or BG.FB1
        local logTbl = logFB and BiaoGe and BiaoGe[logFB] and BiaoGe[logFB].auctionLog
        local tradedLogBefore = completed.tradedLogBefore or {}

        if logTbl then
            for _, item in ipairs(tradedItems) do
                local itemID = GetItemID(item.link)
                if itemID then
                    for _, v in ipairs(logTbl) do
                        if v.type == 1 and v.maijia == buyerName and GetItemID(v.zhuangbei) == itemID then
                            if not matchedAuctionPrices[itemID] and v.jine and tonumber(v.jine) then
                                matchedAuctionPrices[itemID] = tonumber(v.jine)
                            end
                        end
                    end

                    local beforeTraded = tradedLogBefore[itemID]
                    local afterTraded = CountTradedLogForItem(logFB, buyerName, itemID)
                    -- 仅当原生 T.SetItemTradeState 未能增加已交易计数时，才补标 v.trade = true（防止买2件同ID物品时误标第2件）
                    if beforeTraded ~= nil and afterTraded <= beforeTraded then
                        for _, v in ipairs(logTbl) do
                            if v.type == 1 and not v.trade and v.maijia == buyerName and GetItemID(v.zhuangbei) == itemID then
                                v.trade = true
                                anyAuctionLogUpdated = true
                                matchedAuctionPrices[itemID] = tonumber(v.jine) or matchedAuctionPrices[itemID]
                                tradedLogBefore[itemID] = beforeTraded + 1
                                break
                            end
                        end
                    elseif beforeTraded ~= nil then
                        tradedLogBefore[itemID] = beforeTraded + 1
                    end
                end
            end
        end

        if anyAuctionLogUpdated and BG.UpdateAuctionLogFrame then
            pcall(BG.UpdateAuctionLogFrame, true, true)
        end

        -- 2. 强校验并补齐主表格 BiaoGe[FB] 的买家与金额（仅当原生存档漏记该物品时触发）
        if not (completed.autoTrade and IsInRaid(1) and completed.checkBtn) then return end
        if BG.IsAutoCreateBill and BG.IsAutoCreateBill() then return end

        local FB = BG.FB1
        if not (FB and BiaoGe and BiaoGe[FB] and BG.Frame and BG.Frame[FB]) then return end

        local filledBefore = completed.filledBefore or {}
        local qiankuan = completed.qiankuan or 0
        local isFirstUnrecorded = true

        for _, item in ipairs(tradedItems) do
            local itemID = GetItemID(item.link)
            if itemID then
                local beforeCount = filledBefore[itemID]
                local afterCount = CountFilledSlotsForItem(FB, itemID)

                -- 若交易前后已填格数未增加，说明上游 SaveMoney 漏记了这件装备
                if beforeCount ~= nil and afterCount <= beforeCount then
                    local moneyToWrite = nil
                    local qkToWrite = 0

                    -- 优先从 autoAuction 快照提取对应金额
                    if completed.autoAuction then
                        for _, av in ipairs(completed.autoAuction) do
                            if GetItemID(av.link) == itemID and av.money then
                                moneyToWrite = av.money
                                qkToWrite = av.qiankuan or 0
                                break
                            end
                        end
                    end

                    -- 其次从 auctionLog 成交记录提取金额
                    if not moneyToWrite and matchedAuctionPrices[itemID] then
                        moneyToWrite = matchedAuctionPrices[itemID]
                        if isFirstUnrecorded and qiankuan > 0 then
                            qkToWrite = min(qiankuan, moneyToWrite)
                        end
                    end

                    -- 再次使用实际交易金额兜底
                    if not moneyToWrite and (tradedGold > 0 or qiankuan > 0) then
                        if isFirstUnrecorded then
                            moneyToWrite = tradedGold + qiankuan
                            qkToWrite = qiankuan
                        else
                            moneyToWrite = L["打包交易"]
                        end
                    end

                    if moneyToWrite ~= nil then
                        local maxb = (Maxb and Maxb[FB]) or 20
                        local written = false
                        for b = 1, maxb do
                            local maxi = (BG.GetMaxi and BG.GetMaxi(FB, b)) or 20
                            for i = 1, maxi do
                                local bossFrame = BG.Frame[FB]["boss" .. b]
                                local bossDB = BiaoGe[FB]["boss" .. b]
                                local bt = bossFrame and bossFrame["zhuangbei" .. i]
                                if bt and GetItemID(bt:GetText()) == itemID and
                                    bossFrame["maijia" .. i]:GetText() == "" and
                                    bossFrame["jine" .. i]:GetText() == "" and
                                    not bossDB["qiankuan" .. i]
                                then
                                    bossFrame["maijia" .. i]:SetText(buyerName)
                                    bossFrame["maijia" .. i]:SetCursorPosition(0)
                                    if GetClassRGB then
                                        bossFrame["maijia" .. i]:SetTextColor(GetClassRGB(buyerName))
                                    end
                                    bossDB["maijia" .. i] = buyerName

                                    if BG.playerClass then
                                        for k, v in pairs(BG.playerClass) do
                                            local val = buyerInfo[k]
                                            if val == nil and v.func then
                                                val = select(v.select, v.func(buyerName))
                                            end
                                            bossDB[k .. i] = val
                                        end
                                    end

                                    bossFrame["jine" .. i]:SetText(moneyToWrite)
                                    bossDB["jine" .. i] = moneyToWrite

                                    if qkToWrite and qkToWrite > 0 then
                                        bossDB["qiankuan" .. i] = qkToWrite
                                        if bossFrame["qiankuan" .. i] then
                                            bossFrame["qiankuan" .. i]:Show()
                                        end
                                    end

                                    if buyerName == BG.playerName and BG.CancelGuanZhuAndHopeInTrade then
                                        pcall(BG.CancelGuanZhuAndHopeInTrade, itemID)
                                    end

                                    if BiaoGe.options and BiaoGe.options["tradeNotice"] == 1 and BG.FrameTradeMsg then
                                        local tex = select(10, GetItemInfo(item.link))
                                        local bossColor = (BG.Boss and BG.Boss[FB] and BG.Boss[FB]["boss" .. b] and BG.Boss[FB]["boss" .. b]["color"]) or "FFFFFF"
                                        local bossName = (BG.Boss and BG.Boss[FB] and BG.Boss[FB]["boss" .. b] and BG.Boss[FB]["boss" .. b]["name2"]) or ""
                                        local qkStr = (qkToWrite and qkToWrite > 0) and format("|cffFF0000" .. L["（欠款%d）"] .. "|r", qkToWrite) or ""
                                        local msg = format("|cff00BFFF" .. L["< 交易记账成功 >|r\n装备：%s\n买家：%s\n金额：%s%s|rg%s\nBoss：%s%s|r"],
                                            AddTexture(tex) .. item.link,
                                            SetClassCFF(buyerName),
                                            "|cffFFD700",
                                            tostring(moneyToWrite),
                                            qkStr,
                                            "|cff" .. bossColor,
                                            bossName)
                                        pcall(function() BG.FrameTradeMsg:AddMessage(msg) end)
                                    end

                                    filledBefore[itemID] = beforeCount + 1
                                    isFirstUnrecorded = false
                                    written = true
                                    break
                                end
                            end
                            if written then break end
                        end
                    end
                else
                    if beforeCount ~= nil then
                        filledBefore[itemID] = beforeCount + 1
                    end
                    isFirstUnrecorded = false
                end
            end
        end
    end

    BG.RegisterEvent("UI_INFO_MESSAGE", function(self, event, _, text)
        if text == ERR_TRADE_COMPLETE then
            RestoreSnapshotToBGTrade()
            if not BG.trade._filledBeforeSave then
                CaptureFilledCountsBeforeSave()
            end

            local s = BG.trade.snapshot or {}
            local completedCopy = {
                target = (BG.trade.target and BG.trade.target ~= "") and BG.trade.target or s.target,
                player = (BG.trade.player and BG.trade.player ~= "") and BG.trade.player or s.player,
                targetmoney = (BG.trade.targetmoney and BG.trade.targetmoney > 0) and BG.trade.targetmoney or s.targetmoney or 0,
                playermoney = (BG.trade.playermoney and BG.trade.playermoney > 0) and BG.trade.playermoney or s.playermoney or 0,
                targetitems = (BG.trade.targetitems and next(BG.trade.targetitems)) and CopyTable(BG.trade.targetitems) or (s.targetitems and CopyTable(s.targetitems)) or {},
                playeritems = (BG.trade.playeritems and next(BG.trade.playeritems)) and CopyTable(BG.trade.playeritems) or (s.playeritems and CopyTable(s.playeritems)) or {},
                targetinfo = (BG.trade.targetinfo and next(BG.trade.targetinfo)) and CopyTable(BG.trade.targetinfo) or (s.targetinfo and CopyTable(s.targetinfo)) or {},
                playerinfo = (BG.trade.playerinfo and next(BG.trade.playerinfo)) and CopyTable(BG.trade.playerinfo) or (s.playerinfo and CopyTable(s.playerinfo)) or {},
                autoAuction = (BG.trade.autoAuction and next(BG.trade.autoAuction)) and CopyTable(BG.trade.autoAuction) or (BG.trade.autoAuctionSnapshot and CopyTable(BG.trade.autoAuctionSnapshot)) or nil,
                qiankuan = s.qiankuan or ((BG.tradeQianKuanEdit and tonumber(BG.tradeQianKuanEdit:GetText())) or 0),
                filledBefore = BG.trade._filledBeforeSave and CopyTable(BG.trade._filledBeforeSave) or nil,
                tradedLogBefore = BG.trade._tradedLogBeforeSave and CopyTable(BG.trade._tradedLogBeforeSave) or nil,
                autoTrade = BiaoGe and BiaoGe.options and BiaoGe.options["autoTrade"] == 1,
                checkBtn = not (BG.tradeSeeFrame and BG.tradeSeeFrame.CheckButton and not BG.tradeSeeFrame.CheckButton:GetChecked()),
                isRefund = BG.tradeSeeFrame and BG.tradeSeeFrame.refundButton and BG.tradeSeeFrame.refundButton.isChoose,
                isFakuan = BG.tradeSeeFrame and BG.tradeSeeFrame.fakuanButton and BG.tradeSeeFrame.fakuanButton.isChoose,
            }

            C_Timer.After(0.05, function()
                pcall(ReconcileCompletedTrade, completedCopy)
                ClearTradeSnapshots()
            end)
        end
    end)

    BG.SendSystemMessage("|cff00FF00[BGLite_Plus]|r 交易防漏单保护已启用")
end

ns.InitTradeFix = InitTradeFix

if IsLoggedIn() then
    InitTradeFix()
else
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_LOGIN")
        InitTradeFix()
    end)
end
