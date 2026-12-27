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
 -- Check count, stride, object field address and removal call. Skip relocated pools.
 if ffi.string(image+0x58DF7,6)~="\x69\xC9\x6C\x02\x00\x00"
    or ffi.string(image+0x58E27,9)~="\xC1\xE6\x05\x81\xC6\xC4\x88\x97\x00"
    or ffi.string(image+0x58E89,6)~="\x50\xE8\xF1\xA3\x10\x00" then return end
 local slots=ffi.cast("uint32_t*",image+0x5788C0)
 local reported=false
 return function()
  for i=0,619 do
   local k=i*8
   if slots[k+1]==1 and slots[k+7]%256~=0 then
    slots[k+1]=0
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
