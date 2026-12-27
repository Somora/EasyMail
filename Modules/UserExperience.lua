-- Original EasyMail mailbox hub. No external UI library or Postal code.
local addon = EasyMail
local module = {}
local PAGE_SIZE = 8

local function getSend()
    return addon.modules.SendTools
end

local function canCompose()
    return SendMailFrame and SendMailFrame:IsShown()
end

local function makePanel(name, width, height)
    local frame = CreateFrame("Frame", name, UIParent, addon.compat.backdropTemplate)
    frame:SetSize(width, height)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left=4, right=4, top=4, bottom=4 },
    })
    frame:SetBackdropColor(0.06, 0.06, 0.07, 0.98)
    frame:SetBackdropBorderColor(0.55, 0.55, 0.55, 1)
    frame:Hide()
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() frame:Hide() end)
    return frame
end

local function label(parent, text, x, y, font)
    local value = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    value:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    value:SetText(text)
    value:SetJustifyH("LEFT")
    return value
end

local function button(parent, title, width, x, y, func)
    local element = addon:CreateButton(parent, title, width, 22, "TOPLEFT", parent, "TOPLEFT", x, y)
    element:SetScript("OnClick", func)
    return element
end

function module:BuildContacts()
    local settings = addon:GetSendToolsSettings()
    local contacts, seen = {}, {}
    local function add(name, source)
        name = addon:NormalizeRecipient(name)
        if not name or seen[name] then return end
        seen[name] = true
        table.insert(contacts, {name=name, source=source, note=addon:GetRecipientNote(name)})
    end
    local function list(entries, source)
        for _, entry in ipairs(entries or {}) do add(entry.fullName or entry.name, source) end
    end
    add(addon:GetDefaultRecipient(), "Default")
    list(addon:GetFavoriteRecipients(), "Favorite")
    if settings.showTarget then add(addon.compat.GetTargetName(), "Target") end
    if settings.showLastMailed then add(addon:GetLastMailedRecipient(), "Last sent") end
    if settings.showAlts then list(addon:GetAlternateCharacters(), "Alt") end
    if settings.showRecents then list(addon:GetRecentRecipients(), "Recent") end
    if settings.showFriends then list(addon:GetFriendRecipients(), "Friend") end
    if settings.showGuild then list(addon:GetGuildRecipients(), "Guild") end
    self.contacts = contacts
    return contacts
end

function module:FindContacts(query, prefix)
    query = string.lower(query or "")
    local result = {}
    for _, contact in ipairs(self.contacts or self:BuildContacts()) do
        local name, note = string.lower(contact.name), string.lower(contact.note or "")
        local match = name:find(query, 1, true)
        if query == "" or (prefix and match == 1) or
            (not prefix and (match or note:find(query, 1, true) or string.lower(contact.source):find(query, 1, true))) then
            table.insert(result, contact)
        end
    end
    return result
end

function module:ChooseContact(contact)
    if not canCompose() or not contact then return end
    getSend():SetRecipient(contact.name)
    self:HideSuggestions()
    if self.panel then self.panel:Hide() end
end

