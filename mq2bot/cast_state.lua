-- Bards sing while moving, fighting and looting, so a song in progress must
-- not pause the bot. Every other class is busy for the whole cast.
local mq=require('mq')
local M={}

function M.busy()
    local me=mq.TLO.Me
    if not me.Casting() then return false end
    return me.Class.ShortName()~='BRD'
end

return M
