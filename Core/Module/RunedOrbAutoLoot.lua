if BG.IsBlackListPlayer then return end
local AddonName, ns = ...

--------------------------------------------------------------------------------
-- 符文宝珠独立自动分配模块 (RunedOrbAutoLoot)
-- 作用：在奥杜尔等团本中，为【符文宝珠】(45087) 提供独立的专属人员分配功能。
-- 特性：
--   1. 独立双老板：与【橙锤碎片】完全解耦，分别指定不同人员，互不影响；
--   2. 纯净指定：团长在拾取框上方专属【符文宝珠：未指定】按钮上，左键点选 40 人名单指定，右键清除；
--   3. 安全分配：仅当团长明确指定人员后，摸尸体或点击【一键分配】时才会自动将宝珠发放给该人员；未指定时绝不乱分。
--------------------------------------------------------------------------------

local RUNED_ORB_ID = 45087 -- 符文宝珠
local orbBuyer = nil       -- 团长通过按钮手动指定的买家/老板

local function SafeGetItemID(link)
    if not link then return nil end
    local id = link:match("item:(%d+)") or link:match("Hitem:(%d+)")
    return id and tonumber(id) or nil
end

-- 获取当前指定的宝珠人员
local function GetEffectiveOrbBuyer()
    return orbBuyer
end

-- 检查当前副本环境是否适用宝珠分配 (奥杜尔 mapID 603 或掉落中直接存在符文宝珠)
local function IsRunedOrbApplicable()
    if not IsInInstance then return false end
    local inInstance, instanceType = IsInInstance()
    if not inInstance or instanceType ~= "raid" then return false end

    local mapID = select(8, GetInstanceInfo())
    if mapID == 603 then return true end

    -- 若尸体掉落中包含符文宝珠，同样适用
    if GetNumLootItems and GetLootSlotLink then
        local num = GetNumLootItems() or 0
        for li = 1, num do
            if LootSlotHasItem(li) then
                local link = GetLootSlotLink(li)
                if link and SafeGetItemID(link) == RUNED_ORB_ID then
                    return true
                end
            end
        end
    end
    return false
end

-- 执行宝珠的团队分配 (支持单尸体多宝珠依次平滑分发)
local function DistributeRunedOrbs(targetBuyer)
    if not IsMasterLooter() or not targetBuyer or targetBuyer == "" then return end
    if not GetNumLootItems or not GetLootSlotLink then return end

    local orbSlots = {}
    local numItems = GetNumLootItems() or 0
    for li = 1, numItems do
        if LootSlotHasItem(li) then
            local link = GetLootSlotLink(li)
            if link and SafeGetItemID(link) == RUNED_ORB_ID then
                tinsert(orbSlots, li)
            end
        end
    end

    if #orbSlots == 0 then return end

    local delay = 0
    for _, slotIndex in ipairs(orbSlots) do
        C_Timer.After(delay, function()
            if not LootSlotHasItem(slotIndex) then return end
            local link = GetLootSlotLink(slotIndex)
            if link and SafeGetItemID(link) == RUNED_ORB_ID then
                local numMembers = GetNumGroupMembers() or 0
                for ci = 1, numMembers do
                    local cand = GetMasterLootCandidate(slotIndex, ci)
                    if cand == targetBuyer then
                        GiveMasterLoot(slotIndex, ci)
                        if DEFAULT_CHAT_FRAME then
                            local buyerDisplay = (BG and BG.SetClassCFF and BG.SetClassCFF(targetBuyer)) or targetBuyer
                            DEFAULT_CHAT_FRAME:AddMessage(format("|cff00BFFF[BGLite]|r 已将 %s 自动分配给 >%s<。", link or "符文宝珠", buyerDisplay))
                        end
                        break
                    end
                end
            end
        end)
        delay = delay + 0.15
    end
end

-- 2. 创建或更新拾取框上方的【符文宝珠】专属按钮
local orbButton = nil
local rosterFrame = nil

