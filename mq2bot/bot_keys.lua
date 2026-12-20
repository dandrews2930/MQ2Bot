-- Manual EQEmu orders. Validate each saved key again on use. The controller
-- sends a single /say per step, never a pasted MQ command or macro.
local mq=require('mq')
local T=mq.TLO
local Config=require('config')
local AA=require('bot_aa')
local Auto=require('bot_auto')
local Buffs=require('bot_buffs')
local M={}
M.classes={'Warrior','Cleric','Paladin','Ranger','Shadow Knight','Druid','Monk','Bard',
    'Rogue','Shaman','Necromancer','Wizard','Magician','Enchanter','Beastlord','Berserker'}
M.short={'WAR','CLR','PAL','RNG','SHD','DRU','MNK','BRD','ROG','SHM','NEC','WIZ','MAG','ENC','BST','BER'}
M.actions={attack='attack',summon='summon',guard='guard',follow='guard clear',hold='hold',release='hold clear'}
local function tidy(text) return (text or ''):match('^%s*(.-)%s*$') end
local function validActionName(name)
    return type(name)=='string' and #name<=120 and name:find('%a')
        and name:match("^[%w '.(),:+%-]+$")~=nil
end
function M.valid(name)
    return type(name)=='string' and #name<=63 and name:match('^%a+$')~=nil
end
function M.classID(text)
    local key=tostring(text or ''):upper():gsub('[^A-Z]','')
    if key=='SK' then return 5 end
    for i,n in ipairs(M.classes) do
        if key==M.short[i] or key==n:upper():gsub(' ','') then return i end
    end
end
function M.recipient(who)
    if type(who)~='table' then return end
    if who.mode=='all' then return 'spawned','All bots' end
    if who.mode=='class' and M.classes[who.class] then return 'byclass '..who.class,M.short[who.class] end
    if who.mode=='one' and M.valid(who.name) then return 'byname '..who.name,who.name end
end
local function spell(id)
    local s=T.Spell(id)
    local n=s and s.Name()
    local actual=s and tonumber(s.ID())
    if not n or n=='' or n=='NULL' or not actual or actual<1 or actual~=math.floor(actual) then return end
    return s,n,actual
end
local function verify(entry)
    if type(entry)~='table' or type(entry.name)~='string' or type(entry.id)~='number' then return end
    local _,name,id=spell(entry.id)
    if name~=entry.name then _,name,id=spell(entry.name) end
    if name==entry.name then return id end
end

-- EQEmu orders give us a send time, not a per-bot cast acknowledgement.
-- MQ returns the client's base RecastTime in milliseconds, including
-- fractional seconds. Missing data must never prevent sending an order.
function M.recast(pin,id)
    if pin.aa then return AA.recast(pin.id) end
    if pin.kind=='custom' and type(pin.command)=='string' then
        id=tonumber((pin.command:lower()..' '):match('^%^cast%s+spellid%s+(%d+)%s'))
    elseif not pin.kind then id=id or verify(pin) end
    if not id then return end
    local ok,ms=pcall(function() return tonumber(T.Spell(id).RecastTime()) end)
    if ok and ms and ms>0 then return ms end
end

local function duration(pin,id)
    if pin.cooldown==nil then return M.recast(pin,id) end
    local seconds=tonumber(pin.cooldown)
    if seconds and seconds>0 and seconds<=86400 then return seconds*1000 end
end

-- Keyed by the saved button itself, so reordering never moves a running
-- timer to another command. The active clocks stay out of saved profiles.
function M.cooldown(state,pin,now)
    local timer=state.keyTimers[pin]
    if timer then return math.max(0,timer.start+timer.ms-now),timer.ms end
end

function M.setCooldown(state,pin,seconds)
    pin.cooldown=seconds
    local timer=state.keyTimers[pin]
    if timer then
        local ms=duration(pin)
        if ms then timer.ms=ms else state.keyTimers[pin]=nil end
    end
end

local function startTimer(state,pin,id,now)
    -- Allow retrying a rejected cast without extending a running timer.
    if (M.cooldown(state,pin,now) or 0)>0 then return end
    local ms=duration(pin,id)
    if ms then state.keyTimers[pin]={start=now,ms=ms} end
