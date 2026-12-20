-- Compact, movable bot hotbar and the full Bots editor.
local mq=require('mq')
local I=require('window_ui')
local D=require('moon_skin')
local Moon=require('moon_shell')
local Panels=require('panels')
local Keys=require('bot_keys')
local BotBuffs=require('bot_buffs')
local Raid=require('raid_tools')
local Data=require('bot_data')
local GearView=require('gear_view')
local M={}
local ui
function M.reset()
    ui={gear={find='',page=1,raid=true,details=true,gains=false},page='Orders',who={mode='all'},cast={mode='class',class=16},query='',kind='Both',cap=Keys.defaultLevel,label='',
        filterClass=16,pageKeys=1,title='',section=1,plan=false,add='',botFilter='',searchPage=1,autoAAName='',autoAAId=0}
end
M.reset()
function M.open(state,cfg,page)
    if not Moon.supported() then return end
    ui.page=page or 'Orders'
    cfg.ui.classic,state.uiOpen=false,true
    Moon.bots()
end
local function save(s) s.uiCommand='save' end
local function label(who)
    if not who then return 'Custom' end
    if who.mode=='one' then return who.name or 'Choose bot' end
    if who.mode=='class' then return Keys.classes[who.class] or 'Choose class' end
    return 'All spawned bots'
end
-- MQ returns the selection state first and the click second.
local function chosen(text,selected)
    local value,pressed=I.Selectable(text,selected)
    return pressed==true or (pressed==nil and value)
end
local function recipients(s,who,id,w)
    I.SetNextItemWidth(w)
    if I.BeginCombo('##recipient_'..id,label(who)) then
        if chosen('All spawned bots',who.mode=='all') then who.mode='all' end
        I.SeparatorText('Class')
        for i,name in ipairs(Keys.classes) do
            if chosen(name,who.mode=='class' and who.class==i) then who.mode,who.class='class',i end
        end
        I.SeparatorText('One bot')
        if id~='bar' and chosen('Enter a name...',false) then who.mode,who.name='one','' end
        for _,b in ipairs(s.botNames) do
            local text=b.name..'  /  '..(Keys.short[b.class] or '?')
            if chosen(text,who.mode=='one' and who.name==b.name) then who.mode,who.name='one',b.name end
        end
        I.EndCombo()
    end
end
local function notify(s)
    if s.keyStatus and mq.gettime()<(s.keyUntil or 0) then return s.keyStatus end
end
local controls={
    {'Attack','attack','Combat',0xf18a84},{'Summon','summon','Bots',0x78c7ff},{'Guard','guard','shield',0x86e3c4,'follow'},
    {'Hold','hold','Pause',0xf6c57e,'release'},{'Burn','burn','AA',0xf0bd70},
    {'Quick Burn','quickburn','AA',0xffa94d},{'Auras','auras','Buffs',0xc5abff},
}
local function timerText(ms)
    if ms<=0 then return 'Ready' end
    local n=math.ceil(ms/1000)
    if n>=3600 then return ('%d:%02d:%02d'):format(math.floor(n/3600),math.floor(n/60)%60,n%60) end
    return ('%d:%02d'):format(math.floor(n/60),n%60)
