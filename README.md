# Alt Ledger

Alt Ledger is a World of Warcraft: Forever addon that tracks your own characters in one place. It records each alt's inventory, bank, professions, gear, talents, and activity as you play. All records are stored locally in WoW's SavedVariables.

## Features

- **Roster** shows your alts, gold, free bag slots, rested XP, and profession skills.
- **Character** shows notes, inventory and bank slots, recipes, gear, and talents. Search items and recipes across recorded alts.
- **Activity** shows mail in transit, letters expiring soon, instance lockouts, and crafting cooldowns.
- **Tooltips** can show which alts hold an item or still need to learn a recipe.

## Screenshots

**Current character** — Live model, equipped items, and stats.

![Alt Ledger Gear tab showing the current character's 3D model, equipment slots, and stats](docs/screenshots/gear-current.png)

**Offline alt** — Portrait, last recorded gear, and stats.

![Alt Ledger Gear tab showing an offline alt's portrait, equipment slots, and stats](docs/screenshots/gear-alt.png)

## Install

1. Download [AltLedger.zip](https://github.com/impatus/AltLedger/releases/latest/download/AltLedger.zip) and extract it.
2. Copy the extracted `AltLedger` folder into `World of Warcraft/_forever_/Interface/AddOns`. The addon's `.toc` file should be at `Interface/AddOns/AltLedger/AltLedger.toc`.
3. Start WoW Forever, enable **Alt Ledger** in the addon list, and enter `/altledger`. You can also click the red wax seal on the minimap. Right-drag the button to move it.

Log in on each alt to build the roster. Open each alt's bank, mailbox, and profession windows to record those snapshots.

Built for **WoW Forever 1.60.1, build 71309** and addon interface **16001**. Run `/altledger status` to check the current build and supported addon APIs.

## Data

The account-wide **AltLedgerDB** SavedVariables file stores each character's record under the realm when the client provides it. On Forever, a hidden realm is stored as unknown. The addon uses the player's character ID when available and the full character name otherwise. WoW writes those records on **/reload**, logout and clean exit. Character notes are saved as you type.

Inventory and character-bank snapshots preserve the container layout and empty slots. Bank tabs are recorded while the character bank is accessible. Account-bank items are shared by the game and sit outside the per-character ledger. Recipe tooltips use each character's recorded profession book and ignore skill requirements. A profession book that has never been scanned cannot confirm whether its owner has learned a recipe.

Gear uses the current character's live player model. For an offline character it shows a client race-and-sex portrait and the last recorded gear and stats. Talents use client node positions, class-tree metadata and prerequisites, with a spec chooser when there are several readable configs.

## Activity

Select a character's row to see their activity details. Activity uses local snapshots of the inbox, saved instances and learned crafting cooldowns. WoW's new-mail indicator can appear before the first mailbox check.

- **Mail** highlights letters expiring within 48 hours and summarizes the last recorded inbox. Open each character's mailbox for a current reading. For a partially loaded inbox, the totals cover the recorded letters.
- **In transit** shows unconfirmed alt deliveries and auction sale alerts for up to 24 hours. A recipient's mailbox check can confirm that a letter arrived. Auction alerts show **Awaiting auction mail**. The mailbox invoice adds the expected payout and arrival when available. Collectable gold and returned attachments are shown as inbox totals.
- **Lockouts** update from the game's saved-instance response. Active dungeon and raid saves appear in reset order. The first reset also determines the order of the character rows.
- **Crafting Cooldowns** update when you open a learned profession or the game reports a craft in the profession window. The recipe and profession names come from the client. Timers use the last readable client result and become **Ready** when their stored expiry passes.

## Verification

Run the local regression check from the project root using Lua 5.1. It uses simulated WoW APIs and tests SavedVariables across a reload and a realm and character switch.

```sh
lua tests/smoke.lua
```

To verify in the game, open **/altledger** on two characters and save a different note on each. On one character, record a bank and a profession before using **/reload**. Check the notes, search results, bank timestamps and the other character's **Not scanned yet** state. While hovering an item shared by both characters, press and release each configured modifier. Check **Include Bank**, the independent recipe tooltip switch, both Gear portraits, and talent ranks and prerequisites against the game's talent window.

To verify Activity, send an item between two registered alts and check **In transit** before and after opening the recipient's mailbox. When you see a sale notification, check **Awaiting auction mail** and compare its payout with the sale letter when it arrives. Compare **Expiring soon** with the mailbox. On a character with a saved instance or a learned transmute or Mooncloth recipe, compare the timer with the game's instance or profession window. Use **/reload** and switch characters to check that the timers still count from the original expiry. On a long recipe list, drag the scrollbar in both directions and check that the wheel still works.
