-- Boss loot is accounted for by physical inventory position. Never use a
-- name lookup to pick up gear: the player may already own an identical copy.
local mq=require('mq')
local T=mq.TLO
local Items=require('gear_items')
local Rules=require('loot_rules')
local M={}

local function positions()
    local list={}
    local function put(t,where)
        local id=tonumber(t.ID()) or 0
        list[where]={id=id,unit=t}
    end
    for i=1,tonumber(T.Me.NumBagSlots()) or 10 do
        local slot='pack'..i
        local bag=T.InvSlot(slot).Item
        local n=tonumber(bag.Container()) or 0
        if n>0 then
            for j=1,n do put(bag.Item(j),'in '..slot..' '..j) end
        else put(bag,slot) end
    end
    return list
end

-- A fresh server scan, never a saved raid layout, supplies the candidates.
local function choose(s,f,c)
    local best
    for key,spawn in pairs(f.scanned or {}) do
        local p=s.liveBots.raid[key]
        local b=s.gear.bots[key]
        if p and p.here and p.id==spawn and b and (not p.class or p.class==b.class) then
            for _,slot in ipairs(c.slots) do
                if Items.vacant(c,b,slot) then
                    local row=Items.row(c,b,slot,p.group,'live')
                    row.spawn=spawn
                    if not best or Items.better(row,best) then best=row end
                end
            end
        end
    end
    return best
end

function M.batch(s,f)
    local batch={id=f.id,queue={},lore={}}
    local cfg=f.cfg.loot
    function batch.inspect(item,unit)
        if Rules.action(cfg,item.name)=='Ignore' then return false,'Ignored' end
        if (tonumber(unit.WornSlots()) or 0)<1 then return false,'Not equipment' end
        local c=Items.read(unit)
        if not c or #c.slots==0 or c.id~=item.id or c.name~=item.name then return false,'Unknown slot' end
        if item.noDrop and f.plan.noDrop then
            -- This table is a route-only copy. Never change saved loot rules.
            Rules.set(cfg,item.name,'Keep')
        end
        if not Rules.decide(cfg,item) then return false,'Loot rule' end
        if f.plan.give and item.stack==1 then
            item.beforeSlots={}
            for k,v in pairs(positions()) do item.beforeSlots[k]=v.id end
        end
        return true
    end
    function batch.received(item)
        f.loot=f.loot+1
        if not item.beforeSlots then return end
        local found
        for where,v in pairs(positions()) do
            if v.id==item.id and item.beforeSlots[where]==0 then
                if found then found=nil break end
                found={where=where,item=Items.read(v.unit)}
            end
        end
        local c=found and found.item
        if item.received==1 and c and c.name==item.name and c.id==item.id and c.stack==1 and c.link and c.known then
            batch.queue[#batch.queue+1]=found
        else
            s.addLog('warn','Kept '..item.name..' in bags. Could not verify one new bag slot.')
        end
    end
    return batch
end

local function request(s,f,r,now)
    r.route,r.at=f,now
    s.gear.request,f.request=r,r
end

function M.scan(s,f,now)
    if not f.plan.give or f.scanned then return true end
    if not f.request then
        request(s,f,{mode='raid',scanned={}},now)
    elseif f.request.done then
        if not f.request.ok then return false,f.request.message end
        f.scanned,f.request=f.request.scanned,nil
        return
    elseif now-f.request.at>180000 then return false,'Raid equipment scan timed out.' end
    f.note=s.gear.note
end

function M.distribute(s,f,now)
    if f.request then
        local r=f.request
        if not r.done then
            if now-r.at>20000 then return false,'Equipment verification timed out. Check the cursor.' end
            f.note=s.gear.note
            return
        end
        if not r.ok then return false,r.message end
        if f.batch.lore[r.item.id] then f.batch.revisit=true end
        f.given,f.request=f.given+1,nil
        f.note=r.message
        return
    end
    if f.pickup then
        local nextItem=f.pickup
        local c=Items.cursor()
        if not c and now<nextItem.deadline then return end
        local origin=positions()[nextItem.where]
        if not Items.sameCursor(nextItem.item,c) or not origin or origin.id~=0 then
            return false,'Pickup could not be confirmed. Check the cursor and bags.'
        end
        local b=nextItem.bot
        f.pickup=nil
        request(s,f,{mode='give',name=b.name,spawn=b.spawn,slot=b.number,item=c,old={empty=true}},now)
        f.note='Verifying '..c.name..' for '..b.name
        return
    end
    if (tonumber(T.Cursor.ID()) or 0)>0 then return false,'Cursor occupied. Check your bags.' end
    local entry=table.remove(f.batch.queue,1)
    if not entry then return true end
    local slot=positions()[entry.where]
    if not slot or slot.id~=entry.item.id or not Items.sameCursor(entry.item,Items.read(slot.unit)) then
        return false,'Bag contents changed. Check '..entry.item.name..'.'
    end
    local b=choose(s,f,entry.item)
    if not b then
        s.addLog('info','Kept '..entry.item.name..'. No verified empty slot remains.')
        return
    end
    entry.deadline,entry.bot=now+3000,b
    f.pickup=entry
    f.note='Picking up '..entry.item.name..' for '..b.name
    mq.cmdf('/nomodkey /itemnotify %s leftmouseup',entry.where)
end

return M
