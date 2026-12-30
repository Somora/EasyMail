# EasyMail Changelog
All notable changes to this project will be documented in this file.

## Version 1.3.2

- Stop safely when inbox data changes during action preparation instead of looping without issuing a command.
- Clear bulk-processing state if a Lua error interrupts a processing step, and report the error without repeating an unconfirmed action.
- Confirmed the fix in Forever through user testing.
- Align the in-game version and README with the addon manifest.

## Version 1.3.1

- Fix action buttons overlapping inbox mail rows on unskinned Retail and Classic clients by using the integrated header/footer layout on all supported clients. Keep the native mailbox, page controls and OneForAll recovery untouched.
- Raise the header actions slightly when the EllesmereUI Mail skin is active, without moving other UI layouts or footer controls.
- Add regression coverage for all supported client interface versions, standard Retail row geometry and reopening the inbox.

## Version 1.3.0

- Search loaded, readable inbox mail by sender, subject or attachment name; navigate to a matching mailbox page or explicitly select its matching messages without retargeting Open All.
- Save, restore and remove up to twelve named favorite filter combinations; restoring a preset cancels stale selection/resume state and never starts processing.
- Track confirmed incoming bulk gold for the entire login across mailbox visits, with auction-sale and other-mail subtotals. Require exact public wallet evidence as well as a settled expected mailbox change; show unverified amounts separately and exclude untracked manual/quick actions.
- Prevent filter changes during processing and stop before sending a new request if the active settings change externally.
- Preserve all interface targets, inline Forever/ElvUI layout, OneForAll recovery and existing Mass Send queue protections; add mocked search, preset, wallet and click-through regression coverage.

## Version 1.2.0

- Add opt-in recipient rules that prepare a reviewable queue without sending mail automatically.
- Display loaded inbox attachment, gold and expiry summaries; omit unknown data.
- Resume a bag-capacity-paused Open All operation safely after freeing bag space.
- Stabilize bulk inbox actions across delayed updates and mailbox refill; never repeat an unconfirmed action.
- Lua 5.1 mocked regression tests cover the new workflows.

## Version 1.1.1

- Recover the mailbox immediately after a lost anchor in the OneForAll + ElvUI combination, including during a failed drag. Preserve the last valid position and leave other windows and settings untouched.

- Fix Forever and ElvUI mailbox action buttons overlapping native Previous/Next page controls.
- Keep Open All and AH Sold in the inbox header beside Select All, with Open/Return centered between the native page controls. The compact mail count is in the title bar; selection counts remain on the action buttons and session gold in the Open All tooltip/summary.
- Do not create a detached action window or alter native tab visibility, frame movement or pagination.
- Add layout regression tests for default Forever, ElvUI, normal Classic and tab visibility.

## Version 1.1.0

- Central four-tab settings and contacts hub; searchable recipients and click-to-fill suggestions from existing sources.
- Range, same-sender and select-all inbox selection; selection counts, session gold, stop control and bounded server refresh for more mail.
- Verify mailbox changes before counting batch actions; invalidate stale selections and confirm selected returns and sensitive delete actions. Selected actions skip COD and GM messages.
- Optional localized expired/outbid filters, preserving the previous Other AH preference when migrating.
- Finer Quick Attach categories, configurable bags, single-pass category counts and safer attachment handling.
- Mass Send recipient display, explicit queue confirmation, Stop, and pause when the outgoing draft changes.
- Copy received mail text and forward it as a new text-only draft.
- Existing saved recipient data, GPLv3 license, client interface declarations and Baganator hooks retained.
- Lua 5.1 regression tests cover mailbox changes, selection, refresh, contacts, settings and queue safeguards. In-game rendering and real server behavior still require validation.

## Version 1.0.20

