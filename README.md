# MQ2Bot 2.5.7

A MacroQuest Lua script for EQEmu with automatic combat rotations, camps, bot groups, buff upkeep, loot rules and a compact HUD.

**Fixed in 2.5.7** · If the server reports that a corpse is too far away after a warp, MQ2Bot now sends `/say #corpsefix` once and retries the same corpse.

**Fixed in 2.5.6** · In [Bots → Upgrades](mq2bot/README.md#raid-gear-management), select a rogue's **Primary** row and click **Read Backstab**. MQ2Bot reads the damage fields in RoF2's item window for the cursor dagger and the saved primary, then shows the change before you click **Give**.

**New in 2.5.5** · Click **Healer setup** between fights on the HUD, compact Orders bar or **Bots → Orders**. It puts clerics, druids and shamans on Assist, stops their melee and enables single-target slows for shamans and enchanters. Choose a saved all-bot heal preset to send last. [How setup works](mq2bot/README.md#healer-setup)

**Fixed in 2.5.4** · If EQ shows **Unlock** while MQ2Bot reports an unconfirmed lock, leave the raid window open and click **Form raid** again. MQ2Bot places the existing members using the displayed plan and keeps your lock.

**New in 2.5.3** · Under **Bots → Raid → Plan**, select a layout and click **Form raid**. MQ2Bot spawns and invites your bots, temporarily locks the raid to seat them in the planned groups, then unlocks it. Use **Fill only** for just the spawns and invites.

**Fixed in 2.5.2** · Bot Auto recognizes the separate effects for Bloodlust Aura, Champion's Aura and other auras in both Buffs and Songs. Existing rows work without editing. Custom effect names still take precedence.

**New in 2.5.1** · [Bot Auto → Buffs](mq2bot/README.md#maintain-short-buffs) watches your Buff and Song windows for short effects such as Cry Havoc and Thief's Eyes. When one is missing, MQ2Bot targets you or a named bot, sends the order and restores your previous target. Turn it on per character.

**New in 2.5.0** · [Bot Auto](mq2bot/README.md#bot-auto) shows one action per row with a Self or NPC target. Automatic runs once per NPC and skips cooldowns. Burn waits for timed disciplines to finish while other classes continue. [Browse activated AAs](mq2bot/README.md#make-a-spell-discipline-or-aa-button) for another class without typing IDs. Spell, discipline and AA searches default to level 70.

**Added in 2.4.11** · Quick Burn runs the Automatic list on demand.

**New in 2.4.6** · Configure bot spells, disciplines and AAs to trigger during your combat even when the main controller is stopped.

**New in 2.4.3** · Added a retry when the server reports a corpse is too far away after a warp.

**New in 2.4.2** · Build spell, discipline and activated AA buttons or mix them into multi-step bot hotkeys. AA orders use the server's `^cast aa` command and can target all spawned bots, one class or one named bot.

**New in 2.4.1** · [Hotkey cooldowns](mq2bot/README.md#hotkey-cooldowns) show a countdown, progress bar and green **Ready** on saved spell and discipline buttons. Adjust a timer in **Bots → Orders** or right-click a button to clear its estimate.

**New in 2.4.0** · [Repeat routes](mq2bot/README.md#repeat-routes) in Boss Farm use Raid Timers after the first circuit. Wait in Nexus until a selected boss is up, due or ready for a recheck. Open **Show respawn schedule** to see each countdown. Bosses without a timer get a configurable 15-minute recheck.

**New in 2.3.4** · [Scan and equip](mq2bot/README.md#bag-upgrades) skips bots whose old gear would return a lore item you already own. If the server cancels a trade for that reason, MQ2Bot verifies the cancellation and tries the next eligible bot. If no bot qualifies, the upgrade stays in your bags.

**New in 2.3.3** · [Boss Farm](mq2bot/README.md#travel-and-combat) handles packs of adds without pausing when a target dies or switches. It clears eligible attackers, then returns to the original boss corpse and resumes looting.

**New in 2.3.2** · [Boss Farm](mq2bot/README.md#travel-and-combat) scans raid equipment once per auto-equip route, waits for zones and warps to settle, and retargets the named after summoning. It retries missed loot windows, resumes looting after combat and stows rejected drops. Stalled steps retry after 30 seconds idle.

**New in 2.3.1** · **Scan and equip** compares bag items with your saved MQ2Bot gear scans for raid bots in the zone. Only recipients get live equipment checks. Use **Bots → Upgrades → Scan raid** when you want to refresh the full raid.

**New in 2.3.0** · [Boss Farm](mq2bot/README.md#set-up-your-route) now saves separate zone and boss checklists. Check the zones to visit and click any zone name to edit its bosses. Turning a zone off keeps the bosses you picked.

**[Bag upgrades](mq2bot/README.md#bag-upgrades)** · Under **Bots → Upgrades**, choose the bags you want to use. **Scan and equip** can transfer real items and replace worn gear on your raid bots. Possible upgrades for your own character stay in your bags for review under **YOU**. No bags are selected by default.

**New in 2.2.0** · Open [Bots → Upgrades](mq2bot/README.md#raid-gear-management) and put an item on your cursor. Your equipped items and stat changes stay at the top of every page, even without a raid scan. Rogue primary comparisons use Backstab damage.

**Boss Farm** rechecks spawns after zoning, limits warp to one approach per boss and tracks each equipment drop until it is handed off or kept. Rogue primaries require a one-handed piercing weapon with verified positive Backstab damage.

**Automatic Corner mode** is off by default. To enable it, go to [Settings → Appearance](mq2bot/README.md#window-size-and-opacity), check **Use Corner when inventory or bags open** and click **Save settings**. The main window will move to your chosen corner until you close inventory and the last open bag.

**New in 2.1.0** · [Check boss drops](mq2bot/README.md#check-boss-drops) from Raid Timers. Click a boss name to see Deletar's drop list and odds, then click an item to inspect it in EQ through MQ2LinkDB. Works from any zone in Moonlit Keep, Classic and Corner mode.

**New in 2.0.0** · Click **Corner** to fit the current tab into a 400 × 300 window. **Expand** restores its previous size and position. Use `/mq2bot corner` to toggle it with a hotkey.

**Short on screen space?** Open [Settings → Appearance](mq2bot/README.md#window-size-and-opacity) to pick a corner and scale, set opacity or enable fade when the mouse leaves. Try **40%** for a 320 × 240 corner window and click **Save settings**.

[Raid Timers](mq2bot/README.md#raid-timers) shows Deletar's live boss sightings, respawn countdowns, local times and sleeping zones. Run `/mq2bot timers` to search or star bosses for your watchlist. The tab works with Boss Farm off. The public feeds refresh while the tab is open or a repeat route is running.

**New in 1.9.0** · [Boss Farm](mq2bot/README.md#boss-farm) has its own tab. Plan an ordered route, choose bosses in each zone, skip zones with players outside the raid and return through Nexus. Optional auto-equip checks your own live raid bots for compatible empty slots and verifies each give. Unmatched equipment stays in your bags. Use `/mq2bot farm` to configure it. The mode starts disabled and requires **Start route**.

**Hunting tools** · [See the hunting guide](mq2bot/README.md#smart-pulling).

- **Combat → Smart pulling** favors isolated NPCs. Bring a single attacker back to camp before sending bots in.
- **Camp or Radar → Blacklisted areas** marks places to skip by zone. The check covers destinations and direct crossings. MQ2Nav can still curve through a marked area.
- **Navigation → Follow mode** tracks a player or bot and suspends fresh pulls. Try `/mq2bot follow target` while running.
- **Camp → Return to camp after resurrection** brings you back to the same camp and leaves hunting paused.

**Post-combat raid recovery** works after manual boss fights even with hunting idle. As raid leader, save a plan and enable **Bots → Raid → Plan → Refill saved raid**. MQ2Bot respawns your missing bots by name while the raid stays locked. Invitations for bots that lost their seats wait for an unlocked raid with space. [Raid refill details](mq2bot/README.md#raid-and-gear).

**Faster raid fill** uses a 150 ms command delay and can spawn more bots while an invitation is pending. Adjust **Bots → Raid → Plan → Fill delay** for your server.

**Editable bot hotkeys** are under **Bots → Hotkeys** or `/mq2bot hotkeys`. Save separate 80% and 60% buttons for heal over time, fast heals and very fast heals. Each button can set one or several thresholds. You can also save a single custom bot command. [Set up hotkeys](mq2bot/README.md#heal-presets-and-custom-commands).

**Session** now includes [live raid DPS, named alerts, learned respawn intervals, history and zone profiles](mq2bot/README.md#session-tools). Use `/mq2bot dps` to see each bot's damage or enable a compact top-five meter.

**Discord alerts** are optional. Open `/mq2bot discord` and click **Webhook help** for setup. You can send a test before enabling alerts for deaths, full bags, watched loot or named spawns. Each profile's webhook is encrypted for your Windows account in the MacroQuest config folder. **Update** leaves it in place. [Setup and troubleshooting](mq2bot/README.md#discord-alerts).

**Raid gear management** is available under **Bots → Upgrades**, on the compact bar's **Gear** button and through `/mq2bot gear`. Pause hunting, empty the cursor and choose **Scan raid**. MQ2Bot reads equipment from your own bots in the live raid and saves the results by character. Place one item on your cursor to rank compatible slots by role. Select a row and click the named **Give** button to request one exchange and verify the result. [Read the setup and server requirements](mq2bot/README.md#raid-gear-management).

**Hunting and melee recovery** support searches up to 10,000 feet from you or your camp. MQ2Bot checks melee reach and line of sight, then tries a closer Nav route when blocked. For an optional one-time warp per stalled engagement, leave **Use MQ2RWarp** off and enable **Navigation → Warp if melee stalls**. The delay defaults to 8 seconds.

**Bot hotbar and raid tools** let you send orders, search your client's spells and disciplines by name, pin a button for all spawned bots, a class or one bot, and plan raid groups. Use `/mq2bot bar` for the compact window or `/mq2bot bots` for the editor. Existing EmuBot layouts and gear records are optional read-only sources.

**Camp radar** shows nearby NPCs and corpses, your heading, movement trail and camp radius. Click **Radar** on Overview or use `/mq2bot radar`. Select a marker or row to change its Hunt or Ignore rule. Set the estimated respawn interval for each zone to match your server.

**Moonlit Keep** brings a live dashboard, a collapsible sidebar and four themes. Choose **Main** to watch your rotation or **Loot alt** to watch corpse collection. Both views keep the same automation settings. Use `/mq2bot classic` to return to the tabbed interface.

## Install

1. [Download the latest ZIP](https://github.com/dandrews2930/MQ2Bot/archive/refs/heads/main.zip) and extract it.
2. Copy the **mq2bot** folder inside **MQ2Bot-main** to your MacroQuest **lua** folder. You should have `lua/mq2bot/init.lua`.
3. Run `/lua run mq2bot`. Choose the modules you want, save your settings and click **Start**.

## Update

On Windows, click **Update** at the top of the MQ2Bot window. The script downloads changes, saves applied settings and reloads automatically when safe. Click **Start** to resume. No GitHub account is required.

[Read the setup guide and command reference](mq2bot/README.md) for requirements, update behavior and troubleshooting.

## Publish changes

The update button reads the **mq2bot** directory on the **main** branch. Changes become available when pushed or merged there. Local edits stay on your computer until published. Include all related module changes in one commit. Keep this folder limited to the script's Lua modules and README. Do not commit profiles, account data or backups.
