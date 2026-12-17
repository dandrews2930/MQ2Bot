-- Only configure the route and queue actions here. No game commands in draw.
local T=require('mq').TLO
local I=require('window_ui')
local D=require('moon_skin')
local Plan=require('boss_plan')
local M={}
local ui
function M.reset()
    ui={zone='',boss='',selected=1,page='Route'}
end
M.reset()
local function same() I.SameLine() end
local function addZone(p,z)
    local i,msg=Plan.addZone(p,z)
    ui.note=msg
    if i then ui.selected,ui.zone,ui.remove=i,'',nil end
end
local function addBoss(entry,name)
    local ok,msg=Plan.addBoss(entry,name)
    ui.note=msg
    if ok then ui.boss='' end
end
local function shift(t,i,d)
    local j=i+d
    if t[j] then t[i],t[j]=t[j],t[i] return j end
    return i
end
local function summary(s,cfg)
    local f=s.farm
    local last=f or s.farmReport or {}
    local count,bosses=0,0
    local plan=f and f.plan or cfg.farm
    for _,z in ipairs(plan.zones) do
        if z.enabled~=false then
            count=count+1
            for _,b in ipairs(z.bosses) do if b.enabled~=false then bosses=bosses+1 end end
        end
    end
    local fields={{'ZONES',count},{'BOSSES',bosses},{'KILLS',last.kills or 0},
        {'LOOTED',last.loot or 0},{'EQUIPPED',last.given or 0},{'SKIPPED',last.skips or 0}}
    if not cfg.ui.classic and require('moon_shell').supported() then
        local x,y,w=D.canvas()
        D.box(x,y,w,55,D.panel,6)
        D.border(x,y,w,55,D.line,6)
        for i,v in ipairs(fields) do
            local a=x+w*(i-1)/6
            if i>1 then D.lineTo(a,y+10,a,y+45,D.line) end
            D.text(a+10,y+15,v[1],D.muted,11,w/6-14)
            D.text(a+10,y+36,v[2],i==5 and D.green or D.gold,19,w/6-14)
        end
        D.finish(x,y,w,55)
    else
        I.TextWrapped('%d zones / %d bosses / %d kills / %d looted / %d equipped / %d zones skipped',
            count,bosses,last.kills or 0,last.loot or 0,last.given or 0,last.skips or 0)
    end
end
local function settings(p)
    I.SeparatorText('Travel')
    p.hub=I.InputText('Hub short name',p.hub)
    p.porter=I.InputText('Porter NPC',p.porter)
    same()
    if I.SmallButton('Use target##porter') then
        if T.Target.Type()=='NPC' then p.porter=T.Target.CleanName() or p.porter end
    end
    p.gate=I.InputText('Gate item',p.gate)
    same()
    if I.SmallButton('Use cursor') then p.gate=T.Cursor.Name() or p.gate end
    I.TextWrapped('MQ2Nav approaches the porter. Each destination uses its short name. Outside players cause a return to the hub and a skip to the next zone.')
    p.repeatRoute=I.Checkbox('Repeat route',p.repeatRoute)
    if p.repeatRoute then p.delay=I.SliderInt('Wait at hub',p.delay,30,3600,'%d sec') end
    I.SeparatorText('Equipment')
    p.give=I.Checkbox('Auto-equip empty raid bot slots',p.give)
    p.noDrop=I.Checkbox('Accept no-drop boss equipment',p.noDrop)
    I.TextWrapped('Only equipment from the engaged boss is collected. Ignore rules still apply. Without auto-equip, all drops stay in your bags. Unmatched gear always stays in bags.')
    I.TextWrapped('Auto-equip sends real items to your own raid bots. MQ2Bot checks compatibility and confirms the empty slot before giving. Stop and inspect any interrupted transfer.')
