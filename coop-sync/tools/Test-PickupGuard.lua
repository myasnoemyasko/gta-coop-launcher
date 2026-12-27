-- Run in 32-bit LuaJIT. Only the allocated test array is exposed to the guard.
local ffi=require("ffi")
local image=ffi.new("uint8_t[?]",0x5788C0+620*32+32)
local slots=ffi.cast("uint32_t*",image+0x5788C0)
ffi.copy(image+0x58DF7,"\x69\xC9\x6C\x02\x00\x00",6)
ffi.copy(image+0x58E27,"\xC1\xE6\x05\x81\xC6\xC4\x88\x97\x00",9)
ffi.copy(image+0x58E89,"\x50\xE8\xF1\xA3\x10\x00",6)
local proxy=setmetatable({},{__index=ffi})
local coop=true
proxy.C={GetModuleHandleA=function(name)
 if name=="coop.asi" and not coop then return nil end
 return image
end}
function proxy.cast(t,x)
 if t=="void*" and x==0x400000 then return image end
 return ffi.cast(t,x)
end
local hits,skips,removals,updates=0,0,0,0
local env=setmetatable({
 script_name=function()end,
 require=function(name) assert(name=="ffi");return proxy end,
 print=function(s)
  if s=="[CrashFixes] pickup removal: unsupported" then removals=removals+1;return end
  if s=="[CrashFixes] pickup update: unsupported" then updates=updates+1;return end
  if s:find("fire crew:",1,true) then return end; if s:find("inactive") then skips=skips+1 else hits=hits+1 end
 end,
 wait=coroutine.yield
},{__index=_G})
setfenv(assert(loadfile("coop-sync/mod/moonloader/CrashFixes.lua")),env)()
local function run()
 local thread=coroutine.create(env.main)
 local ok,err=coroutine.resume(thread)
 assert(ok,err)
 return thread
end
for _,i in ipairs{0,592,619,620} do
 slots[i*8+1]=1
 slots[i*8+6]=1212
 slots[i*8+7]=8
end
slots[8+1]=1 -- inactive
slots[8+7]=0x100
slots[16+1]=0x23456780 -- normal pointer
slots[16+7]=3
slots[24+1]=2 -- different value
slots[24+7]=8
coop=false
run()
coop=true
image[0x58E2C]=0
run()
assert(skips==2 and hits==0 and slots[592*8+1]==1)
image[0x58E2C]=0xC4
local expected=ffi.new("uint32_t[?]",621*8)
ffi.copy(expected,slots,621*32)
for _,i in ipairs{0,592,619} do expected[i*8+1]=0 end
local thread=run()
assert(ffi.string(expected,621*32)==ffi.string(slots,621*32))
slots[592*8+1]=1
for i=1,200 do assert(coroutine.resume(thread)) end
assert(slots[592*8+1]==0 and hits==1 and removals==2 and updates==1)
assert(ffi.C.GetModuleHandleA(nil)~=nil and ffi.C.GetModuleHandleA('missing-coop-test.asi')==nil)
