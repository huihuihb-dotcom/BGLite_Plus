if BG.IsBlackListPlayer then return end
local AddonName, ns = ...
local AddTexture = ns.AddTexture or (BG and BG.AddTexture) or function() return "" end

--------------------------------------------------------------------------------
-- 符文宝珠独立自动分配模块 (RunedOrbAutoLoot)
-- 作用：在奥杜尔等团本中，为【符文宝珠】(45087) 提供独立的专属人员分配功能。
-- 特性：
--   1. 独立双老板：与【橙锤碎片】完全解耦，分别指定不同人员，互不影响；
--   2. 纯净指定：团长在拾取框上方专属【符文宝珠：未指定】按钮上，左键点选 40 人名单指定，右键清除；
--   3. 拦截抢分：由于符文宝珠 (45087) 为非绑定紫装材料 (bindType == 0)，上游 BGLite 的 IsTrueLoot
--      会将其视为普通装备并在 GiveLoot (0.10s) 中直接分给团长自己。本模块在已指定宝珠人员时，
--      在原版 GiveLoot 执行期屏蔽其对 45087 的分配，随后由本模块独立精准发放给指定人员。
--------------------------------------------------------------------------------

local RUNED_ORB_ID = 45087 -- 符文宝珠
local orbBuyer = nil       -- 团长通过按钮手动指定的买家/老板

local function SafeGetItemID(link)
    if not link or type(link) ~= "string" then return nil end
    local id = link:match("item:(%d+)") or link:match("Hitem:(%d+)")
    return id and tonumber(id) or nil
end

local function ShortName(name)
    if not name or type(name) ~= "string" or name == "" then return nil end
    if BG and BG.GSN then
        local ok, res = pcall(BG.GSN, name)
        if ok and res and res ~= "" then return res end
    end
    return name:match("^([^-]+)") or name
end

local function SetOrbBuyer(name)
    orbBuyer = name
    if BiaoGe and type(BiaoGe) == "table" then
        BiaoGe.runedOrbBuyer = name
    end
end

-- 获取当前指定的宝珠人员
local function GetEffectiveOrbBuyer()
    if orbBuyer and orbBuyer ~= "" then
        return orbBuyer
    end
    if BiaoGe and type(BiaoGe) == "table" and type(BiaoGe.runedOrbBuyer) == "string" and BiaoGe.runedOrbBuyer ~= "" then
        orbBuyer = BiaoGe.runedOrbBuyer
        return orbBuyer
    end
    return nil
end

-- 在候选人列表中查找目标玩家的序号 (必须遍历 1..40，兼容跨小队摆放及服务器后缀差异)
local function FindCandidateIndex(slotIndex, targetBuyer)
    if not slotIndex or not targetBuyer or targetBuyer == "" then return nil end
    if not GetMasterLootCandidate then return nil end
    local targetShort = ShortName(targetBuyer)
    local maxCand = math.max(40, (GetNumGroupMembers and GetNumGroupMembers()) or 40)
    for ci = 1, maxCand do
        local cand = GetMasterLootCandidate(slotIndex, ci)
        if cand and cand ~= "" then
            if cand == targetBuyer or ShortName(cand) == targetShort then
                return ci
            end
        end
    end
    return nil
end

-- 检查当前副本环境是否适用宝珠分配 (奥杜尔 mapID 603 或掉落中直接存在符文宝珠)
local function IsRunedOrbApplicable()
    if not IsInInstance then return false end
    local inInstance, instanceType = IsInInstance()
    if not inInstance or instanceType ~= "raid" then return false end

    local mapID = select(8, GetInstanceInfo())
    if mapID == 603 then return true end

    -- 若尸体掉落中包含符文宝珠，同样适用
    if GetNumLootItems and GetLootSlotLink and LootSlotHasItem then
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

local recentDispatchedSlot = {}

