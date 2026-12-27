local addon = EasyMail
local module = {}

module.selection = {}
module.anchor = nil

local function getOpenAllModule()
    return addon.modules and addon.modules.OpenAll or nil
end

local function getInboxCount()
    return GetInboxNumItems() or 0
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

function module:GetSelectedMailCount()
    local count = 0
    for mailIndex, isSelected in pairs(self.selection) do
        if isSelected and mailIndex <= getInboxCount() then
            count = count + 1
        end
    end
    return count
end

function module:IsMailSelected(mailIndex)
    return self.selection and self.selection[mailIndex] == true
end

function module:NotifyChanged()
    self:UpdateVisibleSelections()
    local openAll = getOpenAllModule()
    if openAll then openAll:UpdateButtonState() end
end

function module:ClearSelection()
    self.selection = {}
    self.anchor = nil
    self.snapshot = nil
    self:NotifyChanged()
end

function module:Validate(snapshot)
    if not self.snapshot then return true end
    if not snapshot or #snapshot ~= #self.snapshot then return false end
    for i, key in ipairs(snapshot) do
        if key ~= self.snapshot[i] then return false end
    end
    return true
end

function module:RefreshSnapshot()
    local openAll = getOpenAllModule()
    if not openAll then return false end
    local snapshot = openAll:GetInboxSnapshot()
    if not self:Validate(snapshot) then
        self:ClearSelection()
        addon:Print("Inbox changed; selection cleared for safety.")
    end
    self.snapshot = snapshot
    return true
end

function module:ToggleSelection(mailIndex, mode)
    local openAll = getOpenAllModule()
    if openAll and openAll.isProcessing then return end
    if not mailIndex or mailIndex < 1 or mailIndex > getInboxCount() then return end
    if not self:RefreshSnapshot() then return end
    local selected = not self.selection[mailIndex]
    if mode == "range" and self.anchor then
        for index = math.min(self.anchor, mailIndex), math.max(self.anchor, mailIndex) do
            self.selection[index] = selected or nil
        end
    elseif mode == "sender" then
        local _, _, sender = GetInboxHeaderInfo(mailIndex)
        if sender and sender ~= "" then
            for index = 1, getInboxCount() do
                local _, _, other = GetInboxHeaderInfo(index)
                if other == sender then self.selection[index] = selected or nil end
            end
        else
            self.selection[mailIndex] = selected or nil
        end
    else
        self.selection[mailIndex] = selected or nil
    end
    self.anchor = mailIndex
    self:NotifyChanged()
end

function module:SelectAll()
    local openAll = getOpenAllModule()
    if openAll and openAll.isProcessing then return end
    if not self:RefreshSnapshot() then return end
    if self:GetSelectedMailCount() == getInboxCount() then
        self:ClearSelection()
        return
    end
    self.selection = {}
    for i = 1, getInboxCount() do self.selection[i] = true end
    self.anchor = nil
    self:NotifyChanged()
end

-- Explicitly select a read-only search result set. Reject any unreadable
-- or changed snapshot; an implicit filter must never affect native indices.
function module:ReplaceSelection(indices,snapshot)
    local openAll=getOpenAllModule()
    if not openAll or openAll.isProcessing or type(indices)~="table"
        or type(snapshot)~="table" or #indices==0 then return false end
    local current=openAll:GetInboxSnapshot()
    if #current~=#snapshot then return false end
    for i,key in ipairs(current) do
        if key=="" or key~=snapshot[i] then return false end
    end
    local chosen={}
    for _,index in ipairs(indices) do
        if type(index)~="number" or index~=math.floor(index)
            or index<1 or index>#current then return false end
        chosen[index]=true
    end
    self.selection=chosen
    self.snapshot=current
    self.anchor=nil
    self:NotifyChanged()
    return true
end

-- Remap only after OpenAll has confirmed the exact expected mailbox change.
function module:ReconcileAction(index, removed, finished, snapshot)
    if removed then
        local shifted = {}
        for i, value in pairs(self.selection) do
            if i ~= index then shifted[i > index and i - 1 or i] = value end
        end
        self.selection = shifted
    elseif finished then
        self.selection[index] = nil
    end
    self.anchor = nil
    self.snapshot = snapshot
end

function module:GetRowCheckbox(displayIndex)
    local itemFrame, rowButton = getDisplayMailFrames(displayIndex)
    local parent = itemFrame or rowButton
    if not parent then
        return nil
    end

    if parent.easyMailSelectCheckbox then
        return parent.easyMailSelectCheckbox
    end

    local checkbox = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    checkbox:SetSize(18, 18)
    checkbox:SetPoint("TOPLEFT", parent, "TOPLEFT", -12, -12)
    checkbox:SetScript("OnClick", function(selfCheckbox)
        if selfCheckbox.mailIndex then
            module:ToggleSelection(selfCheckbox.mailIndex, IsShiftKeyDown() and "range" or IsControlKeyDown() and "sender" or nil)
        end
    end)
    checkbox:SetScript("OnEnter", function(selfCheckbox)
        GameTooltip:SetOwner(selfCheckbox, "ANCHOR_RIGHT")
        GameTooltip:AddLine("EasyMail Select")
        GameTooltip:AddLine("Click: select mail. Shift: range. Ctrl: same sender.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    checkbox:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    parent.easyMailSelectCheckbox = checkbox
    return checkbox
end

function module:UpdateVisibleSelections()
    local perPage = INBOXITEMS_TO_DISPLAY or 7
    local page = InboxFrame and InboxFrame.pageNum or 1

    for displayIndex = 1, perPage do
        local checkbox = self:GetRowCheckbox(displayIndex)
        if checkbox then
            local _, row = getDisplayMailFrames(displayIndex)
            local mailIndex = row and type(row.index) == "number" and row.index > 0 and row.index or displayIndex + ((page - 1) * perPage)
            if mailIndex > getInboxCount() then
                checkbox.mailIndex = nil
                checkbox:SetChecked(false)
                checkbox:Hide()
            else
                checkbox.mailIndex = mailIndex
                checkbox:SetChecked(self:IsMailSelected(mailIndex))
                local openAll = getOpenAllModule()
                checkbox:SetEnabled(not (openAll and openAll.isProcessing))
                checkbox:Show()
            end
        end
    end
end

addon:RegisterModule("OpenAllSelect", module)
