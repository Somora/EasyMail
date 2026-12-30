local addon = EasyMail
local GetItemInfo = addon.compat.GetItemInfo
local GetItemFamily = addon.compat.GetItemFamily
local module = {}

module.isProcessing = false
module.timer = 0
module.interval = 0.35
local ACTION_TIMEOUT = 30
local MAX_PRESETS = 12
module.button = nil
module.openSelectedButton = nil
module.returnSelectedButton = nil
module.ahSoldButton = nil
module.menuButton = nil
module.isUiReady = false
module.defaultButtonText = OPEN_ALL_MAIL or "Open All"
module.menuFrame = nil
module.stats = nil
module.stopReason = nil
module.currentRun = nil
module.hiddenBlizzardButton = nil

local processor = CreateFrame("Frame")
local inboxRowHooksApplied = false

local function getSelectionModule()
    return addon.modules and addon.modules.OpenAllSelect or nil
end

local function getInboxCount()
    return GetInboxNumItems() or 0
end

local function getInboxItemIndex(button)
    if not button then
        return nil
    end
    -- Modern mailbox buttons store the absolute index, not a page-relative ID.
    if type(button.index) == "number" and button.index > 0 then
        return button.index
    end
    if not button.GetID or button:GetID() < 1 then return nil end

    local page = 1
    if InboxFrame and InboxFrame.pageNum then
        page = InboxFrame.pageNum
    end

    local perPage = INBOXITEMS_TO_DISPLAY or 7
    return ((page - 1) * perPage) + button:GetID()
end

local function isForeverClient()
    local _, _, _, interface = GetBuildInfo()
    return interface and interface >= 16000 and interface < 17000
end

local function getDisplayMailFrames(displayIndex)
    local itemFrame = _G["MailItem" .. displayIndex] or _G["InboxItem" .. displayIndex]
    local button = _G["MailItem" .. displayIndex .. "Button"] or _G["InboxItem" .. displayIndex .. "Button"]

    if not button and itemFrame and itemFrame:IsObjectType("Button") then
        button = itemFrame
    end

    if not itemFrame and button then
        itemFrame = button:GetParent() or button
    end

    return itemFrame, button
end

local function countAttachments(index)
    local total = 0
    for attachmentIndex = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        local itemName = GetInboxItem(index, attachmentIndex)
        if not addon.compat.IsPublicValue(itemName) then return nil end
        if itemName then
            total = total + 1
        end
    end
    return total
end

-- Invoice type is authoritative for sales and purchases. Other mail uses
-- localized subject templates only when the sender is a known auction house.
local function templateMatches(subject, template)
    if type(subject) ~= "string" or type(template) ~= "string" or template == "" then return false end
    local token = "\001"
    local pattern = template:gsub("%%[%d]+%$s", token):gsub("%%s", token)
    pattern = pattern:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub(token, ".+")
    return subject:match("^" .. pattern .. "$") ~= nil
end

local function detectMailType(index, sender, subject)
    local invoiceType = GetInboxInvoiceInfo and GetInboxInvoiceInfo(index)
    if not addon.compat.IsPublicValue(invoiceType) then return nil end
    if invoiceType == "seller" then return "ahSold" end
    if invoiceType == "buyer" then return "ahWon" end
    if invoiceType == "cancel" then return "ahCancelled" end
    if invoiceType == "seller_temp_invoice" then return "ahOther" end
    if not sender or sender == "" then return "nonAH" end
    local known = { "AUCTION_HOUSE_MAIL_MULTIPLE", "AUCTION_HOUSE_AUCTION_SOLD", "AUCTION_HOUSE_AUCTION_WON",
        "AUCTION_HOUSE", "AUCTION_HOUSE_MAIL_SENDER", "AUCTION_HOUSE_MAIL_SENDER_NEUTRAL" }
    local isAH = false
    for _, key in ipairs(known) do
        if _G[key] and sender == _G[key] then isAH = true; break end
    end
    if not isAH then return "nonAH" end
    if templateMatches(subject, AUCTION_EXPIRED_MAIL_SUBJECT) then return "ahExpired" end
    if templateMatches(subject, AUCTION_OUTBID_MAIL_SUBJECT) then return "ahOutbid" end
    if templateMatches(subject, AUCTION_CANCELLED_MAIL_SUBJECT) or templateMatches(subject, AUCTION_CANCELED_MAIL_SUBJECT) then return "ahCancelled" end
    if templateMatches(subject, AUCTION_SOLD_MAIL_SUBJECT) then return "ahSold" end
    if templateMatches(subject, AUCTION_WON_MAIL_SUBJECT) then return "ahWon" end
    return "ahOther"
end

local function getMailInfo(index)
    if not index or index < 1 then
        return nil
    end

    local _, _, sender, subject, money, codAmount, daysLeft, hasItem, _, _, _, _, isGM = GetInboxHeaderInfo(index)
    local public = addon.compat.IsPublicValue
    if not public(sender) or not public(subject) or not public(money) or not public(codAmount)
        or not public(daysLeft) or not public(hasItem) or not public(isGM) then return nil end
    if not sender or sender == "" then return nil end
    local declaredItems = type(hasItem) == "number" and hasItem or nil
    if declaredItems then hasItem = declaredItems > 0 end
    local attachments = hasItem and countAttachments(index) or 0
    local readableAttachments = attachments ~= nil and (not hasItem or attachments > 0)
        and (not declaredItems or declaredItems == attachments)
    local mailType = detectMailType(index, sender, subject)
    return {
        sender = sender,
        subject = subject,
        money = money or 0,
        codAmount = codAmount or 0,
        daysLeft = daysLeft or 0,
        expiryKnown = type(daysLeft) == "number",
        hasItem = hasItem,
        attachmentCount = attachments or 0,
        snapshotReadable = readableAttachments and mailType ~= nil,
        isGM = isGM,
        mailType = mailType or "ahOther",
    }
end

local function encode(value)
    local text = tostring(value or "")
    return #text .. ":" .. text
end

local function identity(info)
    return encode(info.sender) .. encode(info.subject) .. encode(info.mailType) .. encode(info.isGM)
end

local function fingerprint(index, info)
    local parts = { identity(info), encode(info.money), encode(info.codAmount), encode(info.attachmentCount) }
    if info.hasItem then
        for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
            local name, itemID, _, count = GetInboxItem(index, slot)
            local link = GetInboxItemLink and GetInboxItemLink(index, slot)
            local public = addon.compat.IsPublicValue
            if not public(name) or not public(itemID) or not public(count) or not public(link) then return "" end
            if name then
                table.insert(parts, encode(slot) .. encode(link or itemID or name) .. encode(count))
            end
        end
    end
    return table.concat(parts, "|")
end

function module:GetInboxSnapshot()
    local snapshot = {}
    for i = 1, getInboxCount() do
        local info = getMailInfo(i)
        snapshot[i] = info and info.snapshotReadable and fingerprint(i, info) or ""
    end
    return snapshot
end

local function snapshotReady(snapshot)
    for _, key in ipairs(snapshot) do if key == "" then return false end end
    return true
end

local function snapshotsEqual(before, after)
    if #before ~= #after then return false end
    for i, key in ipairs(before) do
        if key ~= after[i] then return false end
    end
    return true
end

-- Mail indices are transient. Only accept removal of precisely the requested row,
-- or a content change in that row with every other row unchanged.
local function expectedChange(before, after, index)
    if #after == #before - 1 then
        for i, key in ipairs(after) do
            if key ~= before[i < index and i or i + 1] then return nil end
        end
        return "removed"
    elseif #after == #before then
        for i, key in ipairs(after) do
            if i ~= index and key ~= before[i] then return nil end
        end
        if before[index] ~= after[index] then return "changed" end
        return "unchanged"
    end
end

-- When the server exposes the next mail as one is removed, the visible row
-- count can stay at 50. Only accept this if previously known hidden mail exists,
-- the total has fallen, every other old row remains in order, and the number
-- of exact target fingerprints fell. Selected/return runs never use this path.
local function refillRemoval(before, after, index)
    if #after < #before or not before[index] then return false end
    for i=1,#before-1 do
        if after[i] ~= before[i < index and i or i+1] then return false end
    end
    local oldCount,newCount=0,0
    for _,key in ipairs(before) do if key==before[index] then oldCount=oldCount+1 end end
    for _,key in ipairs(after) do if key==before[index] then newCount=newCount+1 end end
    return newCount < oldCount
end

local function getTotalInboxCount()
    local visible, total = GetInboxNumItems()
    return visible or 0, total or visible or 0
end

local function commandPending()
    return C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending()
end

local function formatMoney(amount)
    return GetMoneyString(amount or 0, true) or "0"
end

-- Wallet evidence is additional to the settled mailbox snapshot. An
-- unavailable, restricted or concurrently changed wallet is never guessed.
local function readWallet()
    if type(GetMoney) ~= "function" then return nil end
    local money = GetMoney()
    if not addon.compat.IsPublicValue(money) or type(money) ~= "number"
        or money < 0 or money ~= math.floor(money) then return nil end
    return money
end

function module:SessionGoldLines()
    local types = self.sessionGoldByType or {}
    local sold = types.ahSold or 0
    local total = self.sessionMoney or 0
    return {
        "Confirmed bulk gold this login: " .. formatMoney(total),
        "Auction sales: " .. formatMoney(sold) .. " | Other mail: " .. formatMoney(total - sold),
        "Wallet-unverified bulk gold: " .. formatMoney(self.sessionUnverifiedMoney or 0),
        "Open All, AH Sold and Open Sel only; manual/quick loot excluded.",
    }
end

