"""Run with Python and lupa installed. Mocks cannot reproduce WoW's taint engine."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


class ApiSafetyTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute((ROOT / 'Compat.lua').read_text())

    def run_lua(self, code):
        self.lua.execute(code)

    def test_all_addon_files_compile_as_lua51(self):
        for file in [*ROOT.glob('*.lua'), *ROOT.glob('Modules/*.lua')]:
            self.lua.compile(file.read_text(), name=str(file))

    def test_item_subject_updates_and_preserves_custom_subject(self):
        self.run_lua('''
            CreateFrame = function() return {} end
            EasyMail.modules = {}
            function EasyMail:RegisterModule(name, module) self.modules[name]=module end
            strtrim = function(text) return text:match("^%s*(.-)%s*$") end
            subject = ""
            SendMailSubjectEditBox = {
                GetText=function() return subject end,
                SetText=function(_, value) subject=value end,
            }
            items = {[2]="Linen Cloth", [3]="Copper Ore"}
            counts = {}
            GetSendMailItem = function(slot) return items[slot], nil, nil, counts[slot] end
        ''')
        self.lua.execute((ROOT / 'Modules/SendTools.lua').read_text())
        self.run_lua('''
            local module = EasyMail.modules.SendTools
            module.GetSettings = function() return {autoWireSubject=true} end
            module:UpdateWireSubject()
            assert(subject == "Linen Cloth x1")
            counts[2] = 20
            items[4] = "Linen Cloth"
            counts[4] = 5
            module:UpdateWireSubject()
            assert(subject == "Linen Cloth x25")
            items[4] = nil
            items[2] = nil
            module:UpdateWireSubject()
            assert(subject == "Copper Ore x1")
            items = {}
            module:UpdateWireSubject()
            assert(subject == "")
            subject = "A gift for you"
            items[1] = "Linen Cloth"
            module:UpdateWireSubject()
            assert(subject == "A gift for you")
            subject = "Linen Cloth"
            module.lastAutoSubject = subject
            module.subjectEditedByUser = true
            items[1] = "Copper Ore"
            module:UpdateWireSubject()
            assert(subject == "Linen Cloth")
            module.subjectEditedByUser = nil
            subject = ""
            SendMailMoneyGold = {GetText=function() return "10" end}
            module:UpdateWireSubject()
            assert(subject == "10g")
            module.GetSettings = function() return {autoWireSubject=false} end
            module:UpdateWireSubject()
            assert(subject == "Copper Ore x1")
        ''')

    def test_target_names_and_classic_without_secret_api(self):
        self.run_lua('''
            UnitExists = function() return true end
            UnitIsPlayer = function() return true end
            UnitIsUnit = function() return false end
            UnitName = function() return "Somora", "TestRealm" end
            assert(EasyMail.compat.GetTargetName() == "Somora-TestRealm")
            UnitName = function() return "Somora", nil end
            assert(EasyMail.compat.GetTargetName() == "Somora")
            UnitIsUnit = function() return true end
            assert(EasyMail.compat.GetTargetName() == nil)
        ''')

    def test_secret_target_inputs_stop_before_use(self):
        self.run_lua('''
            secret = setmetatable({}, {
                __concat = function() error("secret concatenated") end,
                __eq = function() error("secret compared") end,
            })
            issecretvalue = function(v) return rawequal(v, secret) end
            for _, stage in ipairs({"exists", "player", "self", "name", "realm"}) do
                UnitExists = function() if stage == "exists" then return secret end return true end
                UnitIsPlayer = function() if stage == "player" then return secret end return true end
                UnitIsUnit = function() if stage == "self" then return secret end return false end
                UnitName = function()
                    assert(stage ~= "exists" and stage ~= "player" and stage ~= "self")
                    if stage == "name" then return secret, "Realm" end
                    return "Somora", secret
                end
                assert(EasyMail.compat.GetTargetName() == nil)
            end
        ''')

    def test_legacy_item_lock_and_stack_preserved(self):
        self.run_lua('''
            GetContainerItemInfo = function() return 123, 20, true end
            local item = EasyMail.compat.GetContainerItemInfo(0, 1)
            assert(item.stackCount == 20 and item.isLocked == true)
            C_Container = { GetContainerItemInfo = function() return {stackCount=7, isLocked=false} end }
            assert(EasyMail.compat.GetContainerItemInfo(0, 1).stackCount == 7)
        ''')

    def test_quick_attach_leaves_blizzard_error_handlers_untouched(self):
        self.run_lua('''
            EasyMail.modules = {}
            function EasyMail:RegisterModule(name, module) self.modules[name] = module end
            local original = function() end
            UIErrorsFrame = {AddMessage=original, SetScript=function() error("Blizzard script replaced") end}
            originalErrorHandler = original
        ''')
        self.lua.execute((ROOT / 'Modules/QuickAttach.lua').read_text())
        self.run_lua('''
            EasyMail.modules.QuickAttach:OnInitialize()
            assert(UIErrorsFrame.AddMessage == originalErrorHandler)
        ''')

    def load_open_all(self):
        self.run_lua('''
            function CreateFrame()
                return {Hide=function() end, RegisterEvent=function() end,
                    SetScript=function(self, event, callback) self[event]=callback end}
            end
            EasyMail.modules = {}
            function EasyMail:RegisterModule(name, module) self.modules[name]=module end
        ''')
        # Capture the module's processor frame while loading it.
        self.run_lua('''
            local create = CreateFrame
            CreateFrame = function() processor = create() return processor end
        ''')
        self.lua.execute((ROOT / 'Modules/OpenAll.lua').read_text())

    def test_inbox_page_recovers_after_looting_and_reopening(self):
        self.load_open_all()
        self.run_lua('''
            count, refreshes = 3, 0
            GetInboxNumItems = function() return count end
            InboxFrame = {pageNum=4, Update=function() refreshes=refreshes+1 end}
            local module = EasyMail.modules.OpenAll
            module:RefreshInboxPage(false)
            assert(InboxFrame.pageNum == 1 and refreshes == 1)
            count, InboxFrame.pageNum = 15, 2
            module:RefreshInboxPage(false)
            assert(InboxFrame.pageNum == 2 and refreshes == 1)
            module:RefreshInboxPage(true)
            assert(InboxFrame.pageNum == 1 and refreshes == 2)
            count, InboxFrame.pageNum = 0, 3
            module:RefreshInboxPage(false)
            assert(InboxFrame.pageNum == 1 and refreshes == 3)
            InboxFrame.Update = nil
            InboxFrame_Update = function() refreshes=refreshes+1 end
            InboxFrame.pageNum = 2
            module:RefreshInboxPage(false)
            assert(refreshes == 4)
        ''')

    def test_hiding_native_open_all_does_not_touch_other_buttons(self):
        self.load_open_all()
        self.run_lua('''
            local hidden = 0
            OPEN_ALL_MAIL = nil
            InboxFrame = {
                OpenAllMail={Hide=function() hidden=hidden+1 end},
                GetChildren=function() error("Unrelated buttons inspected") end,
            }
            EasyMail.modules.OpenAll:HideBlizzardButton()
            assert(hidden == 1)
        ''')

    def test_forever_row_click_uses_absolute_index_without_repeating_native_loot(self):
        self.load_open_all()
        self.run_lua('''
            GetBuildInfo = function() return nil, nil, nil, 16001 end
            InboxFrame = {pageNum=2}
            GetInboxNumItems = function() return 9 end
            GetInboxHeaderInfo = function(index)
                assert(index == 8)
                return nil, nil, "Sender", "Subject", 0, 0, 10, 0
            end
            GetInboxItem = function() error("No attachments to scan") end
            IsControlKeyDown = function() return true end
            ReturnInboxItem = function(index) returned = index end
            local module = EasyMail.modules.OpenAll
            local row = {index=8, GetID=function() return 0 end}
            IsModifiedClick = function() return true end
            module:HandleInboxRowClick(row)
            assert(returned == nil)
            IsModifiedClick = function() return false end
            module:HandleInboxRowClick(row)
            assert(returned == 8)
        ''')

    def test_forever_page_methods_refresh_selection_and_delete_buttons(self):
        self.load_open_all()
        self.run_lua('''
            InboxFrame = {pageNum=1}
            InboxFrame.NextPageButton = {NextPage=function() InboxFrame.pageNum=2 end}
            InboxFrame.PrevPageButton = {PrevPage=function() InboxFrame.pageNum=1 end}
            hooksecurefunc = function(object, key, hook)
                local original = object[key]
                object[key] = function(...) original(...) hook(...) end
            end
            C_Timer = {After=function(_, callback) callback() end}
            local module = EasyMail.modules.OpenAll
            module.UpdateVisibleExpiryIndicators = function() expiryPage=InboxFrame.pageNum end
            module.UpdateVisibleSelections = function() selectionPage=InboxFrame.pageNum end
            module:HookPageNavigation()
            InboxFrame.NextPageButton:NextPage()
            assert(expiryPage == 2 and selectionPage == 2)
            InboxFrame.PrevPageButton:PrevPage()
            assert(expiryPage == 1 and selectionPage == 1)
        ''')

    def test_inbox_secret_error_ignored_and_public_error_still_stops(self):
        self.load_open_all()
        self.run_lua('''
            local module = EasyMail.modules.OpenAll
            module.EnsureMenu = function() end
            module.GetSettings = function() return {stopOnBagsFull=true} end
            module.StopProcessing = function(self, reason) stopped=reason end
            module:OnInitialize()
            module.isProcessing = true
            module.pending = {action="items", info={codAmount=0}}
            local secret = {}
            issecretvalue = function(v) return rawequal(v, secret) end
            processor.OnEvent(nil, "UI_ERROR_MESSAGE", secret, secret)
            assert(stopped == nil)
            ERR_INV_FULL = "full"
            module.pending.action = "money"
            processor.OnEvent(nil, "UI_ERROR_MESSAGE", 1, "full")
            assert(stopped == nil)
            module.pending.action = "items"
            processor.OnEvent(nil, "UI_ERROR_MESSAGE", 1, "full")
            assert(stopped == "bags full")
        ''')

    def test_take_all_only_loots_open_non_cod_non_gm_mail(self):
        self.load_open_all()
        self.run_lua('''
            local module = EasyMail.modules.OpenAll
            EasyMail.Print = function() end
            InboxFrame = {openMailID=2}
            OpenMailFrame = {IsShown=function() return true end}
            GetInboxNumItems = function() return 3 end
            cod, gm, pending = 0, false, false
            GetInboxHeaderInfo = function(index)
                assert(index == 2)
                return nil, nil, "Sender", "Subject", 100, cod, 10, 0, nil, nil, nil, nil, gm
            end
            C_Mail = {IsCommandPending=function() return pending end}
            calls = 0
            AutoLootMailItem = function(index) assert(index == 2) calls=calls+1 end
            module:TakeAllFromOpenMail()
            assert(calls == 1)
            cod = 100
            module:TakeAllFromOpenMail()
            cod, gm = 0, true
            module:TakeAllFromOpenMail()
            gm, pending = false, true
            module:TakeAllFromOpenMail()
            pending, module.isProcessing = false, true
            module:TakeAllFromOpenMail()
            assert(calls == 1)
        ''')


if __name__ == '__main__':
    unittest.main()
