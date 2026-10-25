if BG.IsBlackListPlayer then return end
local AddonName, ns = ...

--------------------------------------------------------------------------------
-- 团本任务掉落物拾取入表自愈补丁 (LootFix)
-- 作用：彻底根治 BGLite 底层因 bindType == 4 (任务物品) 误杀团本首领核心掉落的问题
-- 例如：哈卡之心 (19802)、奈法利安的头颅 (19003)、奥妮克希亚的头颅 (18422)
--------------------------------------------------------------------------------

local RAID_QUEST_LOOT = {
    [19802] = true, -- 哈卡之心 (祖尔格拉布 - 哈卡)
    [19003] = true, -- 奈法利安的头颅 (黑翼之巢 - 奈法利安)
    [18422] = true, -- 奥妮克希亚的头颅 (奥妮克希亚)
    [46053] = true, -- 回复代码阿尔法 (奥杜尔 25人 - 观察者奥尔加隆)
    [46052] = true, -- 回复代码贝塔 (奥杜尔 10人 - 观察者奥尔加隆)
}

local function SafeGetItemID(link)
    if not link then return nil end
    local id = link:match("item:(%d+)") or link:match("Hitem:(%d+)")
    return id and tonumber(id) or nil
end

-- 动态查找道具所属首领序号
local function GetBossNum(FB, itemID)
    if BG and BG.Loot and BG.Loot[FB] then
        local diffs = (BG.difficultyTable and BG.difficultyTable[FB]) or { "N" }
        for _, hard in ipairs(diffs) do
            local lootTable = BG.Loot[FB][hard]
            if lootTable and type(lootTable) == "table" then
                local b = 1
                while lootTable["boss" .. b] do
                    local list = lootTable["boss" .. b]
                    if type(list) == "table" then
                        for _, id in ipairs(list) do
                            if id == itemID then return b end
                        end
                    end
                    b = b + 1
                end
            end
        end
    end
    -- 兜底首领序号
    if itemID == 19802 then return 10 end
    if itemID == 19003 then return 8 end
    if itemID == 18422 then return 11 end
    if itemID == 46053 or itemID == 46052 then return 14 end
    return 10
end

local recentLoot = {}
local function IsRecentlyRecorded(itemID)
    local now = GetTime()
    if recentLoot[itemID] and (now - recentLoot[itemID] < 3) then
        return true
    end
    recentLoot[itemID] = now
    return false
end

-- 检查当前副本全部格子是否已存在该物品（防止与上游异步写入或杂项归类冲突导致重复录入）
local function IsAlreadyInTable(FB, numb, itemID)
    if not (BiaoGe and BiaoGe[FB]) then return false end
    local maxb = (BG and BG.Maxb and BG.Maxb[FB]) or 16
    for b = 1, maxb do
        if BiaoGe[FB]["boss" .. b] then
            local maxI = (BG and BG.GetMaxi and BG.GetMaxi(FB, b)) or 20
            for i = 1, maxI do
                local text = BiaoGe[FB]["boss" .. b]["zhuangbei" .. i]
                if text and text ~= "" then
                    local id = SafeGetItemID(text)
                    if id == itemID then
                        return true
                    end
                end
            end
        end
    end
    return false
end

local lootFixFrame = CreateFrame("Frame")
lootFixFrame:RegisterEvent("CHAT_MSG_LOOT")
lootFixFrame:SetScript("OnEvent", function(self, event, msg)
    if not msg then return end
    if BiaoGe and BiaoGe.options and BiaoGe.options.autoLoot ~= 1 then return end
    if IsInRaid and not (IsInRaid(1) or IsInRaid()) then return end
    if (TradeFrame and TradeFrame:IsVisible()) or (MerchantFrame and MerchantFrame:IsVisible()) then return end

    local link = msg:match("(|c%x+|Hitem:%d+.-|h%[.-%]|h|r)")
    if not link then return end

    local itemID = SafeGetItemID(link)
    if not (itemID and RAID_QUEST_LOOT[itemID]) then return end

    -- 核心防重 1：仅针对 bindType == 4 (任务物品) 进行补录！
    -- 像【回复代码阿尔法】(46053) 虽然 classID == 12，但其 bindType == 1 (拾取绑定)，
    -- 上游 BGLite 原生 Loot.lua 会正常将其记入表格，若此处不拦截会导致双倍入表并触发 2 次自动拍卖！
    local name, _, quality, level, _, _, _, _, _, Texture, _, typeID, _, bindType = GetItemInfo(link)
    if not bindType then
        bindType = select(14, GetItemInfo(itemID))
    end
    if bindType and bindType ~= 4 then
        return
    end

    if IsRecentlyRecorded(itemID) then return end

    -- 提取拾取者名称
    local lootplayer = msg:match("^(.-)获得了物品") or msg:match("^(.-)獲得了物品") or msg:match("^(.-)获得了") or msg:match("^(.-)獲得了")
    if not lootplayer or lootplayer == "" or lootplayer:find("你") or lootplayer:find("You") or lootplayer:find("you") then
        lootplayer = UnitName("player")
    else
        lootplayer = lootplayer:match("^([^-]+)") or lootplayer
    end

    local FB = (BG and BG.FB2) or (BG and BG.FB1) or "ZUG"
    local numb = GetBossNum(FB, itemID) or 10

    -- 核心防重 2：延后 0.25s（等待上游 Loot.lua 的 0.1s 异步入表执行完毕），全表扫描确认未入表后再补录
    C_Timer.After(0.25, function()
        if IsAlreadyInTable(FB, numb, itemID) then return end

        local count = 1
        local _, _, _, lvl, _, _, _, _, _, tex, _, tID, _, bType = GetItemInfo(link)
        if bType and bType ~= 4 then return end
        tex = tex or Texture or select(5, GetItemInfoInstant(itemID))
        lvl = lvl or level or 68
        tID = tID or typeID or 12

        local isHope = BG and BG.IsHope and BG.IsHope(itemID, FB)
        if BG and BG.AddLootItem then
            BG.AddLootItem(FB, numb, link, tex, lvl, isHope, count, tID, lootplayer)
        end
    end)
end)
