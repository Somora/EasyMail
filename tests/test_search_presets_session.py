"""EasyMail 1.3.0 search, favorites and confirmed-wallet session checks."""
import unittest
from lupa.lua51 import LuaRuntime
from test_mailbox_ux import ROOT, INBOX, UI


class SearchPresetSessionTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute((ROOT/'Compat.lua').read_text())
        self.lua.execute(INBOX)
        self.lua.execute("""
            local create=CreateFrame
            CreateFrame=function(...) local frame=create(...); processor=processor or frame; return frame end
            InboxFrame={pageNum=1, IsShown=function() return true end, Update=function() pageUpdated=true end}
            settings.stopOnBagsFull=true
            settings.mailTypes.ahCancelled=true
            settings.mailTypes.ahWon=true
        """)
        for path in ('Modules/OpenAll.lua','Modules/OpenAllSelect.lua'):
            self.lua.execute((ROOT/path).read_text())
        self.lua.execute("""
            inbox=EasyMail.modules.OpenAll; selectMail=EasyMail.modules.OpenAllSelect
            inbox.UpdateVisibleSelections=function() end
            inbox.UpdateVisibleExpiryIndicators=function() end
            selectMail.UpdateVisibleSelections=function() end
            inbox.CanFitAnyInboxAttachment=function() return true end
            wallet=1000
            GetMoney=function() return wallet end
        """)

    def test_search_sender_subject_attachment_and_literal_query(self):
        self.lua.execute("""
            add("Alice-Realm","Hi",10,{"Silver Bar"})
            add("Bob","ALICE says % hello",20)
            add("Carol","Send",0,{"AlIcE's Potion"})
            add("Dave","Another",0,{"Iron Ore"})
            total=9
            local r=inbox:FindInboxMail("  aLiCe ")
            assert(r.shown==4 and r.total==9 and #r.matches==3 and r.unknown==0)
            assert(r.matches[1].index==1 and r.matches[2].index==2 and r.matches[3].item=="AlIcE's Potion")
            assert(#inbox:FindInboxMail("%").matches==1)
            assert(#inbox:FindInboxMail("").matches==0)
            assert(#inbox:FindInboxMail("silver").matches==1)
            assert(#calls==0 and selectMail:GetSelectedMailCount()==0)
        """)

    def test_search_omits_readability_unknown_and_blocks_selection(self):
        self.lua.execute("""
            add("Alice","Visible",100)
            add(nil,"missing sender",100)
            add("Carol","Unreadable item",0,{"Silver Bar"})
            local secret={}
            issecretvalue=function(x) return rawequal(x,secret) end
            local old=GetInboxItem
            GetInboxItem=function(i,j) if i==3 and j==1 then return secret end; return old(i,j) end
            local r=inbox:FindInboxMail("Alice")
            assert(#r.matches==1 and r.unknown==2 and not inbox:SelectSearchMatches(r))
            assert(selectMail:GetSelectedMailCount()==0 and #calls==0)
        """)

    def test_search_navigation_only_and_stale_results_rejected(self):
        self.lua.execute("""
            for i=1,9 do add("Sender",tostring(i),0) end
            local r=inbox:FindInboxMail("9")
            assert(inbox:GoToSearchResult(r,r.matches[1]) and InboxFrame.pageNum==2 and pageUpdated)
            assert(#calls==0 and selectMail:GetSelectedMailCount()==0)
            table.remove(mail,2)
            assert(not inbox:GoToSearchResult(r,r.matches[1]))
            assert(not inbox:SelectSearchMatches(r) and #calls==0)
        """)

    def test_search_select_matches_explicitly_but_open_all_stays_unfiltered(self):
        self.lua.execute("""
            add("Alice","A",10); add("Bob","B",20); add("Alice","C",30)
            local r=inbox:FindInboxMail("Alice")
            assert(inbox:SelectSearchMatches(r))
            assert(selectMail:GetSelectedMailCount()==2 and selectMail:IsMailSelected(1) and selectMail:IsMailSelected(3))
            assert(#calls==0)
            inbox:StartProcessing({})
            inbox:ProcessNextMail(.35); assert(calls[1][2]==3)
            wallet=wallet+30; table.remove(mail,3)
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(calls[2][2]==2) -- Bob was not a search match, but Open All is unchanged.
        """)

    def test_selected_search_matches_remain_guarded_against_mailbox_change(self):
        self.lua.execute("""
            add("Alice","A",10); add("Bob","B",20); add("Alice","C",30)
            local r=inbox:FindInboxMail("Alice")
            assert(inbox:SelectSearchMatches(r))
            table.remove(mail,2)
            inbox:HandleOpenSelectedClick()
            assert(not inbox.isProcessing and #calls==0 and selectMail:GetSelectedMailCount()==0)
        """)

    def test_filter_presets_copy_restore_and_clear_resume_and_selection(self):
        self.lua.execute("""
            add("Alice","A",10)
            settings.takeItems=false; settings.leaveFreeSlots=3; settings.mailTypes.ahSold=false
            local ok=inbox:SaveFilterPreset(" Gold only ")
            assert(ok and #inbox:ListFilterPresets()==1 and inbox:ListFilterPresets()[1].active)
            settings.takeItems=true; settings.leaveFreeSlots=0; settings.mailTypes.ahSold=true
            selectMail:ToggleSelection(1)
            inbox.pausedRun={}
            assert(inbox:LoadFilterPreset("gold ONLY"))
            assert(not settings.takeItems and settings.leaveFreeSlots==3 and not settings.mailTypes.ahSold)
            assert(not inbox.pausedRun and selectMail:GetSelectedMailCount()==0 and #calls==0)
            settings.mailTypes.ahSold=true
            assert(not settings.favoritePresets["Gold only"].mailTypes.ahSold)
            assert(inbox:SaveFilterPreset("gold only") and #inbox:ListFilterPresets()==1)
            assert(settings.favoritePresets["Gold only"].mailTypes.ahSold)
            assert(inbox:RemoveFilterPreset("Gold ONLY") and #inbox:ListFilterPresets()==0)
        """)

    def test_filter_presets_refuse_invalid_busy_and_corrupt_values(self):
        self.lua.execute("""
            assert(not inbox:SaveFilterPreset("")); assert(not inbox:SaveFilterPreset("|cBlue"))
            for i=1,12 do assert(inbox:SaveFilterPreset("Favorite "..i)) end
            assert(not inbox:SaveFilterPreset("Overflow"))
            settings.favoritePresets["Favorite 1"].allowCOD="yes"
            assert(not inbox:LoadFilterPreset("Favorite 1") and settings.allowCOD==false)
            add("Alice","A",10); inbox:StartProcessing({})
            assert(not inbox:SaveFilterPreset("Test"))
            assert(not inbox:LoadFilterPreset("Favorite 2"))
            assert(not inbox:RemoveFilterPreset("Favorite 2"))
            inbox:ToggleMailType("ahSold"); inbox:AdjustReservedSlots(1)
            assert(settings.mailTypes.ahSold and settings.leaveFreeSlots==0)
        """)

    def test_filter_change_during_run_stops_before_next_request(self):
        self.lua.execute("""
            add("Alice","A",10); add("Bob","B",20)
            inbox:StartProcessing({}); inbox:ProcessNextMail(.35)
            assert(#calls==1 and calls[1][2]==2)
            settings.allowCOD=true
            wallet=wallet+20; table.remove(mail,2)
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(not inbox.isProcessing and #calls==1 and inbox.sessionMoney==20)
        """)

    def test_session_gold_needs_exact_wallet_delta_and_persists_across_mailboxes(self):
        self.lua.execute("""
            add("Auction House","Sold",30); mail[1].invoice="seller"
            inbox:StartProcessing({ahSoldOnly=true}); inbox:ProcessNextMail(.35)
            table.remove(mail,1); wallet=wallet+30
            inbox:ProcessNextMail(.35)
            assert(not inbox.sessionMoney)
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(inbox.sessionMoney==30 and inbox.sessionGoldByType.ahSold==30)
            inbox.EnsureMenu=function() end; inbox.EnsureUi=function() end; inbox.HideBlizzardButton=function() end
            inbox:OnInitialize()
            processor.OnEvent(nil,"MAIL_CLOSED"); processor.OnEvent(nil,"MAIL_SHOW")
            add("Alice","Second",20)
            inbox:StartProcessing({}); inbox:ProcessNextMail(.35)
            table.remove(mail,1); wallet=wallet+20
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(inbox.sessionMoney==50)
            assert(inbox:SessionGoldLines()[2]:find("30",1,true) and inbox:SessionGoldLines()[2]:find("20",1,true))
        """)

    def test_mismatched_wallet_and_missing_wallet_are_not_counted(self):
        self.lua.execute("""
            add("Alice","A",10); inbox:StartProcessing({}); inbox:ProcessNextMail(.35)
            table.remove(mail,1); wallet=wallet+9
            inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(not inbox.sessionMoney and inbox.sessionUnverifiedMoney==10)
            GetMoney=nil
            add("Alice","B",20); inbox:StartProcessing({}); inbox:ProcessNextMail(.35)
            table.remove(mail,1); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(not inbox.sessionMoney and inbox.sessionUnverifiedMoney==30)
        """)

    def test_unconfirmed_or_returned_gold_never_counted(self):
        self.lua.execute("""
            add("Alice","A",10); inbox:StartProcessing({}); inbox:ProcessNextMail(.35)
            wallet=wallet+10
            inbox:ProcessNextMail(31)
            assert(not inbox.isProcessing and not inbox.sessionMoney and not inbox.sessionUnverifiedMoney)
            selectMail:SelectAll(); inbox:StartProcessing({selectedAction="return"}); inbox:ProcessNextMail(.35)
            table.remove(mail,1); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35); inbox:ProcessNextMail(.35)
            assert(not inbox.sessionMoney and not inbox.sessionUnverifiedMoney)
        """)


