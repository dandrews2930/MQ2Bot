-- Engage the selected NPC, then optionally rally already-spawned EQEmu bots.
-- Movement and bot orders advance on controller ticks so they can be canceled.

local mq = require('mq')
local Nav = require('nav')
local Camp = require('camp')
local Targets = require('targets')
local Session = require('session')
local Readiness = require('readiness')
local Rotation = require('rotation')

local M = {
    id = 'combat',
    label = 'Combat',
}

local ACQUIRE_INTERVAL = 750
local ASSIST_INTERVAL = 1000
local SUMMON_DELAY_MS = 500 -- wait after warping/arriving before ^summon all (use 5000 for 5s)
local BOT_DELAY_MS = 500    -- wait between ^summon all and ^attack
local NAV_GRACE_MS = 3000
local RANGE_BUFFER = 2
local NAV_MARGIN = 2

local runtime = {}

local function resetRuntime()
    runtime = {
        attacking = false,
        approach = nil,
        orders = nil,
        ownedTargetId = 0,
        nextAcquireAt = 0,
        nextAssistAt = 0,
        facedTargetId = 0,
        arrived = nil,
        assistTried = false,
        searchStatus = nil,
    }
end

resetRuntime()

local function number(fn, default)
    local ok, value = pcall(fn)
    if not ok or value == nil then
        return default
    end
    local converted, result = pcall(tonumber, value)
    if converted and result then
        return result
    end
    return default
end

local function boolean(fn, default)
    local ok, value = pcall(fn)
    if not ok or value == nil then
        return default
    end
    if type(value) == 'boolean' then
        return value
    end
    local text = tostring(value):lower()
    if text == 'true' or text == '1' then
        return true
    elseif text == 'false' or text == '0' then
        return false
    end
    return default
end

local function stringValue(fn, default)
    local ok, value = pcall(fn)
    if ok and value ~= nil then
        return tostring(value)
    end
    return default
end

local function readTarget()
    local id = number(function() return mq.TLO.Target.ID() end, 0)
    if id <= 0 then
        return nil
    end

    return {
        id = id,
        name = stringValue(function() return mq.TLO.Target.CleanName() end, 'unknown'),
        type = stringValue(function() return mq.TLO.Target.Type() end, ''),
        dead = boolean(function() return mq.TLO.Target.Dead() end, false),
        hp = number(function() return mq.TLO.Target.PctHPs() end, 0),
        distance = number(function() return mq.TLO.Target.Distance3D() end, 9999),
    }
end

local function setAttack(enabled)
    if runtime.attacking == enabled then
        return
    end
    mq.cmd(enabled and '/attack on' or '/attack off')
    runtime.attacking = enabled
end

local function stopApproach()
    Nav.stopMovement('combat')
    runtime.approach = nil
end

local function abandon(state, cfg, target, reason)
    setAttack(false)
    stopApproach()
    runtime.orders, runtime.health = nil, nil
    runtime.facedTargetId, runtime.ownedTargetId = 0, 0
    Targets.skip(state, cfg, target, reason)
    if tonumber(mq.TLO.Target.ID()) == target.id then mq.cmd('/target clear') end
end

local function approach(state, cfg, target, range, now)
    local warp = cfg.nav.useWarp
    local trip = runtime.approach
    if trip and (trip.id ~= target.id or trip.warp ~= warp) then
        stopApproach()
        return
    end
    if not trip then
        trip = {id = target.id, warp = warp, requested=now}
        runtime.approach = trip
    end
    if trip.started then
        if warp then
            if now - trip.started >= NAV_GRACE_MS then
                return abandon(state, cfg, target, 'Warp did not reach target')
            end
        elseif now - trip.started >= NAV_GRACE_MS and not Nav.isActive('combat') then
            return abandon(state, cfg, target, 'Navigation ended out of range')
        elseif target.distance < trip.best - 2 then
            trip.best, trip.progress = target.distance, now
        elseif now - trip.progress >= cfg.nav.stuckTimeout * 1000 or now - trip.started > 60000 then
            return abandon(state, cfg, target, 'No progress approaching mob')
        end
    elseif now >= (trip.retry or 0) then
        local ok, err = Nav.moveToSpawn(target.id, math.max(3, range - NAV_MARGIN), 'combat', warp)
        if ok then
            trip.started, trip.error = now, nil
            trip.progress, trip.best = now, target.distance
        else
            if now - trip.requested >= math.max(5,cfg.nav.stuckTimeout)*1000 then
                return abandon(state, cfg, target, err)
            end
            if trip.error ~= err then state.addLog('warn', err) end
            trip.retry, trip.error = now + 2000, err
        end
    end
    state.modules.combat.status = ('%s - %s (%.1f ft)'):format(
        target.name, trip.error or (warp and 'Warping' or 'Approaching'), target.distance)