local function UpdateOrbButton()
    if not orbButton or not orbButton:IsShown() then return end

    local buyer = GetEffectiveOrbBuyer()
    local titlePrefix = "|cffffff00符文宝珠|r"

    if buyer then
        local displayName = (BG and BG.SetClassCFF and BG.SetClassCFF(buyer)) or buyer
        orbButton:SetText(titlePrefix .. "：" .. displayName)
    else
        orbButton:SetText(titlePrefix .. "：" .. "|cffff0000未指定|r")
    end

    local textWidth = orbButton:GetFontString():GetWidth() + 12
    orbButton:SetWidth(max(textWidth, 120))

    -- 动态重定位：确保与原有橙片按钮优雅纵向堆叠
    orbButton:ClearAllPoints()
    if BG and BG.autoLootButton and BG.autoLootButton.SPbutton and BG.autoLootButton.SPbutton:IsShown() then
        orbButton:SetPoint("BOTTOM", BG.autoLootButton.SPbutton, "TOP", 0, 2)
    elseif BG and BG.autoLootButton then
        orbButton:SetPoint("BOTTOM", BG.autoLootButton, "TOP", 0, 2)
    end
end

-- 创建 40 人名单选择浮窗 (完全对齐 BGLite 原生 SPbutton 体验)
local function ShowOrbRaidMemberFrame()
    if rosterFrame then
        if rosterFrame:IsShown() then
            rosterFrame:Hide()
            return
        end
    else
        local f = CreateFrame("Frame", "BGLite_Plus_OrbRaidMemberFrame", orbButton, "BackdropTemplate")
        f:SetBackdrop({
            bgFile = "Interface/ChatFrame/ChatFrameBackground",
            edgeFile = "Interface/ChatFrame/ChatFrameBackground",
            edgeSize = 1,
        })
        f:SetBackdropColor(0, 0, 0, 0.92)
        f:SetBackdropBorderColor(1, 0.82, 0, 0.6)
        f:SetSize(410, 385)
        f:SetPoint("TOPLEFT", orbButton, "TOPRIGHT", 5, 0)
        f:SetFrameLevel(220)
        f:SetToplevel(true)
        f:EnableMouse(true)
        f:SetClampedToScreen(true)
        f.buttons = {}

        if BG and BG.CreateCloseButton then
            BG.CreateCloseButton(f)
        end

        local title = f:CreateFontString(nil, "OVERLAY")
        title:SetFont(BIAOGE_TEXT_FONT or STANDARD_TEXT_FONT, 13, "OUTLINE")
        title:SetPoint("TOPLEFT", 12, -8)
        title:SetText("|cffffff00指定【符文宝珠】专属分配人员：|r")

        for i = 1, 40 do
            local btn = CreateFrame("Frame", nil, f, "BackdropTemplate")
            btn:SetBackdrop({
                bgFile = "Interface/ChatFrame/ChatFrameBackground",
                edgeFile = "Interface/ChatFrame/ChatFrameBackground",
                edgeSize = 1,
            })
            btn:SetBackdropColor(0, 0, 0, 0.25)
            btn:SetBackdropBorderColor(1, 1, 1, 0.2)
            btn:SetSize(92, 30)

            if i == 1 then
                btn:SetPoint("TOPLEFT", 15, -28)
            elseif i == 21 then
                btn:SetPoint("TOPLEFT", f.buttons[5], "BOTTOMLEFT", 0, -28)
            elseif (i - 1) % 5 == 0 then
                btn:SetPoint("TOPLEFT", f.buttons[i - 5], "TOPRIGHT", 5, 0)
            else
                btn:SetPoint("TOPLEFT", f.buttons[i - 1], "BOTTOMLEFT", 0, -1)
            end

            -- 小队分组标识
            if (i - 1) % 5 == 0 then
                local gText = btn:CreateFontString(nil, "OVERLAY")
                gText:SetFont(BIAOGE_TEXT_FONT or STANDARD_TEXT_FONT, 12, "OUTLINE")
                gText:SetPoint("BOTTOM", btn, "TOP", 0, 2)
                gText:SetText(math.floor((i - 1) / 5) + 1 .. "队")
                gText:SetTextColor(0.8, 0.8, 0.8)
            end

            local nameText = btn:CreateFontString(nil, "OVERLAY")
            nameText:SetFont(BIAOGE_TEXT_FONT or STANDARD_TEXT_FONT, 13, "OUTLINE")
            nameText:SetPoint("CENTER", 0, 0)
            nameText:SetWidth(btn:GetWidth() - 6)
            nameText:SetJustifyH("CENTER")
            nameText:SetWordWrap(false)
            btn.nameText = nameText

            btn:SetScript("OnEnter", function(self)
                if self.playerName then
                    self:SetBackdropColor(0.5, 0.5, 0.5, 0.3)
                end
            end)
            btn:SetScript("OnLeave", function(self)
                self:SetBackdropColor(0, 0, 0, 0.25)
            end)
            btn:SetScript("OnMouseDown", function(self)
                if self.playerName then
                    if BG and BG.PlaySound then BG.PlaySound(1) end
                    orbBuyer = self.playerName
                    f:Hide()
                    UpdateOrbButton()
                    if DEFAULT_CHAT_FRAME then
                        local coloredName = (BG and BG.SetClassCFF and BG.SetClassCFF(self.playerName)) or self.playerName
                        DEFAULT_CHAT_FRAME:AddMessage(format("|cff00BFFF[BGLite]|r 已指定【符文宝珠】专属分配给：%s（右键按钮可清除）。", coloredName))
                    end
                end
            end)

            tinsert(f.buttons, btn)
        end

        rosterFrame = f
    end

    -- 刷新花名册成员
    for _, btn in ipairs(rosterFrame.buttons) do
        btn.playerName = nil
        btn.nameText:SetText("")
        btn:Hide()
    end

    local members = {}
    if BG and BG.raidRosterInfo and #BG.raidRosterInfo > 0 then
        for _, v in ipairs(BG.raidRosterInfo) do
            tinsert(members, { name = v.name, subgroup = v.subgroup, class = v.class })
        end
    else
        local num = GetNumGroupMembers() or 0
        for i = 1, num do
            local name, _, subgroup, _, _, class = GetRaidRosterInfo(i)
            if name then
                tinsert(members, { name = name, subgroup = subgroup or 1, class = class })
            end
        end
    end

    for _, v in ipairs(members) do
        local team = v.subgroup or 1
        for slot = 1, 5 do
            local idx = (team - 1) * 5 + slot
            local btn = rosterFrame.buttons[idx]
            if btn and not btn.playerName then
                btn.playerName = v.name
                btn.nameText:SetText(v.name)
                local r, g, b = 1, 1, 1
                if v.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[v.class] then
                    r = RAID_CLASS_COLORS[v.class].r
                    g = RAID_CLASS_COLORS[v.class].g
                    b = RAID_CLASS_COLORS[v.class].b
                end
                btn.nameText:SetTextColor(r, g, b)
                btn:Show()
                break
            end
        end
    end

    rosterFrame:Show()
