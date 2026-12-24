"""Validate the new mailbox footer using the same EnsureUi entry point as MAIL_SHOW."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
MOCK = r'''
local methods = {}
function methods:SetPoint(...) self.anchor = {...} end
function methods:ClearAllPoints() self.anchor = nil end
function methods:SetSize(w,h) self.width=w; self.height=h end
function methods:GetBottom() return self.bottom end
function methods:GetTop() return self.top end
function methods:GetLeft() return self.left end
function methods:GetRight() return self.right end
function methods:GetEffectiveScale() return self.scale or 1 end
function methods:SetScript(event,fn) self.scripts[event]=fn end
function methods:HookScript(event,fn) self.scripts[event]=fn end
function methods:Show() self.shown=true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
function methods:Hide() self.shown=false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
function methods:IsShown() return self.shown end
function methods:CreateFontString() return CreateFrame("Frame",nil,self) end
function methods:SetText(v) self.text=v end
function methods:SetEnabled() end
function methods:IsObjectType() return false end
function methods:RegisterForClicks() end
function methods:RegisterEvent() end
function methods:SetBackdrop() end
function methods:SetBackdropColor() end
function methods:SetBackdropBorderColor() end
function CreateFrame(_,_,parent)
    return setmetatable({parent=parent,scripts={},shown=true}, {__index=methods})
end
function rect(left,bottom,right,top,scale)
    local f=CreateFrame()
    f.left=left; f.bottom=bottom; f.right=right; f.top=top; f.scale=scale
    return f
end
MailFrame=rect(20,300,370,740,1)
InboxFrame=CreateFrame("Frame",nil,MailFrame)
MailFrameTab1=rect(30,272,100,300,1)
MailFrameTab2=rect(100,270,190,300,1)
UIParent=rect(0,0,1920,1080,1)
InboxFrame.PrevPageButton=CreateFrame("Button",nil,InboxFrame)
InboxFrame.NextPageButton=CreateFrame("Button",nil,InboxFrame)
InboxFrame.PrevPageButton:SetPoint("BOTTOMLEFT",InboxFrame,"BOTTOMLEFT",8,5)
InboxFrame.NextPageButton:SetPoint("BOTTOMRIGHT",InboxFrame,"BOTTOMRIGHT",-8,5)
priorPrev=InboxFrame.PrevPageButton.anchor
priorNext=InboxFrame.NextPageButton.anchor
client=16001; elv=false
GetBuildInfo=function() return nil,nil,nil,client end
GetInboxNumItems=function() return 0,0 end
GetMoneyString=function(n) return tostring(n) end
CheckInbox=function() end
EasyMail.modules={}
function EasyMail:RegisterModule(name,m) self.modules[name]=m end
function EasyMail:GetElvUISkins() return elv and {} or nil end
function EasyMail:GetOpenAllSettings() return {takeMoney=true,takeItems=true,mailTypes={}} end
function EasyMail:CreateButton(parent,label,w,h,...) local b=CreateFrame("Button",nil,parent); b:SetSize(w,h); b:SetPoint(...); return b end
'''

class MailboxLayoutTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute((ROOT/'Compat.lua').read_text())
        self.lua.execute(MOCK)
        self.lua.execute((ROOT/'Modules/OpenAll.lua').read_text())
        self.lua.execute('''
            inbox=EasyMail.modules.OpenAll
            inbox.UpdateVisibleSelections=function() end
            inbox.UpdateVisibleExpiryIndicators=function() end
        ''')

    def test_forever_keeps_native_navigation_and_tabs_clear(self):
        self.lua.execute('''
            inbox:EnsureUi()
            local bar=inbox.footer
            assert(bar and bar:IsShown() and bar.parent==MailFrame)
            assert(bar.anchor[1]=="TOP" and bar.anchor[2]==MailFrame and bar.anchor[3]=="BOTTOM")
            assert(bar.anchor[5] <= -(MailFrame:GetBottom()-MailFrameTab2:GetBottom())-6)
            assert(inbox.button.parent==bar and inbox.ahSoldButton.parent==bar)
            assert(inbox.openSelectedButton.parent==bar and inbox.returnSelectedButton.parent==bar)
            assert(inbox.status.parent==bar and inbox.status.anchor[2]==bar)
            assert(inbox.button.anchor[1]=="BOTTOMLEFT" and inbox.button.anchor[2]==bar)
            assert(inbox.ahSoldButton.anchor[2]==inbox.button and inbox.openSelectedButton.anchor[2]==inbox.ahSoldButton)
            assert(inbox.returnSelectedButton.anchor[2]==inbox.openSelectedButton)
            assert(InboxFrame.PrevPageButton.anchor==priorPrev and InboxFrame.NextPageButton.anchor==priorNext)
            assert(inbox.menuButton.parent==InboxFrame and inbox.selectAllButton.parent==InboxFrame)
            InboxFrame:Hide(); assert(not bar:IsShown())
            InboxFrame:Show(); assert(bar:IsShown())
            inbox:EnsureUi(); assert(inbox.footer==bar)
        ''')

    def test_skinned_client_uses_same_non_overlapping_footer(self):
        self.lua.execute('''
            client=120107; elv=true
            inbox:EnsureUi()
            assert(inbox.footer and inbox.button.parent==inbox.footer)
            assert(inbox.footer.anchor[3]=="BOTTOM")
            assert(InboxFrame.PrevPageButton.anchor==priorPrev and InboxFrame.NextPageButton.anchor==priorNext)
        ''')

    def test_scaled_deeper_tabs_determine_clearance(self):
        self.lua.execute('''
            MailFrame.bottom=300; MailFrame.scale=1.5
            MailFrameTab1.bottom=300; MailFrameTab1.scale=1
            MailFrameTab2.bottom=350; MailFrameTab2.scale=1
            inbox:EnsureUi()
            assert(inbox.footer.anchor[5] <= -106)
        ''')

    def test_low_positioned_mailbox_uses_side_dock(self):
        self.lua.execute('''
            MailFrame.bottom=30; MailFrame.top=470
            inbox:EnsureUi()
            assert(inbox.footer.anchor[1]=="TOPLEFT" and inbox.footer.anchor[3]=="TOPRIGHT")
            MailFrame.bottom=300
            MailFrame.scripts.OnDragStop()
            assert(inbox.footer.anchor[1]=="TOP" and inbox.footer.anchor[3]=="BOTTOM")
        ''')

    def test_classic_default_does_not_change_old_action_layout(self):
        self.lua.execute('''
            client=11509
            inbox:EnsureUi()
            assert(inbox.footer==nil and inbox.button.parent==InboxFrame)
            assert(inbox.button.anchor[2]==InboxFrame and inbox.button.anchor[4]==-145 and inbox.button.anchor[5]==102)
            assert(inbox.status.anchor[2]==inbox.button)
        ''')

if __name__ == "__main__":
    unittest.main()