local function getExpiryBehavior(info)
    if not info then
        return "delete"
    end

    if info.mailType ~= "nonAH" then
        return "delete"
    end

    if (info.attachmentCount or 0) > 0 or (info.money or 0) > 0 or (info.codAmount or 0) > 0 then
        return "return"
    end

    return "delete"
end

local function getExpiryColor(daysLeft)
    if daysLeft <= 3 then
        return 1, 0.25, 0.25
    end
    if daysLeft <= 7 then
        return 1, 0.82, 0
    end
    return 0.35, 1, 0.35
end

local function getFreeBagSlots()
    local freeSlots = 0
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = BACKPACK_CONTAINER or 0, lastBag do
        if C_Container and C_Container.GetContainerNumFreeSlots then
            local count = C_Container.GetContainerNumFreeSlots(bag)
            freeSlots = freeSlots + (count or 0)
        else
            local count = GetContainerNumFreeSlots(bag)
            freeSlots = freeSlots + (count or 0)
        end
    end
    return freeSlots
end

local function getFreeBagSlotBuckets()
    local genericSlots = 0
    local specialtySlots = {}
    local reagentSlots = 0
    local reagentBagIndex = NUM_TOTAL_EQUIPPED_BAG_SLOTS and (NUM_TOTAL_EQUIPPED_BAG_SLOTS > (NUM_BAG_SLOTS or 4)) and NUM_TOTAL_EQUIPPED_BAG_SLOTS or nil

    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = BACKPACK_CONTAINER or 0, lastBag do
        local count, family
        if C_Container and C_Container.GetContainerNumFreeSlots then
            count, family = C_Container.GetContainerNumFreeSlots(bag)
        else
            count, family = GetContainerNumFreeSlots(bag)
        end

        count = count or 0
        family = family or 0

        if family == 0 then
            genericSlots = genericSlots + count
        elseif reagentBagIndex and bag == reagentBagIndex then
            reagentSlots = reagentSlots + count
        elseif count > 0 then
            specialtySlots[family] = (specialtySlots[family] or 0) + count
        end
    end

    return genericSlots, specialtySlots, reagentSlots
end

local function getInboxAttachmentDescriptors(index)
    local descriptors = {}

    for attachmentIndex = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        local itemLink = GetInboxItemLink and GetInboxItemLink(index, attachmentIndex)
        local itemName = nil
        if not itemLink then
            itemName = GetInboxItem(index, attachmentIndex)
        end

        if itemLink then
            local _, _, _, _, _, _, _, _, _, _, _, classID = GetItemInfo(itemLink)
            table.insert(descriptors, {
                family = GetItemFamily and (GetItemFamily(itemLink) or 0) or 0,
                classID = classID or 0,
            })
        elseif itemName then
            local _, _, _, _, _, _, _, _, _, _, _, classID = GetItemInfo(itemName)
            table.insert(descriptors, {
                family = 0,
                classID = classID or 0,
            })
        end
    end

    return descriptors
end

local function shouldConfirmDeleteAction(info)
    if not info then
        return false
    end

    return (info.money or 0) > 0
        or (info.codAmount or 0) > 0
        or (info.attachmentCount or 0) > 0
end

function module:GetSettings()
    return addon:GetOpenAllSettings()
end

function module:ExecuteDeleteAction(mailIndex)
    if self.isProcessing or commandPending() or not mailIndex or mailIndex < 1 or mailIndex > getInboxCount() then
        return
    end

    if InboxItemCanDelete and InboxItemCanDelete(mailIndex) and DeleteInboxItem then
        DeleteInboxItem(mailIndex)
    elseif ReturnInboxItem then
        ReturnInboxItem(mailIndex)
    end
end

function module:BuildDeleteConfirmText(info, canDelete)
    local actionText = canDelete and "delete" or "return"
    local senderText = info and info.sender and info.sender ~= "" and (" from " .. info.sender) or ""
    local detailParts = {}

    if (info.money or 0) > 0 then
        table.insert(detailParts, formatMoney(info.money))
    end
    if (info.attachmentCount or 0) > 0 then
        table.insert(detailParts, (info.attachmentCount or 0) .. " item" .. ((info.attachmentCount or 0) == 1 and "" or "s"))
    end
    if (info.codAmount or 0) > 0 then
        table.insert(detailParts, "COD " .. formatMoney(info.codAmount))
    end

    local details = #detailParts > 0 and ("\n\nContains: " .. table.concat(detailParts, ", ")) or ""
    return "EasyMail: " .. actionText:gsub("^%l", string.upper) .. " this mail" .. senderText .. "?" .. details
end

