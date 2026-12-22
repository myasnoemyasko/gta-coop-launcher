script_name("CoopPickupGuard")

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
     print(("[CoopPickupGuard] cleared invalid object=1, slot=%d model=%d type=%d")
      :format(i,slots[k+6]%65536,slots[k+7]%256))
    end
   end
  end
 end
end

function main()
 local ok,scan=pcall(bind,require("ffi"))
 if not ok or not scan then
  print("[CoopPickupGuard] inactive: unsupported game, pool layout or missing SA:COOP")
  return
 end
 while true do
  scan()
  wait(0)
 end
end
