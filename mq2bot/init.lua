-- init.lua
-- Entry point for MQ2 Bot.
--
-- Run in game with: /lua run mq2bot
-- Toggle the window with: /mq2bot

local mq = require('mq')

local Config = require('config')
local State = require('state')
local Bot = require('bot')
local Combat = require('combat')
local UI = require('ui')
local Camp = require('camp')
local Session = require('session')
local Bags = require('bags')
local Buffs = require('upkeep')
local Builder = require('rotation_builder')
local Update = require('update')
local Radar = require('radar')
local Keys = require('bot_keys')
local Raid = require('raid_tools')
local Gear = require('gear')

local cfg = Config.load()
State.init(cfg)
State.addLog('info', 'Use /mq2bot to toggle the window.')

local function save(message)
    local ok,err=Config.save(cfg)
    State.saveFailed=not ok
    State.saveNotice=ok and (message or 'Settings saved.') or 'Save failed: '..tostring(err)
    State.addLog(ok and 'info' or 'error', State.saveNotice)
end

local function campRequest()
    local req=State.campRequest
    State.campRequest=nil
    if not req then return end
    local ok,message
    if req.op=='store' then
        local key
        ok,message,key=Camp.remember(cfg,req.name,req.replace)
        State.campConflict=key
    elseif req.op=='use' then
        ok,message=Camp.use(cfg,req.key)
        if ok and State.engaged and not State.paused then Bot.pause(State,'Camp selected. Resume when ready.') end
    elseif req.op=='remove' then
        ok,message=Camp.forget(cfg,req.key)
    end
    if ok then State.campConflict=nil save(message) else State.saveNotice=message end
end

local function handleCommand(...)
    local args = { ... }
    local sub = ''
    if args[1] ~= nil then
        sub = string.lower(tostring(args[1]))
    end

    if sub=='start' or sub=='pause' or sub=='stop' or sub=='reload' or sub=='update' then
        Gear.cancel(State)
    end
    if sub == 'start' then
        if not cfg.profile or cfg.profile~=Config.identity() then State.addLog('warn','Waiting for character profile') return end
        Bot.start(State, cfg)
    elseif sub == 'pause' then
        State.keyJob,State.raidJob,State.raidRequest=nil,nil,nil
        Bot.pause(State)
    elseif sub == 'stop' then
        State.keyJob,State.raidJob,State.raidRequest=nil,nil,nil
        Bot.stop(State)
    elseif sub == 'update' then
        if args[2]=='cancel' then Update.cancel(State) else Update.start(State,cfg) end
    elseif sub == 'cancelupdate' then
        Update.cancel(State)
    elseif sub == 'hud' then
        cfg.ui.hud = not cfg.ui.hud
    elseif sub == 'bar' then
        cfg.botKeys.open=not cfg.botKeys.open
    elseif sub == 'bots' then
        UI.openBots(State,cfg,'Orders')
    elseif sub == 'gear' then
        UI.openBots(State,cfg,'Upgrades')
    elseif sub == 'key' then
        local op=(args[2] or ''):lower()
        Keys.request(State,cfg,tonumber(op) or op,{mode='all'})
    elseif sub == 'radar' then
        UI.openRadar(State,cfg)
    elseif sub == 'classic' or sub == 'moonlit' then
        cfg.ui.classic = sub == 'classic'
        State.uiOpen = true
    elseif sub=='autobuild' then
        local op=(args[2] or 'scan'):lower()
        if op=='off' then
            cfg.rotation.auto=false
            Builder.reset(State)
            State.addLog('info','Using manual rotation.')
        elseif op=='on' or op=='scan' then
            cfg.rotation.auto=true
            if op=='on' then cfg.rotation.enabled=true end
            Builder.request(State)
            State.addLog('info','Automatic rotation selected. Scanning character.')
        else State.addLog('warn','Use /mq2bot autobuild on, off or scan.') end
    elseif sub == 'bags' then
        local ok, err = pcall(Bags.scan, State)
        if not ok then State.addLog('warn', 'Could not read bags - ' .. tostring(err)) end
    elseif sub == 'buffbook' then
        local ok, list = pcall(Buffs.scanBook)
        State.buffBook = ok and list or {}
        if not ok then State.addLog('warn', 'Could not read spellbook - ' .. tostring(list)) end
    elseif sub == 'resetstats' then
        Session.reset(State)
    elseif sub == 'export' then
        local ok, result = Session.export(State)
        State.exportNotice = (ok and 'Saved ' or 'Export failed - ') .. result
        State.addLog(ok and 'info' or 'warn', State.exportNotice)
    elseif sub == 'save' then
        save()
    elseif sub == 'savedcamp' then
        campRequest()
    elseif sub == 'reload' then
        if not cfg.profile or cfg.profile~=Config.identity() then return end
        Config.reload(cfg)
        Keys.reset(State)
        Raid.reset(State)
        UI.reset()
        State.saveNotice = 'Settings reloaded from disk.'
        State.addLog('info', State.saveNotice)
    elseif sub == 'camp' then
        local ok, reason = Camp.setHere(State, cfg)
        State.saveNotice = ok and 'Camp set. Save settings to keep this location.' or reason
        if not ok then State.addLog('warn', reason) end
    elseif sub == 'clearcamp' then
        if cfg.camp.enabled and State.engaged and not State.paused then Bot.pause(State) end
        Camp.stop()
        cfg.camp.enabled, cfg.camp.point, cfg.camp.selected = false, nil, nil
        State.saveNotice = 'Camp cleared. Save settings to remove the saved location.'
        State.addLog('info', 'Camp cleared.')
    elseif sub == 'rescan' then
        State.lootRescan = true
        State.addLog('info', 'Loot rescan requested.')
    elseif sub == '' then
        State.uiOpen = not State.uiOpen
    else
        State.addLog('warn', 'Use /mq2bot [start|pause|stop|save|reload|update|camp|clearcamp|rescan|hud|bar|bots|gear|key|radar|classic|moonlit|bags|buffbook|autobuild|resetstats|export].')
    end
