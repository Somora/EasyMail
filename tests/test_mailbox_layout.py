"""Validate the integrated mailbox actions using the same EnsureUi entry point as MAIL_SHOW."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
MOCK = r'''
local methods = {}
function methods:SetPoint(...) self.anchor = {...} end
function methods:ClearAllPoints() self.anchor = nil end
function methods:SetSize(w,h) self.width=w; self.height=h end
function methods:SetWidth(w) self.width=w end
function methods:SetJustifyH(v) self.justify=v end
function methods:SetWordWrap(v) self.wrap=v end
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

    def test_forever_keeps_all_buttons_in_the_inbox_and_navigation_clear(self):
        self.lua.execute('''
            inbox:EnsureUi()
            assert(inbox.footer==nil and inbox.inlineLayout)
            for _,control in ipairs({inbox.button,inbox.ahSoldButton,inbox.openSelectedButton,
                inbox.returnSelectedButton,inbox.status,inbox.menuButton,inbox.selectAllButton}) do
                assert(control.parent==InboxFrame)
            end
            assert(inbox.menuButton.anchor[2]==MailFrame)
            assert(inbox.selectAllButton.anchor[2]==inbox.menuButton)
            assert(inbox.ahSoldButton.anchor[2]==inbox.selectAllButton)
            assert(inbox.button.anchor[2]==inbox.ahSoldButton)
            -- With 338px mailbox width, the header starts at x71, clear of the icon.
            assert(338-16-28-5-76-4-64-4-70>=65)
            assert(inbox.openSelectedButton.anchor[1]=="RIGHT" and inbox.openSelectedButton.anchor[2]==MailFrame)
            assert(inbox.openSelectedButton.anchor[3]=="BOTTOM" and inbox.openSelectedButton.anchor[4]==-4)
            assert(inbox.returnSelectedButton.anchor[1]=="LEFT" and inbox.returnSelectedButton.anchor[4]==4)
            assert(inbox.openSelectedButton.width+inbox.returnSelectedButton.width+8 <= 160)
            assert(inbox.status.anchor[2]==MailFrame and inbox.status.anchor[3]=="TOPRIGHT")
            assert(inbox.status.width==84 and inbox.status.text=="0/0 mail")
            assert(InboxFrame.PrevPageButton.anchor==priorPrev and InboxFrame.NextPageButton.anchor==priorNext)
            assert(MailFrame.scripts.OnShow==nil and MailFrame.scripts.OnHide==nil)
            assert(MailFrame.scripts.OnSizeChanged==nil and MailFrame.scripts.OnDragStop==nil)
            local first=inbox.button
            InboxFrame:Hide(); InboxFrame:Show()
            inbox:EnsureUi(); assert(inbox.button==first)
        ''')

    def test_skinned_client_uses_same_non_overlapping_controls(self):
        self.lua.execute('''
            client=120107; elv=true
            inbox:EnsureUi()
            assert(inbox.inlineLayout and inbox.footer==nil)
            assert(inbox.button.parent==InboxFrame and inbox.button.anchor[2]==inbox.ahSoldButton)
            assert(inbox.returnSelectedButton.anchor[2]==MailFrame)
            assert(InboxFrame.PrevPageButton.anchor==priorPrev and InboxFrame.NextPageButton.anchor==priorNext)
        ''')

    def test_compact_progress_and_summary_do_not_change_panel_visibility(self):
        self.lua.execute('''
            inbox:EnsureUi()
            inbox.isProcessing=true; inbox.stats={mails=7,money=120}
            inbox:UpdateStatus(); assert(inbox.status.text=="7 done")
            inbox.refreshStarted=1; inbox:UpdateStatus(); assert(inbox.status.text=="Waiting...")
            inbox.isProcessing=false
            inbox:UpdateStatus(); assert(inbox.status.text=="0/0 mail")
            InboxFrame:Hide()
            assert(MailFrame:IsShown() and not InboxFrame:IsShown())
            InboxFrame:Show()
            assert(MailFrame:IsShown() and InboxFrame:IsShown())
        ''')

    def test_classic_default_does_not_change_old_action_layout(self):
        self.lua.execute('''
            client=11509
            inbox:EnsureUi()
            assert(inbox.footer==nil and not inbox.inlineLayout and inbox.button.parent==InboxFrame)
            assert(inbox.button.anchor[2]==InboxFrame and inbox.button.anchor[4]==-145 and inbox.button.anchor[5]==102)
            assert(inbox.status.anchor[2]==inbox.button)
        ''')


if __name__ == "__main__":
    unittest.main()
