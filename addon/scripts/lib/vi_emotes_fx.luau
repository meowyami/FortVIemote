-- Math glyph trajectories/sizes/colors are baked from their source Niagara VM.
-- HUD billboards remain a compatibility renderer; other emitters are unfinished.
local Clock=require("vi_emotes_fx_clock")
local Catalog=require("vi_emotes_fx_catalog")
local states,draws={},{}
local now,paused=0,false
local camera=nil
local reported_draws={}
local probes={}
local last_probe=-1
-- "play" events arm every effect. Asking the plugin what already runs is only needed after a hot
-- reload or after switching effects back on, so it stops a few seconds later.
local probe_until=6
local projection_x,projection_y=buffer.create(4),buffer.create(4)
local TAG="[VI FX] "
local function call(n,s,...)return pcall(vise.native.call,n,s,...)end
local function handle(hex)
 if type(hex)~="string"or #hex~=32 or hex:find("[^%x]")then return nil end
 return (hex:gsub("..",function(s)return string.char(tonumber(s,16))end))
end
local function valid(ped)return vise.native.handle_valid(ped)end
local function bone(st,name)
 local got,model=call("ENTITY::GET_ENTITY_MODEL","h->u64",st.ped)
 if not got then return nil end
 if model~=st.model then st.model=model;st.bones={};st.root_height=nil end
 local index=st.bones[name]
 if index==nil then
  local ok,n=call("PED::GET_PED_BONE_INDEX","h,u32->i32",st.ped,vise.joaat(name))
  if not ok or type(n)~="number"or n<0 then return nil end
  st.bones[name]=n;index=n
 end
 local ok,x,y,z=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",st.ped,index)
 if ok then return {x,y,z}end
 return nil
end
local function anchor(st,event)
 if event.socket=="lowerarm_twist_01_l"then return bone(st,"SKEL_L_Forearm")end
 if event.socket=="lowerarm_twist_01_r"then return bone(st,"SKEL_R_Forearm")end
 -- Fortnite Root is at the actor's foot plane. The target SKEL_ROOT can be
 -- at the capsule centre; adding a source175cm notify there doubles its
 -- character-height offset. Measure the same actor-to-ground frame used by
 -- root-space props, then retain it as the character moves or jumps.
 if not st.root_height then
  local ok,height=call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND","h->f32",st.ped)
  if not ok or not Clock.root_height(height)then return nil end
  st.root_height=height
 end
 local p=event.offset
 -- source is right-handed (x right, y forward, z up); GTA VI world is z-up with y forward
 -- negated in the offset call above. When a socket has no offset, use the actor itself.
 local good,a,b,c=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",st.ped,-p[2],p[1],p[3]-st.root_height)
 if good then return {a,b,c}end
 local ok2,x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",st.ped,true)
 if ok2 then return {x,y,z+st.root_height}end
 return nil
end
local function sprite(name,point,size,alpha,dx,dy,color)
 table.insert(draws,{name=name,point=point,size=size,alpha=alpha,dx=dx or 0,dy=dy or 0,color=color or {.55,.42,1}})
