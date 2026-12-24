local addon = EasyMail
local module = {}

module.queue = {}
module.state = nil
module.viewer = nil
module.closeHooksApplied = false
module.sendAttemptToken = 0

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

-- Bag data can be missing or locked while the client is updating a slot. Only
-- act on readable, unlocked data; unavailable data is not proof of a change.
local function getQueueSlot(bag, slot)
    local link = getContainerItemLinkCompat(bag, slot)
    local info = getContainerItemInfoCompat(bag, slot)
    local isPublic = addon.compat.IsPublicValue
    if not isPublic(link) or not isPublic(info) or type(link) ~= "string" or link == "" or type(info) ~= "table" then
        return nil
    end
    if not isPublic(info.isLocked) or info.isLocked then
        return nil
    end
    if not isPublic(info.stackCount) or type(info.stackCount) ~= "number" or info.stackCount <= 0 then
        return nil
    end
    return link, info.stackCount
end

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

local function getOutgoingMoneyAmount()
    local gold = tonumber(SendMailMoneyGold and SendMailMoneyGold:GetText() or "") or 0
    local silver = tonumber(SendMailMoneySilver and SendMailMoneySilver:GetText() or "") or 0
    local copper = tonumber(SendMailMoneyCopper and SendMailMoneyCopper:GetText() or "") or 0
    return (gold * 10000) + (silver * 100) + copper
end

local function getCurrentRecipient()
    return addon:NormalizeRecipient(SendMailNameEditBox and SendMailNameEditBox:GetText())
end

local function getCurrentSubject()
    return SendMailSubjectEditBox and (SendMailSubjectEditBox:GetText() or "") or ""
end

local function getCurrentBody()
    return SendMailBodyEditBox and (SendMailBodyEditBox:GetText() or "") or ""
end

local function getViewerPositionSettings()
    local settings = addon.GetSendToolsSettings and addon:GetSendToolsSettings() or nil
    settings.queueViewerPosition = settings.queueViewerPosition or {
        point = "CENTER",
        relativePoint = "CENTER",
        x = 0,
        y = 0,
    }
    return settings.queueViewerPosition
end

local function setComposeFields(recipient, subject, body)
    if SendMailNameEditBox then
        SendMailNameEditBox:SetText(recipient or "")
    end
    if SendMailSubjectEditBox then
        SendMailSubjectEditBox:SetText(subject or "")
    end
    if SendMailBodyEditBox then
        SendMailBodyEditBox:SetText(body or "")
    end
end

local function attachContainerItem(bag, slot)
    if bag == nil or slot == nil or not SendMailFrame or not SendMailFrame:IsShown() then
        return false
    end

    if CursorHasItem() then
        return false
    end

    if C_Container and C_Container.PickupContainerItem then
        C_Container.PickupContainerItem(bag, slot)
    else
        PickupContainerItem(bag, slot)
    end

    if not CursorHasItem() then
        return false
    end

    ClickSendMailItemButton()
    return true
end

function module:GetQueueCount()
    return #self.queue
end

function module:ApplyViewerPosition()
    if not self.viewer then
        return
    end

    local position = getViewerPositionSettings()
    self.viewer:ClearAllPoints()
    self.viewer:SetPoint(
        position.point or "CENTER",
        UIParent,
        position.relativePoint or position.point or "CENTER",
        tonumber(position.x) or 0,
        tonumber(position.y) or 0
    )
end

function module:SaveViewerPosition()
    if not self.viewer then
        return
    end

    local point, _, relativePoint, x, y = self.viewer:GetPoint(1)
    if not point then
        return
    end

    local position = getViewerPositionSettings()
    position.point = point
    position.relativePoint = relativePoint or point
    position.x = math.floor((x or 0) + 0.5)
    position.y = math.floor((y or 0) + 0.5)
end

function module:EnsureCloseHooks()
    if self.closeHooksApplied then
        return
    end

    local hooked = false
    local function hookFrame(frame)
        if not frame or not frame.HookScript then
            return
        end

        frame:HookScript("OnHide", function()
            module:HandleMailClosed()
        end)
        hooked = true
    end

    hookFrame(MailFrame)
    hookFrame(SendMailFrame)
    hookFrame(InboxFrame)

    if hooked then
        self.closeHooksApplied = true
    end
