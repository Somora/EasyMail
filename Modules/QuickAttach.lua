local addon = EasyMail
local GetItemInfo = addon.compat.GetItemInfo
local module = {}

module.hookApplied = false
module.mixinHookApplied = false
module.clickHookApplied = false
module.pickupHookApplied = false
module.useHookApplied = false
module.lastHandledKey = nil
module.lastHandledAt = 0
module.definitions = {
    {
        key = "tradeGoods",
        text = "Attach Trade Goods",
        match = function(classID)
            return classID == 7
        end,
    },
    { key="cloth", text="Attach Cloth", match=function(classID, sub) return classID==7 and sub==5 end },
    { key="herbs", text="Attach Herbs", match=function(classID, sub) return classID==7 and sub==9 end },
    { key="ore", text="Attach Ore / Metal", match=function(classID, sub) return classID==7 and sub==7 end },
    { key="leather", text="Attach Leather", match=function(classID, sub) return classID==7 and sub==6 end },
    { key="enchanting", text="Attach Enchanting Materials", match=function(classID, sub) return classID==7 and sub==12 end },
    {
        key = "consumables",
        text = "Attach Consumables",
        match = function(classID)
            return classID == 0
        end,
    },
    {
        key = "gems",
        text = "Attach Gems",
        match = function(classID)
            return classID == 3
        end,
    },
    {
        key = "recipes",
        text = "Attach Recipes",
        match = function(classID)
            return classID == 9
        end,
    },
    {
        key = "stackables",
        text = "Attach Stackables",
        match = function(_, _, maxStack)
            return (maxStack or 1) > 1
        end,
    },
}

local function getMassSendModule()
    return addon.modules and addon.modules.MassSend or nil
end

local function getContainerNumSlotsCompat(bag)
    if C_Container and C_Container.GetContainerNumSlots then
        return C_Container.GetContainerNumSlots(bag)
    end

    return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end

local function getContainerItemLinkCompat(bag, slot)
    if C_Container and C_Container.GetContainerItemLink then
        return C_Container.GetContainerItemLink(bag, slot)
    end

    return GetContainerItemLink and GetContainerItemLink(bag, slot) or nil
end

local getContainerItemInfoCompat = addon.compat.GetContainerItemInfo

local function getUsedAttachmentSlots()
    local used = 0
    local maxSlots = ATTACHMENTS_MAX_SEND or 12
    for index = 1, maxSlots do
        local itemName = GetSendMailItem and GetSendMailItem(index)
        if itemName then
            used = used + 1
        end
    end
    return used, maxSlots
end

local function getQueueKey(bag, slot)
    return tostring(bag) .. ":" .. tostring(slot)
end


local getContainerLocation = addon.compat.GetContainerLocation

function module:AttachContainerItem(bag, slot)
    if bag == nil or slot == nil or not SendMailFrame or not SendMailFrame:IsShown() then
        return false
    end

    if CursorHasItem() then return false end
    local info = getContainerItemInfoCompat(bag, slot)
    if not info or not addon.compat.IsPublicValue(info.isLocked) or info.isLocked then return false end

    if C_Container and C_Container.PickupContainerItem then
        C_Container.PickupContainerItem(bag, slot)
    else
        PickupContainerItem(bag, slot)
    end

    if not CursorHasItem() then
        return false
    end

    ClickSendMailItemButton()
    return not CursorHasItem()
end


function module:GetDefinitions()
    return self.definitions
end

-- Scan each readable, eligible bag slot once for all category counters.
function module:GetMatchCounts()
    local counts = {}
    local settings = addon.GetSendToolsSettings and addon:GetSendToolsSettings() or {}
    local bags = settings.quickAttachBags or {}
    local public = addon.compat.IsPublicValue
    for bag = BACKPACK_CONTAINER or 0, addon.compat.GetLastBagIndex() do
        local numSlots = bags[bag] == false and 0 or getContainerNumSlotsCompat(bag) or 0
        for slot = 1, numSlots do
            local itemInfo, itemLink = getContainerItemInfoCompat(bag, slot), getContainerItemLinkCompat(bag, slot)
            if public(itemInfo) and public(itemLink) and itemInfo and itemLink and public(itemInfo.isLocked)
                and not itemInfo.isLocked and public(itemInfo.stackCount) and GetItemInfo then
                local _, _, _, _, _, _, _, maxStack, _, _, _, classID, subclassID = GetItemInfo(itemLink)
                if public(classID) and public(subclassID) and public(maxStack) and classID ~= nil then
                    for _, definition in ipairs(self.definitions) do
                        if definition.match(classID, subclassID, maxStack, itemLink, itemInfo.stackCount or 1) then
                            counts[definition.key] = (counts[definition.key] or 0) + 1
                        end
                    end
                end
            end
        end
    end
    return counts
end

function module:GetMatchCount(definition)
    return self:GetMatchCounts()[definition.key] or 0
end

