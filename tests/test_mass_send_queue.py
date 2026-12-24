"""Mass Send queue lifecycle regression checks using Lua 5.1 and mock mail APIs."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]

FIXTURE = r'''
items = {}
messages = {}
attachments = {}
sent = {}
timers = {}
cursor = nil
ATTACHMENTS_MAX_SEND = 12
C_Container = {
    GetContainerItemInfo = function(_, slot) return items[slot] end,
    GetContainerItemLink = function(_, slot)
        local item = items[slot]
        return item and item.link
    end,
    PickupContainerItem = function(_, slot)
        local item = items[slot]
        assert(item and not item.isLocked and not cursor)
        cursor = item
        items[slot] = nil
    end,
}
function addItem(slot, link, count)
    items[slot] = {link=link, stackCount=count, isLocked=false}
end
GetSendMailItem = function(slot)
    return attachments[slot] and attachments[slot].link
end
CursorHasItem = function() return cursor ~= nil end
ClickSendMailItemButton = function()
    assert(cursor and #attachments < ATTACHMENTS_MAX_SEND)
    table.insert(attachments, cursor)
    cursor = nil
end
SendMailFrame = {IsShown=function() return true end}
SendMailNameEditBox = {GetText=function() return "Recipient" end, SetText=function() end}
SendMailSubjectEditBox = {GetText=function() return "Subject" end, SetText=function() end}
SendMailBodyEditBox = {GetText=function() return "Body" end, SetText=function() end}
GetTime = function() return 1 end
C_Timer = {After=function(_, callback) table.insert(timers, callback) end}
SendMail = function(recipient, subject, body)
    assert(recipient == "Recipient" and subject == "Subject" and body == "Body")
    table.insert(sent, attachments)
    attachments = {}
end
function EasyMail:RegisterModule(_, module) self.massSend = module end
function EasyMail:NormalizeRecipient(name) return name end
function EasyMail:Print(message) table.insert(messages, message) end
function EasyMail:AddRecentRecipient() end
function EasyMail:SetLastMailedRecipient() end
function hasMessage(text)
    for _, message in ipairs(messages) do
        if string.find(message, text, 1, true) then return true end
    end
    return false
end
'''


class MassSendQueueTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute((ROOT / 'Compat.lua').read_text())
        self.lua.execute(FIXTURE)
        self.lua.execute((ROOT / 'Modules/MassSend.lua').read_text())
        self.lua.execute('queue = EasyMail.massSend')

    def run_lua(self, code):
        self.lua.execute(code)

    def test_locked_entry_pauses_then_sends_after_unlock(self):
        self.run_lua('''
            addItem(1, "item:42", 3)
            assert(queue:QueueItem(0, 1))
            items[1].isLocked = true
            queue:StartFromQueue()
            assert(not queue:IsActive() and #sent == 0)
            assert(queue:GetQueueCount() == 1 and hasMessage("1 queued stack(s) retained"))
            assert(hasMessage("click Start Mass Send again"))
            items[1].isLocked = false
            queue:StartFromQueue()
            assert(queue:IsActive() and queue:GetQueueCount() == 0 and #sent == 1)
            assert(sent[1][1].link == "item:42" and sent[1][1].stackCount == 3)
            queue:ContinueAfterSuccess()
            assert(not queue:IsActive() and hasMessage("Mass Send complete"))
        ''')

    def test_mixed_queue_skips_changed_slots_retains_locked_and_sends_only_matching(self):
        self.run_lua('''
            for i = 1, 4 do
                addItem(i, "item:" .. i, 2)
                assert(queue:QueueItem(0, i))
            end
            items[1].isLocked = true
            addItem(2, "item:99", 2)
            items[3].stackCount = 10
            queue:StartFromQueue()
            assert(#sent == 1 and #sent[1] == 1 and sent[1][1].link == "item:4")
            assert(items[2].link == "item:99" and items[3].stackCount == 10)
            assert(queue:GetQueueCount() == 1 and queue.queue[1].slot == 1)
            assert(hasMessage("Mass Send removed 2 queued stack(s)"))
            queue:ContinueAfterSuccess()
            assert(not queue:IsActive() and hasMessage("Mass Send paused"))
            assert(not hasMessage("Mass Send complete") and #sent == 1)
            items[1].isLocked = false
            queue:StartFromQueue()
            assert(#sent == 2 and sent[2][1].link == "item:1")
            queue:ContinueAfterSuccess()
            assert(not queue:IsActive() and queue:GetQueueCount() == 0)
        ''')

    def test_missing_and_secret_slot_data_are_not_removed_or_sent(self):
        self.run_lua('''
            addItem(1, "item:1", 4)
            assert(queue:QueueItem(0, 1))
            local original = items[1]
            items[1] = nil
            queue:StartFromQueue()
            assert(queue:GetQueueCount() == 1 and #sent == 0)
            local secret = setmetatable({}, {__concat=function() error("secret concatenated") end})
            issecretvalue = function(value) return rawequal(value, secret) end
            items[1] = {link=secret, stackCount=4, isLocked=false}
            assert(queue:AttachQueuedItems() == 0 and queue:GetQueueCount() == 1)
            items[1] = {link="item:1", stackCount=secret, isLocked=false}
            assert(queue:AttachQueuedItems() == 0 and queue:GetQueueCount() == 1)
            items[1] = original
            queue:StartFromQueue()
            assert(#sent == 1 and sent[1][1].link == "item:1")
        ''')

    def test_send_failure_and_timeout_do_not_continue_automatically(self):
        self.run_lua('''
            ATTACHMENTS_MAX_SEND = 1
            for i = 1, 3 do
                addItem(i, "item:" .. i, 1)
                assert(queue:QueueItem(0, i))
            end
            queue:StartFromQueue()
            assert(queue:IsActive() and #sent == 1 and queue:GetQueueCount() == 2)
            queue:HandleSendFailed()
            assert(not queue:IsActive() and queue:GetQueueCount() == 2)
            timers[1]()
            assert(#sent == 1 and hasMessage("send failure"))
            queue:StartFromQueue()
            assert(queue:IsActive() and #sent == 2 and queue:GetQueueCount() == 1)
            timers[2]()
            assert(not queue:IsActive() and #sent == 2 and queue:GetQueueCount() == 1)
            assert(hasMessage("game never confirmed"))
        ''')

    def test_queue_confirmation_refuses_changed_recipient(self):
        self.run_lua('''
            addItem(1, "item:42", 3)
            assert(queue:QueueItem(0, 1))
            peer="Recipient"
            SendMailNameEditBox.GetText=function() return peer end
            StaticPopupDialogs={}
            StaticPopup_Show=function(name,_,_,data) dialog=StaticPopupDialogs[name]; popup={data=data} end
            queue:ConfirmStart()
            peer="Someoneelse"
            dialog.OnAccept(popup)
            assert(#sent==0 and queue:GetQueueCount()==1 and not queue:IsActive())
            peer="Recipient"
            queue:ConfirmStart()
            dialog.OnAccept(popup)
            assert(#sent==1 and queue:IsActive())
        ''')

    def test_changed_draft_pauses_queue_between_mails(self):
        self.run_lua('''
            ATTACHMENTS_MAX_SEND=1
            addItem(1, "item:1", 1); addItem(2, "item:2", 1)
            assert(queue:QueueItem(0,1) and queue:QueueItem(0,2))
            queue:StartFromQueue()
            assert(#sent==1 and queue:GetQueueCount()==1)
            SendMailNameEditBox.GetText=function() return "Other" end
            queue:ContinueAfterSuccess()
            assert(#sent==1 and queue:GetQueueCount()==1 and not queue:IsActive())
        ''')

    def test_full_draft_sends_before_queued_items(self):
        self.run_lua('''
            ATTACHMENTS_MAX_SEND=1
            attachments[1]={link="item:1",stackCount=1}
            addItem(2,"item:2",1)
            assert(queue:QueueItem(0,2))
            queue:StartFromQueue()
            assert(#sent==1 and sent[1][1].link=="item:1" and queue:GetQueueCount()==1)
            queue:ContinueAfterSuccess()
            assert(#sent==2 and sent[2][1].link=="item:2")
        ''')


if __name__ == '__main__':
    unittest.main()