- Target Retail 12.1.7 (interface 120107); validated with mock regression tests, not in-game.
- Retain temporarily locked or unreadable queued stacks for retry; warn and remove changed items or stack quantities.
- Pause Mass Send safely when the queue cannot be attached, and add queue lifecycle regression tests.
- Include the existing repository license and exclude development tests from the runtime package.
- Retain the project's GPLv3 license.

## Version 1.0.19 (21/12/2026)
- Reset the inbox to page one when reopened and correct out-of-range pages after mail is removed, refreshing native mail rows as well as EasyMail controls.
- Hide only Blizzard's named Open All button instead of matching arbitrary controls by their labels.

## Version 1.0.18 (21/11/2026)
- Added Take All for opened mail, leaving COD and GM attachments manual.
- Match standard mail-button styling when ElvUI's mail skin is active; leave a 3px gap between Take All and Reply.
- Confirmed this version working in Forever through user testing.

## Version 1.0.17 (21/11/2026)
- Include the total attached quantity of the first item in automatic subjects (for example, `Linen Cloth x25`), combining matching stacks.
- Automatically fill an empty subject with the first attached item's name, updating it when attachments change while preserving custom subjects. Existing automatic gold subjects take priority when enabled.
- Confirmed automatic item subjects and quantities in Forever through user testing.

## Version 1.0.16 (10/11/2026)
- Fixed inbox row indexes and refreshes after page changes in Forever, including controller navigation.
- Avoided repeating Forever's built-in modified-click auto-loot and handled numeric inbox attachment counts.
- Skip guild recipient lookup when the client does not expose the guild roster reader.

## Version 1.0.15 (05/11/2026)
- Centered the inbox action buttons in the Forever mail window footer and moved its EM menu into the header. Other clients keep their existing layout.
- Confirmed the corrected button placement in Forever through user testing.

## Version 1.0.14 (23/10/2026)
- Removed global UIErrorsFrame method and event-handler replacements to avoid tainting unrelated Blizzard error handling. Attachment-limit errors are now left visible.
- Skip restricted target identities, secret inbox error messages, and secret frame coordinates/text before inspecting them.
- Removed the obsolete GetMouseFocus path from context-menu dismissal; use the addon's menu bounds instead.
- Added six Lua 5.1 regression tests and documented the API review; Retail client validation remains pending.

## Version 1.0.13 (15/10/2026)
- Updated the WoW Retail interface version to `120105` for patch 12.1.5.
- Kept the existing Classic and Forever interface targets unchanged.

## Version 1.0.12 (08/10/2026)
- Added capability-based compatibility for legacy and modern container/item APIs and backdrop frames.
- Fixed legacy container item counts and lock status, Classic bag-button location detection, and modern container hook arguments.
- Added guild roster API fallback and delayed addon hook discovery.
- Added one shared addon manifest listing Retail, Classic client families, and Forever beta interface versions; no client-specific build step is needed.
- Confirmed working in TBC Anniversary through user testing; other added clients remain pending in-game validation.

## Version 1.0.11 (12/08/2026)
- Updated the WoW Retail interface version to `120100`.

## Version 1.0.10 (11/08/2026)
- Fixed a Blizzard taint issue caused by EasyMail's Baganator compatibility hook touching protected Cooldown Viewer and related Blizzard UI flows.
- Replaced the broad Baganator hook with a narrower category-button hook so normal EasyMail features stay taint-free.
- Restored Baganator category right-click overflow into EasyMail's Mass Send queue without reintroducing the protected UI taint.

## Version 1.0.9 (17/06/2026)
- Updated the WoW Retail interface version to `120007`.

## Version 1.0.8 (16/06/2026)
- Fixed a Blizzard taint issue where EasyMail's Baganator compatibility layer could trigger `ADDON_ACTION_BLOCKED` errors in unrelated protected UI such as Communities.
- Replaced the global `CallMethodOnNearestAncestor` override with a safe hook-based integration so Baganator overflow support remains intact without poisoning protected Blizzard flows.

