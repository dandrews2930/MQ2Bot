-- One combat queue at a time. A local cooldown belongs to an action. An
-- active discipline occupies the recipient until its effect wears off.
local mq=require('mq')
local T=mq.TLO
local Config=require('config')
local M={}

local function inGame()
    return T.EverQuest.GameState()=='INGAME' and not T.Me.Zoning() and not T.Me.Dead()
        and not T.Me.Hovering() and (tonumber(T.Me.ID()) or 0)>0
end
local function fighting() return T.Me.Combat()==true or T.Me.CombatState()=='COMBAT' end
local function zone() return tostring(T.Zone.ID())..'/'..tostring(T.Me.Instance()) end
local function target() return tonumber(T.Target.ID()) or 0 end
local function original(j)
    local u=T.Spawn(j.id)
    return tonumber(u.ID())==j.id and u.Type()=='NPC' and u.Dead()==false and u.CleanName()==j.name
end
local function busy(s)
    return s.keyJob or s.transfer or s.lootBusy or s.raidJob or s.groupJob or s.deathEvent
        or T.Window('LootWnd').Open() or T.Window('TradeWnd').Open() or T.Window('GiveWnd').Open()
end

local function group(who)
    if who.mode=='class' then return 'class'..who.class end
    if who.mode=='one' then return 'bot'..who.name:lower() end
    return 'all'
end
local function overlaps(a,b)
    -- A named bot might also be in a class-wide order. Without reliable
    -- membership, wait rather than sending two disciplines to that bot.
    return a==b or a=='all' or b=='all' or a:sub(1,1)~=b:sub(1,1)
end
local function untilFree(locks,key,now)
    local at=0
    for other,t in pairs(locks) do
        if t<=now then locks[other]=nil
        elseif overlaps(key,other) then at=math.max(at,t) end
    end
    return at
end

local function effect(pin,id)
    if not pin.disc or pin.aa then return 0 end
    local sp=T.Spell(id or pin.id)
    -- Many group cries and instant attacks are also marked IsSkill.
    if not pin.name:lower():find('discipline',1,true) and sp.TargetType()~='Self' then return 0 end
    local seconds=tonumber(sp.Duration.TotalSeconds()) or 0
    if seconds>0 and seconds<=3600 then return seconds*1000+1000 end
    return 0
end
function M.duration(pin,id)
    local ok,ms=pcall(effect,pin,id)
    return ok and ms or 0
end
function M.record(s,pin,id,now)
    local ms=M.duration(pin,id)
    if ms>0 then
        local k=group(pin.who)
        s.activeDiscs[k]={id=id or pin.id,expires=now+ms}
    end
end
function M.clear(s,pin)
    if not pin.disc or not pin.who then return end
    local k=group(pin.who)
    local old=s.activeDiscs[k]
    if old and old.id==pin.id then s.activeDiscs[k]=nil end
end
function M.discWait(s,pin,now,manual)
    if not pin or not pin.disc or pin.aa or not next(s.activeDiscs) then return 0 end
    local k,delay=group(pin.who),0
    for other,active in pairs(s.activeDiscs) do
        if active.expires<=now then s.activeDiscs[other]=nil
        elseif overlaps(k,other) and not (manual and active.id==pin.id) then
            delay=math.max(delay,active.expires-now)
        end
    end
    if delay>0 and M.duration(pin)>0 then return delay end
    return 0
end

local function status(s,j,msg)
    if j.burn then s.botBurnStatus=msg else s.botAutoStatus=msg end
end
local function finish(s,j,msg)
    if j.burn then s.botBurn=nil else s.botAutoJob=nil end
    status(s,j,msg)
end
local function seen(s,z)
    if s.botAutoSeenZone~=z then s.botAutoSeenZone,s.botAutoSeen=z,{} end
    return s.botAutoSeen
end

