script_name("CoopHub")
local root=getWorkingDirectory().."/lib/"
-- Local ASI trial: no CoopChaos native callbacks or Lua rotation.
local ffi=require("ffi")
ffi.cdef[[void* __stdcall GetModuleHandleA(const char* name);]]
ffi.cdef[[int bridgeStep(int ready); unsigned bridgeEvents(void); void bridgeStop(void);]]
local ok,bridge=pcall(ffi.load,root.."ZCoop.dll")
local status={
 [-3]="Очікування списку ефектів",[-2]="Канал 249 зайнятий",[-1]="Несумісний ASI або SA:COOP",
 [0]="Поза лобі",[10]="Хост • увімкни Chaos у F7",[11]="Хост • передаю ефекти",
 [20]="Гість • очікування хоста",[21]="Гість • хаос вимкнений",[22]="Гість • завантаження",[23]="Гість • приймаю ефекти"
}
local last,total=nil,0
local function sync()
 if not ok then return end
 local state=bridge.bridgeStep(isPlayerPlaying(PLAYER_HANDLE) and 1 or 0)
 local n=tonumber(bridge.bridgeEvents())
 if last~=state or n~=total then
  last,total=state,n
  print(("[ZCoop] state=%d events=%d"):format(state,n))
 end
end
function onScriptTerminate(script)
 if ok and script==thisScript() then bridge.bridgeStop() end
end
local function originalChaos()
 local loaded=ffi.C.GetModuleHandleA("ZChaosSA.asi")~=nil
 widget(9,"ZChaosSA / v23.09.11.1")
 widget(3,loaded and "ASI завантажено. Меню ZChaos — F7." or "ZChaosSA.asi не завантажено")
 widget(3,ok and ((status[last] or "...").." / "..total) or "ZCoop.dll не завантажено")
 widget(3,"Num 8 / 2 — вибір, 4 / 6 — зміна, 5 — підтвердити, 0 — назад.")
 return true
end
local startSave=assert(package.loadlib(root.."coopSave.dll","luaopen_coopSave"))()
local point=assert(loadfile(root.."CoopHub/SavePoint.lua"))()
local waypoint=assert(loadfile(root.."CoopHub/Waypoint.lua"))()
local page=math.min(5,math.max(1,setting("HubPage",1)))
local hot=math.min(123,math.max(112,setting("MenuKey",117)))
local visible,refresh=false,true
local function reset()
 refresh=true;point.reset()
end
local function selectPage(p)
 if p~=page then page=p;setting("HubPage",0,p);reset() end
end
local keys,labels,names={},{},{}
local function add(k,n)
 keys[#keys+1]=k;labels[#keys]=n;names[k]=n
end
add(45,"Insert");add(36,"Home");add(35,"End");add(46,"Delete")
add(33,"Page Up");add(34,"Page Down");add(145,"Scroll Lock");add(19,"Pause")
for i=1,12 do add(111+i,"F"..i) end
add(106,"Num *");add(107,"Num +");add(109,"Num -");add(111,"Num /");add(110,"Num .")
for i=13,24 do add(111+i,"F"..i) end
for i=0,9 do add(96+i,"Num "..i) end
for i=65,90 do add(i,string.char(i)) end
for i=48,57 do add(i,string.char(i)) end
add(192,"~")
local master=setting("HubKey",45)
if not names[master] then master=45 end
local shortcuts={}
local mods={"CoopSave"}
for i,n in ipairs(mods)do shortcuts[i]=setting("Shortcut"..n,0)==1 end
local function bindings()return {hot}end
local reloadPending,reloadError=false,nil
local function checkScripts()
 local files={root.."../CoopHub.lua",root.."CoopHub/SavePoint.lua",root.."CoopHub/Waypoint.lua"}
 for _,file in ipairs(files)do
  local chunk,err=loadfile(file)
  if not chunk then
   print("[CoopHub] "..tostring(err))
   return "Перевір файл "..file:match("[^/]+$").." (moonloader.log)"
  end
 end
end
local function settings()
 local w=widget
 if w(4,"Перезавантажити плагіни") then
  reloadPending=true;reloadError=nil
 end
 w(3,reloadError or "Перезапускає Lua-модулі CoopHub. ZChaos перезапускається разом із грою.")
 w(7)
 w(9,"Головне меню")
 local idx=1
 for i,k in ipairs(keys)do if master==k then idx=i end end
 local pick=keys[w(6,"Клавіша CoopHub",idx,labels)]
 if pick~=master and setting("HubKey",0,pick) then master=pick end
 w(7)
 w(9,"Швидкий виклик розділів")
 w(3,"Галочка вмикає лише клавішу. Сам мод працює й без неї.")
 local used={[master]=true}
 for i,k in ipairs(bindings())do
  local n=mods[i]
  local v=w(5,n.."    /    "..(names[k] or tostring(k)).."###shortcut"..i,shortcuts[i])
  if v~=shortcuts[i] and setting("Shortcut"..n,0,v and 1 or 0)then shortcuts[i]=v end
  if shortcuts[i] then
   if used[k] then w(3,"Клавіша зайнята. Використай меню зліва.") end
   used[k]=true
  end
 end
 if w(4,"Вимкнути всі швидкі виклики")then
  for i,n in ipairs(mods)do if setting("Shortcut"..n,0,0)then shortcuts[i]=false end end
 end
end
local function draw()
 local toggle=key(master)
 local direct
 local used={[master]=true}
 for i,k in ipairs(bindings())do
  if shortcuts[i] and not used[k] then
   if key(k)then direct=2 end
   used[k]=true
  end
 end
 if toggle or direct then
  visible=not visible or (direct~=nil and direct~=page)
  if direct then selectPage(direct)end
  reset()
 end

 local x,y,d,c=pointer(visible)
 if visible and x==nil then visible=false;reset()end
 if visible and x then
  local open,p,shortcut=hubBegin(x,y,d,c,page,master)
  if open~=nil then
   if shortcut and shortcut>0 and setting("HubKey",0,shortcut) then master=shortcut end
   selectPage(p)
   if open then
    if page==1 then open=originalChaos()
    elseif page==2 then
     local k
     open,k=panel(x,y,d,c,hot,refresh);refresh=false
     if k and hot~=k then hot=k;setting("MenuKey",0,k) end
    elseif page==3 then open=point.draw() elseif page==5 then waypoint() else settings()end
   end
   hubEnd()
   if not open then visible=false;pointer(false);reset() end
  end
 end
 point.toast()
end
function tick(...)
 if select("#",...)==0 then draw() end
end
function main()
 startSave()
 -- Leave both native render callbacks before MoonLoader destroys the Lua VM.
 while true do
  wait(0)
  sync()
  if reloadPending then
   reloadPending=false
   reloadError=checkScripts()
   if not reloadError then
    visible=false;pointer(false)
    thisScript():reload()
   end
  end
 end
end