end

mq.bind('/mq2bot', handleCommand)
Gear.events(State)
local function died()
    if State.engaged and not State.paused then State.deathEvent = true end
end
mq.event('MQ2BotDeath', 'You have been slain by #*#', died)
mq.event('MQ2BotDied', 'You died.', died)
mq.event('MQ2BotSlain', 'You have slain #1#!', function(_, name) Session.slain(State,name) end)
mq.event('MQ2BotSight', 'You cannot see your target#*#', Combat.blockedSwing)
mq.event('MQ2BotSightAlt', "You can't see your target#*#", Combat.blockedSwing)
mq.event('MQ2BotReach', 'Your target is too far away#*#', Combat.blockedSwing)

-- Rendering is registered separately from the controller loop. Do not call
-- mq.delay or blocking game actions from inside this callback.
mq.imgui.init('mq2bot', function()
    UI.draw(State, cfg)
end)

while not State.terminate do
    local key=Config.identity()
    if key and key~=cfg.profile then
        Bot.stop(State)
        Config.reload(cfg)
        State.init(cfg)
        UI.reset()
        State.addLog('info','Profile loaded. Press Start when ready.')
    end
    if State.uiCommand then
        local pending = State.uiCommand
        State.uiCommand = nil
        handleCommand(pending)
    end
    mq.doevents()
    if Update.tick(State,cfg) then
        -- Leave this Lua VM completely so require() uses the new modules.
        -- MQ's timed command runs after our binds and ImGui are released.
        Bot.stop(State)
        mq.cmd('/timed 10 /lua run mq2bot')
        break
    end
    Keys.tick(State,cfg)
    Bot.tick(State, cfg)
    Raid.tick(State,cfg)
    Radar.tick(State,cfg)
    mq.delay(50)
end