function module:ConfirmDeleteAction(mailIndex)
    if self.isProcessing or commandPending() then return end
    local info = getMailInfo(mailIndex)
    if not info then
        return
    end

    local canDelete = InboxItemCanDelete and InboxItemCanDelete(mailIndex) and DeleteInboxItem
    if not shouldConfirmDeleteAction(info) then
        self:ExecuteDeleteAction(mailIndex)
        return
    end

    StaticPopupDialogs["EASYMAIL_CONFIRM_DEL_ACTION"] = StaticPopupDialogs["EASYMAIL_CONFIRM_DEL_ACTION"] or {
        button1 = YES,
        button2 = CANCEL,
        OnAccept = function(selfPopup)
            local data = selfPopup.data
            if data and snapshotsEqual(data.snapshot, module:GetInboxSnapshot()) then
                module:ExecuteDeleteAction(data.index)
            else
                addon:Print("Inbox changed; delete/return cancelled.")
            end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

    local dialog = StaticPopupDialogs["EASYMAIL_CONFIRM_DEL_ACTION"]
    dialog.text = self:BuildDeleteConfirmText(info, canDelete)
    StaticPopup_Show("EASYMAIL_CONFIRM_DEL_ACTION", nil, nil, {index=mailIndex, snapshot=self:GetInboxSnapshot()})
end

function module:IsOverrideActive()
    return self.currentRun and self.currentRun.overrideFilters
end

function module:IsAhSoldOnlyRun()
    return self.currentRun and self.currentRun.ahSoldOnly
end

function module:IsSelectedOpenRun()
    return self.currentRun and self.currentRun.selectedAction == "open"
end

function module:IsSelectedReturnRun()
    return self.currentRun and self.currentRun.selectedAction == "return"
end

function module:EnsureStats()
    self.stats = self.stats or {
        mails = 0,
        items = 0,
        money = 0,
        confirmedMoney = 0,
        codSpent = 0,
        skippedCOD = 0,
        skippedGM = 0,
        skippedByType = 0,
        bagStops = 0,
        byType = {},
    }
end

function module:ResetStats()
    self.stats = {
        mails = 0,
        items = 0,
        money = 0,
        confirmedMoney = 0,
        codSpent = 0,
        skippedCOD = 0,
        skippedGM = 0,
        skippedByType = 0,
        bagStops = 0,
        byType = {},
    }
    self.stopReason = nil
end

function module:GetEffectiveTakeMoney()
    if self:IsOverrideActive() or self:IsAhSoldOnlyRun() or self:IsSelectedOpenRun() then
        return true
    end

    return self:GetSettings().takeMoney
end

function module:GetEffectiveTakeItems()
    if self:IsOverrideActive() or self:IsSelectedOpenRun() then
        return true
    end

    if self:IsAhSoldOnlyRun() then
        return false
    end

    return self:GetSettings().takeItems
end

function module:IsMailTypeEnabled(info)
    if self:IsAhSoldOnlyRun() then
        return info and info.mailType == "ahSold"
    end

    if self:IsOverrideActive() or self:IsSelectedOpenRun() then
        return true
    end

    local mailTypes = self:GetSettings().mailTypes or {}
    return mailTypes[info.mailType] ~= false
end

function module:HasEnoughFreeSlots(neededSlots)
    local reservedSlots = math.max(0, self:GetSettings().leaveFreeSlots or 0)
    return (getFreeBagSlots() - reservedSlots) >= (neededSlots or 1)
end

function module:GetUsableFreeBagSlots()
    local reservedSlots = math.max(0, self:GetSettings().leaveFreeSlots or 0)
    return math.max(0, getFreeBagSlots() - reservedSlots)
end

function module:CanFitAnyInboxAttachment(index, info)
    if not info or not info.hasItem then
        return false, 0
    end

    local genericSlots, specialtySlots, reagentSlots = getFreeBagSlotBuckets()
    local reservedSlots = math.max(0, self:GetSettings().leaveFreeSlots or 0)

    if reservedSlots > 0 then
        local genericReserve = math.min(genericSlots, reservedSlots)
        genericSlots = genericSlots - genericReserve
        reservedSlots = reservedSlots - genericReserve

        if reservedSlots > 0 then
            for family, count in pairs(specialtySlots) do
                if reservedSlots <= 0 then
                    break
                end

                local familyReserve = math.min(count, reservedSlots)
                specialtySlots[family] = count - familyReserve
                reservedSlots = reservedSlots - familyReserve
            end

            if reservedSlots > 0 and reagentSlots > 0 then
                local reagentReserve = math.min(reagentSlots, reservedSlots)
                reagentSlots = reagentSlots - reagentReserve
                reservedSlots = reservedSlots - reagentReserve
            end
        end
    end

    local usableSlots = genericSlots
    for _, count in pairs(specialtySlots) do
        usableSlots = usableSlots + count
    end
    usableSlots = usableSlots + reagentSlots

    if usableSlots <= 0 then
        return false, 0
    end

    local descriptors = getInboxAttachmentDescriptors(index)
    if #descriptors == 0 then
        return usableSlots > 0, usableSlots
    end

    for _, descriptor in ipairs(descriptors) do
        if genericSlots > 0 then
            return true, usableSlots
        end

        local family = descriptor.family or 0
        if family and family > 0 then
            for bagFamily, count in pairs(specialtySlots) do
                if count > 0 and bit.band(family, bagFamily) ~= 0 then
                    return true, usableSlots
                end
            end
        end

        if reagentSlots > 0 and (descriptor.classID == 7) then
            return true, usableSlots
        end
    end

    return false, usableSlots
end

function module:CountProcessableMail(filterType)
    local count = 0
    for index = getInboxCount(), 1, -1 do
        local info = getMailInfo(index)
        if info and self:IsMailProcessable(info, filterType) then
            count = count + 1
        end
    end
    return count
end

function module:HideBlizzardButton()
    -- Never identify controls by a possibly nil/localized label.
    local button = InboxFrame and InboxFrame.OpenAllMail or OpenAllMail
    if button then button:Hide() end
end

function module:RefreshInboxPage(reset)
    if not InboxFrame then return end
    local count = getInboxCount()
    local pages = math.max(1, math.ceil(count / (INBOXITEMS_TO_DISPLAY or 7)))
    local current = InboxFrame.pageNum or 1
    local page = reset and 1 or math.max(1, math.min(current, pages))
    if current == page then return end
    InboxFrame.pageNum = page
    -- Update native rows too, not only EasyMail's checkboxes and DEL buttons.
    if InboxFrame.Update then
        InboxFrame:Update()
    elseif InboxFrame_Update then
        InboxFrame_Update()
    end
end
function module:UpdateButtonState()
    if self.button then
        local buttonText = self.defaultButtonText
        if self.isProcessing then
            if self:IsSelectedOpenRun() then
                buttonText = "Opening Sel..."
            else
                buttonText = self:IsOverrideActive() and "Opening All..." or "Opening..."
            end
        end
        self.button:SetText(self.isProcessing and "Stop" or (self.pausedRun and "Resume" or buttonText))

        local hasMail = getInboxCount() > 0
        local hasActionsEnabled = self:GetSettings().takeMoney or self:GetSettings().takeItems
        self.button:SetEnabled(self.isProcessing or (hasMail and (self.pausedRun or hasActionsEnabled or self:IsOverrideActive())))
    end

    if self.openSelectedButton then
        local selectedCount = self:GetSelectedMailCount()
        self.openSelectedButton:SetText(self.isProcessing and self:IsSelectedOpenRun() and "Opening..." or ("Open (" .. selectedCount .. ")"))
        self.openSelectedButton:SetEnabled(selectedCount > 0 and not self.isProcessing)
    end

    if self.returnSelectedButton then
        local selectedCount = self:GetSelectedMailCount()
        self.returnSelectedButton:SetText(self.isProcessing and self:IsSelectedReturnRun() and "Returning..." or ("Return (" .. selectedCount .. ")"))
        self.returnSelectedButton:SetEnabled(selectedCount > 0 and not self.isProcessing)
    end

    if self.ahSoldButton then
        local hasSoldMail = self:CountProcessableMail("ahSold") > 0
        self.ahSoldButton:SetText(self.isProcessing and self:IsAhSoldOnlyRun() and "Opening..." or "AH Sold")
        self.ahSoldButton:SetEnabled(hasSoldMail and not self.isProcessing)
    end

    if self.menuButton then
        self.menuButton:SetEnabled(not self.isProcessing)
    end
    if self.selectAllButton then
        local selected = self:GetSelectedMailCount()
        self.selectAllButton:SetText(selected > 0 and selected == getInboxCount() and "Clear" or "Select All")
        self.selectAllButton:SetEnabled(not self.isProcessing and getInboxCount() > 0)
    end
    self:UpdateStatus()
end

function module:UpdateStatus()
    if not self.status then return end
    local shown, total = getTotalInboxCount()
    if self.inlineLayout then
        if self.isProcessing then
            local stats = self.stats or {}
            local count = self:IsSelectedReturnRun() and (stats.returned or 0) or (stats.mails or 0)
            self.status:SetText(self.refreshStarted and "Waiting..." or (count .. " done"))
        else
            self.status:SetText(shown .. "/" .. total .. " mail")
        end
        return
    end
    if self.isProcessing then
        local stats = self.stats or {}
        local text = self.refreshStarted and "Waiting for more mail..." or
            (self:IsSelectedReturnRun() and ((stats.returned or 0).." returned") or ((stats.mails or 0) .. " processed | " .. formatMoney(stats.confirmedMoney or 0)))
        self.status:SetText(text)
    elseif self.sessionMoney and self.sessionMoney > 0 then
        self.status:SetText(shown .. "/" .. total .. " mail | " .. formatMoney(self.sessionMoney) .. " confirmed")
    else
        self.status:SetText(shown .. "/" .. total .. " mail | " .. self:GetSelectedMailCount() .. " selected")
    end
end

-- Read-only totals include only presently loaded, readable messages.
function module:GetLoadedOverview()
    local shown,total = getTotalInboxCount()
    local out = {shown=shown,total=total,gold=0,attachments=0,expiring=0,unreadable=0}
    for i=1,shown do
        local info=getMailInfo(i)
        if info and info.snapshotReadable and info.expiryKnown then
            out.gold=out.gold+info.money
            out.attachments=out.attachments+info.attachmentCount
            if info.daysLeft <= 2 then out.expiring=out.expiring+1 end
        else
            out.unreadable=out.unreadable+1
        end
    end
    return out
end

function module:OverviewLines()
    local o=self:GetLoadedOverview()
    return {
        "Loaded mail: "..o.shown.."/"..o.total.." ("..o.unreadable.." unreadable)",
        "Loaded gold: "..formatMoney(o.gold).." | Attachment stacks: "..o.attachments,
        "Loaded mail expiring in 2 days: "..o.expiring,
    }
end

-- Search is a read-only index of loaded mail, not an Open All filter.
-- Do not hide, reorder or retarget native inbox rows.
local function searchText(value)
    if not addon.compat.IsPublicValue(value) or type(value) ~= "string" then return nil end
    return value:match("^%s*(.-)%s*$")
end

function module:FindInboxMail(query)
    query = searchText(query) or ""
    local needle = string.lower(query)
    local shown,total = getTotalInboxCount()
    local result = {query=query, shown=shown, total=total, unknown=0, matches={}, snapshot={}}
    for index=1,shown do
        local info = getMailInfo(index)
        local key = info and info.snapshotReadable and fingerprint(index, info) or ""
        result.snapshot[index] = key
        local subject = info and searchText(info.subject)
        local sender = info and searchText(info.sender)
        local items, matchingItem = {}, nil
        local readable = key ~= "" and subject ~= nil and sender ~= nil
        if readable and info.hasItem then
            for slot=1,ATTACHMENTS_MAX_RECEIVE or 16 do
                local name = GetInboxItem(index,slot)
                if not addon.compat.IsPublicValue(name) then readable=false; break end
                if name ~= nil then
                    name = searchText(name)
                    if not name or name == "" then readable=false; break end
                    items[#items+1] = name
                    if needle ~= "" and string.lower(name):find(needle,1,true) then matchingItem=matchingItem or name end
                end
            end
            if #items ~= info.attachmentCount then readable=false end
        end
        if not readable then
            result.unknown=result.unknown+1
        elseif needle ~= "" and (string.lower(sender):find(needle,1,true)
            or string.lower(subject):find(needle,1,true) or matchingItem) then
            result.matches[#result.matches+1]={index=index,sender=sender,subject=subject,item=matchingItem,key=key}
        end
    end
    return result
end

function module:GoToSearchResult(result, match)
    if self.isProcessing or commandPending() or not InboxFrame or not InboxFrame:IsShown() then return false end
    if not result or not match or not snapshotsEqual(result.snapshot,self:GetInboxSnapshot())
        or result.snapshot[match.index] ~= match.key then
        addon:Print("Inbox changed; search again.")
        return false
    end
    -- Navigate only. Never open/loot/return a message from search results.
    local page = math.floor((match.index - 1) / (INBOXITEMS_TO_DISPLAY or 7)) + 1
    if page ~= (InboxFrame.pageNum or 1) then
        if not InboxFrame.Update and not InboxFrame_Update then return false end
        InboxFrame.pageNum = page
        if InboxFrame.Update then InboxFrame:Update() else InboxFrame_Update() end
    end
    self:UpdateVisibleSelections()
    self:UpdateVisibleExpiryIndicators()
    addon:Print("Search match: page "..page..", row "..((match.index-1)%(INBOXITEMS_TO_DISPLAY or 7)+1)..".")
    return true
end

function module:SelectSearchMatches(result)
    if self.isProcessing or commandPending() or not InboxFrame or not InboxFrame:IsShown() then return false end
    if not result or #result.matches == 0 then return false end
    local snapshot=self:GetInboxSnapshot()
    if result.unknown>0 or not snapshotReady(snapshot) or not snapshotsEqual(result.snapshot,snapshot) then
        addon:Print("Inbox changed or is still loading; search again before selecting.")
        return false
    end
    local selection=getSelectionModule()
    if not selection then return false end
    local indices={}
    for _,match in ipairs(result.matches) do indices[#indices+1]=match.index end
    return selection:ReplaceSelection(indices,snapshot)
end

-- Favorites store independent copies of only the relevant filter values.
local filterKeys={"takeMoney","takeItems","allowCOD","skipGM","stopOnBagsFull"}
local mailTypeKeys={"nonAH","ahSold","ahCancelled","ahExpired","ahOutbid","ahWon","ahOther"}

local function filterSignature(settings)
    local parts={}
    for _,k in ipairs(filterKeys) do parts[#parts+1]=tostring(settings[k]) end
    parts[#parts+1]=tostring(settings.leaveFreeSlots)
    for _,k in ipairs(mailTypeKeys) do parts[#parts+1]=tostring((settings.mailTypes or {})[k]) end
    return table.concat(parts,"|")
end

local function safePresetName(name)
    name=searchText(name)
    if not name or name=="" or #name>48 or name:find("[%c|]") then return nil end
    return name
end

local function copyFilterPreset(settings)
    if type(settings)~="table" or type(settings.mailTypes)~="table" then return nil end
    local out={mailTypes={}}
    for _,k in ipairs(filterKeys) do
        if type(settings[k])~="boolean" then return nil end
        out[k]=settings[k]
    end
    local slots=settings.leaveFreeSlots
    if type(slots)~="number" or slots<0 or slots>40 or slots~=math.floor(slots) then return nil end
    out.leaveFreeSlots=slots
    for _,k in ipairs(mailTypeKeys) do
        if type(settings.mailTypes[k])~="boolean" then return nil end
        out.mailTypes[k]=settings.mailTypes[k]
    end
    return out
end

function module:ListFilterPresets()
    local settings=self:GetSettings()
    local presets=type(settings.favoritePresets)=="table" and settings.favoritePresets or {}
    local result={}
    for name,preset in pairs(presets) do
        if safePresetName(name)==name and type(name)=="string" then
            local copy=copyFilterPreset(preset)
            if copy then
                result[#result+1]={name=name,active=filterSignature(settings)==filterSignature(copy),
                    allowCOD=copy.allowCOD,includeGM=not copy.skipGM}
            end
        end
    end
    table.sort(result,function(a,b) return string.lower(a.name)<string.lower(b.name) end)
    return result
end

local function findPresetName(module,name)
    name=safePresetName(name)
    if not name then return nil end
    for _,preset in ipairs(module:ListFilterPresets()) do
        if string.lower(preset.name)==string.lower(name) then return preset.name end
    end
    return name
end

function module:SaveFilterPreset(name)
    if self.isProcessing or commandPending() then return false,"Wait for the current mail action." end
    name=findPresetName(self,name)
    if not name then return false,"Enter a preset name (1-48 bytes, no control codes)." end
    local settings=self:GetSettings()
    local copy=copyFilterPreset(settings)
    if not copy then return false,"Current filters are invalid." end
    settings.favoritePresets=type(settings.favoritePresets)=="table" and settings.favoritePresets or {}
    if not settings.favoritePresets[name] and #self:ListFilterPresets()>=MAX_PRESETS then
        return false,"Remove a preset first (maximum "..MAX_PRESETS..")."
    end
    settings.favoritePresets[name]=copy
    return true,"Saved current filters as "..name.."."
end

function module:LoadFilterPreset(name)
    if self.isProcessing or commandPending() then return false,"Wait for the current mail action." end
    name=findPresetName(self,name)
    local settings=self:GetSettings()
    local preset=name and type(settings.favoritePresets)=="table" and copyFilterPreset(settings.favoritePresets[name])
    if not preset then return false,"Preset missing or invalid." end
    for _,k in ipairs(filterKeys) do settings[k]=preset[k] end
    settings.leaveFreeSlots=preset.leaveFreeSlots
    settings.mailTypes=preset.mailTypes
    -- Loading a preset is never a processing action and cancels any old resume
    -- or selection, even if the labels happen to match.
    self.pausedRun=nil
    self:ClearSelection()
    self:UpdateButtonState()
    return true,"Loaded filters: "..name..". Review them before starting Open All."
end

function module:RemoveFilterPreset(name)
    if self.isProcessing or commandPending() then return false,"Wait for the current mail action." end
    name=findPresetName(self,name)
    local settings=self:GetSettings()
    if not name or type(settings.favoritePresets)~="table" or not settings.favoritePresets[name] then
        return false,"Preset not found."
    end
    settings.favoritePresets[name]=nil
    return true,"Removed preset "..name.."."
end

-- Resume only after a pre-action space stop. An unconfirmed server
-- operation can never create a resumable state.

function module:ResumeOpenAll()
    local paused=self.pausedRun
    if not paused or self.isProcessing or commandPending() then return end
    if paused.signature~=filterSignature(self:GetSettings()) then
        self.pausedRun=nil; self:UpdateButtonState()
        addon:Print("Filters changed; click Open All for a fresh run.")
        return
    end
    if not self:HasEnoughFreeSlots(1) then addon:Print("Free some bag space first."); return end
    self:StartProcessing({overrideFilters=paused.overrideFilters})
end

function module:BuildTooltip()
    local settings = self:GetSettings()
    local overrideNote = IsShiftKeyDown() and "Shift held: next click ignores mail type filters." or "Shift-click: ignore mail type filters once."
    local shown, total = getTotalInboxCount()
    local lines=self:OverviewLines()
    return {
        lines[1],lines[2],lines[3],
        self.pausedRun and "Resume after freeing bag space (Shift-click starts fresh)." or "Left click: process inbox",
        "Mailbox: " .. shown .. "/" .. total .. " | Selected: " .. self:GetSelectedMailCount(),
        self:SessionGoldLines()[1], self:SessionGoldLines()[3],
        "Use AH Sold for auction sales only",
        "Use the small EM button for filters",
        overrideNote,
        "Shift-click mail row: quick loot money or attachments.",
        "Ctrl-click mail row: return mail.",
        "DEL sits under the expiry time and returns when delete is not allowed.",
        "Gold: " .. (settings.takeMoney and "on" or "off"),
        "Items: " .. (settings.takeItems and "on" or "off"),
        "Leave free slots: " .. (settings.leaveFreeSlots or 0),
    }
end

function module:HandleButtonClick(_, mouseButton)
    if self.isProcessing then self:StopProcessing(self.pending and "stopped by user; current action may still finish" or "stopped by user"); return end
    if mouseButton == "RightButton" then
        if module.menuButton then
            module:ToggleMenu(module.menuButton)
        end
        return
    end

    if self.pausedRun and not IsShiftKeyDown() then self:ResumeOpenAll(); return end
    module:StartProcessing({ overrideFilters = IsShiftKeyDown() })
end

function module:HandleAhSoldButtonClick()
    module:StartProcessing({ ahSoldOnly = true })
end

function module:HandleOpenSelectedClick()
    module:StartProcessing({ selectedAction = "open" })
end

function module:HandleReturnSelectedClick()
    if self.isProcessing or self:GetSelectedMailCount() == 0 then return end
    local selection = getSelectionModule()
    local snapshot = self:GetInboxSnapshot()
    if not selection or not selection:Validate(snapshot) then
        self:ClearSelection()
        addon:Print("Inbox changed; select your mail again.")
        return
    end
    local chosen = {}
    for index, value in pairs(selection.selection) do chosen[index] = value end
    StaticPopupDialogs["EASYMAIL_CONFIRM_RETURN_SELECTED"] = {
        text = "Return the %d selected mail(s)? COD and GM mail will be skipped.",
        button1 = YES, button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true,
        OnAccept = function(popup)
            local data = popup.data
            if not data or not snapshotsEqual(data.snapshot, module:GetInboxSnapshot()) then
                module:ClearSelection(); addon:Print("Inbox changed; return cancelled."); return
            end
            local selected = getSelectionModule()
            if not selected then return end
            for index, value in pairs(selected.selection) do
                if data.chosen[index] ~= value then return end
            end
            for index, value in pairs(data.chosen) do
                if selected.selection[index] ~= value then return end
            end
            module:StartProcessing({ selectedAction = "return" })
        end,
    }
    StaticPopup_Show("EASYMAIL_CONFIRM_RETURN_SELECTED", self:GetSelectedMailCount(), nil,
        { snapshot = snapshot, chosen = chosen })
end

function module:HandleInboxRowClick(button)
    if self.isProcessing or commandPending() then return end
    -- Forever already processes its configured auto-loot modifier before our post-hook.
    if isForeverClient() and IsModifiedClick and IsModifiedClick("MAILAUTOLOOTTOGGLE") then
        return
    end
    local index = getInboxItemIndex(button)
    if not index or index < 1 or index > getInboxCount() then
        return
    end

    local info = getMailInfo(index)
    if not info then
        return
    end

    if info.isGM then return end
    if IsControlKeyDown() then
        if info.codAmount and info.codAmount > 0 then
            addon:Print("Cannot return COD mail with Ctrl-click.")
            return
        end

        ReturnInboxItem(index)
        return
    end

    if not IsShiftKeyDown() then
        return
    end
    if info.codAmount > 0 then addon:Print("Open COD attachments manually to confirm payment."); return end

    if info.money and info.money > 0 then
        TakeInboxMoney(index)
        addon:Debug("Quick loot: requested " .. formatMoney(info.money) .. ".")
        return
    end

    if info.hasItem then
        AutoLootMailItem(index)
    end
end

function module:GetExpireTimeFrame(displayIndex)
    return _G["MailItem" .. displayIndex .. "ExpireTime"] or _G["InboxItem" .. displayIndex .. "ExpireTime"]
end

function module:GetSelectedMailCount()
    local selection = getSelectionModule()
    return selection and selection:GetSelectedMailCount() or 0
end

function module:IsMailSelected(mailIndex)
    local selection = getSelectionModule()
    return selection and selection:IsMailSelected(mailIndex) or false
end

function module:ClearSelection()
    local selection = getSelectionModule()
    if selection then
        selection:ClearSelection()
    end
end

function module:ToggleSelection(mailIndex)
    local selection = getSelectionModule()
    if selection then
        selection:ToggleSelection(mailIndex)
    end
end

function module:GetRowCheckbox(displayIndex)
    local selection = getSelectionModule()
    return selection and selection:GetRowCheckbox(displayIndex) or nil
end

function module:UpdateVisibleSelections()
    local selection = getSelectionModule()
    if selection then
        selection:UpdateVisibleSelections()
    end
end

local function styleExpiryActionButton(button)
    button:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 8,
        edgeSize = 8,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    button:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
    button:SetBackdropBorderColor(0.45, 0.45, 0.45, 1)
    button.text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.text:SetPoint("CENTER", button, "CENTER", 0, 0)
    button:SetScript("OnEnter", function(selfButton)
        GameTooltip:SetOwner(selfButton, "ANCHOR_RIGHT")
        GameTooltip:SetText(selfButton.tooltipText or "")
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

function module:EnsureExpiryIndicator(displayIndex)
    local expireTime = self:GetExpireTimeFrame(displayIndex)
    if not expireTime then
        return nil
    end

    if expireTime.easyMailExpiryButtons then
        return expireTime.easyMailExpiryButtons
    end

    local holder = CreateFrame("Frame", nil, expireTime)
    holder:SetSize(26, 14)
    holder:SetPoint("TOP", expireTime, "BOTTOM", 29, 0)

    local delButton = CreateFrame("Button", nil, holder, addon.compat.backdropTemplate)
    delButton:SetSize(26, 14)
    delButton:SetPoint("CENTER", holder, "CENTER", 0, 0)
    styleExpiryActionButton(delButton)
    delButton.text:SetText("DEL")
    delButton:SetScript("OnClick", function(selfButton)
        if not selfButton.mailIndex then
            return
        end

        module:ConfirmDeleteAction(selfButton.mailIndex)
    end)

    expireTime.easyMailExpiryButtons = {
        holder = holder,
        del = delButton,
    }
    return expireTime.easyMailExpiryButtons
end

function module:UpdateVisibleExpiryIndicators()
    local perPage = INBOXITEMS_TO_DISPLAY or 7
    local page = InboxFrame and InboxFrame.pageNum or 1

    for displayIndex = 1, perPage do
        local buttons = self:EnsureExpiryIndicator(displayIndex)
        if buttons then
            local mailIndex = displayIndex + ((page - 1) * perPage)
            if mailIndex > getInboxCount() then
                buttons.holder:Hide()
            else
                local info = getMailInfo(mailIndex)
                if info then
                    local canDelete = InboxItemCanDelete and InboxItemCanDelete(mailIndex)
                    buttons.del.mailIndex = mailIndex
                    if shouldConfirmDeleteAction(info) then
                        buttons.del.tooltipText = canDelete and "Delete this mail. EasyMail will ask for confirmation because it still contains gold, attachments, or COD." or "Delete is not allowed here, so DEL will return the mail instead. EasyMail will ask for confirmation because it still contains gold, attachments, or COD."
                    else
                        buttons.del.tooltipText = canDelete and "Delete this mail now." or "Delete is not allowed here, so DEL will return the mail instead."
                    end
                    buttons.del.text:SetTextColor(1, 0.30, 0.30)
                    buttons.del:SetAlpha(1)
                    buttons.del:SetEnabled(not self.isProcessing)
                    buttons.holder:Show()
                else
                    buttons.holder:Hide()
                end
            end
        end
    end
end

function module:ShowTooltip(owner)
    if not owner then
        return
    end

    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine("EasyMail")
    for _, line in ipairs(module:BuildTooltip()) do
        GameTooltip:AddLine(line, 1, 1, 1, true)
    end
    GameTooltip:Show()
end

function module:ApplyButtonScripts(button)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(selfButton, mouseButton)
        module:HandleButtonClick(selfButton, mouseButton)
    end)
    button:SetScript("OnEnter", function(selfButton)
        module:ShowTooltip(selfButton)
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

function module:IsMailProcessable(info, forcedType)
    if not info then
        return false
    end

    local settings = self:GetSettings()

    if settings.skipGM and info.isGM then
        return false
    end

    if not settings.allowCOD and info.codAmount > 0 then
        return false
    end

    if forcedType then return info.mailType == forcedType and info.money > 0 end

    if not self:IsMailTypeEnabled(info) then
        return false
    end

    if self:GetEffectiveTakeMoney() and info.money > 0 then
        return true
    end

    if self:GetEffectiveTakeItems() and info.hasItem then
        return true
    end

    return false
end

function module:ScanInboxOverview()
    local stats = {
        skippedCOD = 0,
        skippedGM = 0,
        skippedByType = 0,
    }

    for index = getInboxCount(), 1, -1 do
        local info = getMailInfo(index)
        if info then
            if info.isGM and self:GetSettings().skipGM then
                stats.skippedGM = stats.skippedGM + 1
            elseif info.codAmount > 0 and not self:GetSettings().allowCOD then
                stats.skippedCOD = stats.skippedCOD + 1
            elseif not self:IsMailTypeEnabled(info) then
                stats.skippedByType = stats.skippedByType + 1
            end
        end
    end

    return stats
end

function module:FindNextLootableMail()
    local forcedType = self:IsAhSoldOnlyRun() and "ahSold" or nil
    for index = getInboxCount(), 1, -1 do
        local info = getMailInfo(index)
        if self:IsMailProcessable(info, forcedType) then
            return index, info
        end
    end

    return nil, nil
end

function module:FindNextSelectedMail()
    local selection = getSelectionModule()
    if not selection then return nil end
    for index = getInboxCount(), 1, -1 do
        if self:IsMailSelected(index) then
            local info = getMailInfo(index)
            local allowed = info and not info.isGM and info.codAmount == 0
            if allowed and (self:IsSelectedReturnRun() or self:IsMailProcessable(info)) then
                return index, info
            end
            selection.selection[index] = nil
        end
    end
    return nil, nil
end

function module:TrackMailType(mailType)
    self.stats.byType[mailType] = (self.stats.byType[mailType] or 0) + 1
end

function module:BeginAction(index, info, action)
    local snapshot=self:GetInboxSnapshot()
    if not snapshotReady(snapshot) or not snapshotsEqual(self.runSnapshot or snapshot,snapshot) then
        return false
    end
    local _,total=getTotalInboxCount()
    self.pending = { index=index, info=info, action=action, snapshot=snapshot, total=total, elapsed=0, walletBefore=readWallet() }
    if action == "money" then TakeInboxMoney(index)
    elseif action == "items" then AutoLootMailItem(index)
    else ReturnInboxItem(index) end
    return true
end

function module:TakeFromMail(index, info)
    if self:GetEffectiveTakeMoney() and info.money > 0 then
        return self:BeginAction(index, info, "money")
    end
    if self:GetEffectiveTakeItems() and info.hasItem then
        local canFit = self:CanFitAnyInboxAttachment(index, info)
        if not canFit then
            self.stats.bagStops = self.stats.bagStops + 1
            self:StopProcessing("reserved bag space reached")
            return false
        end
        return self:BeginAction(index, info, "items")
    end
    return false
end

function module:ResolvePending(elapsed)
    local pending = self.pending
    if not pending then return true end
    pending.elapsed = pending.elapsed + elapsed
    local function wait(reason)
        pending.candidate = nil
        if pending.elapsed >= ACTION_TIMEOUT then self:StopProcessing(reason) end
        return false
    end
    if commandPending() then return wait("mail command still pending; no action repeated") end
    local after = self:GetInboxSnapshot()
    if not snapshotReady(after) then return wait("mail data did not finish loading; no action repeated") end
    local change = expectedChange(pending.snapshot, after, pending.index)
    local refill = false
    if not self:IsSelectedOpenRun() and not self:IsSelectedReturnRun()
        and pending.total > #pending.snapshot then
        local _, total = getTotalInboxCount()
        if total < pending.total and refillRemoval(pending.snapshot, after, pending.index) then
            change,refill = "removed",true
        end
    end
    if not change then return wait("inbox changed unexpectedly; select again (no action repeated)") end
    if change == "unchanged" then return wait("mail server did not confirm the action; no action repeated") end
    local info = change == "changed" and getMailInfo(pending.index) or nil
    if change == "changed" then
        -- Invoice classification may change after the gold is removed. Sender,
        -- subject and GM identity still have to match the original row.
        if not info or not info.snapshotReadable or info.sender~=pending.info.sender
            or info.subject~=pending.info.subject or (not not info.isGM)~=(not not pending.info.isGM) then
            return wait("inbox changed unexpectedly; select again (no action repeated)")
        end
    end
    if pending.action == "return" and change ~= "removed" then
        return wait("return not confirmed; no action repeated")
    end
    local old = pending.info
    if pending.action ~= "return" then
        local gold = math.max(0, old.money - (info and info.money or 0))
        local items = math.max(0, old.attachmentCount - (info and info.attachmentCount or 0))
        if (pending.action == "money" and gold == 0) or (pending.action == "items" and items == 0) then
            return wait("mail contents did not confirm loot; no action repeated")
        end
    end
    -- At least two identical readable observations, with no pending command,
    -- prevent an interim multi-attachment update from advancing the queue.
    if not pending.candidate or not snapshotsEqual(pending.candidate,after) then
        if pending.elapsed >= ACTION_TIMEOUT then self:StopProcessing("mail update did not settle; no action repeated"); return false end
        pending.candidate=after
        return false
    end
    if pending.action == "return" then
        self.stats.returned = (self.stats.returned or 0) + 1
    else
        local gold = math.max(0, old.money - (info and info.money or 0))
        local items = math.max(0, old.attachmentCount - (info and info.attachmentCount or 0))
        local codSpent = old.codAmount > 0 and items > 0 and old.codAmount or 0
        local walletAfter=readWallet()
        if gold > 0 and pending.walletBefore ~= nil and walletAfter ~= nil
            and walletAfter-pending.walletBefore == gold-codSpent and gold>codSpent then
            self.stats.confirmedMoney=(self.stats.confirmedMoney or 0)+gold
            self.sessionMoney=(self.sessionMoney or 0)+gold
            self.sessionGoldByType=self.sessionGoldByType or {}
            self.sessionGoldByType[old.mailType]=(self.sessionGoldByType[old.mailType] or 0)+gold
        elseif gold>0 then
            self.sessionUnverifiedMoney=(self.sessionUnverifiedMoney or 0)+gold
        end
        self.stats.money = self.stats.money + gold
        self.stats.items = self.stats.items + items
        self.stats.codSpent = self.stats.codSpent + codSpent
        -- Count completed messages once, including mail that still contains text.
        if not info or not self:IsMailProcessable(info) then
            self.stats.mails = self.stats.mails + 1
            self:TrackMailType(old.mailType)
        end
    end
    self.pending = nil
    local selection = getSelectionModule()
    if selection and refill then
        selection:ClearSelection()
    elseif selection then
        selection:ReconcileAction(pending.index, change == "removed",
            not info or not self:IsMailProcessable(info), after)
    end
    self.runSnapshot = after
    self:UpdateVisibleSelections()
    self:UpdateStatus()
    return true
end

function module:WaitForMoreMail()
    local shown, total = getTotalInboxCount()
    if total <= shown or not CheckInbox then return false end
    if shown >= 50 then self:StopProcessing("visible mailbox full; remaining mails are filtered"); return true end
    local now = GetTime()
    self.refreshStarted = self.refreshStarted or now
    if now - self.refreshStarted >= 70 then
        self:StopProcessing("more mail waiting; server refresh timed out")
        return true
    end
    if not self.lastRefresh or now - self.lastRefresh >= 5 then
        self.lastRefresh = now
        CheckInbox()
    end
    self:UpdateStatus()
    return true
end

function module:ProcessNextMail(elapsed)
    if self.pending then self:ResolvePending(elapsed or self.interval); return end
    if commandPending() then
        self.commandWait = (self.commandWait or 0) + (elapsed or self.interval)
        if self.commandWait >= ACTION_TIMEOUT then self:StopProcessing("mail command still pending") end
        return
    end
    self.commandWait = 0
    if self.currentRun and self.currentRun.filterSignature ~= filterSignature(self:GetSettings()) then
        self:StopProcessing("filters changed; start a fresh run")
        return
    end
    local snapshot = self:GetInboxSnapshot()
    local selected = self:IsSelectedOpenRun() or self:IsSelectedReturnRun()
    if not snapshotReady(snapshot) then
        self.idleWait=(self.idleWait or 0)+(elapsed or self.interval)
        self.idleCandidate=nil
        if self.idleWait>=ACTION_TIMEOUT then self:StopProcessing("inbox data did not finish loading") end
        return
    end
    if self.refreshStarted then
        self.runSnapshot = snapshot
    elseif self.runSnapshot and not snapshotsEqual(self.runSnapshot, snapshot) then
        if selected then self:StopProcessing("inbox changed unexpectedly; select again"); return end
        -- A bulk run can safely re-scan freshly read indices once the mailbox
        -- settles. No selected or return actions may use this relaxation.
        if not self.idleCandidate or not snapshotsEqual(self.idleCandidate,snapshot) then
            self.idleWait=(self.idleWait or 0)+(elapsed or self.interval)
            self.idleCandidate=snapshot
            if self.idleWait>=ACTION_TIMEOUT then self:StopProcessing("inbox updates did not settle") end
            return
        end
        self.runSnapshot=snapshot
        local selection=getSelectionModule()
        if selection then selection:ClearSelection() end
    end
    self.idleWait,self.idleCandidate=0,nil
    local index, info
    if self:IsSelectedOpenRun() or self:IsSelectedReturnRun() then
        index, info = self:FindNextSelectedMail()
    else
        index, info = self:FindNextLootableMail()
    end
    if not index or not info then
        if not self:IsSelectedOpenRun() and not self:IsSelectedReturnRun() and self:WaitForMoreMail() then return end
        self:StopProcessing()
        return
    end
    self.refreshStarted, self.lastRefresh = nil, nil
    self.runSnapshot = snapshot
    if self:IsSelectedReturnRun() then
        if not self:BeginAction(index, info, "return") then
            self:StopProcessing("inbox changed while preparing the action; start again")
        end
    elseif not self:TakeFromMail(index, info) and self.isProcessing then
        self:StopProcessing("inbox changed while preparing the action; start again")
    end
end

function module:RunProcessingStep(elapsed)
    local ok, err = pcall(self.ProcessNextMail, self, elapsed)
    if ok then return end
    -- Release processing state even if the UI refresh itself raises an error.
    -- Never repeat an action whose result is unknown.
    local stopped = pcall(self.StopProcessing, self, "processing error; no action repeated")
    if not stopped then
        self.isProcessing = false
        self.pending, self.currentRun = nil, nil
        processor:Hide()
        addon:Print("Open All stopped after an error; no action repeated.")
    end
    if geterrorhandler then geterrorhandler()(err) else addon:Print(tostring(err)) end
end

function module:BuildTypeSummaryParts()
    local labels = {
        nonAH = "non-AH",
        ahSold = "AH sold",
        ahCancelled = "AH cancelled",
        ahExpired = "AH expired",
        ahOutbid = "AH outbid",
        ahWon = "AH won",
        ahOther = "AH other",
    }
    local parts = {}

    for _, key in ipairs({ "nonAH", "ahSold", "ahCancelled", "ahExpired", "ahOutbid", "ahWon", "ahOther" }) do
        local count = self.stats.byType[key]
        if count and count > 0 then
            table.insert(parts, labels[key] .. " " .. count)
        end
    end

    return parts
end

function module:BuildSummaryMessage()
    self:EnsureStats()

    local actionLabel = "Open All"
    if self:IsSelectedReturnRun() then
        actionLabel = "Return Sel"
    elseif self:IsSelectedOpenRun() then
        actionLabel = "Open Sel"
    elseif self:IsAhSoldOnlyRun() then
        actionLabel = "AH Sold"
    end

    if self:IsSelectedReturnRun() then
        local returned = self.stats.returned or 0
        local parts = {
            "returned " .. returned .. " selected mail" .. (returned == 1 and "" or "s"),
        }
        if self.stats.skippedCOD > 0 then
            table.insert(parts, "skipped " .. self.stats.skippedCOD .. " COD")
        end
        local suffix = self.stopReason and (" (" .. self.stopReason .. ")") or ""
        return "Mailbox Summary - " .. actionLabel .. ": " .. table.concat(parts, ", ") .. suffix
    end

    local parts = {
        self.stats.mails .. " mail" .. (self.stats.mails == 1 and "" or "s"),
    }

    local confirmed=self.stats.confirmedMoney or 0
    if confirmed>0 then table.insert(parts,formatMoney(confirmed).." confirmed") end
    if self.stats.money>confirmed then
        table.insert(parts,formatMoney(self.stats.money-confirmed).." wallet-unverified")
    end
    if self.stats.items > 0 then
        table.insert(parts, self.stats.items .. " item" .. (self.stats.items == 1 and "" or "s"))
    end
    if self.stats.codSpent > 0 then
        table.insert(parts, "paid " .. formatMoney(self.stats.codSpent) .. " COD")
    end
    if self.stats.skippedCOD > 0 then
        table.insert(parts, "skipped " .. self.stats.skippedCOD .. " COD")
    end
    if self.stats.skippedGM > 0 then
        table.insert(parts, "skipped " .. self.stats.skippedGM .. " GM")
    end
    if self.stats.skippedByType > 0 then
        table.insert(parts, "filtered " .. self.stats.skippedByType)
    end

    local typeParts = self:BuildTypeSummaryParts()
    for _, part in ipairs(typeParts) do
        table.insert(parts, part)
    end

    local suffix = self.stopReason and (" (" .. self.stopReason .. ")") or ""
    return "Mailbox Summary - " .. actionLabel .. ": " .. table.concat(parts, ", ") .. suffix
end

function module:StartProcessing(options)
    if self.isProcessing then return end
    if commandPending() then
        addon:Print("The mail server is still processing an earlier action. Wait for it to finish before starting again.")
        return
    end

    options = options or {}
    local overrideFilters = options.overrideFilters == true
    local ahSoldOnly = options.ahSoldOnly == true
    local selectedAction = options.selectedAction

    if selectedAction and self:GetSelectedMailCount() == 0 then
        addon:Print("Select at least one mail first.")
        return
    end

    if not selectedAction and not ahSoldOnly and not overrideFilters and not self:GetSettings().takeMoney and not self:GetSettings().takeItems then
        addon:Print("Enable gold or attachment looting first, or Shift-click to override once.")
        return
    end

    local snapshot = self:GetInboxSnapshot()
    local selection = getSelectionModule()
    for _, key in ipairs(snapshot) do if key == "" then addon:Print("Inbox is still loading. Try again."); return end end
    if selectedAction and (not selection or not selection:Validate(snapshot)) then
        self:ClearSelection()
        addon:Print("Inbox changed; select your mail again.")
        return
    end
    self.pausedRun=nil
    self.pending, self.refreshStarted, self.lastRefresh, self.commandWait = nil, nil, nil, 0
    self.idleWait,self.idleCandidate=0,nil
    self.runSnapshot = snapshot
    self.currentRun = {
        overrideFilters = overrideFilters,
        ahSoldOnly = ahSoldOnly,
        selectedAction = selectedAction,
        filterSignature = filterSignature(self:GetSettings()),
    }

    self:ResetStats()
    local overview = self:ScanInboxOverview()
    self.stats.skippedCOD = overview.skippedCOD
    self.stats.skippedGM = overview.skippedGM
    self.stats.skippedByType = overview.skippedByType

    self.isProcessing = true
    self.timer = 0
    processor:Show()
    self:UpdateButtonState()
    self:UpdateVisibleSelections()
    self:UpdateVisibleExpiryIndicators()
end

function module:StopProcessing(reason)
    self.isProcessing = false
    self.timer = 0
    processor:Hide()
    self.stopReason = reason
    local finishedRun = self.currentRun
    if reason=="reserved bag space reached" and not self.pending and finishedRun
        and not finishedRun.ahSoldOnly and not finishedRun.selectedAction then
        self.pausedRun={overrideFilters=finishedRun.overrideFilters,signature=filterSignature(self:GetSettings())}
    else self.pausedRun=nil end
    local summary = self:BuildSummaryMessage()
    self.currentRun = nil
    self.pending, self.runSnapshot, self.refreshStarted, self.lastRefresh = nil, nil, nil, nil
    self.idleWait,self.idleCandidate=0,nil
    self:UpdateButtonState()
    if finishedRun then
        self:ClearSelection()
    end
    self:UpdateVisibleExpiryIndicators()
    self:UpdateVisibleSelections()
    addon:Print(summary)
end

function module:ToggleSetting(key)
    if self.isProcessing then return end
    local settings = self:GetSettings()
    settings[key] = not settings[key]
    self:UpdateButtonState()
end

function module:ToggleMailType(key)
    if self.isProcessing then return end
    local settings = self:GetSettings()
    settings.mailTypes[key] = not settings.mailTypes[key]
    self:UpdateButtonState()
end

function module:AdjustReservedSlots(delta)
    if self.isProcessing then return end
    local settings = self:GetSettings()
    settings.leaveFreeSlots = math.max(0, math.min(40, (settings.leaveFreeSlots or 0) + delta))
    self:UpdateButtonState()
end

function module:EnsureMenu()
    if self.menuFrame then
        return
    end

    self.menuFrame = addon:CreateContextMenu("EasyMailOpenAllMenu")
end

function module:BuildMenuItems(anchor)
    local settings = self:GetSettings()
    return {
        {
            text = "EasyMail Filters",
            isTitle = true,
        },
        {
            text = "Take Gold",
            checked = settings.takeMoney,
            keepShownOnClick = true,
            func = function()
                module:ToggleSetting("takeMoney")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "Take Attachments",
            checked = settings.takeItems,
            keepShownOnClick = true,
            func = function()
                module:ToggleSetting("takeItems")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "Allow COD",
            checked = settings.allowCOD,
            keepShownOnClick = true,
            func = function()
                module:ToggleSetting("allowCOD")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "Skip GM Mail",
            checked = settings.skipGM,
            keepShownOnClick = true,
            func = function()
                module:ToggleSetting("skipGM")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "Stop On Bags Full",
            checked = settings.stopOnBagsFull,
            keepShownOnClick = true,
            func = function()
                module:ToggleSetting("stopOnBagsFull")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "Leave Free Slots: " .. (settings.leaveFreeSlots or 0),
            isTitle = true,
        },
        {
            text = "Reserve One More Slot",
            keepShownOnClick = true,
            func = function()
                module:AdjustReservedSlots(1)
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "Reserve One Less Slot",
            keepShownOnClick = true,
            func = function()
                module:AdjustReservedSlots(-1)
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "Mail Types",
            isTitle = true,
        },
        {
            text = "Non-AH Mail",
            checked = settings.mailTypes.nonAH,
            keepShownOnClick = true,
            func = function()
                module:ToggleMailType("nonAH")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "AH Sold",
            checked = settings.mailTypes.ahSold,
            keepShownOnClick = true,
            func = function()
                module:ToggleMailType("ahSold")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "AH Cancelled",
            checked = settings.mailTypes.ahCancelled,
            keepShownOnClick = true,
            func = function()
                module:ToggleMailType("ahCancelled")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "AH Won",
            checked = settings.mailTypes.ahWon,
            keepShownOnClick = true,
            func = function()
                module:ToggleMailType("ahWon")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "AH Expired",
            checked = settings.mailTypes.ahExpired,
            keepShownOnClick = true,
            func = function()
                module:ToggleMailType("ahExpired")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "AH Outbid",
            checked = settings.mailTypes.ahOutbid,
            keepShownOnClick = true,
            func = function()
                module:ToggleMailType("ahOutbid")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
        {
            text = "Other AH Mail",
            checked = settings.mailTypes.ahOther,
            keepShownOnClick = true,
            func = function()
                module:ToggleMailType("ahOther")
                addon:PopulateContextMenu(module.menuFrame, anchor, module:BuildMenuItems(anchor))
            end,
        },
    }
end

function module:ToggleMenu(anchor)
    self:EnsureMenu()
    addon:ToggleContextMenu(self.menuFrame, anchor, self:BuildMenuItems(anchor))
end

function module:TakeAllFromOpenMail()
    if self.isProcessing or not OpenMailFrame or not OpenMailFrame:IsShown() then return end
    local index = InboxFrame and InboxFrame.openMailID
    if not index or index < 1 or index > getInboxCount() then return end
    local info = getMailInfo(index)
    if not info then return end
    if info.codAmount > 0 then
        addon:Print("Open COD attachments manually to confirm payment.")
        return
    end
    if info.isGM then
        addon:Print("Open GM mail attachments manually.")
        return
    end
    if C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending() then return end
    if info.money > 0 or info.hasItem then AutoLootMailItem(index) end
end

function module:GetOpenMailText()
    if self.isProcessing or not OpenMailFrame or not OpenMailFrame:IsShown() or not GetInboxText then return nil end
    local index = InboxFrame and InboxFrame.openMailID
    if not index or index < 1 or index > getInboxCount() then return nil end
    local info = getMailInfo(index)
    if not info then return nil end
    local body = GetInboxText(index)
    if not addon.compat.IsPublicValue(body) then return nil end
    return { subject=info.subject or "", sender=info.sender or "", body=body or "" }
end

function module:CopyOpenMailText()
    local mail = self:GetOpenMailText()
    if not mail then return end
    addon:ShowCopyDialog("EasyMail - Mail Text", "From: "..mail.sender.."\nSubject: "..mail.subject.."\n\n"..mail.body)
end

local function composeIsEmpty()
    for _, field in pairs({SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox}) do
        if field:GetText() and field:GetText() ~= "" then return false end
    end
    for _, field in pairs({SendMailMoneyGold, SendMailMoneySilver, SendMailMoneyCopper}) do
        if (tonumber(field:GetText()) or 0) > 0 then return false end
    end
    for slot = 1, ATTACHMENTS_MAX_SEND or 12 do
        if GetSendMailItem and GetSendMailItem(slot) then return false end
    end
    local queue = addon.modules.MassSend
    return not queue or (queue:GetQueueCount()==0 and not queue:IsActive())
end

function module:ForwardOpenMailText()
    local mail = self:GetOpenMailText()
    if not mail then return end
    if not composeIsEmpty() then addon:Print("Finish or clear your existing draft first."); return end
    if not MailFrameTab2 or not MailFrameTab2.Click or not SendMailSubjectEditBox or not SendMailBodyEditBox then
        addon:Print("Forward draft unavailable here; use Copy Text."); return
    end
    MailFrameTab2:Click()
    if not SendMailFrame or not SendMailFrame:IsShown() or not composeIsEmpty() then
        addon:Print("Could not safely open a blank send draft."); return
    end
    local send = addon.modules.SendTools
    if send then send.subjectEditedByUser = true; send.lastAutoSubject = nil end
    SendMailSubjectEditBox:SetText("Fwd: "..mail.subject)
    SendMailBodyEditBox:SetText("From: "..mail.sender.."\n\n"..mail.body)
    if SendMailNameEditBox then SendMailNameEditBox:SetFocus() end
    addon:Print("Forward draft created (text only). Choose a recipient and send manually.")
end

function module:EnsureOpenMailTools()
    if self.takeAllButton or not OpenMailFrame then return end
    local button = addon:CreateButton(OpenMailFrame, "Take All", 78, 22,
        "BOTTOMLEFT", OpenMailFrame, "BOTTOMLEFT", 8, 4)
    button:SetScript("OnClick", function() module:TakeAllFromOpenMail() end)
    local function layout()
        button:ClearAllPoints()
        if addon:GetElvUISkins() and OpenMailReplyButton then
            button:SetPoint("RIGHT", OpenMailReplyButton, "LEFT", -3, 0)
        else
            button:SetPoint("BOTTOMLEFT", OpenMailFrame, "BOTTOMLEFT", 8, 4)
        end
    end
    button:HookScript("OnShow", layout)
    layout()
    local textButton = addon:CreateButton(OpenMailFrame, "Text", 48, 22,
        "TOPRIGHT", OpenMailFrame, "TOPRIGHT", -8, -28)
    textButton:SetScript("OnClick", function()
        if not module.textMenu then module.textMenu=addon:CreateContextMenu("EasyMailTextMenu") end
        addon:ToggleContextMenu(module.textMenu, textButton, {
            {text="Copy mail text",func=function() module:CopyOpenMailText() end},
            {text="Forward text to a new draft",func=function() module:ForwardOpenMailText() end},
        })
    end)
    self.textButton = textButton
    self.takeAllButton = button
end

-- All supported mailbox layouts use the native footer for page navigation.
-- Keep bulk actions in the header and selection actions between page controls.
-- The old fixed 102px offset crosses mail rows on unskinned Retail clients.
-- All controls remain children of InboxFrame; never move the native panel.
function module:LayoutButtons()
    if not self.button or not InboxFrame then return end

    local frame = MailFrame or InboxFrame
    self.inlineLayout = true
    for _, button in ipairs({ self.button, self.ahSoldButton, self.openSelectedButton,
        self.returnSelectedButton, self.menuButton, self.selectAllButton }) do
        button:ClearAllPoints()
    end
    -- EllesmereUI's Mail skin starts its row border higher than Blizzard's.
    -- Move only our header group, and only while that skin is enabled.
    local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    local euiMailSkin = isLoaded and isLoaded("EllesmereUIBlizzardSkin")
        and type(EllesmereUIDB) == "table" and EllesmereUIDB.reskinMail ~= false
        and not addon:GetElvUISkins()
    local headerY = euiMailSkin and -26 or -38
    self.menuButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, headerY)
    self.selectAllButton:SetPoint("RIGHT", self.menuButton, "LEFT", -5, 0)
    self.ahSoldButton:SetWidth(64)
    self.ahSoldButton:SetPoint("RIGHT", self.selectAllButton, "LEFT", -4, 0)
    self.button:SetWidth(70)
    self.button:SetPoint("RIGHT", self.ahSoldButton, "LEFT", -4, 0)
    -- Occupy only the central 154px, at the same height as native navigation.
    self.openSelectedButton:SetPoint("RIGHT", frame, "BOTTOM", -4, 27)
    self.returnSelectedButton:SetPoint("LEFT", frame, "BOTTOM", 4, 27)
    if self.status then
        self.status:ClearAllPoints()
        self.status:SetWidth(84)
        self.status:SetJustifyH("RIGHT")
        self.status:SetWordWrap(false)
        self.status:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -32, -8)
    end
end

function module:EnsureUi()
    self:EnsureOpenMailTools()
    if self.isUiReady or not InboxFrame then
        return
    end

    self:HideBlizzardButton()

    local buttonAnchor = InboxFrame

    local button = addon:CreateButton(buttonAnchor, self.defaultButtonText, 70, 22, "TOP", buttonAnchor, "TOP", 0, -38)
    button:ClearAllPoints()
    button:SetPoint("TOP", buttonAnchor, "TOP", 0, -38)

    local ahSoldButton = addon:CreateButton(buttonAnchor, "AH Sold", 64, 22, "TOP", buttonAnchor, "TOP", 0, -38)
    ahSoldButton:ClearAllPoints()
    ahSoldButton:SetPoint("LEFT", button, "RIGHT", 8, 0)
    ahSoldButton:SetScript("OnClick", function()
        module:HandleAhSoldButtonClick()
    end)
    ahSoldButton:SetScript("OnEnter", function(selfButton)
        GameTooltip:SetOwner(selfButton, "ANCHOR_TOP")
        GameTooltip:AddLine("EasyMail")
        GameTooltip:AddLine("Open only sold Auction House mail.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    ahSoldButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local openSelectedButton = addon:CreateButton(buttonAnchor, "Open Sel", 68, 22, "RIGHT", buttonAnchor, "BOTTOM", -4, 27)
    openSelectedButton:ClearAllPoints()
    openSelectedButton:SetPoint("RIGHT", buttonAnchor, "BOTTOM", -4, 27)
    openSelectedButton:SetScript("OnClick", function()
        module:HandleOpenSelectedClick()
    end)
    openSelectedButton:SetScript("OnEnter", function(selfButton)
        GameTooltip:SetOwner(selfButton, "ANCHOR_TOP")
        GameTooltip:AddLine("EasyMail Select")
        GameTooltip:AddLine("Open the mails you selected with the row checkboxes.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    openSelectedButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local returnSelectedButton = addon:CreateButton(buttonAnchor, "Return Sel", 78, 22, "LEFT", buttonAnchor, "BOTTOM", 4, 27)
    returnSelectedButton:ClearAllPoints()
    returnSelectedButton:SetPoint("LEFT", buttonAnchor, "BOTTOM", 4, 27)
    returnSelectedButton:SetScript("OnClick", function()
        module:HandleReturnSelectedClick()
    end)
    returnSelectedButton:SetScript("OnEnter", function(selfButton)
        GameTooltip:SetOwner(selfButton, "ANCHOR_TOP")
        GameTooltip:AddLine("EasyMail Select")
        GameTooltip:AddLine("Return the mails you selected with the row checkboxes.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    returnSelectedButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local menuButton = addon:CreateButton(InboxFrame, "EM", 28, 22, "TOPRIGHT", InboxFrame, "TOPRIGHT", -68, -30)
    menuButton:ClearAllPoints()
    menuButton:SetPoint("TOPRIGHT", InboxFrame, "TOPRIGHT", -68, -30)
    menuButton:SetScript("OnClick", function()
        local ux = addon.modules.UserExperience
        if ux then ux:ShowSettings("Inbox") else module:ToggleMenu(menuButton) end
    end)
    menuButton:SetScript("OnEnter", function(selfButton)
        GameTooltip:SetOwner(selfButton, "ANCHOR_TOP")
        GameTooltip:AddLine("EasyMail Filters")
        GameTooltip:AddLine("Open or close the Open All filter menu.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    menuButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local selectAllButton = addon:CreateButton(InboxFrame, "Select All", 76, 20, "RIGHT", menuButton, "LEFT", -5, 0)
    selectAllButton:SetScript("OnClick", function()
        local selection = getSelectionModule()
        if selection then selection:SelectAll() end
    end)
    local status = buttonAnchor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetText("")
    self.selectAllButton = selectAllButton
    self.status = status
    self.button = button
    self.openSelectedButton = openSelectedButton
    self.returnSelectedButton = returnSelectedButton
    self.ahSoldButton = ahSoldButton
    self.menuButton = menuButton
    self:LayoutButtons()
    self:ApplyButtonScripts(button)
    self.isUiReady = true
    self:UpdateButtonState()
    self:UpdateVisibleExpiryIndicators()
    self:UpdateVisibleSelections()

    if not inboxRowHooksApplied then
        local perPage = INBOXITEMS_TO_DISPLAY or 7
        for index = 1, perPage do
            local _, rowButton = getDisplayMailFrames(index)
            if rowButton then
                rowButton:HookScript("OnClick", function(selfButton)
                    module:HandleInboxRowClick(selfButton)
                end)
            end
        end
        inboxRowHooksApplied = true
    end

    InboxFrame:HookScript("OnShow", function()
        module:RefreshInboxPage(true)
        module:LayoutButtons()
        module:HideBlizzardButton()
        CheckInbox()
        module:UpdateButtonState()
        module:UpdateVisibleExpiryIndicators()
        module:UpdateVisibleSelections()
    end)

    InboxFrame:HookScript("OnHide", function()
        if module.isProcessing then module:StopProcessing("inbox closed") end
    end)
    self:HookPageNavigation()
end

function module:HookPageNavigation()
    local function refreshRows()
        C_Timer.After(0, function()
            module:UpdateVisibleExpiryIndicators()
            module:UpdateVisibleSelections()
        end)
    end
    local function hook(button, method)
        if not button then return end
        if type(button[method]) == "function" then
            -- Both mouse and controller navigation call these methods in Forever.
            hooksecurefunc(button, method, refreshRows)
        else
            button:HookScript("OnClick", refreshRows)
        end
    end
    hook(InboxFrame.PrevPageButton or InboxPrevPageButton, "PrevPage")
    hook(InboxFrame.NextPageButton or InboxNextPageButton, "NextPage")
end

function module:OnInitialize()
    self:EnsureMenu()

    processor:Hide()
    processor:SetScript("OnUpdate", function(_, elapsed)
        if not module.isProcessing then
            return
        end

        module.timer = module.timer + elapsed
        if module.timer < module.interval then
            return
        end

        local elapsed = module.timer
        module.timer = 0
        module:RunProcessingStep(elapsed)
    end)

    processor:RegisterEvent("MAIL_INBOX_UPDATE")
    processor:RegisterEvent("MAIL_CLOSED")
    processor:RegisterEvent("MAIL_SHOW")
    processor:RegisterEvent("UI_ERROR_MESSAGE")
    processor:SetScript("OnEvent", function(_, event, arg1, arg2)
        if event == "MAIL_INBOX_UPDATE" then
            module:RefreshInboxPage(false)
            module:UpdateButtonState()
            module:UpdateVisibleExpiryIndicators()
            module:UpdateVisibleSelections()
            if not module.isProcessing then
                local selection = getSelectionModule()
                if selection and selection:GetSelectedMailCount() > 0 and not selection:Validate(module:GetInboxSnapshot()) then
                    module:ClearSelection()
                    addon:Print("Inbox changed; selection cleared for safety.")
                end
            end
        elseif event == "MAIL_SHOW" then
            module.pausedRun=nil
            module:ClearSelection()
            module:RefreshInboxPage(true)
            module:EnsureUi()
            module:HideBlizzardButton()
            CheckInbox()
            module:UpdateButtonState()
            module:UpdateVisibleExpiryIndicators()
            module:UpdateVisibleSelections()
        elseif event == "MAIL_CLOSED" then
            module.pausedRun=nil
            if module.isProcessing then module:StopProcessing("mailbox closed") end
            module:ClearSelection()
        elseif event == "UI_ERROR_MESSAGE" and module.isProcessing then
            -- This event is global and can carry restricted combat errors too.
            if not addon.compat.IsPublicValue(arg1) or not addon.compat.IsPublicValue(arg2) then
                return
            end
            local message = arg2 or arg1
            local pending = module.pending
            -- These events are global. A bag or COD error is relevant only
            -- while receiving an attachment, never while AH Sold takes gold.
            if pending and pending.action == "items" and message then
                if message == ERR_INV_FULL or message == ERR_ITEM_MAX_COUNT or message == ERR_ITEM_MAX_COUNT_SOCKETED then
                    if module:GetSettings().stopOnBagsFull then
                        module:StopProcessing("bags full")
                    end
                elseif message == ERR_NOT_ENOUGH_MONEY and pending.info.codAmount > 0 then
                    module:StopProcessing("not enough money for COD")
                end
            end
        end
    end)
end

addon:RegisterModule("OpenAll", module)











































