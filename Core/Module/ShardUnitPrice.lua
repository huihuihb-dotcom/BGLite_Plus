if BG.IsBlackListPlayer then return end
local AddonName, ns = ...

--------------------------------------------------------------------------------
-- 堆叠物品与橙片单价智能核算模块 (ShardUnitPrice)
-- 作用：在金团表格中，为【瓦兰奈尔的碎片】等橙片/宝珠/堆叠物品提供专属单价核算。
-- 交互：
--   1. 视觉零侵入：直接利用表格物品前面的 16x16 装备图标作为交互入口；
--   2. 悬停提示：鼠标悬停在橙片/宝珠图标上时高亮发光并显示单价气泡提示；
--   3. 点击弹窗：左键点击图标在侧边弹出半透明迷你设置框，支持实时联动计算；
--   4. 自动累加：支持开启【随后续掉落自动更新金额】，新掉落堆叠时金额自动重算！
--------------------------------------------------------------------------------

local TARGET_SHARD_ITEMS = {
    [45038]  = true, -- 瓦兰奈尔的碎片 (原版)
    [270187] = true, -- 瓦兰奈尔的碎片 (时光服)
    [50274]  = true, -- 暗影霜碎片 (ICC)
    [45087]  = true, -- 符文宝珠 (奥杜尔)
    [47556]  = true, -- 十字军宝珠 (TOC)
    [49908]  = true, -- 萨隆邪铁原始碎块 (ICC)
    [22726]  = true, -- 碎裂的橙杖碎片 (NAXX)
}

local function SafeGetItemID(link)
    if not link then return nil end
    local id = link:match("item:(%d+)") or link:match("Hitem:(%d+)")
    return id and tonumber(id) or nil
end

local function ParseItemCount(text)
    if not text or text == "" then return 0 end
    local count = text:match("x(%d+)%s*$") or text:match("x(%d+)")
    if count then
        return tonumber(count) or 1
    end
    return 1
end

local function GetSlotKey(FB, bossnum, i)
    return tostring(FB) .. "_" .. tostring(bossnum) .. "_" .. tostring(i)
end

-- 检查某个表格行是否为支持单价计算的堆叠/碎片物品
local function IsRowEligible(zb)
    if not zb or not zb:GetText() then return false end
    local text = zb:GetText()
    if text == "" then return false end

    local itemID = SafeGetItemID(text)
    if itemID and TARGET_SHARD_ITEMS[itemID] then
        return true, itemID
    end
    if text:find("x%d+") then
        return true, itemID
    end
    if text:find("碎片", 1, true) or text:find("宝珠", 1, true) then
        return true, itemID
    end
    return false
end

-- 确保存档表安全初始化
local function EnsureDB()
    BiaoGe = BiaoGe or {}
    BiaoGe.unitPriceDB = BiaoGe.unitPriceDB or {}
    return BiaoGe.unitPriceDB
end

--------------------------------------------------------------------------------
-- 迷你单价设置弹窗 (Popover UI)
--------------------------------------------------------------------------------
local popover = nil

