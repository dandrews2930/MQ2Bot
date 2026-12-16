local mq = require('mq')
local Camp = require('camp')
local Rules = require('loot_rules')
local T = mq.TLO
local M = {}

function M.allowed(state, cfg, spawn)
    local id = tonumber(spawn.ID()) or 0
    if id <= 0 or spawn.Type() ~= 'NPC' or spawn.Dead() ~= false or spawn.Targetable() == false then
        return false, 'Unavailable target'
    end
    if not Camp.contains(cfg, spawn) then return false, 'Outside camp' end
    local f = cfg.mobs
    local name = spawn.CleanName() or ''
    local skip = state.blocked[id]
    if skip and skip.name == name and skip.untilMs > mq.gettime() then return false, 'Temporarily skipped' end
    state.blocked[id] = nil
    local rule = Rules.action(f, name)
    if rule == 'Ignore' then return false, 'On ignore list' end
    if f.listedOnly and rule ~= 'Keep' then return false, 'Not on hunt list' end
    local level = tonumber(spawn.Level())
    if f.leveling then
        -- Leveling mode: skip mobs too far below us to give XP. No upper limit.
        local mine = tonumber(T.Me.Level())
        if not level or not mine or level < mine - (f.levelingBelow or 6) then
            return false, 'Too low for XP'
        end
    end
    if f.minLevel > 0 and (not level or level < f.minLevel) then return false, 'Below minimum level' end
    if f.maxLevel > 0 and (not level or level > f.maxLevel) then return false, 'Above maximum level' end
    if f.namedOnly and not spawn.Named() then return false, 'Named only' end
    return true
end

function M.find(state, cfg, adds)
    local search
    if cfg.camp.enabled then
        search = Camp.search(cfg, adds)
    elseif adds then
        search = 'npc xtarhater targetable'
    else
        search = ('npc radius %d zradius %d targetable'):format(cfg.combat.targetRadius, cfg.combat.targetZRadius)
    end
    if not search then return end
    local firstId, firstName
    local total = tonumber(T.SpawnCount(search)()) or 0
    M.lastScan = {total = total, reason = nil}
    for i=1,total do
        local spawn = T.NearestSpawn(i .. ',' .. search)
        local okSpawn, why = M.allowed(state, cfg, spawn)
        if not okSpawn and not M.lastScan.reason then M.lastScan.reason = why end
        if okSpawn then
            local id, name = tonumber(spawn.ID()), spawn.CleanName() or 'unknown'
            if adds or not cfg.mobs.preferNamed or spawn.Named() then return id, name end
            if not firstId then firstId, firstName = id, name end
        end
    end
    return firstId, firstName
end

function M.skip(state, cfg, target, reason)
    local seconds = cfg.mobs.skipSeconds
    state.blocked[target.id] = {name=target.name, untilMs=mq.gettime()+seconds*1000}
    state.stats.skips = state.stats.skips + 1
    state.modules.combat.status = reason
    state.addLog('warn', ('Skipping %s for %ds - %s'):format(target.name, seconds, reason))
end

return M
