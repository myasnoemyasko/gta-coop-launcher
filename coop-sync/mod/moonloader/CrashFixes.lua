script_name("CrashFixes")

-- The fire truck driver already has a driving task. If SetupPassenger
-- returned NULL, skip the paired tasks and use the existing SEH epilogue.
-- No new code pages, file edits or Lua callbacks from the engine.
local function bytes(hex)
 return (hex:gsub("%s",""):gsub("..",function(h) return string.char(tonumber(h,16)) end))
end
local addr=0x1568C90
local before=bytes("6A1C E809190BFF 83C404 89442410 85C0 C744241C01000000 740D 6A01 53 56 8BC8 E85B060FFF EB02 33C0")
local after=bytes(
 "85DB 0F84D8000000 ".. -- test ebx,ebx; jz 01568D70
 "6A1C E801190BFF 59 89442410 ".. -- allocate task, discard arg, save result
 "6A01 8F44241C 8BC8 85C0 7409 ".. -- SEH state 1, this=eax, skip ctor if null
 "6A01 53 56 E857060FFF") -- same constructor at 00659310
-- EDI is SetupDriver's result. Preserve the passenger in EBX and leave
-- before allocating any task if the driver is absent (01568C79).
local driver=0x1568C4D
local original=bytes("6A60 8BD8 E84A190BFF 83C404 89442410 85C0 C744241C00000000 740E 6A00 6A00 56 8BC8 E8CB360DFF EB02 33C0")
local guarded=bytes(
 "8BD8 85FF 0F8419010000 ".. -- mov ebx,eax; test edi,edi; jz 01568D70
 "6A60 E842190BFF 59 89442410 ".. -- allocate the original 0x60-byte task
 "6A00 8F44241C 8BC8 85C0 740A ".. -- SEH state 0, skip ctor on null allocation
 "6A00 6A00 56 E8C7360DFF") -- same constructor at 0063C340