end

local function GetOrCreateOrbButton()
    if orbButton then return orbButton end
    if not (BG and BG.autoLootButton) then return nil end

    local parent = BG.autoLootButton
    local btn = CreateFrame("Button", "BGLite_Plus_RunedOrbAutoLootButton", parent)
    btn:SetSize(130, 20)
    btn:SetNormalFontObject(BG.FontGreen15 or GameFontNormal)
    btn:SetDisabledFontObject(BG.FontDis15 or GameFontDisable)
    btn:SetHighlightFontObject(BG.FontWhite15 or GameFontHighlight)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    if BG.SetTextHighlightTexture then
        BG.SetTextHighlightTexture(btn)
    end

    btn:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            ShowOrbRaidMemberFrame()
        elseif button == "RightButton" then
            if rosterFrame then rosterFrame:Hide() end
            orbBuyer = nil
            UpdateOrbButton()
            if DEFAULT_CHAT_FRAME then
                DEFAULT_CHAT_FRAME:AddMessage("|cff00BFFF[BGLite]|r 已清除【符文宝珠】指定分配人员。")
            end
        end
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 0, 0)
        GameTooltip:ClearLines()
        GameTooltip:AddLine("|cffffff00符文宝珠独立自动分配|r", 1, 1, 1, true)
        local buyer = GetEffectiveOrbBuyer()
        if buyer then
            local displayName = (BG and BG.SetClassCFF and BG.SetClassCFF(buyer)) or buyer
            GameTooltip:AddLine("当前指定人员：" .. displayName, 1, 0.82, 0, true)
        else
            GameTooltip:AddLine("当前指定人员：|cffff0000未指定 (不自动分配)|r", 1, 0.82, 0, true)
        end
        GameTooltip:AddLine(" ", 1, 1, 1, true)
        GameTooltip:AddLine(AddTexture("LEFT") .. " 左键：从 40 人名单中选择指定人员", 1, 0.82, 0, true)
        GameTooltip:AddLine(AddTexture("RIGHT") .. " 右键：清除指定人员（恢复未指定）", 1, 0.82, 0, true)
        GameTooltip:AddLine("说明：与橙锤碎片互不干扰。摸尸体自动拾取或点击【一键分配】时，将符文宝珠发放给该人员。", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", GameTooltip_Hide)

    orbButton = btn
    return orbButton
end

-- 3. 挂钩与事件驱动

-- 挂钩 BG.autoLootButton:GiveLoot：当团长点击【一键分配】时，分发宝珠给指定人员
local function HookAutoLootGiveLoot()
    if BG and BG.autoLootButton and not BG.autoLootButton.orbHooked then
        BG.autoLootButton.orbHooked = true
        hooksecurefunc(BG.autoLootButton, "GiveLoot", function(self, onlyGiveGem)
            if not IsMasterLooter() then return end
            local buyer = GetEffectiveOrbBuyer()
            if buyer then
                DistributeRunedOrbs(buyer)
            end
        end)
    end
end

-- 监听 LOOT_OPENED 与相关生命周期
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("LOOT_OPENED")
watcher:RegisterEvent("LOOT_CLOSED")
watcher:RegisterEvent("ZONE_CHANGED_NEW_AREA")
watcher:RegisterEvent("GROUP_ROSTER_UPDATE")

watcher:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        HookAutoLootGiveLoot()
    elseif event == "LOOT_OPENED" then
        HookAutoLootGiveLoot()
        if IsMasterLooter() and IsRunedOrbApplicable() then
            local btn = GetOrCreateOrbButton()
            if btn then
                btn:Show()
                UpdateOrbButton()
            end

            -- 若团长开启了【自动拾取全部】(autoAllLootToMe)，且明确指定了宝珠人员，摸尸时自动分配
            if BiaoGe and BiaoGe.options and BiaoGe.options.autoAllLootToMe == 1 and not IsModifierKeyDown() then
                local buyer = GetEffectiveOrbBuyer()
                if buyer then
                    C_Timer.After(0.12, function()
                        DistributeRunedOrbs(buyer)
                    end)
                end
            end
        else
            if orbButton then orbButton:Hide() end
            if rosterFrame then rosterFrame:Hide() end
        end
    elseif event == "LOOT_CLOSED" then
        if orbButton then orbButton:Hide() end
        if rosterFrame then rosterFrame:Hide() end
    elseif event == "GROUP_ROSTER_UPDATE" then
        if not (IsInRaid and (IsInRaid(1) or IsInRaid())) then
            orbBuyer = nil
        end
    end
end)
