-- Logical pixels for the main MQ2Bot window. This wrapper is local to the
-- script: the shared ImGui table, HUD, orders bar and other scripts stay intact.
local I=require('ImGui')
local mq=require('mq')
local M=setmetatable({scale=1,alpha=1},{__index=I})
local floor,min,max=math.floor,math.min,math.max
local sizes,active,drag={},nil,nil
local function clamp(n,lo,hi,default)
    return min(hi,max(lo,tonumber(n) or default))
end
function M.vector(x,y) return ImVec2(x*M.scale,y*M.scale) end
local function logical(x,y) return x/M.scale,(y or 0)/M.scale end
function M.GetCursorScreenPos() return logical(I.GetCursorScreenPos()) end
function M.GetContentRegionAvail() return logical(I.GetContentRegionAvail()) end
if I.GetMousePos then
    function M.GetMousePos() return logical(I.GetMousePos()) end
end
if I.SetCursorScreenPos then
    function M.SetCursorScreenPos(x,y) I.SetCursorScreenPos(x*M.scale,y*M.scale) end
end
function M.PushClipRect(x,y,u,v,intersect)
    I.PushClipRect(x*M.scale,y*M.scale,u*M.scale,v*M.scale,intersect)
end
function M.SameLine(x,...)
    if not x then return I.SameLine() end
    return I.SameLine(x*M.scale,...)
end
function M.SetNextItemWidth(w) I.SetNextItemWidth(w*M.scale) end
function M.PushItemWidth(w) I.PushItemWidth(w*M.scale) end
function M.TableSetupColumn(name,flags,w)
    if w then return I.TableSetupColumn(name,flags,w*M.scale) end
    return I.TableSetupColumn(name,flags)
end
function M.PushStyleVar(k,a,b)
    if b then I.PushStyleVar(k,a*M.scale,b*M.scale)
    else I.PushStyleVar(k,a*M.scale) end
end
function M.reset()
    sizes,drag={},nil
end

-- Apply a size once when switching profiles or changing scale. Subsequent
-- frames leave the window free to resize via the usual corner grip.
function M.prepare(ui,classic)
    local key=classic and 'classicSize' or 'moonSize'
    local now=mq.gettime()
    local scale=I.SetWindowFontScale and clamp(ui.scale,65,125,100)/100 or 1
    local last=sizes[key]
    if not last or last.ui~=ui then
        last={ui=ui,hover=now}
        sizes[key]=last
    end
    if last.scale~=scale or last.reset then
        local prev=not last.reset and ui[key]
        local width=prev and prev.w or (classic and 720 or 1000)
        local height=prev and prev.h or (classic and 720 or 746)
        local force=last.reset or prev or scale~=1 or last.scale
        I.SetNextWindowSize(ImVec2(floor(width*scale+.5),floor(height*scale+.5)),
            force and (ImGuiCond.Always or 1) or ImGuiCond.FirstUseEver)
        last.scale,last.reset=scale,nil
    end
    if I.SetNextWindowSizeConstraints then
        I.SetNextWindowSizeConstraints(ImVec2((classic and 480 or 760)*scale,(classic and 320 or 400)*scale),ImVec2(4096,4096))
    end
    active={ui=ui,key=key,last=last,styles=0}
    M.scale=scale
    local opacity=clamp(ui.opacity,30,100,100)
    if ui.fade and I.IsWindowHovered then
        local fade=clamp((now-last.hover-600)/300,0,1,0)
        opacity=opacity+(min(opacity,clamp(ui.idleOpacity,20,95,65))-opacity)*fade
    end
    M.alpha=floor(opacity+.5)/100
    local function push(k,...)
        if k==nil then return end
        I.PushStyleVar(k,...)
        active.styles=active.styles+1
    end
    if M.alpha<1 and ImGuiStyleVar then push(ImGuiStyleVar.Alpha,M.alpha) end
    if scale~=1 and ImGuiStyleVar then
        push(ImGuiStyleVar.FramePadding,(classic and 4 or 8)*scale,(classic and 3 or 5)*scale)
        push(ImGuiStyleVar.ScrollbarSize,max(9,14*scale))
        push(ImGuiStyleVar.ItemInnerSpacing,4*scale,4*scale)
        push(ImGuiStyleVar.CellPadding,4*scale,2*scale)
        if classic then
            push(ImGuiStyleVar.WindowPadding,8*scale,8*scale)
            push(ImGuiStyleVar.ItemSpacing,8*scale,4*scale)
        end
    end
end
function M.enter(visible)
    if I.SetWindowFontScale then I.SetWindowFontScale(M.scale) end
    if not visible then return end
    if I.GetWindowSize then
        local w,h=I.GetWindowSize()
        if w and h and w>0 and h>0 then
            local prev=active.ui[active.key]
            if not prev or math.abs(prev.w*M.scale-w)>.55 or math.abs(prev.h*M.scale-h)>.55 then
                active.ui[active.key]={w=w/M.scale,h=h/M.scale}
            end
        end
    end
end
function M.leave()
    if I.IsWindowHovered and (I.IsWindowHovered(ImGuiHoveredFlags and ImGuiHoveredFlags.RootAndChildWindows or 3)
            or (I.IsAnyItemActive and I.IsAnyItemActive() and I.IsWindowFocused
                and I.IsWindowFocused(ImGuiFocusedFlags and ImGuiFocusedFlags.RootAndChildWindows or 3))) then
        active.last.hover=mq.gettime()
    end
    I.End()
    if active.styles>0 then I.PopStyleVar(active.styles) end
    active,M.scale,M.alpha=nil,1,1
end

function M.controls(ui)
    if I.SetWindowFontScale then
        M.SetNextItemWidth(196)
        local value,changed=I.SliderInt('Window scale',drag or ui.scale,65,125,'%d%%')
        if changed then drag=clamp(value,65,125,100) end
        if drag and (not I.IsItemActive or not I.IsItemActive()) then ui.scale,drag=drag,nil end
        I.SameLine()
        if I.SmallButton('75%') then ui.scale,drag=75,nil end
        I.SameLine()
        if I.SmallButton('100%') then ui.scale,drag=100,nil end
    end
    M.SetNextItemWidth(196)
    ui.opacity=clamp((I.SliderInt('Window opacity',ui.opacity,30,100,'%d%%')),30,100,100)
    ui.fade=I.Checkbox('Fade when mouse leaves',ui.fade)
    if ui.fade then
        M.SetNextItemWidth(196)
        ui.idleOpacity=clamp((I.SliderInt('Background opacity',ui.idleOpacity,20,95,'%d%%')),20,95,65)
        I.TextWrapped('Hover over the main window to restore its normal opacity.')
    end
    if I.SmallButton('Reset size and opacity') then
        ui.scale,ui.opacity,ui.idleOpacity,ui.fade,drag=100,100,65,false,nil
        if active then active.last.reset=true end
    end
    I.TextDisabled('Drag a corner to resize. Save settings to keep these preferences.')
end
return M