end
local function orders(s,cfg,width,compact)
    local x,y,w=D.canvas()
    local keys=cfg.botKeys
    local now=mq.gettime()
    w=width or w
    local gap=5
    local step=(w+gap)/#controls
    local _,target=Keys.recipient(ui.who)
    for i,v in ipairs(controls) do
        local bx=x+(i-1)*step
        local id=v[2]
        local tip=v[1]..'  /  '..(id=='burn' and (s.botBurnStatus or 'Run the saved Burn sequence on the current named target')
            or id=='quickburn' and (s.botAutoStatus or 'Run ready Bot Auto actions on their saved targets')
            or (target or 'Select a recipient'))
        if v[5] then tip=tip..'  /  Right-click to clear '..id end
        if id=='auras' then tip=tip..'  /  '..keys.auras[1].name..' + '..keys.auras[2].name end
        if id=='burn' then tip=tip..'  /  Click to start; click again to cancel. Hotkey: /mq2bot burn' end
        if id=='quickburn' then tip=tip..'  /  Run ready actions now with /mq2bot quickburn' end
        local click,hot=D.hit('order_'..id,bx,y,step-gap,47,tip)
        if click and id=='burn' then
            if s.botBurn then Keys.cancelBurn(s,'Burn cancelled by user.')
            else
                local ok,msg=Keys.triggerBurn(s,cfg)
                if not ok then s.keyStatus=msg s.keyUntil=mq.gettime()+4000 end
            end
        elseif click and id=='quickburn' then
            local ok,msg=Keys.triggerQuickBurn(s,cfg)
            if not ok then s.keyStatus=msg s.keyUntil=mq.gettime()+4000 end
        elseif click then Keys.request(s,cfg,id,ui.who)
        elseif hot and v[5] and I.IsItemClicked(1) then Keys.request(s,cfg,v[5],ui.who) end
        D.box(bx,y,step-gap,47,hot and D.hover or D.panel,5)
        D.border(bx,y,step-gap,47,hot and v[4] or D.line,5)
        D.icon(v[3],bx+(step-gap)/2,y+14,17,v[4])
        D.text(bx+2,y+34,v[1],hot and v[4] or D.ink,13,step-gap-4,'center')
    end
    local height=47
    local first=compact and (ui.pageKeys-1)*6+1 or 1
    local last=math.min(#keys.pins,compact and first+5 or 18)
    local columns=compact and 3 or 4
    local cell=(w+gap)/columns
    for i=first,last do
        local pin=keys.pins[i]
        local _,scope=Keys.recipient(pin.who)
        local bx=x+((i-first)%columns)*cell
        local by=y+53+math.floor((i-first)/columns)*46
        local tip
        if pin.kind then
            local lines,msg,target=Keys.preview(pin,false)
            scope=target
            tip=lines and ('^'..table.concat(lines,'\n^')) or msg
        else tip=pin.name..'  /  '..(scope or '?')..'  /  ID '..pin.id end
        local left,total=Keys.cooldown(s,pin,now)
        if left then
            tip=tip..'\nEstimated cooldown  '..timerText(left)..'  /  '..timerText(total)
                ..'\nRight-click to clear the timer. Left-click still sends the order.'
        end
        tip=tip..'\n/mq2bot key '..i
        local click,hot=D.hit('fire_'..i,bx,by,cell-gap,40,tip)
        if click then Keys.request(s,cfg,i)
        elseif hot and left and I.IsItemClicked(1) then Keys.clearTimer(s,pin) left=nil end
        D.box(bx,by,cell-gap,40,hot and D.sel or D.panel,5)
        D.border(bx,by,cell-gap,40,hot and D.gold or D.line,5)
        if pin.kind=='heals' then D.jewel('shield',bx+6,by+7,26,D.green)
        elseif pin.kind=='custom' then D.jewel('Bots',bx+6,by+7,26,D.blue)
        elseif pin.kind=='sequence' then D.jewel('Rotation',bx+6,by+7,26,D.amber)
        else D.jewel(pin.aa and 'AA' or pin.disc and 'Disc' or 'Spell',bx+6,by+7,26,pin.disc and D.amber or 0xc8aaff) end
        D.text(bx+38,by+12,pin.label,D.ink,13,cell-48)
        local room=cell-48
        if left then
            local text=timerText(left)
            local color=left>0 and D.amber or D.green
            D.text(bx+38,by+27,text,color,12,room,'right')
            room=room-D.width(text,12)-5
            D.box(bx+5,by+36,cell-gap-10,2,D.line,1)
            D.box(bx+5,by+36,(cell-gap-10)*(1-left/total),2,color,1)
        end
        D.text(bx+38,by+27,scope or 'Invalid',D.gold,12,room)
        height=by-y+40
    end
    D.finish(x,y,w,height)
end
function M.bar(s,cfg)
    s.raidSeen=mq.gettime()
    local n=D.push(cfg.ui)
    I.PushStyleVar(ImGuiStyleVar.WindowPadding,8,7)
    I.PushStyleVar(ImGuiStyleVar.ItemSpacing,5,5)
    local open,visible=I.Begin('MQ2Bot  /  Orders###MQ2BotOrders',true,ImGuiWindowFlags.AlwaysAutoResize)
    if visible then
        local pages=math.max(1,math.ceil(#cfg.botKeys.pins/6))
        ui.pageKeys=math.min(ui.pageKeys,pages)
        recipients(s,ui.who,'bar',125)
        I.SameLine()
        if I.Button('+ Key') then M.open(s,cfg,'Spells') end
        I.SameLine()
        if I.Button('Raid') then M.open(s,cfg,'Raid') end
        I.SameLine()
        if I.Button('Gear') then M.open(s,cfg,'Upgrades') end
        I.SameLine()
        if I.Button('Edit') then M.open(s,cfg,'Orders') end
        if pages>1 then
            I.SameLine()
            if I.Button(ui.pageKeys..'/'..pages..' >') then ui.pageKeys=ui.pageKeys%pages+1 end
        end
        orders(s,cfg,492,true)
        local x,y=D.canvas()
        local label=Keys.setupLabel(s)
        local clicked,over=D.hit('bar_setup',x+378,y,114,23,Keys.setupTip(cfg))
        if clicked then Keys.setup(s,cfg) end
        D.box(x+378,y,114,23,over and D.hover or D.panel,4)
        D.icon('shield',x+392,y+11,14,D.green)
        D.text(x+404,y+11,label,D.ink,13,84,'center')
        D.text(x,y+11,notify(s) or (#cfg.botKeys.pins==0 and '+ Key adds a spell or disc. Right-click Guard or Hold to clear.'
            or 'Top row uses the selector. Edit opens your saved buttons.'),D.muted,12,372)
        D.finish(x,y,492,23)
    end
    I.End()
    I.PopStyleVar(2)
    D.pop(n)
    cfg.botKeys.open=open
end
local function one(who,id)
    if who.mode=='one' then
        I.SameLine() I.SetNextItemWidth(145)
        who.name=I.InputTextWithHint('##one_'..id,'Bot name',who.name or '')
    end
end
local function editKey(p)
    local who=p and p.who or {mode='all'}
    local h={kind=p and p.kind or 'heals',label=p and not p.autoLabel and p.label or '',
        command=p and p.command or '',who={mode=who.mode,name=who.name,class=who.class},
        original=p,levels={},values={},
        steps=Keys.copySteps(p and p.steps),gapMs=math.floor((tonumber(p and p.gap) or 0.5)*1000+.5)}
    h.gap=h.gapMs/1000
    for _,v in ipairs(Keys.heals) do
        local level=p and p.levels and p.levels[v.key]
        h.values[v.key]=level or 80
        if not p or level then h.levels[v.key]=h.values[v.key] end
    end
    ui.hot,ui.page=h,'Hotkeys'
end
-- The Spells page can add straight to a sequence without leaving the page.
local function sequenceDraft()
    local h=ui.hot
    if h and h.kind=='sequence' then return h end
    local page=ui.page
    editKey()
    ui.hot.kind='sequence'
    ui.page=page
    return ui.hot
end
local function stepText(st)
    if st.command then return st.command end
    return ('%s   %s   /   %s'):format(st.disc and 'Disc' or 'Spell',st.name or '?',label(st.who))
end
local function sequenceEditor(s,cfg,h)
    I.TextWrapped('One button, several orders, sent in this order. Add spells and disciplines from Spells with Add to sequence, copy a saved spell button below, or type an order. Each step keeps its own recipient.')
    I.SetNextItemWidth(260)
    h.gapMs=I.SliderInt('Wait between steps',h.gapMs,100,10000,'%d ms')
    h.gapMs=math.max(100,math.min(10000,h.gapMs))
    h.gap=h.gapMs/1000
    if #h.steps==0 then I.TextDisabled('No steps yet.') end
    local remove,move,delta
    for i,st in ipairs(h.steps) do
        I.PushID('step'..i)
        if I.SmallButton('Up') then move,delta=i,-1 end
        I.SameLine()
        if I.SmallButton('Down') then move,delta=i,1 end
        I.SameLine()
        if I.SmallButton('Remove') then remove=i end
        I.SameLine()
        I.TextWrapped('%d.   %s',i,stepText(st))
        I.PopID()
    end
    if remove then table.remove(h.steps,remove) end
    if move then
        local to=move+delta
        if h.steps[to] then h.steps[move],h.steps[to]=h.steps[to],h.steps[move] end
    end
    I.SetNextItemWidth(300)
    h.order=I.InputTextWithHint('##seq_order','^cast spellid 1234 byclass Berserker',h.order or '')
    I.SameLine()
    if I.SmallButton('Add order') then
        local ok,msg=Keys.addOrder(h,h.order)
        h.note=msg
        if ok then h.order='' end
    end
    local saved={}
    for i,p in ipairs(cfg.botKeys.pins) do
        if not p.kind or p.kind=='custom' then saved[#saved+1]={i=i,p=p} end
    end
    I.SetNextItemWidth(300)
    if I.BeginCombo('##seq_copy','Copy a saved spell or custom button') then
        for _,v in ipairs(saved) do
            local p=v.p
            if I.Selectable(('%d   %s##seqcopy%d'):format(v.i,p.label,v.i),false) then
                local ok,msg
                if p.kind then ok,msg=Keys.addOrder(h,p.command)
                else ok,msg=Keys.addStep(h,p,p.who) end
                h.note=msg
            end
        end
        I.EndCombo()
    end
end
local function hotkeys(s,cfg)
    if not ui.hot then editKey() end
    local h=ui.hot
    local pins=cfg.botKeys.pins
    local slot
    for i,p in ipairs(pins) do if p==h.original then slot=i end end
    if h.original and not slot then editKey() h=ui.hot end
    I.SeparatorText(slot and ('Editing button '..slot) or 'New bot hotkey')
    if I.RadioButton('Heal thresholds',h.kind=='heals') then h.kind,h.note='heals',nil end
    I.SameLine()
    if I.RadioButton('Custom command',h.kind=='custom') then h.kind,h.note='custom',nil end
    I.SameLine()
    if I.RadioButton('Sequence',h.kind=='sequence') then h.kind,h.note='sequence',nil end
    I.SameLine()
    if I.SmallButton('New hotkey') then editKey() return end
    if h.kind=='heals' then
        I.Text('Send to') I.SameLine()
        recipients(s,h.who,'heals',185)
        one(h.who,'heals')
        I.Text('Set selected heals to')
        for _,pct in ipairs({80,60}) do
            I.SameLine()
            if I.SmallButton(pct..'%') then
                for key in pairs(h.levels) do h.levels[key],h.values[key]=pct,pct end
            end
        end
        for _,v in ipairs(Keys.heals) do
            local k=v.key
            local on=I.Checkbox(v.label,h.levels[k]~=nil)
            if on then
                I.SameLine(155) I.SetNextItemWidth(208)
                local value=I.SliderInt('##heal_'..k,h.values[k],0,100,'%d%%')
                h.values[k]=math.max(0,math.min(100,value))
            end
            h.levels[k]=on and h.values[k] or nil
        end
        I.TextWrapped('Set when these bots receive heals. Unchecked types stay unchanged. Clear your self-target before sending. All-bot presets are available in Orders for Healer setup.')
    elseif h.kind=='sequence' then
        sequenceEditor(s,cfg,h)
    else
        I.TextWrapped('Enter one EQEmu bot command starting with ^. Include the recipient in the command if needed. MQ2Bot adds /say for you. Need several orders on one button? Use Sequence.')
        I.SetNextItemWidth(-1)
        h.command=I.InputTextWithHint('##bot_command','^spellmaxthresholds fastheals 80 spawned',h.command)
    end
    local lines,title=Keys.preview(h)
    I.SeparatorText('Command preview')
    if lines then
        for _,line in ipairs(lines) do I.Text('%s','^'..line) end
    else I.TextWrapped('%s',title) end
    I.Text('Button label') I.SameLine() I.SetNextItemWidth(178)
    h.label=I.InputTextWithHint('##preset_label',lines and title or 'Optional',h.label)
    local function commit(at)
        local index,msg=Keys.saveButton(cfg.botKeys,h,at)
        h.note=index and msg or (lines and msg or nil)
        if index then
            h.original=pins[index]
            ui.pageKeys=math.ceil(index/6)
            save(s)
        end
    end
    if slot then
        I.SameLine()
        if I.Button('Save changes') then commit(slot) end
    end
    I.SameLine()
    if I.Button(slot and 'Save as new' or 'Add to bar') then commit() end
    if h.note then I.TextWrapped('%s',h.note) end
    I.TextDisabled('Saving does not send an order. Click the button on the bar to use it.')
    I.SeparatorText('Edit saved commands')
    for i,p in ipairs(pins) do
        if p.kind then
            if I.SmallButton('Edit##preset_'..i) then editKey(p) end
            I.SameLine()
            I.TextWrapped('%d   %s   /   %s',i,p.label,p.command or (p.kind=='sequence' and (#p.steps..' steps') or label(p.who)))
        end
    end
end
local function savedKey(s,p,i)
    if I.SmallButton('Timer') then
        if ui.timer and ui.timer.pin==p then ui.timer=nil
        else
            local ms=Keys.recast(p)
            ui.timer={pin=p,base=ms,seconds=p.cooldown or math.ceil((ms or 0)/1000)}
        end
    end
    I.SameLine()
    local cd=p.cooldown and (p.cooldown==0 and '   /   Timer off' or '   /   '..p.cooldown..'s') or ''
    I.TextWrapped('%d   %s   /   %s   /   %s%s',i,p.label,label(p.who),p.command or p.name,cd)
    local edit=ui.timer
    if not edit or edit.pin~=p then return end
    I.TextWrapped('Cooldown estimate from send time. Client recast %s. Set seconds to 0 to turn it off.',
        edit.base and timerText(edit.base) or 'unavailable')
    I.SetNextItemWidth(125)
    local seconds=I.InputInt('Seconds',edit.seconds)
    edit.seconds=math.max(0,math.min(86400,seconds))
    I.SameLine()
    local manual=I.SmallButton('Save timer')
    I.SameLine()
    if I.SmallButton('Use automatic') or manual then
        Keys.setCooldown(s,p,manual and edit.seconds or nil)
        ui.timer=nil
        save(s)
    end
end
local function healerSetup(s,cfg)
    local keys=cfg.botKeys
    local preset=Keys.setupPreset(keys)
    if I.Button(Keys.setupLabel(s)) then Keys.setup(s,cfg) end
    if I.IsItemHovered() then I.SetTooltip('%s',Keys.setupTip(cfg)) end
    I.SameLine()
    I.Text('Finish with')
    I.SameLine()
    I.SetNextItemWidth(196)
    if I.BeginCombo('##setup_preset',preset and preset.label or 'Skip thresholds') then
        if chosen('Skip thresholds',not preset) then Keys.choosePreset(keys,nil) save(s) end
        for i,p in ipairs(keys.pins) do
            if p.kind=='heals' and p.who and p.who.mode=='all' and chosen(p.label..'##setup_'..i,p==preset) then
                Keys.choosePreset(keys,p) save(s)
            end
        end
        I.EndCombo()
    end
    if preset then I.SameLine() I.TextDisabled('All spawned bots') end
    I.TextWrapped('Between fights, put CLR, DRU and SHM on Assist, stop their melee and enable single-target slows for SHM and ENC. Shaman heals take priority.')
end
local function commandPage(s,cfg)
    local keys=cfg.botKeys
    I.Text('Send orders to')
    I.SameLine()
    recipients(s,ui.who,'orders',186)
    one(ui.who,'orders')
    I.SameLine()
    if I.Button('+ Spell, disc or AA') then ui.page='Spells' end
    I.SameLine()
    if I.Button('+ Hotkey') then editKey() end
    orders(s,cfg,nil,false)
    if I.SmallButton('Clear guard') then Keys.request(s,cfg,'follow',ui.who) end
    I.SameLine()
    if I.SmallButton('Clear hold') then Keys.request(s,cfg,'release',ui.who) end
    I.SameLine()
    I.TextDisabled('%s',notify(s) or 'Attack uses your current NPC target.')
    local running=s.keyJob
    if running and running.sequence then
        if I.SmallButton('Stop running sequence') then Keys.cancel(s) end
        I.SameLine()
        I.TextDisabled('Step %d of %d',running.sent,running.total)
    end
    I.TextWrapped('Manual buttons work even when automatic bot orders are off. The top row uses the recipient above. Saved buttons use their own settings.')
    healerSetup(s,cfg)
    I.SeparatorText('Saved hotkeys')
    if #keys.pins==0 then
        I.TextWrapped('Open Spells and search for Cleaving Rage. Pick Berserker and add it to the bar. You can close the main window while the compact bar stays open.')
    else
        I.TextWrapped('Spell and disc timers use the client recast. Click Timer to override a cooldown or add one to a custom button.')
        for i,p in ipairs(keys.pins) do
            I.PushID(i)
            local changed
            if I.SmallButton('Up') and i>1 then keys.pins[i],keys.pins[i-1]=keys.pins[i-1],p changed=true end
            I.SameLine()
            if I.SmallButton('Down') and i<#keys.pins then keys.pins[i],keys.pins[i+1]=keys.pins[i+1],p changed=true end
            I.SameLine()
            if I.SmallButton('Remove') then table.remove(keys.pins,i) ui.timer=nil changed=true end
            if p.kind then
                I.SameLine()
                if I.SmallButton('Edit##order') then editKey(p) end
            end
            I.SameLine()
            savedKey(s,p,i)
            I.PopID()
            if changed then save(s) break end
        end
        I.TextDisabled('Use /mq2bot key 1 for the first button. Reordering changes these numbers.')
    end
    I.SeparatorText('Auras')
    I.TextWrapped('%s   +   %s',keys.auras[1].name,keys.auras[2].name)
    I.TextDisabled('Select a spell in Spells to replace either aura.')
    if I.Button('Save settings') then save(s) end
end
local function search(s)
    ui.picked,ui.searchPage,ui.note=nil,1,nil
    Keys.search(s,ui.query,ui.filterClass,ui.cap,ui.kind)
end
local function timing(s,p,buff)
    if not ui.timing or ui.timing.pin~=p then return end
    local t=ui.timing
    I.TextWrapped('Automatic cooldown %s.%s',t.recast and timerText(t.recast) or 'unavailable',
        buff and '' or ' Extra waits apply to the same recipients. Set zero for no extra wait.')
    if t.disc>0 then I.TextDisabled('Discipline spacing %ds including a 1s buffer',t.disc/1000) end
    if not buff then
        I.SetNextItemWidth(116)
        local delay,changed=I.InputInt('Wait after (s)',p.waitAfter or 0)
        if changed then p.waitAfter=math.max(0,math.min(3600,delay)) save(s) end
    end
    I.SetNextItemWidth(116)
    local cd,edited=I.InputInt('Cooldown (s)',p.cooldown or math.ceil((t.recast or 0)/1000))
    I.SameLine()
    if I.SmallButton('Use automatic') then Keys.setCooldown(s,p,nil) save(s)
    elseif edited then Keys.setCooldown(s,p,math.max(0,math.min(86400,cd))) save(s) end
    if s.keyTimers[p] then
        I.SameLine()
        if I.SmallButton('Reset timer') then Keys.clearTimer(s,p) end
    end
end

local function buffTarget(s,p)
    local name=p.targetName or ''
    I.SetNextItemWidth(148)
    if I.BeginCombo('##buff_target',p.target=='bot' and (name~='' and name or 'Bot name...') or 'Self') then
        if chosen('Self',p.target=='self') then p.target='self' save(s) end
        if chosen('Enter bot name...',false) then
            p.target,p.targetName='bot',''
            ui.editBuff,ui.timing=p,{pin=p,recast=Keys.recast(p),disc=Keys.discDuration(p)}
            save(s)
        end
        for _,b in ipairs(s.botNames) do
            if chosen(b.name..'  /  '..(Keys.short[b.class] or '?'),p.target=='bot' and name==b.name) then
                p.target,p.targetName='bot',b.name
                save(s)
            end
        end
        I.EndCombo()
    end
end

local function buffEditor(s,p)
    if ui.editBuff~=p then return end
    I.SetNextItemWidth(210)
    local effect,edited=I.InputTextWithHint('Effect on you',p.name,p.effect or p.name)
    if edited then p.effect=effect save(s) end
    local alternate=BotBuffs.auraEffect(p)
    if alternate then I.TextWrapped('Also checks for %s in Buffs and Songs.',alternate) end
    if p.target=='bot' then
        I.SetNextItemWidth(175)
        local name,changed=I.InputTextWithHint('Bot to target','Exact bot name',p.targetName or '')
        if changed then p.targetName=name save(s) end
    end
    timing(s,p,true)
end

local function actionList(s,cfg,list,burn,buff)
    if #list==0 then I.TextWrapped('Use Add actions to pick a spell, discipline or AA.') return end
    local move,to,remove,convert
    local now=mq.gettime()
    for i,p in ipairs(list) do
        I.PushID((buff and 'buff' or burn and 'burn' or 'auto')..i)
        local enabled,changed=I.Checkbox('##active',p.enabled~=false)
        if changed then p.enabled=enabled save(s) end
        I.SameLine()
        if I.SmallButton('Up') then move,to=i,i-1 end
        I.SameLine()
        if I.SmallButton('Down') then move,to=i,i+1 end
        I.SameLine()
        if I.SmallButton('Remove') then remove=i end
        I.SameLine()
        if buff then
            buffTarget(s,p)
        else
            local dest=p.target or (burn and 'npc' or 'self')
            I.SetNextItemWidth(76)
            if I.BeginCombo('##target',dest=='self' and 'Self' or 'NPC') then
                if chosen('Self',dest=='self') then p.target='self' save(s) end
                if chosen('NPC',dest=='npc') then p.target='npc' save(s) end
                I.EndCombo()
            end
        end
        I.SameLine()
        local left=Keys.cooldown(s,p,now)
        if I.SmallButton((buff and 'Edit' or left and timerText(left) or 'Timing')..'###timing') then
            if ui.timing and ui.timing.pin==p then ui.timing,ui.editBuff=nil,nil
            else
                ui.timing={pin=p,recast=Keys.recast(p),disc=Keys.discDuration(p)}
                ui.editBuff=buff and p or nil
            end
        end
        if not burn and not buff then
            I.SameLine()
            if I.SmallButton('To buffs') then convert=p end
        end
        I.SameLine()
        local _,scope=Keys.recipient(p.who)
        local delay=(p.waitAfter or 0)>0 and ('   /   Wait %ds'):format(p.waitAfter) or ''
        if buff then
            I.TextWrapped('%s   /   %s',scope or '?',p.label or p.name)
            local row=s.botBuffRows[p]
            local status=p.enabled==false and 'Disabled' or not cfg.botKeys.buffs.enabled and 'Off'
                or row and row.status or 'Waiting'
            if status=='Cooldown' and left then status=status..' '..timerText(left) end
            I.TextWrapped('%s   /   %s',status,row and row.matched or p.effect or p.name)
            buffEditor(s,p)
            I.Separator()
        else
            I.TextWrapped('%s   /   %s   /   %s%s',scope or '?',p.aa and 'AA' or p.disc and 'Disc' or 'Spell',p.label or p.name,delay)
            timing(s,p)
        end
        I.PopID()
    end
    if convert then
        if s.botAutoJob then ui.buffNote='Finish the current Automatic actions first.'
        else
            local ok,msg=Keys.buffPin(cfg.botKeys,convert,convert.who,convert.label,convert)
            ui.buffNote=msg
            if ok then ui.autoPage,ui.timing='Buffs',nil save(s) end
        end
    elseif remove then
        ui.timing,ui.editBuff,ui.buffNote=nil,nil,nil
        table.remove(list,remove)
        save(s)
    elseif move and list[to] then list[move],list[to]=list[to],list[move] save(s) end
end

local function buffPage(s,cfg,buffs)
    s.raidSeen=mq.gettime()
    local on,changed=I.Checkbox('Enable bot buffs',buffs.enabled)
    if changed then buffs.enabled=on s.botBuffAt=0 save(s) end
    I.SameLine()
    local combat,edited=I.Checkbox('Combat only',buffs.combatOnly)
    if edited then buffs.combatOnly=combat save(s) end
    I.SameLine()
    I.TextDisabled('%s',s.botBuffStatus or 'Off')
    I.TextWrapped('Checks your Buff and Song windows even when hunting is idle. Choose Self or a bot to target. Your previous target is restored after the order.')
    local function shortcut(name,class)
        if I.SmallButton('+ '..name) then
            local ok,msg=Keys.quickBuff(cfg.botKeys,name,class)
            ui.buffNote=msg
            if ok then save(s) end
        end
    end
    shortcut('Cry Havoc',16)
    I.SameLine()
    shortcut("Thief's Eyes",9)
    I.SameLine()
    if I.SmallButton('Browse abilities') then ui.autoPage='Add' end
    if ui.buffNote then I.TextWrapped('%s',ui.buffNote) end
    I.SeparatorText('Maintained buffs')
    I.TextWrapped('The dropdown sets the target. The class or bot beside the ability casts it. Use Edit if the effect has a different name.')
    actionList(s,cfg,buffs.pins,false,true)
end

local function autoPage(s,cfg)
    local auto,burn=cfg.botKeys.auto,cfg.botKeys.burn
    local buffs=cfg.botKeys.buffs
    local page=ui.autoPage or 'Auto'
    if I.RadioButton(('Automatic (%d)###autoList'):format(#auto.pins),page=='Auto') then page='Auto' end
    I.SameLine()
    if I.RadioButton(('Burn (%d)###burnList'):format(#burn.pins),page=='Burn') then page='Burn' end
    I.SameLine()
    if I.RadioButton(('Buffs (%d)###buffList'):format(#buffs.pins),page=='Buffs') then page='Buffs' end
    I.SameLine()
    if I.RadioButton('Add actions',page=='Add') then page='Add' end
    ui.autoPage,s.botActionPage=page,page
    if page=='Add' then s.raidSeen=mq.gettime() return true end
    if page=='Buffs' then buffPage(s,cfg,buffs) return end
    if page=='Auto' then
        local on,changed=I.Checkbox('Enable Bot Auto',auto.enabled)
        if changed then auto.enabled=on save(s) end
        I.SameLine()
        if I.SmallButton('Save Bot Auto') then save(s) end
        I.SameLine()
        if s.botAutoJob then
            if I.SmallButton('Cancel actions') then Keys.cancelAuto(s) end
        elseif I.SmallButton('Quick Burn') then Keys.triggerQuickBurn(s,cfg) end
        I.TextWrapped('%s',s.botAutoStatus or 'Off')
        if ui.buffNote then I.TextWrapped('%s',ui.buffNote) end
        I.TextWrapped('Once per NPC in combat, even when hunting is stopped. Quick Burn checks the list again. Both skip actions on cooldown.')
    else
        local named,edited=I.Checkbox('Require named target',burn.requireNamed~=false)
        if edited then burn.requireNamed=named save(s) end
        I.SameLine()
        if s.botBurn then
            if I.Button('Cancel Burn') then Keys.cancelBurn(s) end
        elseif I.Button('Trigger Burn') then Keys.triggerBurn(s,cfg) end
        I.TextWrapped('%s',s.botBurnStatus or 'Off')
        I.TextWrapped('Trigger manually with Burn or /mq2bot burn. Other classes can act while one finishes a discipline.')
    end
    I.TextWrapped('Self targets your character. NPC uses the original enemy. Click Timing or the countdown to change cooldowns and waits.')
    I.Separator()
    actionList(s,cfg,page=='Auto' and auto.pins or burn.pins,page=='Burn')
end

local function spellPage(s,cfg,autoMode)
    if autoMode and not autoPage(s,cfg) then return end
    if not autoMode then I.TextWrapped('Choose a class and ability type. Leave the name blank to browse.') end
    I.SetNextItemWidth(209)
    local changed
    ui.query,changed=I.InputTextWithHint('##spell_search',ui.kind=='AA' and 'Filter activated AAs (optional)' or 'Spell or discipline name',ui.query)
    if changed then ui.due=mq.gettime()+350 end
    I.SameLine()
    I.SetNextItemWidth(137)
    if I.BeginCombo('##ability_class',Keys.classes[ui.filterClass] or 'Any class') then
        if chosen('Any class',not ui.filterClass) then
            ui.filterClass=nil ui.due=0
            if ui.cast.mode~='one' then ui.cast={mode='all'} end
        end
        for i,name in ipairs(Keys.classes) do
            if chosen(name,ui.filterClass==i) then
                ui.filterClass,ui.due=i,0
                if ui.cast.mode~='one' then ui.cast={mode='class',class=i} end
            end
        end
        I.EndCombo()
    end
    I.SameLine()
    I.SetNextItemWidth(83)
    if I.BeginCombo('##ability_kind',ui.kind) then
        for _,v in ipairs({'Both','Spell','Disc','AA'}) do
            if chosen(v,ui.kind==v) then
                if v=='AA' or ui.kind=='AA' then ui.query='' end
                ui.kind,ui.due=v,0
            end
        end
        I.EndCombo()
    end
    I.SameLine()
    if I.Button('Search') then ui.due=0 end
    I.SetNextItemWidth(112)
    ui.cap,changed=I.InputInt('Max level (0 for all)',ui.cap)
    ui.cap=math.max(0,math.min(254,ui.cap))
    if changed then ui.due=0 end
    I.SameLine()
    if I.SmallButton('Browse AAs') then ui.kind,ui.query,ui.due='AA','',0 end
    I.SameLine()
    if I.SmallButton('Find Cleaving Rage') then
        ui.query,ui.filterClass,ui.kind,ui.due='Cleaving Rage',16,'Both',0
        if ui.cast.mode~='one' then ui.cast={mode='class',class=16} end
    end
    if ui.due and mq.gettime()>=ui.due then search(s) ui.due=nil end
    if ui.due then return end
    local q=s.botSearch
    if not q then return end
    if q.kind=='AA' then
        I.SeparatorText('Activated AAs')
        I.TextDisabled('%s',q.done or q.status or 'Reading client data...')
        I.SetNextItemWidth(-1)
        local current=ui.picked
        if I.BeginCombo('##aa_picker',current and current.name or 'Choose an activated AA') then
            for _,e in ipairs(q.rows) do
                local text=('%s   /   Lv %s   /   ID %d##aa%d'):format(e.name,e.level or '?',e.id,e.id)
                if chosen(text,ui.picked==e) then ui.picked,ui.note,ui.label=e,nil,'' end
            end
            if #q.rows==0 then I.TextDisabled('Try Any class, a different level cap or a shorter filter.') end
            I.EndCombo()
        end
        I.TextWrapped('Uses EQEmu class and level data. Your server decides which abilities each bot has learned.')
        if I.CollapsingHeader('Server-specific AA by ID') then
            I.SetNextItemWidth(184)
            ui.autoAAName=I.InputTextWithHint('##auto_aa_name','AA name',ui.autoAAName)
            I.SameLine()
            I.SetNextItemWidth(120)
            ui.autoAAId=math.max(0,(I.InputInt('AA ID##auto',ui.autoAAId)))
            I.SameLine()
            if I.SmallButton('Select ID') and ui.autoAAId>0 and ui.autoAAName:find('%a') then
                ui.picked,ui.note,ui.label={aa=true,id=ui.autoAAId,name=ui.autoAAName},nil,''
            end
        end
    else
        I.SeparatorText('Client matches')
        local count=math.max(1,math.ceil(#q.rows/5))
        if I.SmallButton('<##results') then ui.searchPage=math.max(1,ui.searchPage-1) end
        I.SameLine()
        if I.SmallButton('>##results') then ui.searchPage=math.min(count,ui.searchPage+1) end
        I.SameLine()
        I.TextDisabled('%d / %d   %s',ui.searchPage,count,q.done or 'Scanning...')
        for i=(ui.searchPage-1)*5+1,math.min(ui.searchPage*5,#q.rows) do
            local e=q.rows[i]
            local row=('%s   %s   %s    /    ID %d'):format(e.disc and 'Disc' or 'Spell',e.level and 'Lv '..e.level or '',e.name,e.id)
            if chosen(row..'##ability'..e.id,ui.picked==e) then ui.picked,ui.note,ui.label=e,nil,'' end
        end
    end
    local e=ui.picked
    if not e then I.TextDisabled('Select a result to make a button.') return end
    I.SeparatorText(autoMode and 'New automatic action' or 'New hotkey')
    I.Text('Send to') I.SameLine()
    recipients(s,ui.cast,'cast',183)
    one(ui.cast,'cast')
    if autoMode then
        I.SameLine()
        I.SetNextItemWidth(122)
        local choice=ui.newTarget
        if I.BeginCombo('Target',choice or 'List default') then
            if chosen('List default',not choice) then ui.newTarget=nil end
            if chosen('Self',choice=='Self') then ui.newTarget='Self' end
            if chosen('NPC',choice=='NPC') then ui.newTarget='NPC' end
            I.EndCombo()
        end
        I.TextWrapped('Defaults to Self for Automatic and NPC for Burn. Buffs start on Self. Choose a different target in Buffs.')
    end
    I.SetNextItemWidth(224)
    ui.label=I.InputTextWithHint('##button_label',e.name,ui.label)
    I.SameLine()
    if autoMode and I.Button('Add to Bot Auto') then
        local ok,msg=Keys.autoPin(cfg.botKeys.auto,e,ui.cast,ui.label,cfg.botKeys.buffs)
        ui.note=msg
        if ok then
            local list=cfg.botKeys.auto.pins
            list[#list].target=(ui.newTarget or 'Self'):lower()
            save(s)
        end
    elseif not autoMode and I.Button('Add to bar') then
        local ok,msg=Keys.pin(cfg.botKeys,e,ui.cast,ui.label)
        ui.note=msg
        if ok then ui.pageKeys=math.ceil(#cfg.botKeys.pins/6) save(s) end
    end
    if autoMode then
        I.SameLine()
        if I.Button('Add to Burn') then
            local ok,msg=Keys.burnPin(cfg.botKeys.burn,e,ui.cast,ui.label)
            ui.note=msg
            if ok then
                local list=cfg.botKeys.burn.pins
                list[#list].target=(ui.newTarget or 'NPC'):lower()
                save(s)
            end
        end
    end
    if autoMode then
        if I.Button('Add to Buffs') then
            local ok,msg=Keys.buffPin(cfg.botKeys,e,ui.cast,ui.label)
            ui.note,ui.buffNote=msg,msg
            if ok then save(s) end
        end
    else I.SameLine() end
    if not autoMode and I.Button('Add to sequence') then
        local h=sequenceDraft()
        local ok,msg=Keys.addStep(h,e,ui.cast)
        ui.note=ok and (msg..' Open Hotkeys to name and save the sequence.') or msg
    end
    if not e.aa and not autoMode then
        if I.SmallButton('Set aura 1') then cfg.botKeys.auras[1]={name=e.name,id=e.id} save(s) ui.note='First aura updated.' end
        I.SameLine()
        if I.SmallButton('Set aura 2') then cfg.botKeys.auras[2]={name=e.name,id=e.id} save(s) ui.note='Second aura updated.' end
    end
    local suffix=Keys.recipient(ui.cast)
    I.TextDisabled('%s',suffix and (e.aa and ('^cast aa '..e.id..' '..suffix) or ('^cast spellid '..e.id..' '..suffix)) or 'Enter one bot name.')
    if ui.note then I.TextWrapped('%s',ui.note) end
    I.TextWrapped(autoMode and 'The selected bot checks its own ability and cooldown when it receives the order.'
        or 'Adding a button does not cast. The bot checks its own ability, level and cooldown when it receives the order.')
end

local function names(tbl)
    local a={}
    for k in pairs(tbl) do a[#a+1]=k end
    table.sort(a)
    return a
end
local function loadPlan(s,cfg,title,slots,imported)
    cfg.raid.slots=Data.copy(slots)
    cfg.raid.selected=imported and '' or title
    cfg.raid.maintain=false
    ui.plan,ui.title,ui.pickedBot,ui.carry=true,title,nil,nil
    s.raidNote=imported and 'Review the plan and save a local copy.' or 'Layout loaded. Refill is off.'
end
local function drag(s,raid,i,name)
    if not I.BeginDragDropSource or s.raidJob then return end
    if name and I.BeginDragDropSource() then
        I.SetDragDropPayload('MQ2BOT_RAID_SLOT',i)
        I.Text('%s',name)
        I.EndDragDropSource()
    end
    if I.BeginDragDropTarget() then
        local payload=I.AcceptDragDropPayload('MQ2BOT_RAID_SLOT')
        local from=payload and tonumber(payload.Data)
        if from and raid.slots[from] and from~=i then
            raid.slots[from],raid.slots[i]=raid.slots[i],raid.slots[from]
            ui.carry=nil
            s.raidNote='Plan updated. Save to keep this change.'
        end
        I.EndDragDropTarget()
    end
end
local function grid(s,cfg)
    local x,y,w=D.canvas()
    local live=s.liveBots
    local slots=ui.plan and cfg.raid.slots or live.slots
    local width=math.floor((w-18)/3)
    for k=0,5 do
        local group=(ui.section-1)*6+k+1
        local bx,by=x+(k%3)*(width+9),y+math.floor(k/3)*193
        D.box(bx,by,width,185,D.panel,5)
        D.border(bx,by,width,185,D.line,5)
        D.icon('Bots',bx+17,by+16,14,D.gold)
        D.text(bx+32,by+16,'GROUP '..group,D.gold,13)
        local num=0
        for j=1,6 do
            local i=(group-1)*6+j
            local name=slots[i]
            local key=name and name:lower()
            local row=live.raid[key] or live.party[key]
            local cache=s.botMap[key]
            local c=Keys.short[row and row.class or cache and cache.class] or '--'
            local top=by+30+(j-1)*25
            local label=name and (row and (row.dead and 'Dead' or not row.here and 'Away' or 'Here') or 'Missing') or ''
            local tip=name and (name..'  /  '..c..'  /  '..label..(row and row.group and '  /  Group '..row.group or '')) or 'Empty slot'
            if row and row.here then tip=tip..'  /  HP '..(row.hp or '-')..'  MP '..(row.mana or '-') end
            local clicked,hover=D.hit('seat_'..i,bx+6,top,width-12,24,tip)
            if ui.plan then drag(s,cfg.raid,i,name) end
            if clicked then
                if ui.plan and ui.carry and not s.raidJob then
                    if ui.carry~=i then
                        slots[i],slots[ui.carry]=slots[ui.carry],slots[i]
                        s.raidNote='Plan updated. Save to keep this change.'
                    end
                    ui.carry=nil
                elseif ui.plan and ui.place and not s.raidJob then
                    Data.put(slots,i,ui.place)
                    ui.place=nil
                    s.raidNote='Plan updated. Save to keep this change.'
                elseif name then
                    ui.pickedBot=name
                    if ui.plan then ui.seat=i end
                end
            end
            if hover or (name and ui.pickedBot==name) or ui.carry==i then
                D.box(bx+6,top,width-12,24,hover and D.hover or D.sel,3)
            end
            if name then
                num=num+1
                D.text(bx+11,top+12,c,D.blue,12,34)
                D.text(bx+46,top+12,name,D.ink,13,width-121)
                if row and row.here and row.hp then
                    local left=bx+width-69
                    D.box(left,top+6,57,5,D.line,2)
                    D.box(left,top+6,57*math.max(0,math.min(1,row.hp/100)),5,row.hp<30 and D.red or D.green,2)
                    if row.mana then
                        D.box(left,top+14,57,4,D.line,2)
                        D.box(left,top+14,57*math.max(0,math.min(1,row.mana/100)),4,D.blue,2)
                    end
                else D.text(bx+width-77,top+12,label,label=='Dead' and D.red or D.muted,12,65,'right') end
            else
                D.text(bx+14,top+12,ui.plan and '+  Place bot' or '-',D.muted,12)
            end
        end
        D.text(bx+width-58,by+16,num..' / 6',D.muted,12,45,'right')
    end
    D.finish(x,y,w,380)
end
local function raidPage(s,cfg)
    local raid=cfg.raid
    if I.RadioButton('Live ('..s.liveBots.count..')',not ui.plan) then ui.plan,ui.carry,ui.place=false,nil,nil end
    I.SameLine()
    if I.RadioButton('Plan',ui.plan) then ui.plan=true end
    I.SameLine()
    if I.SmallButton(ui.section==1 and 'Groups 7-12 >' or '< Groups 1-6') then ui.section=3-ui.section end
    I.SameLine() I.SetNextItemWidth(176)
    if I.BeginCombo('##raidlayout',raid.selected~='' and raid.selected or 'Load layout') then
        for _,name in ipairs(names(raid.saved)) do
            if chosen(name,raid.selected==name) then loadPlan(s,cfg,name,raid.saved[name],false) end
        end
        if next(s.importedRaids) then
            I.SeparatorText('From EmuBot')
            for _,name in ipairs(names(s.importedRaids)) do
                if chosen(name..'##emubot',false) then loadPlan(s,cfg,name,s.importedRaids[name],true) end
            end
        end
        I.EndCombo()
    end
    I.SameLine()
    if I.SmallButton('Capture live') then loadPlan(s,cfg,'',s.liveBots.slots,true) end
    if ui.plan then
        I.SetNextItemWidth(150)
        ui.title=I.InputTextWithHint('##layout_name','Layout name',ui.title)
        I.SameLine()
        if I.Button('Save layout') then
            local ok,msg=Raid.save(raid,ui.title)
            s.raidNote=msg
            if ok then save(s) end
        end
        I.SameLine()
        if I.SmallButton('New') then loadPlan(s,cfg,'',{},true) end
        I.SameLine() I.SetNextItemWidth(163)
        if I.BeginCombo('##placeBot',ui.place or 'Place a bot') then
            for _,b in ipairs(s.botNames) do
                if I.Selectable(b.name..'  /  '..(Keys.short[b.class] or '?'),false) then
                    ui.place,ui.carry=b.name,nil
                end
            end
            I.EndCombo()
        end
        I.SameLine()
        if I.SmallButton('Cancel pick') then ui.carry,ui.place=nil,nil end
        if s.raidJob then
            if I.Button('Cancel raid job') then s.raidRequest='cancel' end
        else
            if I.Button('Form raid') then s.raidRequest='form' end
            I.SameLine()
            if I.Button('Fill only') then s.raidRequest='fill' end
            I.SameLine()
            if I.Button('Apply groups') then s.raidRequest='apply' end
        end
        I.SameLine()
        local old=raid.maintain
        raid.maintain=I.Checkbox('Refill saved raid',raid.maintain)
        if old~=raid.maintain then
            s.refillStopped,s.afterRaid=false,nil
            if raid.selected=='' then raid.maintain=false s.raidNote='Save a layout before enabling refill.'
            else save(s) end
        end
    elseif s.raidJob then
        if I.Button('Cancel raid job') then s.raidRequest='cancel' end
    elseif #s.liveBots.extra>0 then
        I.TextWrapped('Ungrouped   %s',table.concat(s.liveBots.extra,', '))
    end
    if s.raidNote then I.TextWrapped('%s',s.raidNote) end
    grid(s,cfg)
    if ui.pickedBot then
        I.Text('%s',ui.pickedBot) I.SameLine()
        if I.SmallButton('Give orders') then ui.who={mode='one',name=ui.pickedBot} ui.page='Orders' end
        I.SameLine()
        if I.SmallButton('Spell key') then
            local bot=s.botMap[ui.pickedBot:lower()]
            ui.cast={mode='one',name=ui.pickedBot}
            ui.filterClass=bot and bot.class or nil
            ui.page,ui.due='Spells',0
        end
        if ui.plan and ui.seat and raid.slots[ui.seat]==ui.pickedBot then
            I.SameLine()
            if I.SmallButton('Move') then ui.carry,ui.place=ui.seat,nil end
            I.SameLine()
            if I.SmallButton('Remove from plan') then
                raid.slots[ui.seat],ui.pickedBot,ui.carry=nil,nil,nil
            end
        end
    end
    if ui.plan then
        if ui.place or ui.carry then I.TextDisabled('Pick a slot for %s.',ui.place or raid.slots[ui.carry] or 'this bot')
        else I.TextDisabled('Drag to swap slots. Use Move to switch pages.') end
        if raid.maintain then
            if s.refillStopped then
                I.TextDisabled('Auto refill stopped.') I.SameLine()
                if I.SmallButton('Resume refill') then s.refillStopped=false end
            elseif s.paused then I.TextDisabled('Auto refill paused.')
            elseif s.raidJob and s.raidJob.auto then I.TextDisabled('Restoring missing raid bots...')
            elseif s.afterRaid and s.afterRaid.unlock then I.TextDisabled('Waiting for an unlocked raid with space to invite.')
            elseif s.afterRaid then I.TextDisabled('Checking missing bots when combat and looting end.')
            else I.TextDisabled('Watching for the end of combat, including manual fights.') end
        end
        I.SetNextItemWidth(182)
        raid.fillDelay=I.SliderInt('Fill delay',Raid.delay(raid),100,1000,'%d ms')
        raid.fillDelay=Raid.delay(raid)
        I.SameLine()
        if I.SmallButton('Save speed') then save(s) end
        I.TextWrapped('Form raid starts unlocked to spawn and invite, then locks briefly for groups. Already locked? Form raid places existing members and keeps your lock. Fill only skips grouping.')
        I.SetNextItemWidth(175)
        ui.add=I.InputTextWithHint('##known_name','Exact bot name',ui.add)
        I.SameLine()
        if I.Button('Add my bot') and Keys.valid(ui.add) and ui.add:lower()~=(mq.TLO.Me.Name() or ''):lower() then
            raid.owned[ui.add:lower()]=ui.add
            ui.place,ui.add=ui.add,''
            save(s)
        end
        I.SameLine()
        if I.SmallButton('Forget name') then raid.owned[ui.add:lower()]=nil save(s) end
    end
end
function M.draw(s,cfg)
    s.raidSeen=mq.gettime()
    for i,page in ipairs({'Orders','Spells','Hotkeys','Raid','Upgrades','Groups'}) do
        if i>1 then I.SameLine() end
        if I.RadioButton(page,ui.page==page) then ui.page=page end
    end
    I.SameLine()
    local old=cfg.botKeys.open
    cfg.botKeys.open=I.Checkbox('Compact bar',cfg.botKeys.open)
    if old~=cfg.botKeys.open then save(s) end
    I.Separator()
    if ui.page=='Orders' then commandPage(s,cfg)
    elseif ui.page=='Hotkeys' then hotkeys(s,cfg)
    elseif ui.page=='Spells' then spellPage(s,cfg)
    elseif ui.page=='Bot Auto' then spellPage(s,cfg,true)
    elseif ui.page=='Groups' then Panels.bots(s,cfg)
    elseif ui.page=='Raid' then raidPage(s,cfg)
    else GearView.draw(s,cfg,ui.gear) end
    if ui.page=='Raid' or (ui.page=='Upgrades' and not s.gear.bagPane) then
        if I.SmallButton('Refresh EmuBot') then s.refreshBots=true end
        I.SameLine() I.TextDisabled('%s',s.cacheNote or 'Reading local roster...')
    end
    if s.saveFailed then I.TextWrapped('%s',s.saveNotice or 'Save failed.') end
end
function M.auto(s,cfg)
    spellPage(s,cfg,true)
end
return M
