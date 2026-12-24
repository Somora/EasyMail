-- Forever/OneForAll compatibility: recover only a genuinely unpositioned
-- mailbox. Never change OFA's settings, replace its scripts or touch other windows.
local addon = EasyMail
local watcher = CreateFrame("Frame")
local elapsed, missing, attempted = 0, 0, false
local lastLeft, lastTop
local active, pending, repairing = false, false, false
local hookedFrame
local drag

local function ofaMovesWindows()
    local qol = type(OneForAllDB) == "table" and OneForAllDB.qol
    return type(qol) == "table" and qol.moveWindows == true
end

local function publicNumber(value)
    return addon.compat.IsPublicValue(value) and type(value) == "number"
end

local function eligible(f)
    return active and f and ElvUI and ofaMovesWindows() and f.ofaMovable
        and not (f.IsForbidden and f:IsForbidden())
        and not (InCombatLockdown and InCombatLockdown())
        and f:IsShown() and f:IsVisible()
end

local function position(f, x, y)
    repairing = true
    local ok = pcall(function()
        f:ClearAllPoints()
        if x and y then
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
        else
            f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 30, -100)
        end
    end)
    repairing = false
    return ok
end

local function cursor(f)
    if not GetCursorPosition or not f.GetEffectiveScale then return end
    local x, y = GetCursorPosition()
    local scale = f:GetEffectiveScale()
    if publicNumber(x) and publicNumber(y) and publicNumber(scale) and scale > 0 then
        return x / scale, y / scale
    end
end

local function moveFallback(f)
    local x, y = cursor(f)
    if not x or not drag or not drag.x then return end
    local targetX = drag.left + x - drag.x
    local targetY = drag.top + y - drag.y
    local left, top = f:GetLeft(), f:GetTop()
    if not addon.compat.IsPublicValue(left) or not addon.compat.IsPublicValue(top) then return end
    local alpha = f:GetAlpha()
    if not publicNumber(alpha) or alpha < 0.05 then return end
    if publicNumber(left) and publicNumber(top) and drag.lastX == x and drag.lastY == y then return end
    if left == targetX and top == targetY then return end
    drag.lastX, drag.lastY = x, y
    local ok = position(f, targetX, targetY)
    left, top = f:GetLeft(), f:GetTop()
    if ok and publicNumber(left) and publicNumber(top) then
        lastLeft, lastTop = left, top
    else
        drag.fallback = false
    end
end

local function inspect(immediate)
    local f = MailFrame
    if not eligible(f) then
        missing = 0
        return
    end

    local alpha, left, top = f:GetAlpha(), f:GetLeft(), f:GetTop()
    if not publicNumber(alpha) or alpha < 0.05
        or not addon.compat.IsPublicValue(left) or not addon.compat.IsPublicValue(top) then
        missing = 0
        return
    end

    if f.ofaMoving then
        -- Never override a healthy native drag. Only use the cursor when
        -- the native drag actually loses its rectangle.
        if drag and IsMouseButtonDown and IsMouseButtonDown("LeftButton") then
            if drag.fallback then
                moveFallback(f)
            elseif publicNumber(left) and publicNumber(top) then
                local x, y = cursor(f)
                if x then
                    drag.left, drag.top, drag.x, drag.y = left, top, x, y
                    lastLeft, lastTop = left, top
                end
            elseif left == nil and top == nil and drag.x and not drag.attempted then
                drag.attempted = true
                -- Stop the failed native drag once; OFA still owns its
                -- mouse-up handler and will save the final position.
                repairing = true
                local ok = pcall(f.StopMovingOrSizing, f)
                repairing = false
                if ok then
                    drag.fallback = true
                    moveFallback(f)
                end
            end
        end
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
    if (not immediate and missing < 2) or attempted then return end
    attempted = true

    if position(f, lastLeft, lastTop) and addon.Debug then
        addon:Debug("Recovered missing mailbox anchor (OneForAll/ElvUI).")
    end
end

local function installHooks(f)
    if not f or hookedFrame == f or not hooksecurefunc then return end
    -- Do not hook the forbidden native panel manager or alter OFA's scripts.
    if f.IsForbidden and f:IsForbidden() then return end
    hookedFrame = f
    hooksecurefunc(f, "ClearAllPoints", function()
        if active and not repairing then pending = true end
    end)
    hooksecurefunc(f, "StartMoving", function()
        if not eligible(f) or not f.ofaMoving then return end
        local x, y = cursor(f)
        local left, top = f:GetLeft(), f:GetTop()
        if not publicNumber(left) or not publicNumber(top) then left, top = lastLeft, lastTop end
        drag = nil
        if x and publicNumber(left) and publicNumber(top) then
            drag = {x=x, y=y, left=left, top=top}
        end
    end)
    hooksecurefunc(f, "StopMovingOrSizing", function()
        if repairing or not active then return end
        if eligible(f) then
            if drag and drag.fallback then moveFallback(f) end
            -- OFA reads the rectangle just after StopMovingOrSizing returns.
            -- Restore a lost anchor before that read, not several frames later.
            local left, top = f:GetLeft(), f:GetTop()
            if addon.compat.IsPublicValue(left) and addon.compat.IsPublicValue(top)
                and left == nil and top == nil and not f.ofaMoving then
                attempted = false
                inspect(true)
            end
        end
        drag = nil
    end)
end

watcher:RegisterEvent("MAIL_SHOW")
watcher:RegisterEvent("MAIL_CLOSED")
watcher:SetScript("OnEvent", function(_, event)
    if event == "MAIL_CLOSED" then
        active, pending = false, false
        watcher:SetScript("OnUpdate", nil)
        lastLeft, lastTop, drag = nil, nil, nil
        elapsed, missing, attempted = 0, 0, false
    elseif event == "MAIL_SHOW" and ElvUI and ofaMovesWindows() then
        active = true
        elapsed, missing = 0, 0
        installHooks(MailFrame)
        inspect()
        watcher:SetScript("OnUpdate", function(_, delta)
            elapsed = elapsed + delta
            -- A clear from a layout update is checked on the next render tick;
            -- do not race the matching SetPoint in the same call stack.
            local quick = pending
            pending = false
            if not quick and not drag and elapsed < 0.1 then return end
            elapsed = 0
            inspect(quick)
        end)
    end
end)