local function fire(ffi,image)
 local function match(a,s) return ffi.string(image+(a-0x400000),#s)==s end
 if #before~=41 or #after~=41 or not match(0x41C600,bytes("E90BC61401"))
    or #original~=44 or #guarded~=44
    or not match(0x1568C46,bytes("8BF8E8538E16FF"))
    or not match(0x1568C79,bytes("8B8F7C040000"))
    or not match(0x1568C8B,bytes("E8608E11FF"))
    or not match(0x1568CB9,bytes("8B8F7C040000"))
    or not match(0x1568CFA,bytes("8B8B7C040000"))
    or not match(0x1568D70,bytes("8B4C24145F5E5D5B64890D0000000083C410C3"))
    then return "unsupported layout" end
 local hasDriver,hasPassenger=match(driver,guarded),match(addr,after)
 if hasDriver and hasPassenger then return "already active" end
 if (not hasDriver and not match(driver,original)) or
    (not hasPassenger and not match(addr,before)) then return "different game code, skipped" end
 local memory=require("memory")
 local function install(a,s)
  memory.copy(a,tonumber(ffi.cast("uintptr_t",ffi.cast("const char*",s))),#s,true)
  return match(a,s)
 end
 if not hasPassenger and not install(addr,after) then return "passenger write failed" end
 if not hasDriver and not install(driver,guarded) then return "driver write failed" end
 return "active (driver + passenger)"
end
-- GTA SA 1.0 US: CPickups::Update passed m_pObject == 1 to CWorld::Remove.
-- Do not dereference that value or delete the pickup. A null object is the
-- normal state outside streaming range; the engine can recreate it in range.
-- CPickup::Remove can run between scans. Check the sentinel both before
-- CWorld::Remove and after it reloads the object for virtual deletion.
local function pickup(ffi,image,update)
 local a=0x4556EC
 local old=bytes("85C0 741D 50 E88ADB1000 8B4E04 83C404 85C9 7406 8B01 6A01 FF10")
 local new=bytes("83F801 7615 50 E889DB1000 59 8B4E04 83F901 7606 8B01 6A01 FF10")
 if update then
  a=0x458E85
  old=bytes("85C0 741B 50 E8F1A31000 8B0E 83C404 85C9 7406 8B01 6A01 FF10")
  new=bytes("83F801 7614 50 E8F0A31000 59 8B0E 83F901 7606 8B01 6A01 FF10")
 end
 local p=image+(a-0x400000)
 if update then
  if #old~=#new or ffi.string(p-11,11)~=bytes("8B0622CB85C0884E19741F")
     or ffi.string(p+#old,6)~=bytes("C70600000000") then return "unsupported" end
 else
 if #old~=#new or ffi.string(p-6,6)~=bytes("8B4604 83C408")
    or ffi.string(p+#old,7)~=bytes("C74604 00000000") then return "unsupported" end
 end
 if ffi.string(p,#new)==new then return "already active" end
 if ffi.string(p,#old)~=old then return "different code" end
 require("memory").copy(a,tonumber(ffi.cast("uintptr_t",ffi.cast("const char*",new))),#new,true)
 return ffi.string(p,#new)==new and "active" or "write failed"
end

-- Suppress only DrawAreaName during a restart or a damaged scale instruction.
-- Leave the widescreen plugin's width operand at 58AE4C intact.
local restore
local function area(ffi,image,trace)
 local gate=image+0x18D540
 local tail=bytes("05 E809D5FFFF A0C0ACBA00")
 local function owned()
  return ffi.string(gate-7,7)==bytes("A0F8A3BA00 84C0") and ffi.string(gate+1,#tail)==tail
 end
 if gate[0]~=0x75 or not owned() then return end
 local mem=require("memory")
 local paused=false
 local function pause(on)
  if paused==on or gate[0]~=(paused and 0xEB or 0x75) or not owned() then return end
  local b=on and "\235" or "\117"
  mem.copy(0x58D540,tonumber(ffi.cast("uintptr_t",ffi.cast("const char*",b))),1,true)
  paused=gate[0]==0xEB
 end
 restore=function() pause(false) end
 local timer=ffi.cast("const uint32_t*",image+0x77CB84)
 local player=ffi.cast("const uint32_t*",image+0x76F5F0)
 local last,ped,start,wall,reported
 local stock=bytes("D80D0C958500")
 local left,right=bytes("D944241CD80D"),bytes("D86C241C")
 return function(t)
  local now=timer[0]
  if not last or now<last or now-last>1000 or player[0]~=ped or t-wall>=120 then start=t end
  last,ped,wall=now,player[0],t
  local bad=ffi.string(image+0x18AE50,6)~=stock
    and ffi.string(image+0x18AE46,6)==left and ffi.string(image+0x18AE56,4)==right
  if bad and not reported then
   reported=true
   print("[CrashFixes] area scale changed, skipping zone label "..(ffi.string(image+0x18AE50,6):gsub(".",function(c)return ("%02X"):format(c:byte())end)))
  end
  local was=paused
  pause(bad or (t-start)%4294967296<1500)
  if trace and was~=paused then
   trace("hud",paused and (bad and "scale mismatch" or "restart window") or "resumed")
  end
 end
end
function onScriptTerminate(s)
 if restore and s==thisScript() then restore() end
end

local function bind(ffi)
 if ffi.os~="Windows" or ffi.arch~="x86" then return end
 ffi.cdef[[void* __stdcall GetModuleHandleA(const char* name);]]
 local base=ffi.C.GetModuleHandleA(nil)
 if base~=ffi.cast("void*",0x400000) or (base~=ffi.C.GetModuleHandleA("gta-sa.exe") and base~=ffi.C.GetModuleHandleA("gta_sa.exe"))
    or ffi.C.GetModuleHandleA("coop.asi")==nil then return end
 local exe=base==ffi.C.GetModuleHandleA("gta-sa.exe") and "gta-sa.exe" or "gta_sa.exe"
 local image=ffi.cast("const uint8_t*",base)
 local _,status=pcall(fire,ffi,image)
 print("[CrashFixes] fire crew: "..tostring(status).." / "..exe)
 local _,removal=pcall(pickup,ffi,image)
 print("[CrashFixes] pickup removal: "..tostring(removal))
 -- Check count, stride, object field address and removal call. Skip relocated pools.
 if ffi.string(image+0x58DF7,6)~="\x69\xC9\x6C\x02\x00\x00"
    or ffi.string(image+0x58E27,9)~="\xC1\xE6\x05\x81\xC6\xC4\x88\x97\x00"
    or (ffi.string(image+0x58E89,6)~=bytes("50E8F1A31000") and
        ffi.string(image+0x58E85,11)~=bytes("83F801761450E8F0A31000")) then return end
 local _,update=pcall(pickup,ffi,image,true)
 print("[CrashFixes] pickup update: "..tostring(update))
 local slots=ffi.cast("uint32_t*",image+0x5788C0)
 ffi.cdef[[unsigned long __stdcall GetTickCount(void);]]
 -- MoonLoader timestamps these events. Never follow an object pointer.
 local clock=ffi.cast("const uint32_t*",image+0x77CB84)
 local player=ffi.cast("const uint32_t*",image+0x76F5F0)
 local previous,wall,ped,now,t
 local frame,clears=0,0
 local limits={}
 local function trace(kind,msg)
  local l=limits[kind]
  if not l then l={since=t,count=0,lost=0}; limits[kind]=l end
  if (t-l.since)%4294967296>=5000 then
   if l.lost>0 then msg=msg.." suppressed="..l.lost end
   l.since,l.count,l.lost=t,0,0
  end
  if l.count>=8 then l.lost=l.lost+1; return end
  l.count=l.count+1
  print(("[CrashFixes] trace %s frame=%d game_ms=%d clears=%d %s")
    :format(kind,frame,now,clears,msg))
 end
 local hud=area(ffi,image,trace)
 local reported=false
 local watched=592*8
 local lastObject,lastMeta,lastType
 local function state(x)
  return x==nil and "unknown" or x==0 and "null" or x==1 and "sentinel" or "present"
 end
 return function()
  frame=frame+1
  t,now=ffi.C.GetTickCount(),clock[0]
  local gap=wall and (t-wall)%4294967296 or 0
  local transition=not previous or now<previous or now-previous>1000 or player[0]~=ped or gap>=120
  if transition then
   trace("context",("prev_ms=%s gap_ms=%d player=%s hud_guard=%s"):format(
    tostring(previous),gap,player[0]==0 and "absent" or player[0]==ped and "same" or "changed",hud and "on" or "off"))
  end
  previous,wall,ped=now,t,player[0]
  if hud then hud(t) end
  local obj,meta,typ=slots[watched+1],slots[watched+6],slots[watched+7]%256
  if transition or obj~=lastObject or meta~=lastMeta or typ~=lastType then
   trace("watch",("slot=592 model=%d type=%d ref=%d object=%s->%s"):format(
    meta%65536,typ,math.floor(meta/65536),state(lastObject),state(obj)))
  end
  lastObject,lastMeta,lastType=obj,meta,typ
  for i=0,619 do
   local k=i*8
   if slots[k+1]==1 and slots[k+7]%256~=0 then
    slots[k+1]=0
    clears=clears+1
    trace("clear",("slot=%d model=%d type=%d ref=%d object=1->0"):format(
     i,slots[k+6]%65536,slots[k+7]%256,math.floor(slots[k+6]/65536)))
    if not reported then
     reported=true
     print(("[CrashFixes] cleared invalid object=1, slot=%d model=%d type=%d")
      :format(i,slots[k+6]%65536,slots[k+7]%256))
    end
   end
  end
 end
end

function main()
 local ok,scan=pcall(bind,require("ffi"))
 if not ok or not scan then
  print("[CrashFixes] pickup guard inactive: unsupported game, pool layout or missing SA:COOP")
  return
 end

 while true do
  scan()
  wait(0)
 end
end
