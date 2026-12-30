# EasyMail

EasyMail is a lightweight World of Warcraft mail addon built from scratch. It takes inspiration from Postal-style quality-of-life features, but keeps the codebase smaller, clearer, and easier to maintain.

## What's new in 1.3

- **Search loaded inbox:** Click **EM → Search** or type `/em search`. Enter a literal sender, subject or attachment-name fragment (case-insensitive for ordinary Latin text). Results only include loaded, readable messages; the summary distinguishes loaded, total and unreadable counts. Hover for details and click a result to navigate to its original inbox page and row, never to open or process it. **Select matches** deliberately replaces the current selection with the exact readable result set, but does not open or return mail. If the loaded mailbox changes or contains unreadable rows, refresh or wait for it before selecting. Search never hides/reorders Blizzard rows, downloads unseen mail, or changes Open All/AH Sold filters. Review the normal selected-mail confirmation and controls independently.
- **Favorite filters:** Set your preferred options in the **Inbox** tab, then choose **Presets** (or `/em presets`), type a name and click **Save / replace**. Up to 12 named combinations independently save the gold, attachment, GM/COD, bag space and mail type options. Loading one restores those filters, clears old selections and resume state, and never starts a run. Presets explicitly label enabled COD or included GM mail; review before starting Open All. Remove presets you no longer want. Existing settings remain active on upgrade.
- **Confirmed login-session bulk gold:** The Inbox tab's session details, Open All tooltip and `/em session` distinguish confirmed auction proceeds and other incoming gold from wallet-unverified gold. The totals survive closing and reopening a mailbox, reset on login/reload, and only count EasyMail's own completed bulk loot operations (Open All, AH Sold, Open Sel). An expected settled mailbox change plus an exact public wallet increase, net of any observed COD fee, is required. If the wallet value is unavailable, delayed or changed concurrently, the amount is shown separately as unverified, never guessed. Native/manual loot, Quick Loot and Take All in an opened mail are intentionally excluded because their actions are not tracked by the bulk confirmation pipeline.

Changing filters while a batch operation is active is blocked; if settings change from outside the UI, the addon confirms any in-flight action if possible and stops before starting another. No additional Blizzard hooks or protected actions were introduced.

## What's new in 1.1

Click **EM** in the Inbox to open settings, or in Send Mail to open the searchable contacts hub. The hub's tabs cover Contacts, Quick Attach, Rules, Inbox, and Sending. Right-click the Send Mail EM button for the original menu, including pinned recipient management, recipient notes and presets. Use `/em settings` to open the hub even outside the mailbox.

- Select all loaded messages, Shift-click checkboxes to select a range, or Ctrl-click a checkbox to select mail from the same sender.
- Open All becomes Stop while working, with a live count and confirmed collected gold. Additional server mail is requested when the loaded set is exhausted; a server timeout or filtered full mailbox stops the run instead of retrying forever.
- Selected return and data-bearing delete actions confirm the selection, and mailbox changes invalidate stale selections. Batch operations wait for the mailbox to confirm each action. Selected actions skip COD and GM mail.
- Type at least two characters in the recipient box to see matching contacts. Click a suggestion to fill the recipient; no text is automatically replaced.
- Use Quick Attach categories for cloth, herbs, ore/metal, leather and enchanting materials, and choose which bags to include.
- The Mass Send queue displays its recipient, confirms explicit Send Queue actions, and provides a stop button. It pauses if another draft is entered while sending.
- Open a received mail and click Text to copy its sender/subject/body or prepare a **text-only** forward draft. Attachments and gold are never forwarded automatically.
- Auction expired and outbid filters use client-localized subject templates when available. Mail that cannot be classified falls back to the existing categories.

Existing filters, favorites, notes, Baganator integration and item/coin subjects remain supported. Lua mock validation is not a substitute for in-game layout and API testing.

## New convenience tools

- **Rules:** type a character name in the Rules tab, and click a category's set/clear row (blank clears it). Click Prepare for a configured rule with an empty Send Mail draft to queue matching unlocked stacks from enabled bags. Review the recipient and queue; nothing is sent until the normal Send Queue confirmation. One category and recipient at a time.
- **Inbox overview:** the Open All tooltip and Inbox hub display readable loaded gold, attachment stacks, and mail expiring within two days. Unreadable records are counted separately; unloaded mail is not included.
- **Resume Open All:** when the addon stops before starting an attachment action because bag space is insufficient, make room and click Resume. It rescans the inbox with unchanged filters, including the original Shift override. Closing the mailbox discards this state; changed filters or an uncertain server command do not resume. Shift-click starts fresh.