end
local function math_effect(event,t,point)
 -- The baked values come from the original spawn/update VM and renderer pivots.
 -- Unsupported arm-glow systems stay disabled instead of reusing glyph masks.
 if not event.source_emitters then return end
 for _,emitter in event.source_emitters do
  local row=Clock.source_sample(emitter,t-event.time)
  if not row then continue end
  local peak=math.max(1,row[6],row[7],row[8])
  local color={row[6]/peak,row[7]/peak,row[8]/peak}
  if row[4]<=0 or row[5]<=0 or math.max(unpack(color))<=0 then continue end
  local p={point[1]-row[2]*.01,point[2]+row[1]*.01,point[3]+row[3]*.01}
  local tint=emitter.glow_color
  if tint then
   local rgb={row[6]*tint[1],row[7]*tint[2],row[8]*tint[3]};local maximum=math.max(1,unpack(rgb))
   for i=1,3 do rgb[i]/=maximum end
   sprite(emitter.glyph.."_glow",p,row[4]*.01,row[9]*tint[4],0,0,rgb)
   local glow=draws[#draws];glow.aspect=row[5]/row[4];glow.pivot=emitter.pivot
  end
  sprite(emitter.glyph,p,row[4]*.01,row[9],0,0,color)
  local d=draws[#draws];d.aspect=row[5]/row[4];d.pivot=emitter.pivot
 end
end
local function burst(st,event,t,point)
 -- a short root flash: one soft glow that fades out over the event duration
 local u=math.clamp((t-event.time)/math.max(0.05,event.duration),0,1)
 local size=0.55+0.85*u
 local alpha=(1-u)*(1-u)*0.85
 if alpha<=0.01 then return end
 sprite("glow",point,size,alpha,0,0,{0.85,0.92,1.0})
end
local function fireworks(st,_event,_t,_index)
 -- The generic native burst and invented radial dots were rejected visually.
 -- Restore this only after the actual source mesh/emitter port is implemented.
 if not st.source_pending then
  st.source_pending=true
  vise.log(TAG.."Grand Salute source mesh emitter port pending; fabricated fallback disabled")
 end
end
-- Visual effects on/off. The main script sends {"cmd":"fx","on":"0"|"1"} whenever the
-- player toggles the setting (and once at startup), so this module never reads storage.
local fx_on=true
vise.events.on("vi_emotes:pose",function(msg)
 if type(msg)~="table"then return end
 if msg.cmd=="fx"then
  if not fx_on and msg.on~="0"then probe_until=now+6 end
  fx_on=msg.on~="0"
  if not fx_on then
   table.clear(draws);table.clear(states);table.clear(probes)
  end
 end
end)
vise.events.on("vi_emotes:pose",function(msg)
 if type(msg)~="table"then return end
 if msg.cmd=="fx"then return end -- handled by the fx_on listener above
 if msg.cmd=="stop"then
  table.clear(probes)
  if msg.ped then states[msg.ped]=nil else table.clear(states)end
  table.clear(draws)
 elseif msg.cmd=="play"then
  table.clear(probes)
  if not fx_on then return end
  local ped=handle(msg.ped);if not ped then return end
  local id=if type(msg.clip)=="string"then msg.clip:match("([^/\\]+)$")else nil
  if id then id=id:gsub("%.vian$","")end
  local def=if id then Catalog[id]else nil
  states[msg.ped]=nil
  if not def then return end
  local count=0;for _ in states do count+=1 end
  if count>=8 then return end
  states[msg.ped]={ped=ped,clip=msg.clip,def=def,bones={},requested=-1,start=now}
  vise.log(TAG.."source timeline armed: "..id)
 end
end)
vise.events.on("vi_emotes:pose_status",function(msg)
 if type(msg)~="table"then return end
 if msg.cmd=="paused"then paused=msg.value=="1";return end
 if msg.cmd~="prop_reference"then return end
 local st=states[msg.ped]
 -- A read-only reference probe also discovers an emote already playing when
 -- this script hot reloads. It never replays or changes the body animation.
 if not fx_on then return end
 if not st and type(msg.clip)=="string"and Catalog[msg.clip]and probes[msg.ped..":"..msg.clip]
    and now-probes[msg.ped..":"..msg.clip]<1 then
  local ped=handle(msg.ped)
  if ped then
   st={ped=ped,clip=msg.clip,def=Catalog[msg.clip],bones={},requested=now,start=now}
   states[msg.ped]=st
   vise.log(TAG.."discovered active source timeline: "..msg.clip)
  end
 end
 if not st or st.clip~=msg.clip or tonumber(msg.tag)~=st.def.tag then return end
 local r=Clock.reference(msg);if not r then return end
 if not st.reference then vise.log(TAG.."native clock received: "..st.clip)end
 st.reference=r;st.reference_at=now
end)
vise.on_tick(function(dt)
 table.clear(draws)
 camera=nil
 if paused or not fx_on then return end
 now+=math.clamp(dt,0,.1)
 if now<probe_until and now-last_probe>=.5 then
  last_probe=now
  local ok,ped=call("PLAYER::PLAYER_PED_ID","->h")
  if ok and type(ped)=="string"and #ped==16 and valid(ped)then
   local hex=(ped:gsub(".",function(c)return string.format("%02x",string.byte(c))end))
   if not states[hex]then
    for id,def in Catalog do
     probes[hex..":"..id]=now
     vise.events.emit("vi_emotes:pose",{cmd="prop_reference",ped=hex,clip=id,tag=tostring(def.tag)})
    end
   end
  end
 end
 for hex,st in states do
  if not valid(st.ped)then states[hex]=nil;continue end
  if now-st.requested>=.25 then
   st.requested=now
   vise.events.emit("vi_emotes:pose",{cmd="prop_reference",ped=hex,clip=st.clip,tag=tostring(st.def.tag)})
  end
  if not st.reference or now-st.reference_at>1 then continue end
  local t,section=Clock.phase(st.reference,now-st.reference_at,st.def.sections)
  if st.section~=section or(st.time and t<st.time-.05)then st.pulse=nil;st.visual_pulse=nil;st.bursts=nil end
  st.time,st.section=t,section
  for i,event in st.def.events do
   if not Clock.active(event,t)then continue end
   if event.kind=="fireworks"then fireworks(st,event,t,i)
   else
    local p=anchor(st,event)
    if p then
     if event.kind=="burst"then burst(st,event,t,p)
     else math_effect(event,t,p)end
    end
   end
  end
 end
 if #draws>0 then
  local c,x,y,z=call("CAMERA::GET_FINAL_RENDERED_CAM_COORD","->v3")
  local f,fov=call("CAMERA::GET_FINAL_RENDERED_CAM_FOV","->f32")
  if c and f and fov>1 and fov<179 then
   camera={position={x,y,z},fov=fov}
   for _,d in draws do
    buffer.writef32(projection_x,0,-1);buffer.writef32(projection_y,0,-1)
    local ok,visible=call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD","v3,buf,buf->b",d.point[1],d.point[2],d.point[3],projection_x,projection_y)
    -- the native returns 0/1 (BOOL): accept any truthy value, and keep the
    -- screen point even when the check fails so a glance of a glyph is not dropped
    if ok then
     local sx,sy=buffer.readf32(projection_x,0),buffer.readf32(projection_y,0)
     if sx==sx and sy==sy and math.abs(sx)<4 and math.abs(sy)<4 then
      d.sx,d.sy=sx,sy
      d.distance=math.sqrt((d.point[1]-x)^2+(d.point[2]-y)^2+(d.point[3]-z)^2)
     end
    end
   end
  end
 end
end)
vise.ui.on_hud(function()
 if paused or not fx_on or #draws==0 or not camera then return end
 local ok,w,h=pcall(vise.ui.viewport_size);if not ok or not w or w<=0 or h<=0 then return end
 for _,d in draws do
  local size=if d.distance then Clock.pixels(d.distance,camera.fov,h,d.size)else nil
  if d.sx and size then
   local px,py=d.sx*w,d.sy*h
   local dx,dy=d.dx*size/d.size,d.dy*size/d.size
   local color=d.color
   local pivot=d.pivot or {.5,.5};local height=size*(d.aspect or 1)
   local drawn=vise.ui.draw_image("vi_emotes/fx/"..d.name..".png",px+dx-size*pivot[1],py+dy-height*pivot[2],size,height,color[1],color[2],color[3],d.alpha)
   if drawn and not reported_draws[d.name]then
    reported_draws[d.name]=true
    vise.log(string.format(TAG.."source texture drawn: %s (%.1f px)",d.name,size))
   end
  end
 end
end)
vise.on_unload(function()
 table.clear(states);table.clear(draws)
end)
do
 local n=0
 for _ in pairs(Catalog) do n+=1 end
 vise.log(TAG.."ready: source-timed effects for "..n.." emotes (Advanced Math glyphs, Grand Salute)")
end