function module:EnsurePanel()
    if self.panel then return end
    local frame = makePanel("EasyMailMailboxHub", 455, 396)
    self.panel = frame
    if UISpecialFrames then table.insert(UISpecialFrames, "EasyMailMailboxHub") end
    label(frame, "EasyMail", 16, -14, "GameFontNormalLarge")
    frame.subtitle = label(frame, "", 16, -68)
    frame.subtitle:SetWidth(416)
    frame.subtitle:SetWordWrap(true)
    frame.tabs = {}
    local tabX=13
    for _, tab in ipairs({{"Contacts",62},{"Quick Attach",76},{"Rules",46},{"Inbox",48},{"Search",54},{"Presets",61},{"Sending",61}}) do
        local name,width=tab[1],tab[2]
        frame.tabs[name]=button(frame,name,width,tabX,-39,function() module:ShowSettings(name) end)
        tabX=tabX+width+4
    end
    frame.search = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    frame.search:SetSize(404, 24)
    frame.search:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -91)
    frame.search:SetAutoFocus(false)
    frame.search:SetScript("OnTextChanged", function()
        if module.tab=="Contacts" or module.tab=="Search" then module.page=1; module:Render() end
    end)
    frame.search:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
    frame.rows = {}
    for i = 1, PAGE_SIZE do
        local row = button(frame, "", 416, 19, -122-(i-1)*27, function() end)
        if row.text and type(row.text) ~= "string" and row.text.SetWidth then
            row.text:SetWidth(400)
            row.text:SetWordWrap(false)
            row.text:SetFontObject(GameFontHighlightSmall)
        end
        row:HookScript("OnEnter",function(self)
            if not self.searchTooltip or not GameTooltip then return end
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            for _,line in ipairs(self.searchTooltip) do GameTooltip:AddLine(line,1,1,1,true) end
            GameTooltip:Show()
        end)
        row:HookScript("OnLeave",function(self)
            if self.searchTooltip and GameTooltip then GameTooltip:Hide() end
        end)
        frame.rows[i] = row
    end
    frame.prev = button(frame, "<", 40, 20, -348, function() module.page = math.max(1, module.page-1); module:Render() end)
    frame.next = button(frame, ">", 40, 66, -348, function() module.page = module.page+1; module:Render() end)
    frame.page = label(frame, "", 120, -353)
    frame.extra = button(frame, "More options", 110, 325, -348, function()
        local tab = module.tab
        local inbox = addon.modules.OpenAll
        if inbox and inbox.isProcessing and (tab=="Inbox" or tab=="Search" or tab=="Presets") then return end
        if tab=="Search" then
            if inbox and module.searchResults and inbox:SelectSearchMatches(module.searchResults) then
                addon:Print("Selected "..#module.searchResults.matches.." loaded search matches. Review them before Open Sel or Return Sel.")
                frame:Hide()
            else module:Render() end
            return
        elseif tab=="Presets" then
            if inbox then
                local _,message=inbox:SaveFilterPreset(frame.search:GetText())
                addon:Print(message)
                module:Render()
            end
            return
        end
        frame:Hide()
        if tab == "Inbox" then
            local inbox = addon.modules.OpenAll
            if inbox and inbox.menuButton then inbox:ToggleMenu(inbox.menuButton) end
        elseif canCompose() then getSend():ShowMenu() end
    end)
    frame:SetScript("OnHide", function() frame.search:ClearFocus() end)
end

local inboxSettings = {
    {"takeMoney", "Collect gold"}, {"takeItems", "Collect attachments"}, {"skipGM", "Skip GM mail"},
    {"allowCOD", "Allow COD (may cost gold)"}, {"stopOnBagsFull", "Stop when bags fill"},
}
local mailTypes = {
    {"nonAH","Player and other non-AH mail"}, {"ahSold","Auction sales"}, {"ahCancelled","Cancelled auctions"},
    {"ahExpired","Expired auctions"}, {"ahOutbid","Outbid refunds"}, {"ahWon","Auction purchases"}, {"ahOther","Other auction mail"},
}
local sendSettings = {
    {"autocomplete","Show recipient suggestions"}, {"showAlts","Alternate characters"},
    {"showRecents","Recent recipients"}, {"showFriends","Friends"}, {"showGuild","Guild members"},
    {"showTarget","Current target"}, {"showLastMailed","Last recipient"}, {"autoWireSubject","Automatic gold subject"},
    {"showQuickAttach","Quick Attach menu"}, {"showRecipientNotes","Recipient notes"}, {"showProfessionNotes","Profession notes"},
}
local function inboxBusy()
    local inbox=addon.modules.OpenAll
    return inbox and inbox.isProcessing
end

local function isInboxTab(tab)
    return tab=="Inbox" or tab=="Search" or tab=="Presets"
end

local function safeLabel(text)
    -- Mail subjects can contain chat formatting; search displays literal text.
    return (tostring(text or ""):gsub("|","||"):gsub("[%c]"," "))
end

local function toggleRow(rows, settings, key, title, update)
    local function checked() return settings[key] ~= false end
    table.insert(rows, { text=(checked() and "[x] " or "[ ] ")..title, action=function()
        settings[key] = not checked()
        if update then update() end
        module:Render()
    end })
end

function module:Rows()
    local rows = {}
    if self.tab == "Contacts" then
        local results = self:FindContacts(self.panel.search:GetText())
        for _, contact in ipairs(results) do
            local entry = contact
            local detail = entry.note and (" | "..entry.note) or ""
            table.insert(rows, {text=entry.name.."  ["..entry.source.."]"..detail, action=function() module:ChooseContact(entry) end, disabled=not canCompose()})
        end
    elseif self.tab == "Quick Attach" then
        local quick = addon.modules.QuickAttach
        if quick then
            local counts = canCompose() and quick:GetMatchCounts() or {}
            for _, definition in ipairs(quick:GetDefinitions()) do
                local def = definition
                local count = counts[def.key] or 0
                table.insert(rows, {text=def.text.." ("..count..")", disabled=count==0, action=function()
                    local attached = quick:AttachByDefinition(def)
                    addon:Print("Quick Attach: "..attached.." stack(s) attached.")
                end})
            end
        end
        local settings = addon:GetSendToolsSettings()
        for bag = BACKPACK_CONTAINER or 0, addon.compat.GetLastBagIndex() do
            local index = bag
            toggleRow(rows, settings.quickAttachBags, index, bag == 0 and "Include backpack" or ("Include bag "..bag))
        end
    elseif self.tab == "Rules" then
        local quick=addon.modules.QuickAttach
        local rules=addon:GetSendToolsSettings().mailRules
        if quick then
            for _,definition in ipairs(quick:GetDefinitions()) do
                local def=definition
                local recipient=rules[def.key]
                table.insert(rows,{text=def.text.." > "..(recipient or "not set").." (set/clear)",action=function()
                    local input=self.panel.search:GetText() or ""
                    local name=addon:NormalizeRecipient(input)
                    if name and (not name:match("^[^%s,;]+$") or #name>80) then addon:Print("Enter a single character name."); return end
                    rules[def.key]=name
                    addon:Print(name and ("Saved rule for "..name) or "Rule cleared.")
                end})
                if recipient then
                    table.insert(rows,{text="Prepare "..def.text:sub(8).." for "..recipient,disabled=not canCompose(),action=function()
                        local count,message=quick:PrepareRule(def,recipient)
                        addon:Print("Mail rule: "..count.." queued. "..message)
                        if count>0 then self.panel:Hide() end
                    end})
                end
            end
        end
    elseif self.tab == "Search" then
        local inbox=addon.modules.OpenAll
        self.searchResults=nil
        if inbox and InboxFrame and InboxFrame:IsShown() then
            local search=inbox:FindInboxMail(self.panel.search:GetText())
            self.searchResults=search
            table.insert(rows,{text=#search.matches.." matches | "..search.shown.."/"..search.total.." loaded | "..search.unknown.." unreadable",disabled=true,action=function() end})
            for _,match in ipairs(search.matches) do
                local entry=match
                local text="#"..entry.index.." "..safeLabel(entry.sender).." - "..safeLabel(entry.subject)
                if entry.item then text=text.." ["..safeLabel(entry.item).."]" end
                local tooltip={"From: "..safeLabel(entry.sender),"Subject: "..safeLabel(entry.subject)}
                if entry.item then tooltip[#tooltip+1]="Matched item: "..safeLabel(entry.item) end
                tooltip[#tooltip+1]="Click to navigate to this mailbox page; nothing is opened."
                table.insert(rows,{text=text,tooltip=tooltip,action=function()
                    if inbox:GoToSearchResult(search,entry) then
                        self.panel:Hide()
                    end
                end})
            end
        else
            table.insert(rows,{text="Open the mailbox Inbox to search loaded mail.",disabled=true,action=function() end})
        end
    elseif self.tab == "Presets" then
        local inbox=addon.modules.OpenAll
        if inbox then
            for _,preset in ipairs(inbox:ListFilterPresets()) do
                local entry=preset
                local label=(entry.active and "[Active] " or "Load ")..safeLabel(entry.name)
                if entry.allowCOD then label=label.." (COD ON)" end
                if entry.includeGM then label=label.." (GM included)" end
                table.insert(rows,{text=label,action=function()
                    local _,message=inbox:LoadFilterPreset(entry.name)
                    addon:Print(message)
                end})
                table.insert(rows,{text="Remove "..safeLabel(entry.name),action=function()
                    local _,message=inbox:RemoveFilterPreset(entry.name)
                    addon:Print(message)
                end})
            end
            if #rows==0 then table.insert(rows,{text="No favorites yet. Save your current Inbox filters.",disabled=true,action=function() end}) end
        end
    elseif self.tab == "Inbox" then
        local inbox=addon.modules.OpenAll
        if InboxFrame and InboxFrame:IsShown() and inbox and inbox.OverviewLines then
            for _,line in ipairs(inbox:OverviewLines()) do table.insert(rows,{text=line,disabled=true,action=function() end}) end
        end
        if inbox and inbox.SessionGoldLines then
            table.insert(rows,{text=inbox:SessionGoldLines()[1].." (details)",action=function()
                for _,line in ipairs(inbox:SessionGoldLines()) do addon:Print(line) end
            end})
        end
        local settings = addon:GetOpenAllSettings()
        local function update() addon.modules.OpenAll:UpdateButtonState() end
        for _, spec in ipairs(inboxSettings) do toggleRow(rows, settings, spec[1], spec[2], update) end
        table.insert(rows, {text="Reserved free slots: "..(settings.leaveFreeSlots or 0).."  (+1)", action=function()
            settings.leaveFreeSlots = math.min(40,(settings.leaveFreeSlots or 0)+1); update()
        end})
        table.insert(rows, {text="Reserved free slots: "..(settings.leaveFreeSlots or 0).."  (-1)", action=function()
            settings.leaveFreeSlots = math.max(0,(settings.leaveFreeSlots or 0)-1); update()
        end})
        for _, spec in ipairs(mailTypes) do toggleRow(rows, settings.mailTypes, spec[1], spec[2], update) end
    elseif self.tab == "Sending" then
        local settings = addon:GetSendToolsSettings()
        for _, spec in ipairs(sendSettings) do toggleRow(rows, settings, spec[1], spec[2], function()
            module.contacts = nil
            module:HideSuggestions()
            getSend():UpdateWireSubject()
        end) end
    end
    return rows
end

function module:Render()
    local frame = self.panel
    local contacts = self.tab == "Contacts"
    local showSearch=contacts or self.tab=="Rules" or self.tab=="Search" or self.tab=="Presets"
    if showSearch then frame.search:Show() else frame.search:Hide() end
    local subtitles = {
        Contacts="Search by name, contact type or note. Click to fill the recipient.",
        ["Quick Attach"]="Choose a category, or change which bags Quick Attach scans.",
        Rules="Type a recipient, then click set/clear beside a category. Blank clears.",
        Inbox="Choose what Open All collects. COD remains disabled by default.",
        Search="Find loaded mail by sender, subject or attachment. Open All is unchanged.",
        Presets="Type a name and Save / replace to keep current Inbox filters.",
        Sending="Choose recipient sources, suggestions and automatic subjects.",
    }
    frame.subtitle:SetText(subtitles[self.tab] or "")
    local rows = self:Rows()
    local pages = math.max(1, math.ceil(#rows/PAGE_SIZE))
    self.page = math.max(1, math.min(self.page or 1, pages))
    for i, row in ipairs(frame.rows) do
        local item = rows[(self.page-1)*PAGE_SIZE+i]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", 19, (showSearch and -122 or -101)-(i-1)*27)
        if item then
            row:SetText(item.text)
            local busy=isInboxTab(self.tab) and inboxBusy()
            row.searchTooltip=item.tooltip
            row:SetEnabled(not item.disabled and not busy)
            row:SetScript("OnClick", function()
                if item.disabled or (isInboxTab(module.tab) and inboxBusy()) then return end
                item.action()
                if frame:IsShown() then module:Render() end
            end)
            row:Show()
        else row.searchTooltip=nil; row:Hide() end
    end
    frame.prev:SetEnabled(self.page>1)
    frame.next:SetEnabled(self.page<pages)
    frame.page:SetText(self.page.."/"..pages.."  |  "..#rows.." entries")
    if self.tab=="Search" then
        local result=self.searchResults
        frame.extra:SetText("Select matches")
        frame.extra:Show()
        frame.extra:SetEnabled(not inboxBusy() and result~=nil and result.unknown==0 and #result.matches>0)
    elseif self.tab=="Presets" then
        frame.extra:SetText("Save / replace")
        frame.extra:Show()
        frame.extra:SetEnabled(not inboxBusy())
    else
        frame.extra:SetText("More options")
        if (self.tab ~= "Inbox" and canCompose()) or (self.tab == "Inbox" and InboxFrame and InboxFrame:IsShown()) then
            frame.extra:Show()
        else frame.extra:Hide() end
        frame.extra:SetEnabled(not inboxBusy())
    end
end

function module:ShowSettings(tab)
    self:EnsurePanel()
    addon:HideContextMenu()
    self:HideSuggestions()
    self.tab = tab or "Inbox"
    self.page = 1
    if self.tab == "Contacts" then self:BuildContacts() end
    self.panel.search:SetText("")
    self:Render()
    self.panel:Show()
end

function module:HideSuggestions()
    if self.suggestions then self.suggestions:Hide() end
end

function module:ShowSuggestions(input)
    if not canCompose() or (self.panel and self.panel:IsShown()) or addon:GetSendToolsSettings().autocomplete == false then
        self:HideSuggestions(); return
    end
    local query = input:GetText()
    if not addon.compat.IsPublicValue(query) or type(query) ~= "string" or #query < 2 then
        self:HideSuggestions(); return
    end
    local matches = self:FindContacts(query, true)
    if #matches == 0 or (#matches == 1 and string.lower(matches[1].name) == string.lower(query)) then
        self:HideSuggestions(); return
    end
    if not self.suggestions then
        local frame = CreateFrame("Frame", nil, UIParent, addon.compat.backdropTemplate)
        frame:SetFrameStrata("DIALOG")
        frame:SetClampedToScreen(true)
        frame:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8", edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", edgeSize=10})
        frame:SetBackdropColor(0.06,0.06,0.07,0.98)
        frame:SetBackdropBorderColor(0.65,0.55,0.3,1)
        frame.rows = {}
        for i = 1, 5 do
            frame.rows[i] = button(frame, "", 206, 3, -3-(i-1)*23, function() end)
        end
        self.suggestions = frame
    end
    local frame = self.suggestions
    local count = math.min(#matches, #frame.rows)
    frame:SetSize(212, count*23+6)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", input, "TOPRIGHT", 6, 0)
    for i, row in ipairs(frame.rows) do
        local contact = matches[i]
        if contact then
            row:SetText(contact.name.." ["..contact.source.."]")
            row:SetScript("OnClick", function() module:ChooseContact(contact) end)
            row:Show()
        else row:Hide() end
    end
    frame:Show()
end

function module:HookRecipient()
    if self.hooked or not SendMailNameEditBox then return end
    local input = SendMailNameEditBox
    input:HookScript("OnTextChanged", function(box, userInput)
        if userInput then module:ShowSuggestions(box) end
    end)
    input:HookScript("OnEditFocusLost", function()
        C_Timer.After(0.15, function() if not input:HasFocus() then module:HideSuggestions() end end)
    end)
    input:HookScript("OnEscapePressed", function() module:HideSuggestions() end)
    input:HookScript("OnEnterPressed", function() module:HideSuggestions() end)
    if SendMailFrame then SendMailFrame:HookScript("OnHide", function() module:HideSuggestions() end) end
    self.hooked = true
end

function module:OnInitialize()
    local events = CreateFrame("Frame")
    events:RegisterEvent("MAIL_SHOW")
    events:RegisterEvent("MAIL_CLOSED")
    events:RegisterEvent("MAIL_INBOX_UPDATE")
    events:RegisterEvent("MAIL_SEND_SUCCESS")
    events:RegisterEvent("FRIENDLIST_UPDATE")
    events:RegisterEvent("GUILD_ROSTER_UPDATE")
    events:SetScript("OnEvent", function(_, event)
        if event == "MAIL_SHOW" then
            module.contacts = nil
            module:HookRecipient()
        elseif event=="MAIL_INBOX_UPDATE" then
            if module.panel and module.panel:IsShown() and isInboxTab(module.tab) then module:Render() end
        elseif event == "MAIL_CLOSED" then
            module:HideSuggestions()
            if module.panel then module.panel:Hide() end
            module.contacts = nil
        else
            module.contacts = nil
        end
    end)
end

addon:RegisterModule("UserExperience", module)
