"""Regression tests for the original EasyMail 1.1 user flows (Lua 5.1)."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]

INBOX = r'''
mail, calls, messages = {}, {}, {}
clock, total, requests = 0, nil, 0
function CreateFrame()
    return {Show=function() end, Hide=function() end, RegisterEvent=function() end,
        SetScript=function(self,k,v) self[k]=v end}
end
function EasyMail:RegisterModule(name,m) self.modules[name]=m end
EasyMail.modules={}
function EasyMail:Print(s) table.insert(messages,s) end
function EasyMail:Debug() end
GetTime=function() return clock end
IsShiftKeyDown=function() return false end
GetMoneyString=function(n) return tostring(n) end
GetInboxNumItems=function() return #mail,total or #mail end
GetInboxHeaderInfo=function(i)
    local m=mail[i]
    if m then return nil,nil,m.sender,m.subject,m.money or 0,m.cod or 0,10,m.items and #m.items or 0,nil,nil,nil,nil,m.gm end
end
GetInboxItem=function(i,j)
    local item=mail[i].items and mail[i].items[j]
    if item then return item,1,nil,1 end
end
GetInboxItemLink=function(i,j) return mail[i].items and mail[i].items[j] end
GetInboxInvoiceInfo=function(i) return mail[i].invoice end
TakeInboxMoney=function(i) table.insert(calls,{"money",i}) end
AutoLootMailItem=function(i) table.insert(calls,{"items",i}) end
ReturnInboxItem=function(i) table.insert(calls,{"return",i}) end
CheckInbox=function() requests=requests+1 end
settings={takeMoney=true,takeItems=true,allowCOD=false,skipGM=true,leaveFreeSlots=0,
    mailTypes={nonAH=true,ahSold=true,ahOther=true,ahExpired=true,ahOutbid=true}}
function EasyMail:GetOpenAllSettings() return settings end
function add(sender,subject,money,items,cod,gm)
    table.insert(mail,{sender=sender,subject=subject,money=money,items=items,cod=cod,gm=gm})
end
'''

class InboxUXTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute((ROOT/'Compat.lua').read_text())
        self.lua.execute(INBOX)
        for path in ('Modules/OpenAll.lua','Modules/OpenAllSelect.lua'):
            self.lua.execute((ROOT/path).read_text())
        self.lua.execute('''
            inbox=EasyMail.modules.OpenAll; selectMail=EasyMail.modules.OpenAllSelect
            inbox.UpdateVisibleSelections=function() end
            inbox.UpdateVisibleExpiryIndicators=function() end
            selectMail.UpdateVisibleSelections=function() end
            inbox.CanFitAnyInboxAttachment=function() return true end
        ''')

    def test_preparation_race_stops_without_repeating_or_issuing_an_action(self):
        self.lua.execute('''
            add("Alice","A",10)
            inbox:StartProcessing({})
            local read = inbox.GetInboxSnapshot
            local reads = 0
            inbox.GetInboxSnapshot = function(self)
                reads = reads + 1
                if reads == 2 then return {""} end
                return read(self)
            end
            inbox:ProcessNextMail(.35)
            assert(not inbox.isProcessing and #calls == 0 and not inbox.pending)
            assert(inbox.stopReason:find("preparing", 1, true))
        ''')

    def test_processing_exception_releases_stop_state_and_reports_original_error(self):
        self.lua.execute('''
            add("Alice","A",10)
            inbox:StartProcessing({})
            TakeInboxMoney = function() error("simulated API failure") end
            local reported
            geterrorhandler = function() return function(err) reported=err end end
            inbox:RunProcessingStep(.35)
            assert(not inbox.isProcessing and not inbox.pending and not inbox.currentRun)
            assert(reported:find("simulated API failure", 1, true))
        ''')

    def test_loaded_overview_excludes_unreadable_and_counts_expiry(self):
        self.lua.execute("""
            add("Alice","A",10,{"item:A"}); add("Bob","B",20)
            total=5
            local old=GetInboxHeaderInfo
            GetInboxHeaderInfo=function(i)
                local a,b,c,d,e,f,g,h,j,k,l,m,n=old(i)
                if i==1 then g=1 end
                return a,b,c,d,e,f,g,h,j,k,l,m,n
            end
            local totals=inbox:GetLoadedOverview()
            assert(totals.shown==2 and totals.total==5 and totals.gold==30 and totals.attachments==1 and totals.expiring==1)
            mail[2].sender=nil
            totals=inbox:GetLoadedOverview()
            assert(totals.gold==10 and totals.unreadable==1)
        """)

    def test_resume_only_after_preflight_bag_stop_preserves_override(self):
        self.lua.execute("""
            add("Alice","A",0,{"item:A"})
            inbox.CanFitAnyInboxAttachment=function() return false end
            settings.takeItems=false
            inbox:StartProcessing({overrideFilters=true})
            inbox:ProcessNextMail(.35)
            assert(not inbox.isProcessing and inbox.pausedRun and #calls==0)
            inbox.HasEnoughFreeSlots=function() return false end
            inbox:ResumeOpenAll()
            assert(not inbox.isProcessing and #calls==0)
            inbox.HasEnoughFreeSlots=function() return true end
            inbox.CanFitAnyInboxAttachment=function() return true end
            inbox:HandleButtonClick(nil,"LeftButton")
            assert(inbox.isProcessing and inbox:IsOverrideActive())
            inbox:ProcessNextMail(.35)
            assert(#calls==1 and calls[1][1]=="items")
            inbox:StopProcessing("bags full")
            assert(not inbox.pausedRun)
        """)

    def test_changed_filters_cancel_resume(self):
        self.lua.execute("""
            add("Alice","A",0,{"item:A"})
            inbox.CanFitAnyInboxAttachment=function() return false end
            inbox:StartProcessing({})
            inbox:ProcessNextMail(.35)
            assert(inbox.pausedRun)
            settings.allowCOD=true
            inbox:ResumeOpenAll()
            assert(not inbox.pausedRun and not inbox.isProcessing and #calls==0)
        """)

    def test_select_all_range_sender_and_stale_index(self):
        self.lua.execute('''
            add("Alice","A",10); add("Bob","B",20); add("Alice","C",30); add("Dan","D",40)
            selectMail:ToggleSelection(1)
            selectMail:ToggleSelection(3,"range")
            assert(selectMail:GetSelectedMailCount()==3)
            selectMail:ClearSelection()
            selectMail:ToggleSelection(3,"sender")
            assert(selectMail:IsMailSelected(1) and selectMail:IsMailSelected(3) and not selectMail:IsMailSelected(2))
            selectMail:SelectAll(); assert(selectMail:GetSelectedMailCount()==4)
            selectMail:SelectAll(); assert(selectMail:GetSelectedMailCount()==0)
            selectMail:ToggleSelection(3)
            table.remove(mail,2)
            inbox:StartProcessing({selectedAction="return"})
            assert(not inbox.isProcessing and #calls==0 and selectMail:GetSelectedMailCount()==0)
        ''')

    def test_batch_waits_for_confirmed_action_and_remaps_selected(self):
        self.lua.execute('''
            add("Alice","A",10); add("Bob","B",20); add("Alice","C",30)
            selectMail:ToggleSelection(1)
            selectMail:ToggleSelection(3)
            inbox:StartProcessing({selectedAction="open"})
            inbox:ProcessNextMail(.35)
            assert(#calls==1 and calls[1][2]==3 and inbox.stats.money==0)
            inbox:ProcessNextMail(.35); assert(#calls==1)
            table.remove(mail,3)
            inbox:ProcessNextMail(.35); assert(inbox.stats.money==0 and #calls==1)
            inbox:ProcessNextMail(.35)
            assert(inbox.stats.money==30 and selectMail:IsMailSelected(1))
            inbox:ProcessNextMail(.35)
            assert(#calls==2 and calls[2][2]==1)
            table.remove(mail,1)
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            inbox:ProcessNextMail(.35)
            assert(not inbox.isProcessing and inbox.stats.money==40 and #mail==1 and mail[1].sender=="Bob")
        ''')

    def test_stops_on_unexpected_inbox_update_without_another_action(self):
        self.lua.execute('''
            add("Alice","A",10); add("Bob","B",20)
            inbox:StartProcessing({})
            inbox:ProcessNextMail(.35)
            assert(#calls==1 and calls[1][2]==2)
            table.remove(mail,1)
            inbox:ProcessNextMail(.35); assert(inbox.isProcessing and #calls==1)
            inbox:ProcessNextMail(31)
            assert(not inbox.isProcessing and #calls==1 and inbox.stats.money==0)
        ''')

    def test_selected_never_pays_cod_or_returns_gm_mail(self):
        self.lua.execute('''
            add("Alice","A",0,{"item:A"},99); add("GM","G",10,nil,0,true); add("Bob","B",20)
            settings.allowCOD=true; settings.skipGM=false
            selectMail:SelectAll()
            inbox:StartProcessing({selectedAction="return"})
            inbox:ProcessNextMail(.35)
            assert(#calls==1 and calls[1][1]=="return" and calls[1][2]==3)
            table.remove(mail,3); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(not inbox.isProcessing and #calls==1 and inbox.stats.returned==1)
        ''')

    def test_gold_and_attachments_same_mail_count_once(self):
        self.lua.execute('''
            add("Alice","A",10,{"item:A","item:B"})
            inbox:StartProcessing({})
            inbox:ProcessNextMail(.35); mail[1].money=0
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); assert(inbox.stats.money==10 and inbox.stats.mails==0)
            inbox:ProcessNextMail(.35); assert(calls[2][1]=="items")
            mail[1].items={}
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(inbox.stats.mails==1 and inbox.stats.items==2 and inbox.stats.money==10)
        ''')

    def test_refreshes_unloaded_mail_before_finishing(self):
        self.lua.execute('''
            add("Alice","A",10); total=2
            inbox:StartProcessing({})
            inbox:ProcessNextMail(.35); table.remove(mail,1); total=1
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(requests==1 and inbox.isProcessing)
            add("Bob","B",20); clock=2
            inbox:ProcessNextMail(.35); assert(#calls==2)
            table.remove(mail,1); total=0
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(not inbox.isProcessing and inbox.stats.money==30)
        ''')

    def test_timeout_and_stop_do_not_repeat_unconfirmed_actions(self):
        self.lua.execute('''
            add("Alice","A",10)
            inbox:StartProcessing({})
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(31)
            assert(not inbox.isProcessing and #calls==1 and inbox.stats.money==0)
            inbox:StartProcessing({})
            inbox:ProcessNextMail(.35)
            inbox:HandleButtonClick(nil,"LeftButton")
            assert(not inbox.isProcessing and #calls==2)
        ''')

    def test_bulk_refill_at_50_visible_mails(self):
        self.lua.execute("""
            for i=1,50 do
                add("Auction House","Sold "..i,10); mail[i].invoice="seller"
            end
            total=51
            inbox:HandleAhSoldButtonClick()
            inbox:ProcessNextMail(.35); assert(#calls==1 and calls[1][2]==50)
            table.remove(mail,50); add("Auction House","Sold 51",25); mail[50].invoice="seller"
            total=50
            inbox:ProcessNextMail(.35); assert(#calls==1 and inbox.stats.money==0)
            inbox:ProcessNextMail(.35); assert(inbox.stats.money==10 and inbox.isProcessing)
            inbox:ProcessNextMail(.35); assert(#calls==2 and calls[2][2]==50)
            table.remove(mail,50); total=49
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(inbox.stats.money==35 and inbox.isProcessing)
        """)

    def test_transient_unreadable_target_never_counts_as_removed(self):
        self.lua.execute("""
            add("Alice","A",10); add("Bob","B",20)
            inbox:HandleButtonClick(nil,"LeftButton")
            inbox:ProcessNextMail(.35); assert(#calls==1)
            mail[2].sender=nil
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(inbox.isProcessing and inbox.stats.money==0 and #calls==1)
            mail[2].sender="Bob"; table.remove(mail,2)
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(inbox.stats.money==20)
            inbox:ProcessNextMail(.35)
            assert(#calls==2 and calls[2][2]==1)
        """)

    def test_multi_attachment_and_slow_command_are_confirmed_once(self):
        self.lua.execute("""
            add("Alice","A",0,{"item:A","item:B","item:C"})
            local pending=false
            C_Mail={IsCommandPending=function() return pending end}
            inbox:StartProcessing({})
            inbox:ProcessNextMail(.35)
            pending=true; table.remove(mail[1].items,1)
            inbox:ProcessNextMail(18)
            assert(inbox.isProcessing and #calls==1 and inbox.stats.items==0)
            pending=false; inbox:ProcessNextMail(.35)
            table.remove(mail[1].items,1); inbox:ProcessNextMail(.35)
            table.remove(mail[1].items,1); inbox:ProcessNextMail(.35)
            assert(inbox.stats.items==0 and #calls==1)
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(not inbox.isProcessing and inbox.stats.items==3 and #calls==1)
        """)

    def test_late_row_removal_rescans_bulk_without_wrong_index(self):
        self.lua.execute("""
            add("Alice","A",10); add("Bob","B",20)
            inbox:StartProcessing({})
            inbox:ProcessNextMail(.35)
            mail[2].money=0
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(inbox.stats.money==20)
            table.remove(mail,2)
            inbox:ProcessNextMail(.35); assert(#calls==1 and inbox.isProcessing)
            inbox:ProcessNextMail(.35)
            assert(#calls==2 and calls[2][2]==1)
        """)

    def test_selected_never_retargets_automatically_after_refill(self):
        self.lua.execute("""
            add("Alice","A",10); add("Bob","B",20)
            total=3; selectMail:SelectAll()
            inbox:StartProcessing({selectedAction="return"})
            inbox:ProcessNextMail(.35)
            table.remove(mail,2); add("Claire","C",30); total=2
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(31)
            assert(not inbox.isProcessing and #calls==1 and (inbox.stats.returned or 0)==0)
        """)

    def test_localized_auction_filters_and_forced_sold(self):
        self.lua.execute('''
            AUCTION_HOUSE="Auction House"; AUCTION_EXPIRED_MAIL_SUBJECT="Expired: %s"
            add("Auction House","Expired: Copper Ore",10)
            add("Alice","Expired: Copper Ore",20)
            add("Auction House","Gold",30); mail[3].invoice="seller"
            settings.mailTypes.ahExpired=false
            inbox:StartProcessing({})
            assert(inbox:FindNextLootableMail()==3)
            inbox:StopProcessing()
            settings.mailTypes.ahSold=false; settings.takeMoney=false
            assert(inbox:CountProcessableMail("ahSold")==1)
        ''')

    def test_delete_prompt_refuses_shifted_row(self):
        self.lua.execute('''
            add("Alice","A",10); add("Bob","B",20)
            StaticPopupDialogs={}
            StaticPopup_Show=function(name,_,_,data) dialog=StaticPopupDialogs[name]; popup={data=data} end
            InboxItemCanDelete=function() return true end
            DeleteInboxItem=function(i) table.insert(calls,{"delete",i}) end
            inbox:ConfirmDeleteAction(2)
            table.remove(mail,1)
            dialog.OnAccept(popup); assert(#calls==0)
        ''')

    def test_return_confirmation_snapshot_guards_new_mail(self):
        self.lua.execute('''
            add("Alice","A",10); add("Bob","B",20)
            selectMail:ToggleSelection(2)
            StaticPopupDialogs={}
            StaticPopup_Show=function(name,_,_,data) dialog=StaticPopupDialogs[name]; popup={data=data} end
            inbox:HandleReturnSelectedClick()
            add("Alice","New",50)
            dialog.OnAccept(popup)
            assert(not inbox.isProcessing and #calls==0)
        ''')

    def test_text_copy_and_forward_never_send_or_transfer_attachments(self):
        self.lua.execute('''
            add("Alice","Hello",99,{"item:A"})
            InboxFrame={openMailID=1}
            OpenMailFrame={IsShown=function() return true end}
            GetInboxText=function(i) assert(i==1); return "Hi there" end
            EasyMail.ShowCopyDialog=function(_,title,value) copied=value end
            inbox:CopyOpenMailText()
            assert(copied:find("Alice",1,true) and copied:find("Hi there",1,true))
            local function field()
                return {text="",GetText=function(self) return self.text end,SetText=function(self,v) self.text=v end,SetFocus=function() end}
            end
            SendMailNameEditBox=field(); SendMailSubjectEditBox=field(); SendMailBodyEditBox=field()
            SendMailFrame={IsShown=function() return true end}
            MailFrameTab2={Click=function() end}
            SendMailSubjectEditBox:SetText("Existing draft")
            inbox:ForwardOpenMailText(); assert(SendMailSubjectEditBox:GetText()=="Existing draft")
            SendMailSubjectEditBox:SetText("")
            inbox:ForwardOpenMailText()
            assert(SendMailSubjectEditBox:GetText()=="Fwd: Hello" and SendMailBodyEditBox:GetText():find("Hi there",1,true))
            assert(SendMailNameEditBox:GetText()=="" and #calls==0 and mail[1].money==99 and #mail[1].items==1)
        ''')


UI = r'''
local methods = {}
function methods:SetScript(k,v) self.scripts[k]=v end
function methods:HookScript(k,v) self.scripts[k]=v end
function methods:Show() self.shown=true end
function methods:Hide() self.shown=false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
function methods:IsShown() return self.shown end
function methods:SetText(v) self.text=v; if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self,false) end end
function methods:GetText() return self.text or "" end
function methods:SetEnabled(v) self.enabled=v end
function methods:IsEnabled() return self.enabled end
function methods:GetVerticalScroll() return 0 end
function methods:GetHeight() return 720 end
function methods:SetFocus() self.focus=true end
function methods:HasFocus() return self.focus end
function methods:ClearFocus() self.focus=false end
function methods:CreateFontString() return CreateFrame() end
function methods:GetParent() return self.parent end
function CreateFrame(_,_,parent)
    return setmetatable({scripts={},shown=true,parent=parent,text="",focus=false}, {__index=function(_,k)
        return methods[k] or function() end
    end})
end
UIParent=CreateFrame()
SendMailFrame=CreateFrame()
SendMailNameEditBox=CreateFrame()
SendMailSubjectEditBox=CreateFrame()
SendMailBodyEditBox=CreateFrame()
C_Timer={After=function(_,f) f() end}
strtrim=function(s) return s:match("^%s*(.-)%s*$") end
strsplit=function(_,s) return s:match("^([^-]+)-?(.*)$") end
SlashCmdList={}
EasyMailDB={}
'''

class AddressBookTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(UI)
        for path in ('Compat.lua','Core.lua','Modules/UserExperience.lua'):
            self.lua.execute((ROOT/path).read_text())
        self.lua.execute('''
            function EasyMail:GetPlayerFullName() return "Me-Realm" end
            function EasyMail:GetFavoriteRecipients() return {{name="Alice"}} end
            function EasyMail:GetAlternateCharacters() return {{fullName="Bob-Realm"}} end
            function EasyMail:GetRecentRecipients() return {{name="Alice"},{name="Charles"}} end
            function EasyMail:GetFriendRecipients() return {{name="Delta"}} end
            function EasyMail:GetGuildRecipients() return {{name="Echo"}} end
            function EasyMail:GetRecipientNote(name) if name=="Bob-Realm" then return "Bank Alt" end end
            EasyMail.compat.GetTargetName=function() return nil end
            EasyMail.modules.OpenAll={isProcessing=false,UpdateButtonState=function() end}
            EasyMail.modules.SendTools={SetRecipient=function(_,name) SendMailNameEditBox:SetText(name) end,UpdateWireSubject=function() end}
            ux=EasyMail.modules.UserExperience
        ''')

    def test_rule_settings_and_prepare_callback(self):
        self.lua.execute("""
            function EasyMail:Print() end
            local def={key="herbs",text="Attach Herbs"}
            EasyMail.modules.QuickAttach={
                GetDefinitions=function() return {def} end,
                PrepareRule=function(_,category,name) assert(category==def and name=="Bob-Realm"); prepared=true; return 2,"Review." end,
            }
            ux:ShowSettings("Rules")
            ux.panel.search:SetText("Bob-Realm")
            ux.panel.rows[1].scripts.OnClick()
            assert(EasyMail:GetSendToolsSettings().mailRules.herbs=="Bob-Realm")
            assert(not prepared)
            ux.panel.rows[2].scripts.OnClick()
            assert(prepared and not ux.panel:IsShown())
        """)

    def test_address_book_search_deduplicates_and_fills_only_on_choice(self):
        self.lua.execute('''
            ux:ShowSettings("Contacts"); assert(ux.panel:IsShown())
            assert(#ux:FindContacts("")==5)
            ux.panel.search:SetText("bank")
            assert(ux.panel.rows[1]:IsShown() and ux.panel.rows[1]:GetText():find("Bob",1,true))
            assert(SendMailNameEditBox:GetText()=="")
            ux.panel.rows[1].scripts.OnClick()
            assert(SendMailNameEditBox:GetText()=="Bob-Realm" and not ux.panel:IsShown())
            EasyMail:GetSendToolsSettings().showGuild=false
            ux:BuildContacts(); assert(#ux:FindContacts("echo")==0)
        ''')

    def test_suggestion_does_not_change_typed_recipient_until_clicked(self):
        self.lua.execute('''
            ux:BuildContacts(); ux:HookRecipient()
            SendMailNameEditBox:SetText("Al")
            SendMailNameEditBox.scripts.OnTextChanged(SendMailNameEditBox,true)
            assert(ux.suggestions:IsShown() and SendMailNameEditBox:GetText()=="Al")
            ux.suggestions.rows[1].scripts.OnClick()
            assert(SendMailNameEditBox:GetText()=="Alice" and not ux.suggestions:IsShown())
        ''')

    def test_settings_tab_and_paging_updates_saved_variables(self):
        self.lua.execute('''
            ux:ShowSettings("Inbox")
            assert(ux.panel.rows[1]:GetText():find("Collect gold",1,true))
            ux.panel.rows[1].scripts.OnClick()
            assert(EasyMail:GetOpenAllSettings().takeMoney==false)
            ux.panel.next.scripts.OnClick()
            assert(ux.page==2)
        ''')

class QuickAttachTests(unittest.TestCase):
    def test_categories_respect_bag_flags_and_leave_cursor_untouched(self):
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute('''
            GetItemInfo=function(link) return link,nil,nil,nil,nil,nil,nil,20,nil,nil,nil,7,link=="cloth" and 5 or 9 end
            NUM_BAG_SLOTS=1
            bagItems={[0]={link="cloth",stackCount=20,isLocked=false},[1]={link="herb",stackCount=20,isLocked=false}}
            C_Container={
                GetContainerNumSlots=function() return 1 end,
                GetContainerItemInfo=function(bag) return bagItems[bag] end,
                GetContainerItemLink=function(bag) return bagItems[bag] and bagItems[bag].link end,
                PickupContainerItem=function(bag) cursor=bagItems[bag]; bagItems[bag]=nil end,
            }
            SendMailFrame={IsShown=function() return true end}
            CursorHasItem=function() return cursor~=nil end
            attachments={}
            ClickSendMailItemButton=function() table.insert(attachments,cursor); cursor=nil end
            GetSendMailItem=function(slot) return attachments[slot] and attachments[slot].link end
        ''')
        lua.execute((ROOT/'Compat.lua').read_text())
        lua.execute('''
            EasyMail.modules={}
            settings={quickAttachBags={[1]=false}}
            function EasyMail:RegisterModule(name,m) self.modules[name]=m end
            function EasyMail:GetSendToolsSettings() return settings end
        ''')
        lua.execute((ROOT/'Modules/QuickAttach.lua').read_text())
        lua.execute('''
            q=EasyMail.modules.QuickAttach
            local counts=q:GetMatchCounts()
            assert(counts.cloth==1 and not counts.herbs)
            local cloth
            for _,def in ipairs(q:GetDefinitions()) do if def.key=="cloth" then cloth=def end end
            local function field()
                return {text="",GetText=function(self) return self.text end}
            end
            SendMailNameEditBox=field(); SendMailSubjectEditBox=field(); SendMailBodyEditBox=field()
            local queued={}
            EasyMail.modules.MassSend={
                IsActive=function() return false end, GetQueueCount=function() return #queued end,
                QueueItem=function(_,bag,slot) table.insert(queued,{bag,slot}); return true end,
                ShowQueueViewer=function() viewerShown=true end,
            }
            EasyMail.modules.SendTools={SetRecipient=function(_,name) SendMailNameEditBox.text=name end}
            local herb
            for _,def in ipairs(q:GetDefinitions()) do if def.key=="herbs" then herb=def end end
            assert(q:PrepareRule(herb,"Alt")==0 and #queued==0)
            assert(q:PrepareRule(cloth,"Alt")==1 and #queued==1 and queued[1][1]==0)
            assert(viewerShown and #attachments==0 and SendMailNameEditBox.text=="Alt")
            assert(q:PrepareRule(cloth,"Other")==0 and SendMailNameEditBox.text=="Alt")
            cursor={link="unrelated"}
            assert(q:AttachByDefinition(cloth)==0 and cursor.link=="unrelated")
            cursor=nil
            assert(q:AttachByDefinition(cloth)==1)
            assert(attachments[1].link=="cloth" and bagItems[1].link=="herb")
        ''')

if __name__ == "__main__":
    unittest.main()