local function CreateUnitPricePopover()
    if popover then return popover end

    local f = CreateFrame("Frame", "BGLite_Plus_UnitPricePopover", UIParent, "BackdropTemplate")
    f:SetSize(236, 175)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(300)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()

    f:SetBackdrop({
        bgFile = "Interface/ChatFrame/ChatFrameBackground",
        edgeFile = "Interface/ChatFrame/ChatFrameBackground",
        edgeSize = 1.5,
    })
    f:SetBackdropColor(0.08, 0.08, 0.08, 0.95)
    f:SetBackdropBorderColor(0.9, 0.75, 0.2, 0.85)

    -- 关闭按钮
    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetSize(26, 26)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- 物品图标预览
    local itemIcon = f:CreateTexture(nil, "ARTWORK")
    itemIcon:SetSize(20, 20)
    itemIcon:SetPoint("TOPLEFT", 12, -12)
    f.itemIcon = itemIcon

    -- 标题文字 (物品名称)
    local titleText = f:CreateFontString(nil, "OVERLAY")
    titleText:SetFont(BIAOGE_TEXT_FONT or STANDARD_TEXT_FONT, 13, "OUTLINE")
    titleText:SetPoint("LEFT", itemIcon, "RIGHT", 6, 0)
    titleText:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    titleText:SetJustifyH("LEFT")
    titleText:SetWordWrap(false)
    f.titleText = titleText

    -- 分隔线
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 10, -36)
    line:SetPoint("TOPRIGHT", -10, -36)
    line:SetColorTexture(1, 1, 1, 0.15)

    -- 数量显示
    local countLabel = f:CreateFontString(nil, "OVERLAY")
    countLabel:SetFont(BIAOGE_TEXT_FONT or STANDARD_TEXT_FONT, 12, "OUTLINE")
    countLabel:SetPoint("TOPLEFT", 14, -46)
    countLabel:SetTextColor(0.85, 0.85, 0.85)
    f.countLabel = countLabel

    -- 单价输入标签
    local priceLabel = f:CreateFontString(nil, "OVERLAY")
    priceLabel:SetFont(BIAOGE_TEXT_FONT or STANDARD_TEXT_FONT, 12, "OUTLINE")
    priceLabel:SetPoint("TOPLEFT", 14, -72)
    priceLabel:SetText("设定单价：")
    priceLabel:SetTextColor(1, 0.82, 0)

    -- 单价输入框
    local priceEdit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    priceEdit:SetSize(75, 20)
    priceEdit:SetPoint("LEFT", priceLabel, "RIGHT", 4, 0)
    priceEdit:SetNumeric(true)
    priceEdit:SetAutoFocus(false)
    priceEdit:SetMaxLetters(7)
    f.priceEdit = priceEdit

    local goldUnit = f:CreateFontString(nil, "OVERLAY")
    goldUnit:SetFont(BIAOGE_TEXT_FONT or STANDARD_TEXT_FONT, 12, "OUTLINE")
    goldUnit:SetPoint("LEFT", priceEdit, "RIGHT", 6, 0)
    goldUnit:SetText("G / 片")
    goldUnit:SetTextColor(0.9, 0.9, 0.9)

    -- 实时核算总额
    local totalLabel = f:CreateFontString(nil, "OVERLAY")
    totalLabel:SetFont(BIAOGE_TEXT_FONT or STANDARD_TEXT_FONT, 13, "OUTLINE")
    totalLabel:SetPoint("TOPLEFT", 14, -98)
    totalLabel:SetTextColor(0.9, 0.9, 0.9)
    f.totalLabel = totalLabel

    -- 自动更新复选框
    local autoCheck = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    autoCheck:SetSize(22, 22)
    autoCheck:SetPoint("TOPLEFT", 10, -118)
    local checkText = autoCheck:CreateFontString(nil, "OVERLAY")
    checkText:SetFont(BIAOGE_TEXT_FONT or STANDARD_TEXT_FONT, 11, "OUTLINE")
    checkText:SetPoint("LEFT", autoCheck, "RIGHT", 2, 0)
    checkText:SetText("随掉落数量自动更新金额")
    checkText:SetTextColor(0.2, 0.9, 0.2)
    f.autoCheck = autoCheck

    -- 输入变动时实时计算总额
    local function RecalculateTotal()
        local unitPrice = tonumber(priceEdit:GetText()) or 0
        local count = f.currentCount or 1
        local total = unitPrice * count
        f.totalLabel:SetText(format("实时总额：|cffffd700%s|r G", (BG and BG.FormatGold and BG.FormatGold(total)) or tostring(total)))
    end

    priceEdit:SetScript("OnTextChanged", RecalculateTotal)

    -- 确定应用按钮
    local applyBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    applyBtn:SetSize(80, 22)
    applyBtn:SetPoint("BOTTOMLEFT", 14, 10)
    applyBtn:SetText("确定写入")
    applyBtn:SetScript("OnClick", function()
        if not f.targetRow then return end
        local zb = f.targetRow
        local FB = zb.FB
        local bossnum = zb.bossnum
        local i = zb.i
        local unitPrice = tonumber(priceEdit:GetText()) or 0
        local count = f.currentCount or 1
        local totalAmount = unitPrice * count

        local db = EnsureDB()
        local slotKey = GetSlotKey(FB, bossnum, i)
        if unitPrice > 0 then
            db[slotKey] = {
                unitPrice = unitPrice,
                autoUpdate = (autoCheck:GetChecked() == true),
                itemID = f.currentID,
            }
        else
            db[slotKey] = nil
        end

        -- 将计算得到的金额安全写入金额框
        if BG and BG.Frame and BG.Frame[FB] and BG.Frame[FB]["boss" .. bossnum] and BG.Frame[FB]["boss" .. bossnum]["jine" .. i] then
            local jineEdit = BG.Frame[FB]["boss" .. bossnum]["jine" .. i]
            jineEdit:SetText(tostring(totalAmount))
            if jineEdit:GetScript("OnTextChanged") then
                jineEdit:GetScript("OnTextChanged")(jineEdit)
            end
        end

        if BG and BG.PlaySound then BG.PlaySound(1) end
        f:Hide()

        if DEFAULT_CHAT_FRAME and unitPrice > 0 then
            local itemName = f.titleText:GetText() or "物品"
            DEFAULT_CHAT_FRAME:AddMessage(format("|cff00BFFF[BGLite]|r 已将 %s (单价 %dG × %d片) 总额 %dG 写入表格。", itemName, unitPrice, count, totalAmount))
        end
    end)

    priceEdit:SetScript("OnEnterPressed", function()
        applyBtn:GetScript("OnClick")(applyBtn)
    end)

    -- 清除设置按钮
    local clearBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    clearBtn:SetSize(80, 22)
    clearBtn:SetPoint("BOTTOMRIGHT", -14, 10)
    clearBtn:SetText("清除配置")
    clearBtn:SetScript("OnClick", function()
        if not f.targetRow then return end
        local zb = f.targetRow
        local slotKey = GetSlotKey(zb.FB, zb.bossnum, zb.i)
        local db = EnsureDB()
        db[slotKey] = nil
        f:Hide()
        if DEFAULT_CHAT_FRAME then
            DEFAULT_CHAT_FRAME:AddMessage("|cff00BFFF[BGLite]|r 已清除该物品单价配置。")
        end
    end)

    popover = f
    return popover
