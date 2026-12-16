# MQ2Bot

A MacroQuest Lua script for EQEmu with automatic combat rotations, camps, bot groups, buff upkeep, loot rules and a compact HUD.

## Install

1. [Download the latest ZIP](https://github.com/dandrews2930/MQ2Bot/archive/refs/heads/main.zip) and extract it.
2. Copy the **mq2bot** folder inside **MQ2Bot-main** to your MacroQuest **lua** folder. You should have `lua/mq2bot/init.lua`.
3. Run `/lua run mq2bot`. Choose the modules you want, save your settings and click **Start**.

## Update

On Windows, click **Update** at the top of the MQ2Bot window. The script downloads changes, saves applied settings and reloads automatically when safe. Click **Start** to resume. No GitHub account is required.

[Read the setup guide and command reference](mq2bot/README.md) for requirements, update behavior and troubleshooting.

## Publish changes

The update button reads the **mq2bot** directory on the **main** branch. Changes become available when pushed or merged there. Local edits stay on your computer until published. Include all related module changes in one commit. Keep this folder limited to the script's Lua modules and README. Do not commit profiles, account data or backups.
