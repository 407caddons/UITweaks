# Mail (Inbox) APIs

Used by `qualityOfLife/MailItems.lua` (mailbox item list) and `widgets/Mail.lua`. Only valid while the mailbox is open (`MAIL_SHOW` … `MAIL_CLOSED`).

---

### GetInboxNumItems
```lua
local shown, total = GetInboxNumItems()
```
`shown` is how many mails are loaded into the inbox (at most 50); `total` is how many are on the server. Mail beyond `shown` loads only after some are removed and the inbox is checked again (reopen the mailbox).

### GetInboxHeaderInfo
```lua
local packageIcon, stationeryIcon, sender, subject, money, CODAmount, daysLeft, itemCount,
      wasRead, wasReturned, textCreated, canReply, isGM = GetInboxHeaderInfo(index)
```
6th return is the cash-on-delivery amount (copper); **taking an item from COD mail pays it**. 8th return is the number of attachments (nil when none).

### GetInboxItem / GetInboxItemLink
```lua
local name, itemID, texture, count, quality, canUse = GetInboxItem(index, attachIndex)
local link = GetInboxItemLink(index, attachIndex)
```
Attachment slots run 1..`ATTACHMENTS_MAX_RECEIVE` (16) and are **sparse**: taking slot 2 leaves slot 3 at 3, so scan every slot. Caged battle pets all share one item ID.

### TakeInboxItem
```lua
TakeInboxItem(index, attachIndex)
```
Not protected. The server handles one mail request at a time: wait until it has answered (the attachment is gone / `MAIL_INBOX_UPDATE`) before the next, and use `C_Mail.IsCommandPending()` where it exists. A mail with nothing left (no items, money or text) is deleted, which **shifts the indices** of later mail: re-read the inbox before every take. Failures arrive as `UI_ERROR_MESSAGE` (`ERR_INV_FULL`, `ERR_ITEM_MAX_COUNT`, `ERR_MAIL_DATABASE_ERROR`).

### C_Mail.IsCommandPending
```lua
local pending = C_Mail.IsCommandPending()
```
True while a mail request is waiting on the server. Retail docs only; check for it before calling on Forever.

### Events
- `MAIL_SHOW`, `MAIL_CLOSED` — mailbox opened / closed from the UI. **Walking away does not fire `MAIL_CLOSED`**: it fires `PLAYER_INTERACTION_MANAGER_FRAME_HIDE` with `Enum.PlayerInteractionType.MailInfo` (17).
- `MAIL_INBOX_UPDATE` — inbox contents changed (also fires for reasons unrelated to your request).
