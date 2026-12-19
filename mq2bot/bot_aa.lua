-- Bots may belong to any class. The player can see only a subset of the
-- server's AAs, so join EQEmu group IDs to the client's title strings locally.
local T=require('mq').TLO
local data=require('bot_aa_data')
local M={}
local titles,file,missing

local function live(key)
    if not T.AltAbility then return end
    local ok,id,name,level,reuse=pcall(function()
        local a=T.AltAbility(key)
        if a and a.Passive()==false then
            return tonumber(a.ID()),a.Name(),tonumber(a.MinLevel()),tonumber(a.ReuseTime())
        end
    end)
    if ok and id and id>0 and id%1==0 and type(name)=='string' and name~='' and name~='NULL' then
        return id,name,level,reuse
    end
end

function M.recast(id)
    local row=data[id]
    if row then return row[4]>0 and row[4]*1000 or nil end
    local actual,_,_,sec=live(id)
    if actual==id and sec and sec>0 then return sec*1000 end
end

function M.reset()
    if file then file:close() end
    titles,file,missing=nil,nil,nil
end

-- Only cache the source data. Every change of search text, class or level
-- starts from the entire catalog, even if the first search was very narrow.
local function readNames()
    if not titles then
        titles,missing={},{}
        local dir=T.EverQuest.Path and T.EverQuest.Path()
        if dir and dir~='' then file=io.open(dir..'/dbstr_us.txt','rb') end
    end
    if not file then return true end
    for i=1,2000 do
        local line=file:read('*l')
        if not line then file:close() file=nil return true end
        local sid,name=line:match('^(%d+)%^1%^([^^]+)%^')
        if sid and name~='NULL' and #name<=120 then titles[tonumber(sid)]=name end
    end
end

local function include(q,id,name,level)
    if not name or q.seen[id] then return end
    if q.cap>0 and (not level or level>q.cap) then return end
    if q.query~='' and not name:lower():find(q.query,1,true) and id~=tonumber(q.query) then return end
    q.seen[id]=true
    q.rows[#q.rows+1]={id=id,name=name,level=level,aa=true}
end

function M.scan(q)
    if not readNames() then q.status='Reading AA names from the client...' return end
    if not q.pending then
        q.pending={}
        for id,row in pairs(data) do
            if (not q.class or math.floor(row[2]/2^(q.class-1))%2==1)
                    and (q.cap==0 or row[3]<=q.cap) then
                local name=titles[row[1]] or missing[id]
                if name==nil then q.pending[#q.pending+1]=id
                elseif name then include(q,id,name,row[3]) end
            end
        end
        -- Retain exact searches for server additions outside the PEQ index.
        if q.query~='' then
            local id,name,level=live(tonumber(q.text) or q.text)
            if id and not data[id] then include(q,id,name,level) end
        end
    end
    -- A numeric AltAbility lookup walks the client's AA table. Bound the
    -- work if an older client lacks some titles or the entire string file.
    for i=1,4 do
        local id=table.remove(q.pending)
        if not id then break end
        local actual,name=live(id)
        missing[id]=actual==id and name or false
        if missing[id] then include(q,id,name,data[id][3]) end
    end
    if #q.pending>0 then q.status='Checking missing AA names...' return end
    table.sort(q.rows,function(a,b) return a.name==b.name and a.id<b.id or a.name<b.name end)
    q.done=#q.rows..' activated AAs'
    if not next(titles) and #q.rows==0 then q.done='No matches. Check dbstr_us.txt in your EQ folder.' end
end
return M