-- 执行宝珠的团队分配 (支持单尸体多宝珠依次平滑分发，带单槽位防抖防止重复请求)
local function DistributeRunedOrbs(targetBuyer)
    pcall(function()
        if not (IsMasterLooter and IsMasterLooter()) then return end
        if not targetBuyer or targetBuyer == "" then return end
        if not (GetNumLootItems and GetLootSlotLink and LootSlotHasItem and GiveMasterLoot) then return end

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

        local function GiveOrbAtSlot(slotIndex)
            if not LootSlotHasItem(slotIndex) then return end
            local link = GetLootSlotLink(slotIndex)
            if not (link and SafeGetItemID(link) == RUNED_ORB_ID) then return end

            local now = GetTime()
            if recentDispatchedSlot[slotIndex] and (now - recentDispatchedSlot[slotIndex] < 0.20) then
                return
            end

            local ci = FindCandidateIndex(slotIndex, targetBuyer)
            if ci then
                recentDispatchedSlot[slotIndex] = now
                GiveMasterLoot(slotIndex, ci)
                if DEFAULT_CHAT_FRAME then
                    local buyerDisplay = (BG and BG.SetClassCFF and BG.SetClassCFF(targetBuyer)) or targetBuyer
                    DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff00BFFF[BGLite]|r 已将 %s 自动分配给 >%s<。", link or "符文宝珠", buyerDisplay))
                end
            end
        end

        local delay = 0
        for _, slotIndex in ipairs(orbSlots) do
            if delay == 0 then
                GiveOrbAtSlot(slotIndex)
            else
                local sIdx = slotIndex
                C_Timer.After(delay, function()
                    pcall(GiveOrbAtSlot, sIdx)
                end)
            end
            delay = delay + 0.15
        end
    end)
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

    local fs = orbButton:GetFontString()
    local textWidth = (fs and fs:GetWidth() or 108) + 12
    orbButton:SetWidth(math.max(textWidth, 120))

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
                    SetOrbBuyer(self.playerName)
                    f:Hide()
                    UpdateOrbButton()
                    if DEFAULT_CHAT_FRAME then
                        local coloredName = (BG and BG.SetClassCFF and BG.SetClassCFF(self.playerName)) or self.playerName
                        DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff00BFFF[BGLite]|r 已指定【符文宝珠】专属分配给：%s（右键按钮可清除）。", coloredName))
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
            SetOrbBuyer(nil)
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

-- 运行时动态修补上游 BGLite 的掉落配置元数据 (零侵入)
local function PatchBGLiteAutoLootInfo()
    pcall(function()
        if BG and BG.autoLoot and BG.autoLoot.info then
            -- 解决 TOC (649) 十字军宝珠漏配 autoGive = true 导致摸尸无法自动分发的问题
            if BG.autoLoot.info[649] and BG.autoLoot.info[649].gem then
                BG.autoLoot.info[649].gem.autoGive = true
            end
        end
    end)
end

-- 检查当前拾取框是否还有未分完的目标物品（精准过滤灰色杂物与不可交易任务道具）
local function HasRemainingDistributableLoot()
    if not (GetNumLootItems and LootSlotHasItem and GetLootSlotLink) then return false end
    local num = GetNumLootItems() or 0
    if num == 0 then return false end
    local threshold = (GetLootThreshold and GetLootThreshold()) or 2
    for li = 1, num do
        if LootSlotHasItem(li) then
            local link = GetLootSlotLink(li)
            if link and SafeGetItemID(link) then
                local itemID = SafeGetItemID(link)
                -- 重点关注宝珠（奥杜尔符文宝珠 45087、TOC 十字军宝珠 47556）
                if itemID == RUNED_ORB_ID or itemID == 47556 then
                    return true
                end
                -- 其他普通装备：排除任务物品 (bindType == 4) 并符合拾取品质门槛
                local _, _, quality, _, _, _, _, _, _, _, _, _, _, bindType = GetItemInfo(link)
                if quality and quality >= threshold and bindType ~= 4 then
                    return true
                end
            end
        end
    end
    return false
end

-- 3. 挂钩与事件驱动

