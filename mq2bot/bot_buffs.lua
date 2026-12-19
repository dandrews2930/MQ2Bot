-- Short-duration bot upkeep. Watch effects on the character, independently
-- of which bots receive the order and who is targeted when it goes out.
local mq=require('mq')
local T=mq.TLO
local Config=require('config')
local Auto=require('bot_auto')
local M={}

function M.reset(s)
    s.botBuffJob,s.botBuffStatus,s.botBuffAt=nil,'Off',0
    s.botBuffRows=setmetatable({},{__mode='k'})
end

local function id(unit) return tonumber(unit.ID()) or 0 end
local function zone() return tostring(T.Zone.ID())..'/'..tostring(T.Me.Instance()) end
local function available(s,cfg)
    return cfg.profile and cfg.profile==Config.identity() and T.EverQuest.GameState()=='INGAME'
        and not T.Me.Zoning() and id(T.Me)>0 and not T.Me.Dead() and not T.Me.Hovering()
        and s.zoneKey==zone()
end

local function blocked(s,list)
    if s.paused or s.deathEvent or s.death or s.recovering then return 'Paused' end
    if list.combatOnly and not (T.Me.Combat() or T.Me.CombatState()=='COMBAT') then return 'Waiting for combat' end
    if s.farm and s.farm.phase~='fight' and s.farm.phase~='find' then return 'Waiting for Boss Farm' end
    -- afterRaid is armed throughout combat. Only the refill job itself needs
    -- exclusive use of the controller.
    if s.keyJob or s.raidJob or s.raidRequest or s.groupJob or s.groupAction
        or s.lootBusy or s.lootCorpse or s.transfer or s.maintenance or s.buffWork or s.buffRestore
        or s.autoMem or s.gear.job or s.gear.request or s.reloadAfterOrders or require('update').busy
        or T.Me.Casting() or id(T.Cursor)>0 or T.Window('LootWnd').Open() or T.Window('TradeWnd').Open()
        or T.Window('GiveWnd').Open() or T.Window('ConfirmationDialogBox').Open() then
        return 'Waiting for other actions'
    end
end

-- The leading = requests an exact match instead of accepting a similar name.
local function window(effect)
    local key='='..effect
    if id(T.Me.Buff(key))>0 then return 'Buff' end
    if id(T.Me.Song(key))>0 then return 'Song' end
end

-- Saved rows initially watch the cast name. Some auras instead put a
-- separate "Effect" spell on the player. Keep custom names exact.
function M.auraEffect(p)
    local name=p.name
    if type(name)~='string' or (p.effect and p.effect~=name) then return end
    local lower=name:lower()
    if not lower:find('%f[%a]aura%f[%A]') or lower:find('%f[%a]effect%f[%A]') then return end
    local base,rank=name:match('^(.-)( [Rr][Kk]%. *[IVX]+)$')
    return (base or name)..' Effect'..(rank or '')
end

local function named(name,keys)
    if not keys.valid(name) then return end
    local u=T.Spawn('= '..name)
    if id(u)>0 and u.Dead()==false and u.Type()~='Corpse' and u.Targetable()~=false
        and (u.CleanName() or ''):lower()==name:lower() then return id(u) end
end

local function destination(p,keys)
    if p.target=='self' then return id(T.Me) end
    if p.target=='bot' then return named(p.targetName,keys) end
end

local function check(s,p,row,now,keys)
    row.matched=nil
    if p.enabled==false then return 'Off' end
    local effect=p.effect or p.name
    if type(effect)~='string' or not effect:find('%a') or #effect>120 then return 'Set effect name' end
    local active=window(effect)
    if not active then
        local alternate=M.auraEffect(p)
        if alternate then effect,active=alternate,window(alternate) end
    end
    if active then
        row.matched=effect
        row.retry,row.delay=nil,nil
        return 'Active in '..active
    end
    if (keys.cooldown(s,p,now) or 0)>0 then return 'Cooldown' end
    if row.retry and now<row.retry then return ('Recheck in %ds'):format(math.ceil((row.retry-now)/1000)) end
    if Auto.discWait(s,p,now)>0 then return 'Discipline active' end
    if not keys.recipient(p.who) then return 'Check caster' end
    if p.who.mode=='one' and not named(p.who.name,keys) then return 'Caster missing' end
    local dest=destination(p,keys)
    if not dest then return 'Target missing' end
    local cmd=keys.order(p,true)
    if not cmd then return 'Check ability' end
    return 'Missing',dest,cmd