end

function M.pin(keys,entry,who,label)
    local arg=M.recipient(who)
    if not arg or not entry or not entry.name or not entry.id then return nil,'Choose a spell and a valid recipient.' end
    for i,p in ipairs(keys.pins) do
        if p.id==entry.id and (p.aa==true)==(entry.aa==true) and M.recipient(p.who)==arg then return nil,'Already on button '..i..'.' end
    end
    if #keys.pins>=18 then return nil,'Remove a button before adding more.' end
    label=tidy(label)
    if #label>32 or label:find('[%c#]') then return nil,'Use a label of up to 32 characters without #.' end
    local p={id=entry.id,name=entry.name,label=label~='' and label or entry.name:gsub(' Discipline$',''),
        who={mode=who.mode,class=who.class,name=who.name},disc=entry.disc,aa=entry.aa==true}
    keys.pins[#keys.pins+1]=p
    keys.open=true
    return true,'Added '..p.label..' to button '..#keys.pins..'.'
end
local function matches(p,entry,selector)
    return p.id==entry.id and (p.aa==true)==(entry.aa==true) and M.recipient(p.who)==selector
end
function M.autoPin(auto,entry,who,label,buffs)
    local selector=M.recipient(who)
    if not selector or not entry or not entry.name or not entry.id then return nil,'Choose an ability and recipient.' end
    if type(entry.id)~='number' or entry.id<1 or entry.id%1~=0 or not validActionName(entry.name) then
        return nil,'Enter an exact ability name and a positive ID.'
    end
    auto.pins=auto.pins or {}
    for _,p in ipairs(auto.pins) do
        if matches(p,entry,selector) then
            return nil,'That action is already in Bot Auto.'
        end
    end
    if buffs then
        for _,p in ipairs(buffs.pins) do
            if matches(p,entry,selector) then return nil,'Already in Buffs for those bots.' end
        end
    end
    if #auto.pins>=50 then return nil,'Bot Auto supports up to 50 actions.' end
    label=tidy(label)
    if #label>32 or label:find('[%c#]') then return nil,'Use a label of up to 32 characters without #.' end
    local aa=entry.aa==true
    auto.pins[#auto.pins+1]={id=entry.id,name=entry.name,label=label~='' and label or entry.name,
        who={mode=who.mode,class=who.class,name=who.name},disc=entry.disc,aa=aa,
        target='self'}
    return true,'Added '..entry.name..' to Bot Auto.'
end
function M.buffPin(keys,entry,who,label,move)
    local list=keys.buffs
    if not entry or not M.recipient(who) then return nil,'Pick an ability and a caster first.' end
    for _,p in ipairs(list.pins) do
        if matches(p,entry,M.recipient(who)) then return nil,'Already in Buffs for those bots.' end
    end
    for i,p in ipairs(keys.auto.pins) do
        if matches(p,entry,M.recipient(who)) then
            if move~=p then return nil,'Already in Automatic. Use To buffs on that row.' end
            if #list.pins>=50 then return nil,'Remove a buff first.' end
            table.remove(keys.auto.pins,i)
            p.target,p.effect='self',p.name
            list.pins[#list.pins+1]=p
            return true,'Moved '..p.name..' to Buffs.'
        end
    end
    local ok,msg=M.autoPin(list,entry,who,label)
    if not ok then return nil,msg end
    list.pins[#list.pins].effect=entry.name
    return true,'Added '..entry.name..' to Buffs.'
end
function M.quickBuff(keys,name,class)
    local _,title,id=spell(name)
    if title~=name then return nil,'Cannot find '..name..' in your spell data. Try Add actions.' end
    return M.buffPin(keys,{id=id,name=name,disc=true},{mode='class',class=class})
end
function M.burnPin(burn,entry,who,label)
    local selector=M.recipient(who)
    if not selector or not entry or not entry.name or not entry.id then return nil,'Choose an ability and recipient.' end
    if type(entry.id)~='number' or entry.id<1 or entry.id%1~=0 or not validActionName(entry.name) then
        return nil,'Enter an exact ability name and a positive ID.'
    end
    burn.pins=burn.pins or {}
    for _,p in ipairs(burn.pins) do
        if p.id==entry.id and (p.aa==true)==(entry.aa==true) and M.recipient(p.who)==selector then
            return nil,'That action is already in the Burn list.'
        end
    end
    if #burn.pins>=50 then return nil,'The Burn list supports up to 50 actions.' end
    label=tidy(label)
    if #label>32 or label:find('[%c#]') then return nil,'Use a label of up to 32 characters without #.' end
    burn.pins[#burn.pins+1]={id=entry.id,name=entry.name,label=label~='' and label or entry.name,
        who={mode=who.mode,class=who.class,name=who.name},disc=entry.disc,aa=entry.aa==true,waitAfter=0}
    return true,'Added '..entry.name..' to the Burn list.'
end
M.heals={
    {key='hotheals',label='Heal over time',short='HoT'},
    {key='fastheals',label='Fast heals',short='Fast'},
    {key='veryfastheals',label='Very fast heals',short='VFast'},
}
-- A sequence runs several orders from one button. A step is either a spell or
-- discipline cast for a recipient, or one literal ^command like a custom key.
M.MAX_STEPS=12
local CUSTOM='^%^[a-zA-Z][a-zA-Z0-9_ %-]*$'
local function stepLine(step,check)
    if type(step)~='table' then return end
    if step.command~=nil then
        local cmd=step.command
        if type(cmd)~='string' or #cmd>180 or not cmd:match(CUSTOM) then return end
        return tidy(cmd:sub(2))
    end
    local selector=M.recipient(step.who)
    if not selector or type(step.id)~='number' or step.id%1~=0 then return end
    local id=step.id
    if check then
        if step.aa then
            id=id>0 and id or nil -- The recipient bot, not this character, owns the AA.
        else id=verify(step) end
        if not id then return end
    end
    if step.aa then
        return 'cast aa '..id..' '..selector
    end
    return 'cast spellid '..id..' '..selector
end
M.order=stepLine

function M.clearTimer(state,pin)
    state.keyTimers[pin]=nil
    Auto.clear(state,pin)
end
-- Match the actual order and recipient, including casts from a saved
-- sequence. A skipped action never starts a timer on its button.
function M.record(state,cfg,cmd,now,source)
    if not cmd:match('^cast ') then return end
    local keys=cfg.botKeys
    local effect
    if source and not source.kind and not source.command then
        local id=tonumber(cmd:match('^cast %a+ (%d+) '))
        startTimer(state,source,id,now)
        if source.disc then Auto.record(state,source,id,now) effect=true end
    end
    for _,list in ipairs({keys,keys.auto,keys.burn,keys.buffs}) do
        for _,p in ipairs(list.pins) do
            if p~=source and not p.kind and stepLine(p,false)==cmd then
                startTimer(state,p,p.id,now)
                if p.disc and not effect then
                    Auto.record(state,p,p.id,now)
                    effect=true
                end
            end
        end
    end
end
function M.addStep(draft,entry,who)
    draft.steps=draft.steps or {}
    if #draft.steps>=M.MAX_STEPS then return nil,'A sequence can have '..M.MAX_STEPS..' steps.' end
    if type(entry)~='table' or not entry.id or not entry.name then return nil,'Choose a spell, discipline or AA first.' end
    if not M.recipient(who) then return nil,'Choose a class or enter a bot name.' end
    draft.steps[#draft.steps+1]={id=entry.id,name=entry.name,disc=entry.disc,aa=entry.aa==true,
        who={mode=who.mode,class=who.class,name=who.name}}
    return true,'Step '..#draft.steps..' added: '..entry.name..'.'
end
function M.addOrder(draft,command)
    draft.steps=draft.steps or {}
    command=tidy(command)
    if #draft.steps>=M.MAX_STEPS then return nil,'A sequence can have '..M.MAX_STEPS..' steps.' end
    if #command>180 or not command:match(CUSTOM) then
        return nil,'Enter one ^command using letters, digits, spaces, underscores or hyphens.'
    end
    draft.steps[#draft.steps+1]={command=command}
    return true,'Step '..#draft.steps..' added.'
end
function M.copySteps(steps)
    local out={}
    for i,st in ipairs(steps or {}) do
        local c={}
        for k,v in pairs(st) do c[k]=type(v)=='table' and {mode=v.mode,class=v.class,name=v.name} or v end
        out[i]=c
    end
    return out
end

-- Use the same builder for the preview, the saved button and actual dispatch.
-- check=false skips spell verification, which the button bar uses every frame.
function M.preview(p,check)
    if p.kind=='sequence' then
        local steps=p.steps
        if type(steps)~='table' or #steps<1 then return nil,'Add at least one step.' end
        if #steps>M.MAX_STEPS then return nil,'A sequence can have '..M.MAX_STEPS..' steps.' end
        local gap=tonumber(p.gap) or 0.5
        if gap<0.1 or gap>30 then return nil,'Choose a gap from 0.1 to 30 seconds.' end
        local lines={}
        for i,step in ipairs(steps) do
            local line=stepLine(step,check~=false)
            if not line then return nil,('Step %d is invalid, or its spell changed. Check it in Spells.'):format(i) end
            lines[i]=line
        end
        return lines,('Sequence (%d)'):format(#steps),'Sequence'
    end
    if p.kind=='custom' then
        local cmd=p.command
        if type(cmd)~='string' or #cmd>180 or not cmd:match('^%^[a-zA-Z][a-zA-Z0-9_ %-]*$') then
            return nil,'Enter one ^command using letters, digits, spaces, underscores or hyphens.'
        end
        return {tidy(cmd:sub(2))},cmd:match('^%^(%S+)'),'Custom'
    end
    if p.kind~='heals' or type(p.levels)~='table' then return nil,'Invalid preset.' end
    local selector,scope=M.recipient(p.who)
    if not selector then return nil,'Choose a class or enter a bot name.' end
    local lines,short,level={},nil,nil
    for _,h in ipairs(M.heals) do
        local v=p.levels[h.key]
        if v~=nil then
            if type(v)~='number' or v%1~=0 or v<0 or v>100 then return nil,'Choose a percentage from 0 to 100.' end
            lines[#lines+1]=('spellmaxthresholds %s %d %s'):format(h.key,v,selector)
            short=short and 'Heals' or h.short
            if level==nil then level=v elseif level~=v then level=false end
        end
    end
    if not short then return nil,'Select at least one heal type.' end
    return lines,level and (short..' '..level..'%') or 'Heal mix',scope
end
function M.saveButton(keys,draft,slot)
    local lines,title=M.preview(draft)
    if not lines then return nil,title end
    local label=tidy(draft.label)
    if label:find('[%c#]') or #label>32 then return nil,'Use a label of up to 32 characters without #.' end
    local pins=keys.pins
    if slot and (not pins[slot] or not pins[slot].kind) then return nil,'Select the button again.' end
    if not slot and #pins>=18 then return nil,'Remove a button before adding more.' end
    for i,old in ipairs(pins) do
        if i~=slot and old.kind then
            local other=M.preview(old,false)
            if other and table.concat(other,'\n')==table.concat(lines,'\n') then
                return nil,'Already on button '..i..'.'
            end
        end
    end
    local p={kind=draft.kind,name=title,label=label~='' and label or title,autoLabel=label==''}
    if slot then p.cooldown=pins[slot].cooldown end
    if p.kind=='heals' then
        local w=draft.who
        p.who={mode=w.mode,class=w.class,name=w.name}
        if slot and w.mode=='all' then p.forSetup=pins[slot].forSetup end
        p.levels={}
        for _,h in ipairs(M.heals) do p.levels[h.key]=draft.levels[h.key] end
    elseif p.kind=='sequence' then
        p.steps=M.copySteps(draft.steps)
        p.gap=tonumber(draft.gap) or 0.5
    else p.command='^'..lines[1] end
    slot=slot or #pins+1
    pins[slot]=p
    keys.open=true
    return slot,'Saved '..p.label..' on button '..slot..'.'
end
local function notice(state,msg,setup)
    state.keyStatus=msg
    state.keyUntil=mq.gettime()+4000
    state.setupNotice=setup
end
function M.cancel(state)
    local job=state.keyJob
    if job and job.sequence then
        state.keyJob=nil
        notice(state,'Sequence stopped after '..job.sent..' of '..job.total..' steps.')
        return true
    end
end
local function selfTarget()
    local id=tonumber(T.Target.ID()) or 0
    return id>0 and id==tonumber(T.Me.ID())
end

-- Heal thresholds belong to the recipient. Only reuse an all-bot preset,
-- never a custom command or a key that only targets a particular healer.
function M.setupPreset(keys)
    local found
    for _,p in ipairs(keys.pins) do
        if p.kind=='heals' and type(p.who)=='table' and p.who.mode=='all' then
            if keys.manualPreset then
                if p.forSetup then return p end
            elseif found then return nil
            else found=p end
        end
    end
    return found
end
function M.choosePreset(keys,pin)
    keys.manualPreset=true
    for _,p in ipairs(keys.pins) do p.forSetup=p==pin or nil end
end
function M.setupLabel(s)
    return s.keyJob and s.keyJob.setup and 'Stop setup' or 'Healer setup'
end
function M.setupTip(cfg)
    local p=M.setupPreset(cfg.botKeys)
    return 'Between fights, set spawned CLR, DRU and SHM to Assist and stop melee.\n'
        ..'Enable single-target slows for SHM and ENC. Shaman heals come first.\n'
        ..(p and ('Finish with '..(p.label or 'heal preset')..' for all spawned bots.') or 'Skip heal thresholds.')
        ..' Choose a preset in Bots > Orders.'
end
function M.setupStatus(s)
    if s.setupNotice and s.keyStatus and mq.gettime()<s.keyUntil then return s.keyStatus end
end
function M.setup(s,cfg)
    local j=s.keyJob
    if j and j.setup then
        s.keyJob=nil
        notice(s,('Setup stopped after %d/%d orders.'):format(j.sent,j.total),true)
        return
    end
    if j then notice(s,'Finish the current bot order first.',true) return end
    local lines={}
    -- A stance change loads that stance's settings. Apply overrides afterwards.
    for _,class in ipairs({2,6,10}) do lines[#lines+1]='stance 6 byclass '..class end
    for _,class in ipairs({2,6,10}) do lines[#lines+1]='botstopmeleelevel sync byclass '..class end
    -- Assist can hold slows. Release only single-target slows and keep the
    -- shaman behind the default heal and cure priorities (2 through 11).
    for _,class in ipairs({14,10}) do
        local scope=' byclass '..class
        lines[#lines+1]='spellholds slows 0'..scope
        lines[#lines+1]='spellengagedpriority slows '..(class==14 and 2 or 12)..scope
        lines[#lines+1]='spellmaxthresholds slows 100'..scope
    end
    local p=M.setupPreset(cfg.botKeys)
    if p then
        local orders=M.preview(p)
        if not orders then notice(s,'Check your heal preset in Bots > Orders.',true) return end
        for _,cmd in ipairs(orders) do lines[#lines+1]=cmd end
    end
    local now=mq.gettime()
    s.keyJob={setup=true,zone=s.zoneKey,profile=cfg.profile,lines=lines,total=#lines,
        sent=0,gap=300,at=now,expires=now+1800}
    notice(s,'Checking healer setup...',true)
end
local function setupBlocked(s,cfg,now)
    if s.paused or s.deathEvent or s.death or s.recovering then return 'Paused or recovering.' end
    if s.farm and s.farm.phase~='wait' and s.farm.phase~='find' then return 'Boss Farm is busy.' end
    if s.raidJob or s.raidRequest or s.groupJob or s.groupAction or s.botBuffJob or s.botAutoJob
        or s.botBurn or s.transfer or s.lootBusy or s.gear.job or s.gear.request or s.buffWork or s.autoMem
        or s.reloadAfterOrders or require('update').busy then return 'Finish other bot work first.' end
    local last=cfg.monitor.dps and s.meter and s.meter.zone==s.zoneKey and s.meter.last
    if T.Me.Combat() or T.Me.CombatState()=='COMBAT' or (last and now-last<1500)
        or (tonumber(T.SpawnCount('npc xtarhater')()) or 0)>0 then return 'Wait for combat to end.' end
    if selfTarget() then return 'Clear your self-target.' end
end
function M.request(state,cfg,action,who)
    if state.botBuffJob then notice(state,'Restoring your target after a bot buff.') return false end
    local j=state.botAutoJob or state.botBurn
    if j and j.ownsTarget then notice(state,'Wait for the NPC to be retargeted.') return false end
    if state.keyJob then notice(state,'Finish the previous command first.') return false end
    local pin=type(action)=='number' and cfg.botKeys.pins[action] or nil
    if pin then who=pin.who
    elseif action~='auras' and not M.actions[action] then notice(state,'Unknown button.') return false end
    local selector,label=M.recipient(who)
    local lines
    if pin and pin.kind then
        local message
        lines,message=M.preview(pin)
        if not lines then notice(state,message) return false end
        if pin.kind=='heals' and selfTarget() then
            notice(state,'Clear your self-target before changing bot heals.') return false
        end
    elseif not selector then notice(state,'Choose a class or a bot first.') return false end
    local target=tonumber(T.Target.ID()) or 0
    if action=='attack' and (target<=0 or T.Target.Type()~='NPC' or T.Target.Dead()~=false) then
        notice(state,'Target a living NPC first.') return false
    end
    local entries
    if pin and not lines then entries={pin}
    elseif action=='auras' then entries=cfg.botKeys.auras end
    local now=mq.gettime()
    state.keyJob={action=action,pin=pin,entries=entries,lines=lines,selector=selector,label=label,zone=state.zoneKey,
        custom=pin and pin.kind=='custom',heals=pin and pin.kind=='heals',
        sequence=pin and pin.kind=='sequence' or nil,
        steps=pin and pin.kind=='sequence' and M.copySteps(pin.steps) or nil,
        gap=pin and pin.kind=='sequence' and (tonumber(pin.gap) or 0.5)*1000 or 100,
        total=lines and #lines or 1,sent=0,
        target=target,at=now,expires=now+1800,profile=cfg.profile}
    return true
end
local function send(state,cfg,now)
    local job=state.keyJob
    if not job or (not job.setup and now<job.at) then return end
    if not job.zone or job.zone~=state.zoneKey or now>job.expires or not job.profile
        or job.profile~=cfg.profile or Config.identity()~=cfg.profile or T.Me.Dead() or T.Me.Hovering()
        or (tostring(T.Zone.ID())..'/'..tostring(T.Me.Instance()))~=job.zone then
        state.keyJob=nil notice(state,'Command cancelled. Character or zone changed.',job.setup) return
    end
    -- Abort even between steps if combat starts. Never restart automatically.
    if job.setup then
        local reason=setupBlocked(state,cfg,now)
        if reason then
            state.keyJob=nil
            notice(state,('%d/%d sent. %s'):format(job.sent,job.total,reason),true)
            return
        end
        if now<job.at then return end
    end
    if (job.action=='attack' or job.entries or job.custom) and (tonumber(T.Target.ID()) or 0)~=job.target then
        state.keyJob=nil notice(state,'Target changed. Click again.') return
    end
    if job.heals and selfTarget() then
        state.keyJob=nil notice(state,'Stopped heal orders because you targeted yourself.') return
    end
    if job.action=='attack' and (T.Target.Type()~='NPC' or T.Target.Dead()~=false) then
        state.keyJob=nil notice(state,'Attack cancelled. No living NPC.') return
    end
    if not job.lines then
        job.lines={}
        if job.entries then
            for i,e in ipairs(job.entries) do
                local id
                if e.aa then
                    id=type(e.id)=='number' and e.id>0 and e.id%1==0 and e.id or nil
                else id=verify(e) end
                if not id then
                    state.keyJob=nil notice(state,e.aa and 'AA changed or unavailable. Check the button in Spells.' or 'Spell changed or missing. Check the button in Spells.') return
                end
                job.lines[i]=e.aa and ('cast aa '..id..' '..job.selector) or ('cast spellid '..id..' '..job.selector)
            end
        else
            job.lines[1]=M.actions[job.action]..' '..job.selector
            if job.action=='summon' and job.selector=='spawned' then job.lines[1]='summon all' end
        end
    end
    local entry=job.steps and job.steps[job.sent+1] or job.pin
    local wait=Auto.discWait(state,entry,now,not job.sequence)
    if job.waitTarget and ((tonumber(T.Target.ID()) or 0)~=job.waitTarget or T.Target.Dead()) then
        state.keyJob=nil notice(state,'Sequence stopped. Target changed while waiting.') return
    end
    if wait>0 then
        if job.sequence then
            job.waitTarget=tonumber(T.Target.ID()) or 0
            job.at=now+math.min(250,wait)
            job.expires=job.at+1800
        else state.keyJob=nil end
        notice(state,('Discipline active for %ds. %s'):format(math.ceil(wait/1000),job.sequence and 'Waiting.' or 'Retry later.'))
        return
    end
    job.waitTarget=nil
    local cmd=table.remove(job.lines,1)
    if not cmd then state.keyJob=nil notice(state,'Choose an aura first.') return end
    mq.cmd('/say ^'..cmd)
    M.record(state,cfg,cmd,now,entry)
    if job.pin then
        if job.pin.kind then startTimer(state,job.pin,nil,now) end
        job.pin=nil -- one clock even for a multi-line heal preset
    end
    job.sent=job.sent+1
    if job.setup then
        local class=M.short[tonumber(cmd:match('byclass (%d+)$'))]
        local step=cmd:match('^stance ') and 'Assist' or cmd:match('^botstop') and 'Stop melee' or 'Slows'
        local text=class and (class..' '..step) or 'Heal thresholds'
        notice(state,('Setup %d/%d sent. %s'):format(job.sent,job.total,
            #job.lines==0 and 'Check EQ chat.' or text),true)
    else
        notice(state,job.sequence and ('Sent step %d of %d: ^%s'):format(job.sent,job.total,cmd) or 'Sent ^'..cmd)
    end
    if #job.lines==0 then state.keyJob=nil
    else
        job.at=now+(job.setup and cmd:match('^stance ') and 1000 or job.gap)
        job.expires=job.at+1800
    end
end

M.triggerQuickBurn=Auto.quick
M.triggerBurn=Auto.burn
M.cancelBurn=Auto.cancelBurn
M.cancelAuto=Auto.cancel
M.discDuration=Auto.duration

-- Use the current client's spell file as a name index. Check results against
-- the active spell TLO so ranks, levels and IDs follow the server's data.
local catalog,source
local function closeFile()
    if source then source:close() source=nil end
end
function M.reset(state)
    closeFile()
    if catalog and not catalog.ready then catalog=nil end
    AA.reset()
    state.keyJob,state.botSearch,state.keyStatus=nil,nil,nil
    state.setupNotice=nil
    state.keyTimers=setmetatable({},{__mode='k'})
    state.botAutoJob,state.botAutoSeen,state.botAutoSeenZone=nil,nil,nil
    state.botAutoStatus,state.activeDiscs='Off',{}
    state.botBurn,state.botBurnStatus=nil,'Off'
    Buffs.reset(state)
end
local function addResult(q,key)
    local s,name,id=spell(key)
    if not s or q.seen[id] or (type(key)=='number' and key~=id) then return end
    if q.query~='' and not name:lower():find(q.query,1,true) and id~=tonumber(q.query) then return end
    local level
    if q.class or q.cap>0 then
        for i=q.class or 1,q.class or 16 do
            local n=tonumber(s.Level(i)())
            if n and n>0 and n<255 and (not level or n<level) then level=n end
        end
        if not level or (q.cap>0 and level>q.cap) then return end
    end
    local disc=s.IsSkill()==true or name:lower():find('discipline',1,true)~=nil
    if q.kind=='Disc' and not disc or q.kind=='Spell' and disc then return end
    q.seen[id]=true
    q.rows[#q.rows+1]={name=name,id=id,level=level,disc=disc}
end
M.defaultLevel=70
function M.search(state,query,class,cap,kind)
    query=tidy(query)
    state.botSearch={query=query:lower(),text=query,class=class,cap=cap or M.defaultLevel,kind=kind,rows={},seen={},i=1}
end
local function scan(state)
    local q=state.botSearch
    if not q then return end
    if q.done then return end
    if q.kind=='AA' then AA.scan(q) return end
    if not q.started then
        q.started=true
        if q.query=='' and not q.class then q.done='Enter a name or select a class.' return end
        if q.query~='' then
            addResult(q,tonumber(q.text) or q.text)
            if not tonumber(q.text) then addResult(q,q.text..' Discipline') end
        end
        if not catalog then
            local path=T.EverQuest.Path and T.EverQuest.Path()
            if path and path~='' then source=io.open(path..'/spells_us.txt','rb') end
            if not source then q.done='Name index unavailable. Try the full spell or discipline name.' return end
            catalog={}
        end
    end
    -- A finite amount of disk and TLO work per controller pulse.
    if source then
        for i=1,850 do
            local line=source:read('*l')
            if not line then closeFile() catalog.ready=true break end
            local id,name=line:match('^(%d+)%^([^^]+)%^')
            if name then
                local index=tonumber(id)
                catalog[#catalog+1]={id=index,key=name:lower()}
                -- For class browsing skip spells whose class field is 255.
                -- RoF2 spells_us has class levels at zero-based fields 104..119.
                do
                    local pos=1
                    for j=1,104 do
                        local div=line:find('^',pos,true)
                        if not div then pos=nil break end
                        pos=div+1
                    end
                    if pos then
                        local mask,shift=0,1
                        for j=1,16 do
                            local div=line:find('^',pos,true)
                            local level=div and tonumber(line:sub(pos,div-1))
                            if not level then mask=nil break end
                            if level>0 and level<255 then mask=mask+shift end
                            shift=shift*2
                            pos=div+1
                        end
                        catalog[#catalog].mask=mask
                    end
                end
            end
        end
    end
    local budget=45
    while q.i<=#catalog and budget>0 and #q.rows<240 do
        local v=catalog[q.i]
        q.i=q.i+1
        if (q.query=='' and (not v.mask or math.floor(v.mask/2^(q.class-1))%2==1))
            or (q.query~='' and (v.key:find(q.query,1,true) or v.id==tonumber(q.query))) then
            addResult(q,v.id)
            budget=budget-1
        end
    end
    if #q.rows>=240 then q.done='First 240 matches. Narrow your search.'
    elseif catalog.ready and q.i>#catalog then q.done=#q.rows..' matches' end
    if q.done then
        if source then closeFile() catalog=nil end
        table.sort(q.rows,function(a,b)
            if a.level~=b.level then return (a.level or 0)>(b.level or 0) end
            if a.name==b.name then return a.id<b.id end
            return a.name<b.name
        end)
    end
end
function M.tick(state,cfg)
    local ok,err=pcall(send,state,cfg,mq.gettime())
    if not ok then
        notice(state,'Command unavailable. '..tostring(err),state.keyJob and state.keyJob.setup)
        state.keyJob=nil
    end
    if state.botBuffJob then
        Buffs.tick(state,cfg,mq.gettime(),M)
        return
    end
    local autoOK,autoErr=pcall(Auto.tick,state,cfg,mq.gettime(),M)
    if not autoOK then
        Auto.cancel(state)
        state.botAutoStatus='Stopped. '..tostring(autoErr)
    else
        local j=state.botAutoJob or state.botBurn
        if not j or (j.waiting and not j.ownsTarget and not j.cancel) then
            Buffs.tick(state,cfg,mq.gettime(),M)
        end
    end
    if state.botSearch and not state.botSearch.done then
        local success,why=pcall(scan,state)
        if not success then
            closeFile() catalog=nil AA.reset()
            state.botSearch.done='Cannot read client spells. '..tostring(why)
        end
    end
end
return M