end

-- 打开弹窗并根据当前行数据填充初始值
local function OpenUnitPricePopover(zb)
    local p = CreateUnitPricePopover()
    p.targetRow = zb

    local text = zb:GetText() or ""
    local count = ParseItemCount(text)
    p.currentCount = count

    local itemID = SafeGetItemID(text)
    p.currentID = itemID

    -- 图标与标题
    local iconTex = zb.icon and zb.icon:GetTexture()
    if iconTex then
        p.itemIcon:SetTexture(iconTex)
    elseif itemID then
        local t = select(10, GetItemInfo(itemID))
        p.itemIcon:SetTexture(t or 134400)
    else
        p.itemIcon:SetTexture(134400)
    end

    local cleanName = text:match("%[(.-)%]") or text
    cleanName = cleanName:gsub("x%d+$", ""):gsub("%s+$", "")
    p.titleText:SetText(cleanName)

    p.countLabel:SetText(format("当前堆叠数量：|cffffffff%d|r 片", count))

    -- 读取已有配置
    local db = EnsureDB()
    local slotKey = GetSlotKey(zb.FB, zb.bossnum, zb.i)
    local cfg = db[slotKey]

    if cfg and cfg.unitPrice and cfg.unitPrice > 0 then
        p.priceEdit:SetText(tostring(cfg.unitPrice))
        p.autoCheck:SetChecked(cfg.autoUpdate == true)
    else
        p.priceEdit:SetText("")
        p.autoCheck:SetChecked(true)
    end

    local unitPrice = tonumber(p.priceEdit:GetText()) or 0
    local total = unitPrice * count
    p.totalLabel:SetText(format("实时总额：|cffffd700%s|r G", (BG and BG.FormatGold and BG.FormatGold(total)) or tostring(total)))

    p:ClearAllPoints()
    p:SetPoint("LEFT", zb.unitPriceBtn, "RIGHT", 6, 0)
    p:Show()
    p.priceEdit:SetFocus()
    p.priceEdit:HighlightText()
end

--------------------------------------------------------------------------------
-- 附加在 zb.icon 上的透明触发按钮 (Overlay Button)
--------------------------------------------------------------------------------
local function AttachUnitPriceButton(zb)
    if not zb or zb.unitPriceBtn then return end
    if not zb.icon then return end

    local btn = CreateFrame("Button", nil, zb)
    btn:SetSize(18, 18)
    btn:SetPoint("CENTER", zb.icon, "CENTER", 0, 0)
    btn:SetFrameLevel(zb:GetFrameLevel() + 5)
    btn:Hide()

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hl:SetAllPoints()
    hl:SetBlendMode("ADD")

    btn:SetScript("OnEnter", function(self)
        local text = zb:GetText() or ""
        local count = ParseItemCount(text)
        local itemID = SafeGetItemID(text)

        GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 0, 0)
        GameTooltip:ClearLines()
        GameTooltip:AddLine("|cffffff00单价核算与堆叠计算|r", 1, 1, 1, true)

        local slotKey = GetSlotKey(zb.FB, zb.bossnum, zb.i)
        local db = EnsureDB()
        local cfg = db[slotKey]

        GameTooltip:AddLine(format("当前数量：%d 片", count), 0.9, 0.9, 0.9, true)
        if cfg and cfg.unitPrice and cfg.unitPrice > 0 then
            local total = cfg.unitPrice * count
            GameTooltip:AddLine(format("设定单价：%d G | 当前总额：%d G", cfg.unitPrice, total), 0, 1, 0, true)
            if cfg.autoUpdate then
                GameTooltip:AddLine("|cff00ff00已开启随后续掉落自动重算总额|r", 0.5, 0.9, 0.5, true)
            end
        else
            GameTooltip:AddLine("当前未配置单价", 0.6, 0.6, 0.6, true)
        end

        GameTooltip:AddLine(" ", 1, 1, 1, true)
        GameTooltip:AddLine(AddTexture("LEFT") .. " 左键点击：配置单价并一键写入金额", 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", GameTooltip_Hide)

    btn:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            OpenUnitPricePopover(zb)
        end
    end)

    zb.unitPriceBtn = btn
