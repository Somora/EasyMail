"""Regression cases for OneForAll's unpositioned-but-visible mailbox."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
MOCK = r'''
local scripts = {}
watcher = {
    RegisterEvent = function() end,
    SetScript = function(_, event, fn) scripts[event] = fn end,
}
CreateFrame = function() return watcher end
local f = {ofaMovable=true, left=120, top=800, alpha=1, shown=true, visible=true}
MailFrame = f
UIParent = {}
OneForAllDB = {qol={moveWindows=true}}
combat = false
InCombatLockdown = function() return combat end
function f:IsForbidden() return self.forbidden end
function f:IsShown() return self.shown end
function f:IsVisible() return self.visible end
function f:GetAlpha() return self.alpha end
function f:GetLeft() return self.left end
function f:GetTop() return self.top end
function f:ClearAllPoints() self.cleared = (self.cleared or 0) + 1 end
function f:SetPoint(point,relative,relPoint,x,y)
    assert(point=="TOPLEFT" and relative==UIParent)
    self.anchor = {relPoint,x,y}
    self.left = x
    self.top = relPoint=="BOTTOMLEFT" and y or 1080+y
end
function event(e) scripts.OnEvent(watcher,e) end
function tick(n)
    for i=1,n do
        if scripts.OnUpdate then scripts.OnUpdate(watcher,0.11) end
    end
end
function lose() f.left=nil; f.top=nil end
function active() return scripts.OnUpdate ~= nil end
'''

class OneForAllCompatTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute((ROOT/'Compat.lua').read_text())
        self.lua.execute(MOCK)
        self.lua.execute((ROOT/'Modules/OneForAllCompat.lua').read_text())

    def test_preserves_latest_dragged_position(self):
        self.lua.execute('''
            event("MAIL_SHOW")
            MailFrame.left=360; MailFrame.top=870; tick(1)
            lose(); tick(1); assert(MailFrame.cleared==nil)
            tick(1); assert(MailFrame.cleared==1)
            assert(MailFrame.anchor[1]=="BOTTOMLEFT" and MailFrame.left==360 and MailFrame.top==870)
            tick(5); assert(MailFrame.cleared==1)
        ''')

    def test_fallback_when_no_position_has_existed(self):
        self.lua.execute('''
            lose(); event("MAIL_SHOW"); tick(1)
            assert(MailFrame.anchor[1]=="TOPLEFT" and MailFrame.anchor[2]==30 and MailFrame.anchor[3]==-100)
        ''')

    def test_transient_relayout_no_repair(self):
        self.lua.execute('''
            event("MAIL_SHOW"); lose(); tick(1)
            MailFrame.left=240; MailFrame.top=850; tick(1)
            assert(MailFrame.cleared==nil)
        ''')

    def test_no_other_addon_no_monitor(self):
        self.lua.execute('''
            OneForAllDB=nil; event("MAIL_SHOW"); lose(); tick(5)
            assert(not active() and not MailFrame.cleared)
        ''')

    def test_option_disabled_and_frame_flag_absent(self):
        self.lua.execute('''
            OneForAllDB.qol.moveWindows=false; event("MAIL_SHOW")
            assert(not active())
            OneForAllDB.qol.moveWindows=true; MailFrame.ofaMovable=nil
            event("MAIL_SHOW"); lose(); tick(5); assert(not MailFrame.cleared)
        ''')

    def test_never_touches_hidden_combat_or_dragging(self):
        self.lua.execute('''
            event("MAIL_SHOW"); lose()
            for _, k in ipairs({"shown","visible"}) do
                MailFrame[k]=false; tick(3); assert(not MailFrame.cleared); MailFrame[k]=true
            end
            MailFrame.alpha=0; tick(3); assert(not MailFrame.cleared); MailFrame.alpha=1
            combat=true; tick(3); assert(not MailFrame.cleared); combat=false
            MailFrame.ofaMoving=true; tick(3); assert(not MailFrame.cleared); MailFrame.ofaMoving=nil
            MailFrame.forbidden=true; tick(3); assert(not MailFrame.cleared); MailFrame.forbidden=nil
            tick(2); assert(MailFrame.cleared==1)
        ''')

    def test_close_cancels_monitor_even_if_still_shown(self):
        self.lua.execute('''
            event("MAIL_SHOW"); lose(); tick(1); event("MAIL_CLOSED")
            tick(5); assert(not active() and not MailFrame.cleared)
        ''')

    def test_no_loop_on_failed_repair(self):
        self.lua.execute('''
            event("MAIL_SHOW")
            MailFrame.SetPoint=function() error("blocked") end
            lose(); tick(10); assert(MailFrame.cleared==1)
        ''')

    def test_separate_failure_after_recovery_can_be_repaired(self):
        self.lua.execute('''
            event("MAIL_SHOW"); lose(); tick(2); tick(1)
            MailFrame.left=200; MailFrame.top=700; tick(1)
            lose(); tick(2); assert(MailFrame.cleared==2 and MailFrame.left==200 and MailFrame.top==700)
        ''')

    def test_partial_geometry_not_repaired(self):
        self.lua.execute('''
            event("MAIL_SHOW"); MailFrame.left=nil; tick(8)
            assert(not MailFrame.cleared)
        ''')

if __name__ == "__main__":
    unittest.main()