end

-- Never enqueue a timed chat command. Check the same living NPC and the
-- character's actual attack state again before the second command.
local function orderBots(state, cfg, target, now, ranged)
    if not cfg.combat.useBots or (not ranged and not mq.TLO.Me.Combat()) then return end
    local selected = mq.TLO.Target
    if tonumber(selected.ID()) ~= target.id or selected.Type() ~= 'NPC'
            or selected.Dead() ~= false then return end
    -- After a warp/approach, give the server time to register our new position
    -- before bots are summoned to it.
    local arrived = runtime.arrived
    if not runtime.orders and arrived and arrived.id == target.id
            and now - arrived.at < SUMMON_DELAY_MS then
        return
    end
    if not runtime.orders then
        runtime.orders = {id = target.id, attackAt = now + BOT_DELAY_MS}
        mq.cmd('/say ^summon all')
        state.addLog('info', 'Summoning bots for ' .. target.name)
    elseif runtime.orders.attackAt and now >= runtime.orders.attackAt then
        runtime.orders.attackAt = nil
        mq.cmd('/say ^attack')
        state.addLog('info', 'Ordered bots to attack ' .. target.name)
    end
end

local function engageTarget(state, cfg, target, now)
    local range = math.max(5, tonumber(cfg.combat.meleeRange) or 15)
    local maxRange = number(function() return mq.TLO.Target.MaxRangeTo() end, 0)
    if maxRange > range then
        range = maxRange
    end
    local ranged=cfg.rotation.enabled and cfg.rotation.ranged
    if ranged then range=cfg.rotation.range end

    local distance = target.distance
    if distance <= range + RANGE_BUFFER and (runtime.attacking or distance <= range) then
        local hp = runtime.health
        local timeout = cfg.mobs.noDamageSeconds
        if not hp or hp.id ~= target.id or target.hp < hp.best then
            runtime.health = {id=target.id, best=target.hp, since=now}
        elseif timeout > 0 and now - hp.since >= timeout * 1000 then
            return abandon(state, cfg, target, 'No decrease in target HP')
        end
        Session.track(state, target, now)
    else
        runtime.health = nil
    end
    if distance <= range then
        -- Remember when a warp/nav approach finished so orderBots can delay.
        if runtime.approach then runtime.arrived = {id = target.id, at = now} end
        stopApproach()
        setAttack(not ranged)
        orderBots(state, cfg, target, now, ranged)

        if runtime.facedTargetId ~= target.id then
            mq.cmd('/face')
            runtime.facedTargetId = target.id
        end
        Rotation.tick(state,cfg,target,now)
        state.modules.combat.status = string.format('%s %d%% (%.1f)', target.name, target.hp, distance)
    elseif runtime.attacking and distance <= range + RANGE_BUFFER then
        -- Keep attacking through small distance changes instead of toggling
        -- attack and navigation every tick.
        state.modules.combat.status = string.format('%s %d%% (%.1f)', target.name, target.hp, distance)
    else
        setAttack(false)

        if cfg.rotation.enabled and mq.TLO.Me.Casting() then
            state.modules.combat.status='Finishing cast'
        else
            approach(state, cfg, target, range, now)
        end
    end