end

function module:EnsureQueueViewer()
    if self.viewer then
        return
    end

    local frame = CreateFrame("Frame", "EasyMailMassSendQueueViewer", UIParent, addon.compat.backdropTemplate)
    frame:SetSize(440, 325)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(selfFrame)
        selfFrame:StopMovingOrSizing()
        module:SaveViewerPosition()
    end)
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 12,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    frame:SetBackdropColor(0.05, 0.05, 0.05, 0.98)
    frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    frame:Hide()

    frame.title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -14)
    frame.title:SetText("EasyMail Mass Send Queue")

    frame.count = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    frame.count:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -50, -18)
    frame.count:SetText("")

    local closeButton = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)

    local scrollFrame = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -64)
    scrollFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -34, 67)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(332, 1)
    scrollFrame:SetScrollChild(content)

    local clearButton = addon:CreateButton(frame, "Clear Queue", 96, 22, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -22, 16)
    clearButton:SetScript("OnClick", function()
        module:ClearQueue()
    end)

    frame.recipient = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    frame.recipient:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -38)
    frame.recipient:SetWidth(400)
    frame.recipient:SetJustifyH("LEFT")
    local startButton = addon:CreateButton(frame, "Send Queue", 98, 22, "BOTTOMRIGHT", clearButton, "BOTTOMLEFT", -6, 0)
    startButton:SetScript("OnClick", function()
        if module:IsActive() then module:Finish("Mass Send stopped; the current mail may still finish.")
        else module:ConfirmStart() end
    end)
    frame.startButton = startButton

    frame.summary = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    frame.summary:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 48)
    frame.summary:SetJustifyH("LEFT")
    frame.summary:SetText("")

    frame.scrollFrame = scrollFrame
    frame.content = content
    frame.clearButton = clearButton
    frame.rows = {}
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.25 then return end
        elapsed = 0
        module:UpdateViewerStatus()
    end)
    self.viewer = frame
    self:ApplyViewerPosition()
end

function module:UpdateViewerStatus()
    if not self.viewer then return end
    local recipient = self.state and self.state.recipient or getCurrentRecipient()
    self.viewer.recipient:SetText("To: " .. (recipient or "(enter recipient first)"))
    local active = self:IsActive()
    self.viewer.startButton:SetText(active and "Stop" or "Send Queue")
    self.viewer.startButton:SetEnabled(active or (recipient ~= nil and self:GetQueueCount() > 0))
    self.viewer.clearButton:SetEnabled(not active and self:GetQueueCount() > 0)
    if active then
        self.viewer.summary:SetText("Sending to confirmed recipient | "..self:GetQueueCount().." queued")
    end
end