## Features

### Inbox
- `Open All` button for unattended inbox processing.
- `AH Sold` button for quickly opening sold Auction House mail.
- `Open Sel` and `Return Sel` for selected mail only.
- Row checkboxes for selective inbox actions.
- Shift-click a mail row to quick loot money or attachments.
- Ctrl-click a mail row to quickly return mail.
- `DEL` action under mail expiry with confirmation for mails that still contain gold, attachments, or COD, plus safe fallback to return when direct delete is not allowed.
- Mailbox Summary chat output for inbox actions.

### Open All Filters
- Toggle gold looting.
- Toggle attachment looting.
- Allow or block COD mail.
- Skip GM mail.
- Stop when bags are full.
- Leave a chosen number of free bag slots.
- Filter by mail type: Non-AH, AH Sold, AH Cancelled, AH Expired, AH Outbid, AH Won, and Other AH Mail.
- Shift-click `Open All` to temporarily override filters.

### Send Mail Tools
- `EM` quick menu next to the recipient field.
- Quick fill from target, last mailed recipient, alternate characters, recent recipients, friends, and guild members.
- Online-first Friends and Guild sections.
- Pinned recipients for commonly used mail targets.
- Default recipient support.
- Recipient notes.
- Profession note presets.
- Toggle visibility of send-menu sections from Source Settings.

### Quick Attach
- Quick attach Trade Goods.
- Quick attach Consumables.
- Quick attach Gems.
- Quick attach Recipes.
- Quick attach Stackables.
- Alt-click a bag item to attach it instantly while Send Mail is open.
- Right-click overflow support when the current mail is already full.
- If a mail is already full, extra Alt-clicked or overflow items are queued for Mass Send and continue across multiple mails.
- Baganator category-to-mail overflow is supported: the first 12 items attach normally and the rest continue into the Mass Send queue.
- A dedicated Mass Send Queue popup shows queued items, tooltips, per-item removal, and a clear queue action.
- The queue popup auto-opens when overflow starts, remembers its last position, and clears automatically when the mail window closes.

### Mail QoL
- Automatic wire-style subject filling when sending gold and the subject is blank.
- Automatic subject from the first attached item's name and total attached quantity (for example, `Linen Cloth x25`) when no custom subject is entered; matching stacks are combined and automatic gold subjects take priority when enabled.
- Recent recipients are remembered after successful sends.
- Known characters are recorded for alt support.
- Recipient favorites, default recipient, and notes are saved.
- Export or reset settings and recipient data from slash commands.
- Reduced routine chat spam so only important summaries and warnings stay visible during normal use.

## Version
- Addon version: `1.3.2`
- Game version targets: Retail, Classic client families, and Forever live (TBC Anniversary tested; other added clients pending in-game validation).
- Interface versions: `11509`, `20506`, `30405`, `38000`, `40402`, `50504`, `120107`, `16001`.

## Other WoW clients and Forever live

Install the same `EasyMail` folder in each client's `Interface/AddOns` directory. One `EasyMail.toc` lists the interface versions and loads the same Lua files for every client. No build script or separate package is required. The shared code detects modern and legacy container, item, guild, and backdrop APIs.

Current Retail, Era, Anniversary, Mists and Forever interface values were checked against the matching client UI source build versions. Other declared Classic-family interface values are unchanged. These identify client versions, not completed EasyMail in-game tests. Other clients still need verification.

If a client update marks the addon out of date, check its interface number with:

```text
/dump select(4, GetBuildInfo())
```

Update the corresponding number in the comma-separated `## Interface:` list in `EasyMail.toc`. Keep the folder name `EasyMail`.

Before relying on another client, test opening the mailbox, selected mail, money and attachments, full bags, COD filters, sending, Alt-click attach, and overflow queues. Verify locked items remain untouched and reopen the mailbox after closing it. Test optional Baganator integration separately when available.

## Install
Copy the `EasyMail` folder into your WoW addon directory so it ends up like this:

```text
World of Warcraft\_retail_\Interface\AddOns\EasyMail
```

## Notes
- EasyMail is a from-scratch addon, not a Postal fork.
- The goal is to provide strong everyday mail features without dragging in unnecessary complexity.
- Built and tested iteratively for WoW Retail UI behavior.
- License: GPLv3.

## Slash Commands
- `/easymail`
- `/em` or `/em settings`
- `/em help`
- `/em recents`
- `/em export`
- `/em reset settings`
- `/em reset recipients`
- `/em reset all`
- `/em debug`
