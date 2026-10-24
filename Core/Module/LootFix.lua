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

-- 检查当前表格是否已存在该物品（防止极端情况下重复录入）
local function IsAlreadyInTable(FB, numb, itemID)
    if not (BiaoGe and BiaoGe[FB] and BiaoGe[FB]["boss" .. numb]) then return false end
    local maxI = (BG and BG.GetMaxi and BG.GetMaxi(FB, numb)) or 15
    for i = 1, maxI do
        local text = BiaoGe[FB]["boss" .. numb]["zhuangbei" .. i]
        if text and text ~= "" then
            local id = SafeGetItemID(text)
            if id == itemID then
                return true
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

    if IsAlreadyInTable(FB, numb, itemID) then return end

    local count = 1
    local name, _, quality, level, _, _, _, _, _, Texture, _, typeID = GetItemInfo(link)
    Texture = Texture or select(5, GetItemInfoInstant(itemID))
    level = level or 68
    typeID = typeID or 12

    local isHope = BG and BG.IsHope and BG.IsHope(itemID, FB)
    if BG and BG.AddLootItem then
        BG.AddLootItem(FB, numb, link, Texture, level, isHope, count, typeID, lootplayer)
    end
end)