function module:RefreshQueueViewer()
    if not self.viewer then
        return
    end

    local queueCount = self:GetQueueCount()
    local rowHeight = 22
    local contentWidth = 320
    local attachmentsPerMail = ATTACHMENTS_MAX_SEND or 12
    local mailsNeeded = queueCount > 0 and math.ceil(queueCount / attachmentsPerMail) or 0

    self.viewer.count:SetText(queueCount .. " item" .. (queueCount == 1 and "" or "s"))
    if queueCount > 0 then
        self.viewer.summary:SetText(queueCount .. " queued | " .. mailsNeeded .. " mail" .. (mailsNeeded == 1 and "" or "s") .. " needed")
    else
        self.viewer.summary:SetText("Queue empty")
    end

    local visibleRows = math.max(queueCount, 1)
    self.viewer.content:SetHeight(visibleRows * rowHeight)

    for index = 1, visibleRows do
        local row = self.viewer.rows[index]
        if not row then
            row = CreateFrame("Frame", nil, self.viewer.content)
            row:SetSize(contentWidth, rowHeight)
            row:EnableMouse(true)
            row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            row.text:SetPoint("LEFT", row, "LEFT", 0, 0)
            row.text:SetJustifyH("LEFT")
            row.text:SetWidth(contentWidth - 34)
            row:SetScript("OnEnter", function(selfRow)
                if not selfRow.itemLink then
                    return
                end
                GameTooltip:SetOwner(selfRow, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(selfRow.itemLink)
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function()
                GameTooltip:Hide()
            end)

            row.removeButton = CreateFrame("Button", nil, row, addon.compat.backdropTemplate)
            row.removeButton:SetSize(16, 16)
            row.removeButton:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            row.removeButton:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = false,
                edgeSize = 10,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            row.removeButton:SetBackdropColor(0.18, 0.02, 0.02, 0.95)
            row.removeButton:SetBackdropBorderColor(0.8, 0.12, 0.12, 1)
            row.removeButton.label = row.removeButton:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
            row.removeButton.label:SetPoint("CENTER", row.removeButton, "CENTER", 0, -1)
            row.removeButton.label:SetText("X")
            row.removeButton.label:SetTextColor(1, 0.35, 0.35)
            row.removeButton:SetScript("OnEnter", function(selfButton)
                GameTooltip:SetOwner(selfButton, "ANCHOR_LEFT")
                GameTooltip:AddLine("Remove from queue")
                GameTooltip:Show()
            end)
            row.removeButton:SetScript("OnLeave", function()
                GameTooltip:Hide()
            end)
            self.viewer.rows[index] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.viewer.content, "TOPLEFT", 4, -((index - 1) * rowHeight))

        if queueCount == 0 then
            row.itemLink = nil
            row.text:SetText("Queue is empty.")
            row.removeButton:Hide()
        else
            local entry = self.queue[index]
            local itemText = entry.itemLink or ("Bag " .. tostring(entry.bag) .. ", Slot " .. tostring(entry.slot))
            row.itemLink = entry.itemLink
            row.text:SetText(index .. ". " .. itemText)
            row.removeButton:Show()
            row.removeButton:SetScript("OnClick", function()
                if module:IsActive() then return end
                table.remove(module.queue, index)
                module:RefreshQueueViewer()
            end)
        end

        row:Show()
    end

    for index = visibleRows + 1, #self.viewer.rows do
        self.viewer.rows[index]:Hide()
    end

    self:UpdateViewerStatus()
    self.viewer.scrollFrame:SetVerticalScroll(0)
end

function module:ShowQueueViewer()
    self:EnsureCloseHooks()
    self:EnsureQueueViewer()
    self:ApplyViewerPosition()
    self:RefreshQueueViewer()
    self.viewer:Show()
end

function module:ToggleQueueViewer()
    self:EnsureQueueViewer()
    if self.viewer:IsShown() then
        self.viewer:Hide()
    else
        self:RefreshQueueViewer()
        self.viewer:Show()
    end
end

function module:IsActive()
    return self.state ~= nil
end

function module:ClearQueue(keepState)
    self.queue = {}
    if not keepState then
        self.state = nil
    end
    self:RefreshQueueViewer()
end

function module:IsItemQueued(bag, slot)
    local key = getQueueKey(bag, slot)
    for _, entry in ipairs(self.queue) do
        if entry.key == key then
            return true
        end
    end
    return false
end

function module:QueueItem(bag, slot)
    if self:IsActive() or bag == nil or slot == nil or self:IsItemQueued(bag, slot) then
        return false
    end

    local itemLink, stackCount = getQueueSlot(bag, slot)
    if not itemLink then
        return false
    end

    table.insert(self.queue, {
        bag = bag,
        slot = slot,
        key = getQueueKey(bag, slot),
        itemLink = itemLink,
        stackCount = stackCount,
    })
    self:RefreshQueueViewer()
    return true
end

function module:AttachQueuedItems()
    local usedSlots, maxSlots = getUsedAttachmentSlots()
    local freeSlots = math.max(0, maxSlots - usedSlots)
    local attached = 0
    local changed = 0
    local index = 1

    while freeSlots > 0 and index <= #self.queue do
        local entry = self.queue[index]
        local currentLink, currentCount = getQueueSlot(entry.bag, entry.slot)

        if not currentLink then
            -- Keep temporarily locked/unavailable slots for a later attempt.
            index = index + 1
        elseif currentLink ~= entry.itemLink or currentCount ~= entry.stackCount then
            -- Never send the replacement or a differently sized stack by mistake.
            table.remove(self.queue, index)
            changed = changed + 1
            self:RefreshQueueViewer()
        elseif attachContainerItem(entry.bag, entry.slot) then
            table.remove(self.queue, index)
            attached = attached + 1
            freeSlots = freeSlots - 1
            self:RefreshQueueViewer()
        else
            index = index + 1
        end
    end

    if changed > 0 then
        addon:Print("Mass Send removed " .. changed .. " queued stack(s) because the item or stack size in the original slot changed. Re-queue the intended items.")
    end
    return attached
