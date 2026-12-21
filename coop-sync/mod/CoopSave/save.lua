local open=false
local hot=math.min(123,math.max(112,setting("MenuKey",117)))
local refresh=true
function tick()
 if key(hot) then open=not open; refresh=true end
 local x,y,down,click=pointer(open)
 if not open then return end
 if x==nil then open=false;return end
 if x==false then return end
 local show,k=panel(x,y,down,click,hot,refresh)
 if show==nil then return end
 refresh=false
 if k~=hot then hot=k;setting("MenuKey",0,k) end
 open=show
 if not open then pointer(false) end
end