function module:AttachByDefinition(definition)
    if not SendMailFrame or not SendMailFrame:IsShown() or not GetItemInfo then
        return 0, 0
    end

    local usedSlots, maxSlots = getUsedAttachmentSlots()
    local freeSlots = math.max(0, maxSlots - usedSlots)
    if freeSlots <= 0 then
        return 0, 0
    end

    local attached = 0
    local matched = 0
    for bag = BACKPACK_CONTAINER or 0, addon.compat.GetLastBagIndex() do
        local settings = addon.GetSendToolsSettings and addon:GetSendToolsSettings() or {}
        local bags = settings.quickAttachBags or {}
        local numSlots = bags[bag] == false and 0 or getContainerNumSlotsCompat(bag) or 0
        for slot = 1, numSlots do
            if attached >= freeSlots then
                return attached, matched
            end

            local itemInfo = getContainerItemInfoCompat(bag, slot)
            local itemLink = getContainerItemLinkCompat(bag, slot)
            if addon.compat.IsPublicValue(itemInfo) and addon.compat.IsPublicValue(itemLink) and itemInfo and itemLink and addon.compat.IsPublicValue(itemInfo.isLocked) and not itemInfo.isLocked then
                local _, _, _, _, _, _, _, maxStack, _, _, _, classID, subclassID = GetItemInfo(itemLink)
                local public = addon.compat.IsPublicValue
                if public(classID) and public(subclassID) and public(maxStack) and public(itemInfo.stackCount)
                    and classID ~= nil and definition.match(classID, subclassID, maxStack, itemLink, itemInfo.stackCount or 1) then
                    matched = matched + 1
                    if self:AttachContainerItem(bag, slot) then
                        attached = attached + 1
                    end
                end
            end
        end
    end

    return attached, matched
end

-- Build a queue for one category only. This never attaches or sends items;
-- the existing Mass Send confirmation remains the sole send path.
function module:PrepareRule(definition, recipient)
    local queue = getMassSendModule()
    local send = addon.modules.SendTools
    if not queue or not send or not recipient or not SendMailFrame or not SendMailFrame:IsShown()
        or not GetItemInfo or queue:IsActive() or queue:GetQueueCount()>0
        or (CursorHasItem and CursorHasItem()) then return 0,"Open an empty Send Mail draft first." end
    for _,field in ipairs({"SendMailNameEditBox","SendMailSubjectEditBox","SendMailBodyEditBox"}) do
        local box=_G[field]
        if not box or not addon.compat.IsPublicValue(box:GetText()) or (box:GetText() or "")~="" then
            return 0,"Clear the existing draft first."
        end
    end
    for _,field in ipairs({"SendMailMoneyGold","SendMailMoneySilver","SendMailMoneyCopper"}) do
        local box=_G[field]
        if box and (not addon.compat.IsPublicValue(box:GetText()) or (tonumber(box:GetText()) or 0)>0) then
            return 0,"Clear the outgoing money first."
        end
    end
    if getUsedAttachmentSlots()>0 then return 0,"Clear existing attachments first." end
    local settings=addon:GetSendToolsSettings()
    local bags=settings.quickAttachBags or {}
    local public=addon.compat.IsPublicValue
    local count=0
    for bag=BACKPACK_CONTAINER or 0,addon.compat.GetLastBagIndex() do
        for slot=1,(bags[bag]==false and 0 or getContainerNumSlotsCompat(bag) or 0) do
            local itemInfo,itemLink=getContainerItemInfoCompat(bag,slot),getContainerItemLinkCompat(bag,slot)
            if public(itemInfo) and public(itemLink) and itemInfo and itemLink and public(itemInfo.isLocked)
                and not itemInfo.isLocked and public(itemInfo.stackCount) then
                local _,_,_,_,_,_,_,maxStack,_,_,_,classID,subclassID=GetItemInfo(itemLink)
                if public(classID) and public(subclassID) and public(maxStack) and classID~=nil
                    and definition.match(classID,subclassID,maxStack,itemLink,itemInfo.stackCount or 1)
                    and queue:QueueItem(bag,slot) then count=count+1 end
            end
        end
    end
    if count>0 then
        send:SetRecipient(recipient)
        queue:ShowQueueViewer()
        return count,"Review the queue and click Send Queue when ready."
    end
    return 0,"No matching readable stacks in the enabled bags."
end

