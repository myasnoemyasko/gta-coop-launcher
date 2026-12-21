local on=setting("GroupWaypoint",1)==1
mapControl(on)
return function()
 local role,note,status=mapControl(on)
 widget(9,"Телепорт за міткою")
 widget(7)
 if role==2 then
  widget(3,"Перенесення до мітки хоста автоматичне. Водії переміщуються разом з авто, пасажири — з водієм.")
 else
  local value=widget(5,"Переносити всіх до моєї мітки",on)
  if value~=on and setting("GroupWaypoint",0,value and 1 or 0) then
    on=value;role,note,status=mapControl(on)
  end
  widget(3,"Закрий CoopHub, відкрий карту, постав червону мітку правою кнопкою миші й повернись у гру.")
  widget(3,"Можна під час місій. Став мітку на суші. Водії переміщуються зі своїми авто, пасажири — з водієм. Телепорт може зірвати місію.")
  if note~="" then widget(9,note)end
 end
 if role~=0 and status~="" then widget(3,status)end
end