end

function module:Finish(message)
    local sentItems = self.state and self.state.itemsSent or 0
    local sentMails = self.state and self.state.sends or 0
    local queuedLeft = self:GetQueueCount()

    self.sendAttemptToken = self.sendAttemptToken + 1
    self.state = nil
    self:RefreshQueueViewer()

    if message then
        addon:Print(message)
        return
    end

    if sentMails > 0 or sentItems > 0 then
        addon:Print("Mass Send complete: sent " .. sentItems .. " item" .. (sentItems == 1 and "" or "s") .. " across " .. sentMails .. " mail" .. (sentMails == 1 and "" or "s") .. ".")
    elseif queuedLeft > 0 then
        addon:Print("Mass Send stopped with " .. queuedLeft .. " queued item" .. (queuedLeft == 1 and "" or "s") .. " left.")
    end
end

function module:FinishNoAttachableItems(message)
    local remaining = self:GetQueueCount()
    if remaining > 0 then
        message = message .. " " .. remaining .. " queued stack(s) retained. Check locked or unavailable items and free attachment slots. Remove entries you no longer want to send, then click Start Mass Send again."
    end
    self:Finish(message)
end

function module:CaptureState()
    local recipient = getCurrentRecipient()
    if not recipient then
        return nil
    end

    return {
        recipient = recipient,
        subject = getCurrentSubject(),
        body = getCurrentBody(),
        sends = 0,
        itemsSent = 0,
        awaitingResult = false,
    }
end

function module:BeginAwaitingSendResult()
    if not self.state then
        return
    end

    self.sendAttemptToken = (self.sendAttemptToken or 0) + 1
    local token = self.sendAttemptToken

    self.state.awaitingResult = true
    self.state.lastSendAttemptAt = GetTime()

    C_Timer.After(15, function()
        if not module.state or not module.state.awaitingResult or module.sendAttemptToken ~= token then
            return
        end

        module.state.awaitingResult = false
        module:Finish("Mass Send paused because the game never confirmed the last mail. This can happen with Blizzard mail throttling; click Start Mass Send again to continue.")
    end)
end

function module:PerformSend(recipient, subject, body)
    if not self.state then
        return
    end

    self:BeginAwaitingSendResult()
    self:UpdateViewerStatus()
    SendMail(recipient, subject or "", body or "")
end

function module:ArmFromCurrentMail()
    if self:GetQueueCount() == 0 or self.state then
        return
    end

    if getOutgoingMoneyAmount() > 0 then
        addon:Print("Mass Send queue is paused because outgoing gold is set.")
        return
    end

    local state = self:CaptureState()
    local attachedCount = select(1, getUsedAttachmentSlots())
    if state and attachedCount > 0 then
        self.state = state
        self.state.itemsSent = attachedCount
        self.state.sends = 1
        self:BeginAwaitingSendResult()
        self:UpdateViewerStatus()
    end
end

