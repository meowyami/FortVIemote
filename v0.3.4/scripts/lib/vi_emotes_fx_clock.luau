-- Timed effect events use the pose plugin's clock, including intro/loop sections.
local M={}
local function finite(n)return type(n)=="number"and n==n and math.abs(n)<1e20 end
function M.root_height(height)
 return finite(height)and height>0 and height<3
end
function M.pixels(distance,fov,height,size)
 if not finite(distance)or distance<.15 or distance>60 or not finite(fov)or fov<=1 or fov>=179 then return nil end
 return math.min(height,size*height/(2*math.tan(math.rad(fov)*.5)*distance))
end
function M.source_sample(emitter,age)
 if age<0 or age>=emitter.lifetime then return nil end
 local samples=emitter.samples;local f=age/emitter.lifetime*(#samples-1)
 local a=math.floor(f)+1;local b=math.min(#samples,a+1);local u=f-math.floor(f);local row={}
 for i=1,9 do row[i]=samples[a][i]*(1-u)+samples[b][i]*u end
 return row
end
function M.reference(msg)
 local r={}
 for _,k in {"elapsed","rate","fps","frames","loop_start"}do
  local n=tonumber(msg[k]);if not finite(n)then return nil end;r[k]=n
 end
 if r.elapsed<0 or r.rate<=0 or r.rate>4 or r.fps<=0 or r.frames<1 or r.frames%1~=0 or r.loop_start<0 or r.loop_start>=r.frames then return nil end
 r.loop=msg.loop=="1"
 return r
end
function M.phase(r,delta,sections)
 local f=math.max(0,(r.elapsed+math.max(0,delta)*r.rate)*r.fps)
 if r.loop and f>=r.frames then f=r.loop_start+(f-r.loop_start)%(r.frames-r.loop_start)
 else f=math.min(f,r.frames-1)end
 local t=f/r.fps;local i=1
 for n,s in sections do if t>=s.time then i=n else break end end
 local s=sections[i]
 return math.clamp(t-s.time,0,s.length),i
end
function M.active(event,time)
 return time>=event.time and time<event.time+event.duration
end
function M.alpha(event,time)
 if not M.active(event,time)then return 0 end
 local age=time-event.time
 local edge=math.min(.12,event.duration*.25)
 return math.clamp(math.min(age/edge,(event.duration-age)/edge),0,1)
end
-- Camera-facing particles scale with world distance, rather than HUD resolution.
function M.project(camera,point,width,height,size)
 local pitch,yaw,roll=math.rad(camera.pitch),math.rad(camera.yaw),math.rad(camera.roll)
 local cy,sy,cp,sp=math.cos(yaw),math.sin(yaw),math.cos(pitch),math.sin(pitch)
 local right={cy,sy,0};local forward={-sy*cp,cy*cp,sp}
 -- up = right cross forward, including the camera's bank.
 local up={sy*sp,-cy*sp,cp}
 local cr,sr=math.cos(roll),math.sin(roll)
 local u,v,z=0,0,0
 for i=1,3 do
  local d=point[i]-camera.position[i]
  u+=d*(right[i]*cr-up[i]*sr);v+=d*(up[i]*cr+right[i]*sr);z+=d*forward[i]
 end
 if z<.15 or z>45 then return nil end
 local focal=height/(2*math.tan(math.rad(camera.fov)*.5))
 local x,y=width*.5+u*focal/z,height*.5-v*focal/z
 local pixels=math.min(height,size*focal/z)
 if x+pixels<0 or x-pixels>width or y+pixels<0 or y-pixels>height then return nil end
 return x,y,pixels
end
return M