end

function M.start(state, cfg)
    resetRuntime()
    local ok, err = Nav.ready(cfg.nav.useWarp)
    if not ok then state.addLog('warn', err .. '. In-range combat remains available.') end

    if cfg.combat.assistName ~= '' then
        state.modules.combat.status = 'Ready to assist ' .. cfg.combat.assistName
    elseif cfg.combat.autoTarget then
        state.modules.combat.status = 'Ready (auto-target)'
    else
        state.modules.combat.status = 'Ready (manual target)'
    end
end

function M.tick(state, cfg)
    local now = mq.gettime()
    local camping = cfg.camp.enabled
    local ranged=cfg.rotation.enabled and cfg.rotation.ranged
    if not camping and Camp.returning() then Camp.stop() end
    if ranged and not Rotation.hasActions(cfg.rotation,state) then
        runtime.orders,runtime.health=nil,nil
        setAttack(false)
        stopApproach()
        Camp.stop()
        state.rotationStatus=cfg.rotation.auto and not state.autoPlan and state.buildStatus
            or (cfg.rotation.auto and 'No regular ranged attack. Check spellbook suggestions or turn off ranged combat.'
                or 'Enable at least one action for ranged combat')
        state.modules.combat.status=state.rotationStatus
        return
    end
    if state.lootBusy or state.maintenance then
        runtime.orders, runtime.health = nil, nil
        setAttack(false)
        stopApproach()
        state.modules.combat.status = state.autoMem and state.buildStatus
            or (state.maintenance and 'Preparing group or buffs' or 'Waiting for looting')
        return
    end
    local target = readTarget()
    if not target or target.dead or target.type~='NPC' then
        state.rotationStatus=cfg.rotation.enabled and 'Waiting for target' or 'Off'
    end
    local adds = state.addCount > 0 and (cfg.mobs.manageAdds or state.atLimit)
    local auto = cfg.combat.autoTarget and cfg.combat.assistName == ''
    if target and not target.dead and target.type == 'NPC' then
        local ok, reason = Targets.allowed(state, cfg, mq.TLO.Target)
        -- A hold also covers /assist results and a pull already in transit.
        local established=runtime.facedTargetId==target.id and
            (runtime.attacking or (ranged and runtime.health and runtime.health.id==target.id))
        if ok and state.hold and not established then
            local attacker=state.addCount>0 and
                (tonumber(mq.TLO.SpawnCount('npc xtarhater id '..target.id)()) or 0)>0
            if not attacker then ok,reason=false,state.hold end
        end
        if not ok then
            setAttack(false)
            stopApproach()
            runtime.health, runtime.orders = nil, nil
            if runtime.ownedTargetId == target.id or runtime.facedTargetId == target.id
                    or cfg.combat.assistName ~= '' or auto then
                mq.cmd('/target clear')
                runtime.ownedTargetId, runtime.facedTargetId = 0, 0
            end
            state.modules.combat.status = reason
            target = nil
        elseif adds and auto and not established then
            -- An incoming attacker supersedes a pull in progress. Finish an
            -- established fight before picking the next attacker.
            local id, name = Targets.find(state,cfg,true)
            if not id or id ~= target.id then
                stopApproach()
                runtime.orders = nil
                if id then
                    mq.cmdf('/target id %d', id)
                    runtime.ownedTargetId = id
                    state.modules.combat.status = 'Defending - ' .. name
                else
                    state.modules.combat.status = 'Holding for excluded attacker'
                end
                return
            end
        end
    end
    if not target or target.dead or target.type ~= 'NPC' then runtime.health = nil end
    if runtime.orders and (not cfg.combat.useBots or not target or target.dead
            or target.type ~= 'NPC' or target.id ~= runtime.orders.id) then
        runtime.orders = nil
    end

    if target and (target.dead or target.type:upper() == 'CORPSE') then
        setAttack(false)
        stopApproach()

        if runtime.ownedTargetId == target.id or runtime.facedTargetId == target.id
                or cfg.combat.assistName ~= '' then
            mq.cmd('/target clear')
            runtime.ownedTargetId = 0
            runtime.facedTargetId = 0
            state.modules.combat.status = 'Target down'
        else
            state.modules.combat.status = 'Target is dead'
        end
        if not camping then return end
        target = nil
    end

    if target and string.upper(target.type) ~= 'NPC' then
        setAttack(false)
        stopApproach()
        state.modules.combat.status = 'Target is not an NPC'
        if not camping then return end
        local status = Camp.returnHome(state, cfg, now)
        if status then state.modules.combat.status = status end
        return
    end

    if target then
        if camping then Camp.stop() end
        runtime.assistTried, runtime.searchStatus = false, nil
        engageTarget(state, cfg, target, now)
        return
    end

    local disengaging = runtime.attacking or runtime.approach
    setAttack(false)
    stopApproach()
    if disengaging then return end

    if adds and auto and now >= runtime.nextAcquireAt then
        local id, name = Targets.find(state, cfg, true)
        if id then
            Camp.stop()
            runtime.nextAcquireAt = now + ACQUIRE_INTERVAL
            runtime.ownedTargetId = id
            mq.cmdf('/target id %d', id)
            state.modules.combat.status = 'Defending - ' .. name
            return
        end
    end
    if camping then
        local status = Camp.returnHome(state, cfg, now)
        if status then
            state.modules.combat.status = status
            return
        end
    end
    if Readiness.wait(state,cfg,now) then return end
    if adds and cfg.combat.assistName == '' then
        state.modules.combat.status = 'Holding for attackers'
        return
    end

    if cfg.combat.assistName ~= '' and now >= runtime.nextAssistAt then
        if runtime.assistTried and cfg.combat.autoTarget then
            -- The last /assist produced no target (tank has nothing, or is
            -- dead/away). Fall through and hunt in the radius instead.
            runtime.assistTried = false
            runtime.nextAssistAt = now + ASSIST_INTERVAL
        else
            mq.cmdf('/assist %s', cfg.combat.assistName)
            runtime.nextAssistAt = now + ASSIST_INTERVAL
            runtime.assistTried = true
            state.modules.combat.status = 'Assisting ' .. cfg.combat.assistName
            return
        end
    end

    local mayHunt = cfg.combat.assistName == '' or not runtime.assistTried
    if mayHunt and cfg.combat.autoTarget and now >= runtime.nextAcquireAt then
        runtime.nextAcquireAt = now + ACQUIRE_INTERVAL
        local id, name = Targets.find(state, cfg, false)
        if id then
            mq.cmdf('/target id %d', id)
            runtime.ownedTargetId = id
            state.modules.combat.status = 'Targeting ' .. name
        else
            local scan = Targets.lastScan or {total = 0}
            local why
            if scan.total == 0 then
                why = ('no NPCs within %d ft (Z %d)'):format(camping and cfg.camp.radius or cfg.combat.targetRadius,
                    camping and cfg.camp.height or cfg.combat.targetZRadius)
            else
                why = ('%d NPC(s) nearby, all filtered: %s'):format(scan.total, scan.reason or 'unknown')
            end
            runtime.searchStatus = (camping and 'At camp - ' or 'Searching - ') .. why
            state.modules.combat.status = runtime.searchStatus
        end
        return
    end

    if runtime.searchStatus and cfg.combat.autoTarget and mayHunt then
        state.modules.combat.status = runtime.searchStatus
    elseif camping and cfg.combat.autoTarget and mayHunt then
        state.modules.combat.status = 'At camp - waiting for respawns'
    else
        state.modules.combat.status = camping and 'At camp - waiting for target' or 'Waiting for target'
    end
end

function M.stop(state)
    state.rotationStatus='Idle'
    Camp.stop()
    runtime.orders = nil
    setAttack(false)
    stopApproach()
    runtime.ownedTargetId = 0
    runtime.facedTargetId = 0
    state.modules.combat.status = 'Idle'
end

return M