end
local function route(s,p)
    local here=Plan.zone(T.Zone.ShortName())
    I.SeparatorText('Destination order')
    ui.zone=I.InputTextWithHint('##farmzone','Zone short name',ui.zone)
    same()
    if I.Button('Add zone') then addZone(p,ui.zone) end
    same()
    if I.Button('Add current zone') then addZone(p,here) end
    if #p.zones==0 then
        I.TextWrapped('Add a zone, then choose its bosses. The route visits checked zones in order and skips bosses that are down.')
        return
    end
    ui.selected=math.min(ui.selected,#p.zones)
    local i=ui.selected
    local z=p.zones[i]
    if I.BeginCombo('Destination',('%d / %d    %s'):format(i,#p.zones,z.zone)) then
        for n,e in ipairs(p.zones) do
            local label=('%02d    %s    (%d)%s'):format(n,e.zone,#e.bosses,e.enabled==false and '    Off' or '')
            if I.Selectable(label,n==i) then ui.selected,ui.remove,ui.note=n,nil,nil end
        end
        I.EndCombo()
    end
    same()
    z.enabled=I.Checkbox('Visit zone',z.enabled~=false)
    if I.SmallButton('Earlier') then ui.selected=shift(p.zones,i,-1) end
    same()
    if I.SmallButton('Later') then ui.selected=shift(p.zones,i,1) end
    same()
    if ui.remove==z then
        if I.SmallButton('Confirm remove zone') then table.remove(p.zones,i) ui.remove=nil return end
        same()
        if I.SmallButton('Cancel##zone') then ui.remove=nil end
    elseif I.SmallButton('Remove zone') then ui.remove=z end
    I.SeparatorText('Bosses in '..z.zone)
    ui.boss=I.InputTextWithHint('##farmboss','Exact NPC name or search',ui.boss)
    same()
    if I.Button('Add boss') then addBoss(z,ui.boss) end
    if here==z.zone then
        same()
        if I.Button('Add target') then
            if T.Target.Type()=='NPC' and T.Target.Dead()==false then addBoss(z,T.Target.CleanName())
            else ui.note='Target a live NPC.' end
        end
        same()
        if I.Button('Scan NPCs') then s.farmList={zone=here,rows={},seen={},next=1} end
        local a=s.farmList
        if a and a.zone==here then
            if not a.done then I.TextDisabled('Scanning NPCs...')
            elseif I.BeginCombo('Live NPCs','Select to add  /  '..#a.rows..' names') then
                for _,row in ipairs(a.rows) do
                    if row.name:lower():find(ui.boss:lower(),1,true)
                            and I.Selectable((row.named and '* ' or '')..row.name,false) then addBoss(z,row.name) end
                end
                I.EndCombo()
            end
        end
    else I.TextDisabled('Visit the zone to scan live NPCs or add your target.') end
    local remove,move,delta
    for n,b in ipairs(z.bosses) do
        local id='##boss'..n
        b.enabled=I.Checkbox(id,b.enabled~=false)
        same()
        if I.SmallButton('Up'..id) then move,delta=n,-1 end
        same()
        if I.SmallButton('Down'..id) then move,delta=n,1 end
        same()
        if I.SmallButton('Remove'..id) then remove=n end
        same()
        I.TextWrapped('%d. %s',n,b.name)
    end
    if remove then table.remove(z.bosses,remove) end
    if move then shift(z.bosses,move,delta) end
end

function M.draw(s,cfg)
    local p,f=cfg.farm,s.farm
    summary(s,cfg)
    local enabled,changed=I.Checkbox('Enable boss farming',p.enabled)
    if changed then
        p.enabled=enabled
        if not enabled and f then s.uiCommand='stop' end
    end
    if f then
        same()
        if I.Button(s.paused and 'Resume route' or 'Pause route') then s.uiCommand='pause' end
        same()
        if I.Button('Stop route') then s.uiCommand='stop' end
        local entry=f.plan.zones[f.i]
        I.SeparatorText(('Circuit %d   /   %s'):format(f.lap,f.phase:upper()))
        I.TextWrapped('%s',s.pauseReason or f.note)
        if entry then I.Text('Destination %d / %d   %s    %s',f.i,#f.plan.zones,entry.zone,f.boss or '') end
        if f.request then I.TextWrapped('%s',s.gear.note) end
    else
        same()
        if I.Button('Save route') then s.uiCommand='save' end
        same()
        if I.Button('Check setup') then
            local plan,why=Plan.build(cfg)
            if plan then
                why=Plan.hasGate(plan.gate) and 'Route and gate item verified. Check raid and Nav mesh in game.' or 'Missing gate item - '..plan.gate
            end
            s.farmNote=why
        end
        if p.enabled and not s.engaged then
            same()
            if I.Button('Start route') then s.uiCommand='farmstart' end
        end
        if s.farmNote then I.TextWrapped('%s',s.farmNote) end
        if s.saveNotice then I.TextDisabled('%s',s.saveNotice) end
        if not p.enabled then I.TextDisabled('Disabled. Enable here to unlock Start route. Regular Start runs your normal setup.')
        elseif s.engaged then I.TextWrapped('Stop normal hunting before starting a route.')
        else I.TextWrapped('Uses EQEmu bots and your combat rotation. '..(p.give and 'Auto-equip is ON.' or 'Equipment stays in bags.')) end
        if I.RadioButton('Route',ui.page=='Route') then ui.page='Route' end
        same()
        if I.RadioButton('Travel and gear',ui.page=='Travel') then ui.page='Travel' end
        if ui.page=='Travel' then settings(p) else route(s,p) end
        if ui.note then I.TextWrapped('%s',ui.note) end
    end
    local last=f or s.farmReport
    if last then
        I.SeparatorText('Route history')
        for _,msg in ipairs(last.history) do I.TextWrapped('%s',msg) end
    end
end
return M