-- HUD clicks queue work. Only tick changes targets or sends commands.
local function begin(s,cfg,mode)
    local burn=mode=='Burn'
    local list=burn and cfg.botKeys.burn or cfg.botKeys.auto
    local function reject(msg)
        status(s,{burn=burn},msg)
        return false,msg
    end
    if not list or not list.pins or #list.pins==0 then return reject('Add actions to '..mode..' first.') end
    if s.botBurn or s.botAutoJob or s.botBuffJob then return reject('A bot sequence is already running.') end
    if not inGame() or not cfg.profile or cfg.profile~=Config.identity() then return reject('Wait for your character.') end
    if s.paused or busy(s) then return reject('Paused or busy with another order.') end
    if not fighting() then return reject('Waiting for combat') end
    local id,name,z=target(),T.Target.CleanName(),zone()
    if id<=0 or T.Target.Type()~='NPC' or T.Target.Dead()~=false or not name then
        return reject('Waiting for a living NPC target')
    end
    if burn and list.requireNamed~=false and T.Target.Named()~=true then
        return reject('Burn requires a named NPC.')
    end
    if mode=='Bot Auto' and seen(s,z)[id]==name then return false end
    local j={mode=mode,burn=burn,id=id,name=name,me=tonumber(T.Me.ID()),zone=z,profile=cfg.profile,
        nextAt=0,pins={},waits={},sent=0,skipped=0,selected=id}
    for _,p in ipairs(list.pins) do
        if p.enabled~=false then j.pins[#j.pins+1]=p end
    end
    if #j.pins==0 then return reject('No actions enabled.') end
    if burn then s.botBurn=j
    else
        seen(s,z)[id]=name
        s.botAutoJob=j
    end
    local msg=mode..' queued for '..name
    status(s,j,msg)
    return true,msg
end
function M.quick(s,cfg) return begin(s,cfg,'Quick Burn') end
function M.burn(s,cfg) return begin(s,cfg,'Burn') end
function M.cancelBurn(s,msg)
    if not s.botBurn then return false end
    s.botBurn.cancel=msg or 'Burn cancelled.'
    return true
end
function M.cancel(s)
    if s.botBuffJob then s.botBuffJob.cancel=true end
    local j=s.botBurn or s.botAutoJob
    if j then j.cancel='Sequence stopped.' end
end

local function selectTarget(j,id,now)
    j.pending,j.timeout=id,now+2500
    j.ownsTarget=true
    mq.cmdf('/target id %d',id)
end

-- Find the first ready action in saved order. A blocked rogue action holds
-- subsequent rogue steps, while other classes can start their own burns.
local function nextAction(s,j,keys,now)
    j.waiting=false
    local i,blocked,soon,waiting=1,{}
    while i<=#j.pins do
        local p=j.pins[i]
        if p.enabled==false or (keys.cooldown(s,p,now) or 0)>0 then
            table.remove(j.pins,i)
            j.skipped=j.skipped+1
        elseif not keys.recipient(p.who) then
            j.cancel='Invalid recipient. Check Bot Auto.'
            return
        else
            local k=group(p.who)
            local at=math.max(untilFree(j.waits,k,now),untilFree(blocked,k,now))
            at=math.max(at,now+M.discWait(s,p,now))
            if at<=now then return p,i end
            blocked[k]=at
            if not soon or at<soon then soon,waiting=at,p.name end
            i=i+1
        end
    end
    if soon then
        j.waiting=true
        status(s,j,('Waiting %ds for %s'):format(math.ceil((soon-now)/1000),waiting))
        j.nextAt=math.min(soon,now+250)
    end
end

local function run(s,cfg,j,now,keys)
    if not inGame() or cfg.profile~=j.profile or Config.identity()~=j.profile or zone()~=j.zone
            or tonumber(T.Me.ID())~=j.me then return finish(s,j,'Stopped after character or zone change.') end
    local selected=target()
    if not original(j) then
        if j.ownsTarget and selected==j.me then mq.cmd('/target clear') end
        return finish(s,j,'Stopped. Original NPC gone or dead.')
    end
    if j.pending then
        if selected==j.pending then j.selected,j.pending=selected,nil
        elseif selected~=0 and selected~=j.selected then return finish(s,j,'Stopped. Target changed.')
        elseif now>=j.timeout then return finish(s,j,'Stopped. Target switch timed out.')
        else return end
    end
    if selected~=j.selected then return finish(s,j,'Stopped. Target changed.') end
    j.ownsTarget=selected==j.me
    if j.mode=='Bot Auto' and not cfg.botKeys.auto.enabled then j.cancel='Bot Auto disabled.' end
    if not fighting() or s.paused or s.deathEvent then j.cancel='Stopped after combat or interruption.' end
    if j.burn and cfg.botKeys.burn.requireNamed~=false and T.Spawn(j.id).Named()~=true then
        j.cancel='Burn stopped. NPC is no longer named.'
    end
    if not j.cancel and busy(s) then
        if selected==j.me then return selectTarget(j,j.id,now) end
        status(s,j,'Waiting for the current order')
        return
    end
    if not j.cancel and now<j.nextAt then return end
    local pin,index
    if not j.cancel then pin,index=nextAction(s,j,keys,now) end
    if not pin then
        if selected==j.me then return selectTarget(j,j.id,now) end
        if j.cancel or #j.pins==0 then
            return finish(s,j,j.cancel or ('%s complete. %d sent, %d skipped.'):format(j.mode,j.sent,j.skipped))
        end
        return
    end
    local cmd=keys.order(pin,true)
    if not cmd then
        table.remove(j.pins,index)
        j.skipped=j.skipped+1
        status(s,j,'Skipping invalid action '..(pin.name or '?'))
        return
    end
    local self=pin.target=='self' or (pin.target==nil and not j.burn)
    local wanted=self and j.me or j.id
    if selected~=wanted then return selectTarget(j,wanted,now) end
    table.remove(j.pins,index)
    mq.cmd('/say ^'..cmd)
    keys.record(s,cfg,cmd,now,pin)
    j.sent=j.sent+1
    j.nextAt=now+(j.burn and 500 or 250)
    if (tonumber(pin.waitAfter) or 0)>0 then
        j.waits[group(pin.who)]=now+math.min(3600,pin.waitAfter)*1000
    end
    status(s,j,('%s sent %s (%d left)'):format(j.mode,pin.name,#j.pins))
end

function M.tick(s,cfg,now,keys)
    local job=s.botBurn or s.botAutoJob
    if job then return run(s,cfg,job,now,keys) end
    local auto=cfg.botKeys.auto
    if not auto or not auto.enabled then s.botAutoStatus='Off' return end
    if not inGame() or not fighting() then
        s.botAutoSeenZone=nil
        s.botAutoStatus='Waiting for combat'
        return
    end
    if s.paused or busy(s) then return end
    local id=target()
    if id>0 and s.botAutoSeen and s.botAutoSeenZone==zone() then
        if T.Target.Dead()==true then s.botAutoSeen[id]=nil
        elseif s.botAutoSeen[id] and s.botAutoSeen[id]==T.Target.CleanName() then return end
    end
    begin(s,cfg,'Bot Auto')
end
return M