end

local function finish(s,now,msg,delay)
    s.botBuffJob=nil
    s.botBuffAt=now+(delay or 750)
    s.botBuffStatus=msg
end

local function selectID(n)
    if n>0 then mq.cmdf('/target id %d',n) else mq.cmd('/target clear') end
end

local function restore(s,j,now,msg)
    if j.prev==j.dest or id(T.Target)~=j.dest then return finish(s,now,msg) end
    local back=j.prev
    if back>0 then
        local old=T.Spawn(back)
        if id(old)~=back or old.Type()~=j.kind or old.CleanName()~=j.name
            or (old.Dead() and j.kind~='Corpse') then back=0 end
    end
    j.back,j.deadline,j.result=back,now+1500,msg
    selectID(back)
end

local function advance(s,cfg,list,j,now,keys)
    if not available(s,cfg) or cfg.profile~=j.profile or zone()~=j.zone or id(T.Me)~=j.me then
        return finish(s,now,'Stopped after character or zone change',2000)
    end
    local selected=id(T.Target)
    if j.back~=nil then
        if selected==j.back or (selected~=0 and selected~=j.dest) then return finish(s,now,j.result) end
        if now>=j.deadline then return finish(s,now,'Target restore timed out',5000) end
        return
    end
    if selected~=j.dest then
        if j.sent or (selected~=0 and selected~=j.prev) then
            return finish(s,now,'Target changed. Leaving your selection alone.',5000)
        end
        if now>=j.deadline then return finish(s,now,'Target switch timed out',5000) end
        return
    end
    if j.sent then
        if now>=j.sent+250 or j.cancel then return restore(s,j,now,'Requested '..j.pin.name) end
        return
    end
    if j.cancel or not list.enabled or list.pins[j.slot]~=j.pin or blocked(s,list) then
        return restore(s,j,now,'Buff request cancelled')
    end
    -- Recheck after the target switch. Another bot might have refreshed it.
    local row=s.botBuffRows[j.pin]
    local status,dest,cmd=check(s,j.pin,row,now,keys)
    row.status=status
    if dest~=selected or cmd~=j.cmd or j.effect~=j.pin.effect then
        return restore(s,j,now,'Buff request no longer needed')
    end
    mq.cmd('/say ^'..cmd)
    j.sent=now
    row.delay=math.min(60000,(row.delay or 5000)*2)
    row.retry=now+row.delay
    row.status='Requested'
    keys.record(s,cfg,cmd,now,j.pin)
end

local function poll(s,cfg,list,now,keys)
    if not available(s,cfg) then return finish(s,now,'Waiting for character',1500) end
    local reason=blocked(s,list)
    if reason then return finish(s,now,reason,500) end
    local count,active=0,0
    for i,p in ipairs(list.pins) do
        local row=s.botBuffRows[p] or {}
        s.botBuffRows[p]=row
        local status,dest,cmd=check(s,p,row,now,keys)
        row.status=status
        if p.enabled~=false then count=count+1 end
        if status:find('^Active') then active=active+1 end
        if dest then
            local prev=id(T.Target)
            s.botBuffJob={profile=cfg.profile,zone=zone(),me=id(T.Me),slot=i,pin=p,cmd=cmd,
                effect=p.effect,dest=dest,prev=prev,kind=T.Target.Type(),name=T.Target.CleanName(),
                deadline=now+1500}
            s.botBuffStatus='Requesting '..p.name
            if prev~=dest then selectID(dest) end
            return
        end
    end
    finish(s,now,('%d / %d active on you'):format(active,count),750)
end

function M.tick(s,cfg,now,keys)
    local list=cfg.botKeys.buffs
    local j=s.botBuffJob
    local ok,err
    if j then ok,err=pcall(advance,s,cfg,list,j,now,keys)
    elseif not list or not list.enabled then s.botBuffStatus='Off' return
    elseif now<s.botBuffAt then return
    else ok,err=pcall(poll,s,cfg,list,now,keys) end
    if ok then return end
    local msg='Buff check failed. '..tostring(err)
    if j and not j.back then
        local recovered,restored=pcall(function()
            if not available(s,cfg) or j.zone~=zone() or j.profile~=cfg.profile or j.me~=id(T.Me) then return end
            restore(s,j,now,msg)
            return true
        end)
        if recovered and restored then return end
    end
    finish(s,now,msg,10000)
end
return M
