-- Forever/OneForAll compatibility: recover only a genuinely unpositioned
-- mailbox. Never change OFA's settings, drag hooks or any other window.
local addon = EasyMail
local watcher = CreateFrame("Frame")
local elapsed, missing, attempted = 0, 0, false
local lastLeft, lastTop

local function ofaMovesWindows()
    local qol = type(OneForAllDB) == "table" and OneForAllDB.qol
    return type(qol) == "table" and qol.moveWindows == true
end

local function publicNumber(value)
    return addon.compat.IsPublicValue(value) and type(value) == "number"
end

local function inspect()
    local f = MailFrame
    if not f or not ofaMovesWindows() or not f.ofaMovable
        or (f.IsForbidden and f:IsForbidden())
        or (InCombatLockdown and InCombatLockdown())
        or f.ofaMoving or not f:IsShown() or not f:IsVisible() then
        missing = 0
        return
    end

    local alpha, left, top = f:GetAlpha(), f:GetLeft(), f:GetTop()
    if not publicNumber(alpha) or alpha < 0.05
        or not addon.compat.IsPublicValue(left) or not addon.compat.IsPublicValue(top) then
        missing = 0
        return
    end

    if publicNumber(left) and publicNumber(top) then
        lastLeft, lastTop = left, top
        missing, attempted = 0, false
        return
    end
    -- A partially available rectangle isn't the observed failure.
    if left ~= nil or top ~= nil then
        missing = 0
        return
    end

    -- Allow normal Blizzard/OFA layout changes to settle; make at most one
    -- repair until valid coordinates are observed again.
    missing = missing + 1
    if missing < 2 or attempted then return end
    attempted = true

    local function restore()
        f:ClearAllPoints()
        if lastLeft and lastTop then
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", lastLeft, lastTop)
        else
            f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 30, -100)
        end
    end
    local ok = pcall(restore)
    if ok and addon.Debug then addon:Debug("Recovered missing mailbox anchor (OneForAll).") end
end

watcher:RegisterEvent("MAIL_SHOW")
watcher:RegisterEvent("MAIL_CLOSED")
watcher:SetScript("OnEvent", function(_, event)
    if event == "MAIL_CLOSED" then
        watcher:SetScript("OnUpdate", nil)
        lastLeft, lastTop = nil, nil
        elapsed, missing, attempted = 0, 0, false
    elseif event == "MAIL_SHOW" and ofaMovesWindows() then
        elapsed, missing = 0, 0
        -- Sample immediately if the mailbox already has a valid position.
        inspect()
        watcher:SetScript("OnUpdate", function(_, delta)
            elapsed = elapsed + delta
            if elapsed < 0.1 then return end
            elapsed = 0
            inspect()
        end)
    end
end)