function module:HandleMailItemClick(button, mouseButton)
    if not SendMailFrame or not SendMailFrame:IsShown() then
        return
    end

    local isAltAttach = mouseButton == "LeftButton" and IsAltKeyDown()
    local isOverflowQueueClick = mouseButton == "RightButton"

    if not isAltAttach and not isOverflowQueueClick then
        return
    end

    local bag, slot = getContainerLocation(button)
    if bag == nil or slot == nil then
        return
    end

    local key = getQueueKey(bag, slot)
    local now = GetTime()
    if self.lastHandledKey == key and (now - (self.lastHandledAt or 0)) < 0.15 then
        return
    end
    self.lastHandledKey = key
    self.lastHandledAt = now

    local usedSlots, maxSlots = getUsedAttachmentSlots()
    if usedSlots < maxSlots then
        if isAltAttach then
            self:AttachContainerItem(bag, slot)
        end
        return
    end

    local massSend = getMassSendModule()
    if massSend and massSend:QueueItem(bag, slot) then
        massSend:ShowQueueViewer()
        addon:Debug("Queued item for Mass Send (" .. massSend:GetQueueCount() .. " queued).")
    end
end

function module:HandlePickupRoute(bag, slot)
    if not SendMailFrame or not SendMailFrame:IsShown() then
        return
    end

    if bag == nil or slot == nil then
        return
    end

    local isAltFlow = IsAltKeyDown()
    local isRightQueueFlow = IsMouseButtonDown and IsMouseButtonDown("RightButton")

    if not isAltFlow and not isRightQueueFlow then
        return
    end

    local key = getQueueKey(bag, slot)
    local now = GetTime()
    if self.lastHandledKey == key and (now - (self.lastHandledAt or 0)) < 0.15 then
        return
    end
    self.lastHandledKey = key
    self.lastHandledAt = now

    local usedSlots, maxSlots = getUsedAttachmentSlots()
    if usedSlots < maxSlots then
        if isAltFlow then
            C_Timer.After(0, function()
                if CursorHasItem() and SendMailFrame and SendMailFrame:IsShown() then
                    ClickSendMailItemButton()
                end
            end)
        end
        return
    end

    local massSend = getMassSendModule()
    if massSend and massSend:QueueItem(bag, slot) then
        if CursorHasItem() then
            ClearCursor()
        end
        massSend:ShowQueueViewer()
        addon:Debug("Queued item for Mass Send (" .. massSend:GetQueueCount() .. " queued).")
    end
end

function module:HandleUseRoute(bag, slot)
    if not SendMailFrame or not SendMailFrame:IsShown() or bag == nil or slot == nil then
        return
    end

    local key = getQueueKey(bag, slot)
    local now = GetTime()
    if self.lastHandledKey == key and (now - (self.lastHandledAt or 0)) < 0.15 then
        return
    end

    local usedSlots, maxSlots = getUsedAttachmentSlots()
    if usedSlots < maxSlots then
        return
    end

    self.lastHandledKey = key
    self.lastHandledAt = now

    local massSend = getMassSendModule()
    if massSend and massSend:QueueItem(bag, slot) then
        massSend:ShowQueueViewer()
        addon:Debug("Queued item for Mass Send (" .. massSend:GetQueueCount() .. " queued).")
    end
end

function module:EnsureBagHook()
    if not self.hookApplied and ContainerFrameItemButton_OnModifiedClick then
        hooksecurefunc("ContainerFrameItemButton_OnModifiedClick", function(selfButton, mouseButton)
            module:HandleMailItemClick(selfButton, mouseButton)
        end)
        self.hookApplied = true
    end

    if not self.mixinHookApplied and ContainerFrameItemButtonMixin and ContainerFrameItemButtonMixin.OnModifiedClick then
        hooksecurefunc(ContainerFrameItemButtonMixin, "OnModifiedClick", function(selfButton, mouseButton)
            module:HandleMailItemClick(selfButton, mouseButton)
        end)
        self.mixinHookApplied = true
    end

    if not self.clickHookApplied and ContainerFrameItemButtonMixin and ContainerFrameItemButtonMixin.OnClick then
        hooksecurefunc(ContainerFrameItemButtonMixin, "OnClick", function(selfButton, mouseButton)
            module:HandleMailItemClick(selfButton, mouseButton)
        end)
        self.clickHookApplied = true
    end

    if not self.pickupHookApplied then
        if PickupContainerItem then
            hooksecurefunc("PickupContainerItem", function(bag, slot)
                module:HandlePickupRoute(bag, slot)
            end)
        end
        if C_Container and C_Container.PickupContainerItem then
            hooksecurefunc(C_Container, "PickupContainerItem", function(bag, slot)
                module:HandlePickupRoute(bag, slot)
            end)
        end
        self.pickupHookApplied = PickupContainerItem ~= nil or (C_Container and C_Container.PickupContainerItem ~= nil)
    end

    if not self.useHookApplied then
        if UseContainerItem then
            hooksecurefunc("UseContainerItem", function(bag, slot)
                module:HandleUseRoute(bag, slot)
            end)
        end
        if C_Container and C_Container.UseContainerItem then
            hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
                module:HandleUseRoute(bag, slot)
            end)
        end
        self.useHookApplied = UseContainerItem ~= nil or (C_Container and C_Container.UseContainerItem ~= nil)
    end
end

function module:OnInitialize()
    self:EnsureBagHook()
end

addon:RegisterModule("QuickAttach", module)