## Version 1.0.7 (06/05/2026)
- Added a safer Mass Send watchdog so queued sending no longer appears to stall silently when WoW fails to return a send result event.
- Increased the delay between follow-up Mass Send mails to make the queue flow more tolerant of Blizzard mail throttling.
- Improved recovery messaging so interrupted Mass Send runs now explain that the game did not confirm the last mail instead of just stopping with no visible error.

## Version 1.0.6 (02/05/2026)
- Improved inbox bag-space checks so Open All reacts correctly to newly equipped bag space instead of staying stuck on an old "bags full" state.
- Added smarter reagent bag handling for inbox looting, so reagent attachments can continue when only reagent bag space is available.
- Kept the recent Baganator Mass Send overflow compatibility and chat-noise cleanup in the release line.

## Version 1.0.5 (01/05/2026)
- Added a dedicated Mass Send Queue popup for queued overflow items.
- The queue popup now opens automatically when extra Alt-clicked items spill past the mail attachment limit.
- Added item tooltips, per-item removal, and a `Clear Queue` action to the queue popup.
- Polished Mass Send queue layout and replaced the old inline `EM` menu preview with a cleaner `View Queue` action.
- Added automatic queue clearing and popup closing when the mail window closes.
- The queue popup now remembers its last dragged position.
- Added Baganator category-mail overflow support so items beyond the first 12 continue into the Mass Send queue.
- Moved Baganator compatibility into its own module to keep Quick Attach cleaner.
- Reduced routine chat spam from queueing and inbox processing while keeping important summaries and warnings.

## Version 1.0.4 (01/05/2026)
- Added a Mass Send queue for send-mail workflows that exceed the attachment limit per mail.
- Extra Alt-clicked items now queue automatically once the current mail is full.
- Added `Mass Send Queue`, `Start Mass Send`, and `Clear Mass Queue` to the send-mail `EM` menu.
- After the first successful send, EasyMail now continues queued items across follow-up mails automatically.

## Version 1.0.3 (30/04/2026)
- Added a confirmation popup for `DEL` when a mail still contains gold, attachments, or COD.
- Kept direct `DEL` behavior for empty mails so quick cleanup stays fast.
- Moved the send-mail `EM` button away from the `Postage` area to avoid overlap when sending many items.

## Version 1.0.2 (22/04/2026)
- Updated WoW Retail interface version to `120005`.

## Version 1.0.1 (21/04/2026)
- Added `/em export` to open a copyable export of EasyMail saved data.
- Added `/em reset settings` to reset filters and source settings while keeping recipient data.
- Added `/em reset recipients` to clear recents, alts, default recipient, pinned recipients, and notes while keeping settings.
- Added `/em reset all` for a full EasyMail saved data reset.
- Cleaned up unused legacy send-mail autocomplete file from the repository.
- Improved `DEL` expiry action safety around Blizzard delete/return APIs.

## Version 1.0.0 (06/04/2026)
- Initial Retail release of EasyMail.
- Added `Open All` inbox processing for gold and attachments.
- Added mail filters for gold, attachments, COD, GM mail, bag handling, and mail types.
- Added `AH Sold` one-click processing for sold Auction House mail.
- Added selective inbox processing with row checkboxes, `Open Sel`, and `Return Sel`.
- Added inbox shortcuts: Shift-click quick loot and Ctrl-click quick return.
- Added expiry action button under mail duration with `DEL` fallback behavior.
- Added Mailbox Summary chat output for inbox actions including money, items, COD, and filter results.
- Added send-mail `EM` menu with target, last mailed, alts, recents, friends, and guild recipients.
- Added online-first Friends and Guild menu polish with pinned recipients.
- Added Quick Attach actions for common item categories.
- Added automatic wire subject filling for gold mails.
- Added default recipient support.
- Added recipient notes and profession note presets.
- Added source toggles for send-menu sections including Quick Attach, Recipient Notes, and Profession Notes.
- Added saved recipient data for recents, favorites, notes, and known characters.