class SearchPresetsUI(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(UI)
        self.lua.execute("""
            InboxFrame=CreateFrame(); inboxMessages={}
            DEFAULT_CHAT_FRAME={AddMessage=function(_,m) table.insert(inboxMessages,m) end}
            strlower=string.lower
        """)
        for path in ('Compat.lua','Core.lua','Modules/UserExperience.lua'):
            self.lua.execute((ROOT/path).read_text())
        self.lua.execute("""
            ux=EasyMail.modules.UserExperience
            EasyMail.modules.OpenAll={
                isProcessing=false,
                FindInboxMail=function(_,text)
                    return {matches=text=="" and {} or {{index=1,sender="Alice",subject=text,item="Iron",key="1"}},shown=1,total=3,unknown=0}
                end,
                GoToSearchResult=function(_,s,m) navigated=m.index; return true end,
                SelectSearchMatches=function(_,s) selected=#s.matches; return true end,
                SessionGoldLines=function() return {"Confirmed: 100","Auction sales: 30"} end,
                ListFilterPresets=function() return {{name="Gold",active=false,allowCOD=true,includeGM=false}} end,
                SaveFilterPreset=function(_,name) saved=name; return true,"saved" end,
                LoadFilterPreset=function(_,name) loaded=name; return true,"loaded" end,
                RemoveFilterPreset=function(_,name) removed=name; return true,"removed" end,
            }
        """)

    def test_search_entry_and_row_action_callbacks(self):
        self.lua.execute("""
            SlashCmdList.EASYMAIL("search")
            assert(ux.tab=="Search" and not ux.panel.extra:IsEnabled())
            ux.panel.search:SetText("Iron")
            assert(ux.panel.rows[2]:GetText():find("Alice",1,true))
            assert(ux.panel.extra:IsEnabled())
            ux.panel.extra.scripts.OnClick()
            assert(selected==1 and not ux.panel:IsShown())
            SlashCmdList.EASYMAIL("search"); ux.panel.search:SetText("Iron")
            ux.panel.rows[2].scripts.OnClick()
            assert(navigated==1 and not ux.panel:IsShown())
        """)

    def test_presets_ui_and_session_slash(self):
        self.lua.execute("""
            SlashCmdList.EASYMAIL("presets")
            assert(ux.tab=="Presets" and ux.panel.rows[1]:GetText():find("COD ON",1,true))
            ux.panel.search:SetText("New")
            ux.panel.extra.scripts.OnClick(); assert(saved=="New")
            ux.panel.rows[1].scripts.OnClick(); assert(loaded=="Gold")
            ux.panel.rows[2].scripts.OnClick(); assert(removed=="Gold")
            SlashCmdList.EASYMAIL("session")
            assert(inboxMessages[#inboxMessages]:find("Auction sales",1,true))
        """)

    def test_stale_visible_callbacks_are_disabled_when_run_starts(self):
        self.lua.execute("""
            SlashCmdList.EASYMAIL("presets")
            EasyMail.modules.OpenAll.isProcessing=true
            ux.panel.extra.scripts.OnClick(); ux.panel.rows[1].scripts.OnClick()
            assert(not saved and not loaded)
        """)


if __name__=="__main__":
    unittest.main()
