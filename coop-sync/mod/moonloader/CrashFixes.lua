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
local function fire(ffi,image)
 local function match(a,s) return ffi.string(image+(a-0x400000),#s)==s end
 if #before~=41 or #after~=41 or not match(0x41C600,bytes("E90BC61401"))
    or not match(0x1568C48,bytes("E8538E16FF6A608BD8"))
    or not match(0x1568C8B,bytes("E8608E11FF"))
    or not match(0x1568CB9,bytes("8B8F7C040000"))
    or not match(0x1568CFA,bytes("8B8B7C040000"))
    or not match(0x1568D70,bytes("8B4C24145F5E5D5B64890D0000000083C410C3"))
    then return "unsupported layout" end
 if match(addr,after) then return "already active" end
 if not match(addr,before) then return "different game code, skipped" end
 local memory=require("memory")
 memory.copy(addr,tonumber(ffi.cast("uintptr_t",ffi.cast("const char*",after))),#after,true)
 if not match(addr,after) then return "write failed" end
 return "active"
end

-- GTA SA 1.0 US: CPickups::Update passed m_pObject == 1 to CWorld::Remove.
-- Do not dereference that value or delete the pickup. A null object is the
-- normal state outside streaming range; the engine can recreate it in range.
local function bind(ffi)
 if ffi.os~="Windows" or ffi.arch~="x86" then return end
 ffi.cdef[[void* __stdcall GetModuleHandleA(const char* name);]]
 local base=ffi.C.GetModuleHandleA(nil)
 if base~=ffi.cast("void*",0x400000) or base~=ffi.C.GetModuleHandleA("gta-sa.exe")
    or ffi.C.GetModuleHandleA("coop.asi")==nil then return end
 local image=ffi.cast("const uint8_t*",base)
 local _,status=pcall(fire,ffi,image)
 print("[CrashFixes] fire crew: "..tostring(status))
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