end

-- 刷新某行的单价按钮显隐状态
local function UpdateRowButtonState(zb)
    if not zb then return end
    AttachUnitPriceButton(zb)

    if not zb.unitPriceBtn then return end

    local eligible, itemID = IsRowEligible(zb)
    if eligible then
        zb.unitPriceBtn:Show()
    else
        zb.unitPriceBtn:Hide()
        if popover and popover.targetRow == zb then
            popover:Hide()
        end
    end
end

-- 当文本变化时，检查是否需要随掉落数量自动重算金额
local function CheckAutoUpdateAmount(zb)
    if not zb then return end
    local eligible = IsRowEligible(zb)
    if not eligible then return end

    local FB = zb.FB
    local bossnum = zb.bossnum
    local i = zb.i
    local slotKey = GetSlotKey(FB, bossnum, i)
    local db = EnsureDB()
    local cfg = db[slotKey]

    if cfg and cfg.autoUpdate and cfg.unitPrice and cfg.unitPrice > 0 then
        local text = zb:GetText() or ""
        local count = ParseItemCount(text)
        local newTotal = cfg.unitPrice * count

        if BG and BG.Frame and BG.Frame[FB] and BG.Frame[FB]["boss" .. bossnum] and BG.Frame[FB]["boss" .. bossnum]["jine" .. i] then
            local jineEdit = BG.Frame[FB]["boss" .. bossnum]["jine" .. i]
            local currentVal = tonumber(jineEdit:GetText()) or 0
            if currentVal ~= newTotal then
                jineEdit:SetText(tostring(newTotal))
                if jineEdit:GetScript("OnTextChanged") then
                    jineEdit:GetScript("OnTextChanged")(jineEdit)
                end
                if DEFAULT_CHAT_FRAME then
                    local cleanName = text:match("%[(.-)%]") or text
                    DEFAULT_CHAT_FRAME:AddMessage(format("|cff00BFFF[BGLite]|r 【%s】数量更新为 %d 片，金额已自动刷新为 %d G。", cleanName, count, newTotal))
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- 全局表格行扫描与挂载
--------------------------------------------------------------------------------
local function HookAllTableRows(FB)
    pcall(function()
        if not (BG and BG.Frame and FB and BG.Frame[FB]) then return end
        local maxb = (BG and BG.Maxb and BG.Maxb[FB]) or 16
        for b = 1, maxb do
            if BG.Frame[FB]["boss" .. b] then
                local maxi = (BG.GetMaxi and BG.GetMaxi(FB, b)) or 35
                for i = 1, maxi do
                    local zb = BG.Frame[FB]["boss" .. b]["zhuangbei" .. i]
                    if zb and not zb.unitPriceHooked then
                        zb.unitPriceHooked = true
                        AttachUnitPriceButton(zb)
                        UpdateRowButtonState(zb)

                        zb:HookScript("OnTextChanged", function(self)
                            UpdateRowButtonState(self)
                            CheckAutoUpdateAmount(self)
                        end)
                    elseif zb then
                        UpdateRowButtonState(zb)
                    end
                end
            end
        end
    end)
end

-- 模块驱动事件
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:RegisterEvent("ZONE_CHANGED_NEW_AREA")

watcher:SetScript("OnEvent", function(self, event, ...)
    pcall(function()
        local curFB = (BG and BG.FB2) or (BG and BG.FB1) or (BiaoGe and BiaoGe.auctionPreset and BiaoGe.auctionPreset.currentFB) or "ULDtitan"
        HookAllTableRows(curFB)
        HookAllTableRows("ULDtitan")
        HookAllTableRows("ULD")
        HookAllTableRows("ICC")
        HookAllTableRows("TOCtitan")
    end)
end)

-- 挂钩主界面显示与副本切换
C_Timer.After(1.5, function()
    pcall(function()
        if BG and BG.FBMainFrame then
            BG.FBMainFrame:HookScript("OnShow", function()
                local curFB = (BG and BG.FB2) or (BG and BG.FB1) or (BiaoGe and BiaoGe.auctionPreset and BiaoGe.auctionPreset.currentFB) or "ULDtitan"
                HookAllTableRows(curFB)
            end)
        end
    end)
end)