-- 包装 BG.autoLootButton.GiveLoot：
-- 1. 原版 BGLite 的 IsTrueLoot 将符文宝珠 (45087, bindType == 0) 判定为 true，
--    导致 GiveLoot 执行时会直接把符文宝珠分给团长自己 (BG.playerName)！
--    当已指定符文宝珠人员时，在原版 GiveLoot 执行期屏蔽其对 45087 的分配，优先发放给指定人员。
-- 2. 彻底解决“一键分配漏掉宝珠，必须点第 2 次”的核心缺陷：
--    - 优先先发老板宝珠（第一顺位指令）；
--    - 随后发团长普通装备；
--    - 统一通过 DoSafeDistribute 包装调用，杜绝重试时将符文宝珠误分给团长；
--    - 挂载 0.25s / 0.60s 两次阶梯式自动补偿兜底 (Auto-Retry)：
--      若拾取框仍开着且有宝珠/装备未分出，自动静默补发，用户绝对无需手动点第二次！
local function HookAutoLootGiveLoot()
    PatchBGLiteAutoLootInfo()

    if not (BG and BG.autoLootButton) then return end
    if not BG.autoLootButton.orbHooked then
        local origGiveLoot = BG.autoLootButton.GiveLoot
        if type(origGiveLoot) == "function" then
            BG.autoLootButton.orbHooked = true

            -- 统一受保护的分配核心（无论是初次点击还是后续重试，严密防护）
            local function DoSafeDistribute(instance, onlyGiveGem)
                local buyer = GetEffectiveOrbBuyer()
                if not onlyGiveGem and buyer and buyer ~= "" and IsMasterLooter and IsMasterLooter() and GiveMasterLoot then
                    -- 1. 优先将符文宝珠第一顺位分发给指定人员（防原版装备并发截流）
                    DistributeRunedOrbs(buyer)

                    -- 2. 执行原版分配给团长，期间拦截符文宝珠分给团长
                    local origGiveMasterLoot = GiveMasterLoot
                    GiveMasterLoot = function(slotIndex, candidateIndex)
                        local ok, isOrb = pcall(function()
                            local link = GetLootSlotLink and GetLootSlotLink(slotIndex)
                            return link and SafeGetItemID(link) == RUNED_ORB_ID
                        end)
                        if ok and isOrb then
                            -- 阻止原版 GiveLoot 将符文宝珠分给团长自己，留给下方 DistributeRunedOrbs 分给指定人员
                            return
                        end
                        return origGiveMasterLoot(slotIndex, candidateIndex)
                    end

                    local ok, err = pcall(origGiveLoot, instance, onlyGiveGem)
                    GiveMasterLoot = origGiveMasterLoot

                    -- 3. 再次加固符文宝珠分发
                    DistributeRunedOrbs(buyer)

                    if not ok and err then
                        error(err)
                    end
                else
                    -- 普通/TOC/无独立宝珠老板场景：直接调用原版 GiveLoot
                    pcall(origGiveLoot, instance, onlyGiveGem)
                end
            end

            -- 执行带重试的自动补充分配
            local function ScheduleAutoRetry(instance, retryCount)
                if not (IsMasterLooter and IsMasterLooter()) then return end
                retryCount = retryCount or 1
                if retryCount > 2 then return end

                local delay = (retryCount == 1) and 0.25 or 0.35
                C_Timer.After(delay, function()
                    local parent = ElvLootFrame or XLootFrame or LootFrame
                    if parent and parent:IsShown() and IsMasterLooter and IsMasterLooter() then
                        if HasRemainingDistributableLoot() then
                            -- 安全重试，绝对不会发生符文宝珠误分给团长
                            DoSafeDistribute(instance, false)
                            ScheduleAutoRetry(instance, retryCount + 1)
                        end
                    end
                end)
            end

            BG.autoLootButton.GiveLoot = function(self, onlyGiveGem, isInternalRetry, ...)
                DoSafeDistribute(self, onlyGiveGem)
                if not onlyGiveGem and not isInternalRetry and IsMasterLooter and IsMasterLooter() then
                    ScheduleAutoRetry(self, 1)
                end
            end
        end
    end

    if BG.autoLootButton.SPbutton and type(BG.autoLootButton.SPbutton.Update) == "function" and not BG.autoLootButton.SPbutton._orbUpdateHooked then
        BG.autoLootButton.SPbutton._orbUpdateHooked = true
        hooksecurefunc(BG.autoLootButton.SPbutton, "Update", function()
            pcall(UpdateOrbButton)
        end)
    end
end

if BG and BG.Init2 then
    BG.Init2(function()
        pcall(HookAutoLootGiveLoot)
    end)
end

-- 监听 LOOT_OPENED 与相关生命周期
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:RegisterEvent("LOOT_OPENED")
watcher:RegisterEvent("LOOT_CLOSED")
watcher:RegisterEvent("ZONE_CHANGED_NEW_AREA")
watcher:RegisterEvent("GROUP_ROSTER_UPDATE")

watcher:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        pcall(HookAutoLootGiveLoot)
        if IsInRaid and not (IsInRaid(1) or IsInRaid()) then
            SetOrbBuyer(nil)
        end
    elseif event == "LOOT_OPENED" then
        wipe(recentDispatchedSlot)
        pcall(HookAutoLootGiveLoot)
        if IsMasterLooter and IsMasterLooter() and IsRunedOrbApplicable() then
            local btn = GetOrCreateOrbButton()
            if btn then
                btn:Show()
                UpdateOrbButton()
                C_Timer.After(0.03, function()
                    pcall(UpdateOrbButton)
                end)
            end

            -- 若团长开启了【自动拾取全部】(autoAllLootToMe)，且明确指定了宝珠人员，摸尸时自动分配
            -- (0.05s 抢在原版 0.10s GiveLoot 之前执行；0.15s 兜底有橙片未指定老板导致原版跳过 GiveLoot 的场景)
            if BiaoGe and BiaoGe.options and BiaoGe.options.autoAllLootToMe == 1 and not IsModifierKeyDown() then
                local buyer = GetEffectiveOrbBuyer()
                if buyer then
                    C_Timer.After(0.05, function()
                        DistributeRunedOrbs(buyer)
                    end)
                    C_Timer.After(0.15, function()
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
            SetOrbBuyer(nil)
        end
    end
end)
