-- Track manual saves only. No slot writes or automatic load requests.
local newest,stamp,known,seen,watch=0,0,false,{},0
local role,epoch,cmd,last,untilAt,now=-1,-1,nil,"",0,0
function pointStep(t,r,g,why,on,real)
 now=real
 if role~=r or epoch~=g then
  role,epoch,seen,watch,cmd,newest,known=r,g,{},0,nil,0,false
 end
 if r==2 or why==1 then cmd=nil;return end
 if cmd or now>=watch then
  newest,stamp,known=0,0,false
  for i=1,9 do
   local time,ok=observe(i,seen[i]~=nil,seen[i] or 0)
   seen[i]=time
   if time>stamp then newest,stamp,known=i,time,ok end
  end
  watch=now+(known and 500 or 250)
 end
 if cmd then
  cmd=nil
  local rc=known and action(3,newest,stamp) or 7
  last=rc==0 and "Перенесено до сейву" or rc==8 and "Немає вільного місця біля точки збереження" or rc==7 and "Координати сейву змінилися" or "Зараз перенесення недоступне"
  untilAt=now+3500
 end
end
local function draw()
 widget(9,"Телепорт до останнього сейву")
 if role==2 then widget(3,"Групу переносить хост.");return true end
 widget(3,newest==0 and "Сейвів у слотах 1–9 немає." or "Останній сейв   /   Слот "..newest)
 if widget(4,role==1 and "Перенести всіх до останнього сейву" or "До місця останнього збереження",not known or cmd~=nil)then
  cmd={slot=newest,time=stamp}
 end
 if newest>0 and not known then widget(3,"Читаю останній сейв. Якщо файл неповний, перевірю ще раз автоматично.")end
 widget(3,"Телепорт не змінює прогрес. Для завантаження відкрий CoopSave.")
 return true
end
return {draw=draw,reset=function()watch=0 end,toast=function()if now<untilAt then widget(8,last)end end}