-- Only UI actions open a confirmation. StartFromQueue remains the internal
-- execution entry point, called once the exact current draft is confirmed.
function module:QueueSignature()
    local parts = {}
    for _, entry in ipairs(self.queue) do
        table.insert(parts, entry.key .. ":" .. #entry.itemLink .. ":" .. entry.itemLink .. ":" .. entry.stackCount)
    end
    for slot = 1, ATTACHMENTS_MAX_SEND or 12 do
        local name, itemID, _, count = GetSendMailItem(slot)
        if name then
            local link = GetSendMailItemLink and GetSendMailItemLink(slot) or itemID or name
            table.insert(parts, "attached:"..slot..":"..tostring(link)..":"..tostring(count))
        end
    end
    return table.concat(parts, "|")
end

function module:ConfirmStart()
    if self:IsActive() or self:GetQueueCount() == 0 then return end
    if C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending() then
        addon:Print("Wait for the current mail command to finish."); return
    end
    local state = self:CaptureState()
    if not state then addon:Print("Enter a recipient first."); return end
    local signature = self:QueueSignature()
    StaticPopupDialogs["EASYMAIL_CONFIRM_SEND_QUEUE"] = {
        text="Send %d queued stack(s), plus any already attached items, to %s?",
        button1=YES, button2=CANCEL, timeout=0, whileDead=true, hideOnEscape=true,
        OnAccept=function(popup)
            local data, current = popup.data, module:CaptureState()
            if not data or not current or module:IsActive() or not SendMailFrame or not SendMailFrame:IsShown()
                or current.recipient ~= data.state.recipient or current.subject ~= data.state.subject
                or current.body ~= data.state.body or module:QueueSignature() ~= data.signature then
                addon:Print("Mail draft or queue changed; review and confirm again.")
                return
            end
            module:StartFromQueue()
        end,
    }
    StaticPopup_Show("EASYMAIL_CONFIRM_SEND_QUEUE", self:GetQueueCount(), state.recipient, {state=state, signature=signature})
end

function module:StartFromQueue()
    if self:IsActive() or self:GetQueueCount() == 0 or not SendMailFrame or not SendMailFrame:IsShown() then
        return
    end
    if C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending() then
        addon:Print("Wait for the current mail command to finish."); return
    end

    if getOutgoingMoneyAmount() > 0 then
        addon:Print("Mass Send does not support outgoing gold. Clear the money fields first.")
        return
    end

    local state = self:CaptureState()
    if not state then
        addon:Print("Enter a recipient before starting Mass Send.")
        return
    end

    self.state = state
    local previousAttachments = select(1, getUsedAttachmentSlots())
    local attached = self:AttachQueuedItems()
    if attached <= 0 and previousAttachments <= 0 then
        self:FinishNoAttachableItems("Mass Send could not prepare the first mail.")
        return
    end

    self.state.itemsSent = attached + previousAttachments
    self.state.sends = 1
    addon:Print("Mass Send armed for " .. state.recipient .. " with " .. self:GetQueueCount() .. " queued item" .. (self:GetQueueCount() == 1 and "" or "s") .. " remaining.")
    self:PerformSend(state.recipient, state.subject, state.body)
end

function module:ContinueAfterSuccess()
    if not self.state or not self.state.awaitingResult then
        return
    end

    self.state.awaitingResult = false

    addon:AddRecentRecipient(self.state.recipient)
    addon:SetLastMailedRecipient(self.state.recipient)

    if not SendMailFrame or not SendMailFrame:IsShown() then
        self:Finish("Mass Send stopped because the mail window was closed.")
        return
    end

    if self:GetQueueCount() == 0 then
        self:Finish()
        return
    end

    local recipient = getCurrentRecipient()
    local subject, body = getCurrentSubject(), getCurrentBody()
    if (recipient and recipient ~= "" and recipient ~= self.state.recipient)
        or (subject ~= "" and subject ~= self.state.subject)
        or (body ~= "" and body ~= self.state.body)
        or getOutgoingMoneyAmount() > 0 or select(1, getUsedAttachmentSlots()) > 0 then
        self:Finish("Mass Send paused because the outgoing draft changed. Review the recipient and queue before continuing.")
        return
    end
    setComposeFields(self.state.recipient, self.state.subject, self.state.body)

    local attached = self:AttachQueuedItems()
    if attached <= 0 then
        self:FinishNoAttachableItems("Mass Send paused because no queued items could be attached.")
        return
    end

    self.state.itemsSent = (self.state.itemsSent or 0) + attached
    self.state.sends = (self.state.sends or 0) + 1
    self:PerformSend(self.state.recipient, self.state.subject, self.state.body)
end

function module:HandleSendFailed()
    if self.state then
        self.state.awaitingResult = false
        self:Finish("Mass Send stopped after a send failure.")
    end
end

function module:HandleMailClosed()
    self:ClearQueue(true)
    if self.viewer then
        self.viewer:Hide()
    end

    if self.state then
        self:Finish("Mass Send stopped because the mail window was closed.")
        return
    end
end

function module:OnInitialize()
    self:EnsureCloseHooks()
end

addon:RegisterModule("MassSend", module)
