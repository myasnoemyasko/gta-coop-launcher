local setting=setting
local state,reply
-- MoonLoader recreates the Lua VM on load. Keep the switch for this GTA
-- process only, independently for the host and for offline play.
local ffi=require("ffi")
ffi.cdef[[
 void __stdcall Sleep(unsigned long);
 unsigned long __stdcall GetCurrentProcessId(void);
 unsigned long __stdcall GetEnvironmentVariableA(const char*,char*,unsigned long);
 int __stdcall SetEnvironmentVariableA(const char*,const char*);
]]
local kernel=ffi.load("kernel32")
local prefix="CoopHubChaos_"..tonumber(kernel.GetCurrentProcessId()).."_"
local function resume(role)
 if role~=1 and role~=0 then return false end
 local buf=ffi.new("char[2]")
 return kernel.GetEnvironmentVariableA(prefix..role,buf,2)==1 and buf[0]==49
end
-- CoopChaos • effect numbers follow https://zolika1351.pages.dev/chaos/gtasa
local function get(k,d,a,b) return math.min(b,math.max(a,setting(k,d))) end
local function save(k,v) setting(k,0,v) end
local hotkey=get('MenuKey',121,1,255)
local duration,interval=get("Duration",0,0,120),get("Interval",30,5,300)
local hud=get("HUD",1,0,1)==1
-- ZChaosSA 23.09.11.1, default seconds; transient delivery handled separately.
local lengths={[879]=120,[880]=30,[865]=120,[866]=60,[819]=30,[820]=60,[821]=30,[822]=60,[823]=60,[824]=60,[825]=60,[826]=30,[827]=60,[828]=60,[829]=60,[830]=60,[831]=60,[832]=30,[833]=60,[834]=60,[835]=60,[836]=60,[837]=30,[838]=60,[839]=60,[840]=60,[841]=30,[842]=60,[843]=60,[844]=60,[845]=60,[846]=60,[847]=30,[848]=60,[849]=30,[850]=60,[851]=60,[852]=60,[853]=60,[854]=30,[855]=60,[856]=60,[857]=30,[858]=60,[859]=60,[860]=60,[861]=30,[862]=60,[863]=60,[864]=60,
[770]=30,[771]=30,[772]=30,[773]=30,[774]=30,[775]=30,[776]=30,[777]=30,[778]=30,[779]=30,[780]=10,[781]=60,[782]=20,[783]=30,[784]=30,[785]=30,[786]=60,[787]=30,[788]=30,[789]=30,[790]=30,[791]=90,[792]=90,[793]=90,[794]=90,[795]=10,[796]=30,[797]=5,[798]=90,[799]=90,[800]=30,[801]=30,[802]=30,[803]=60,[804]=60,[805]=30,[806]=30,[807]=60,[808]=60,[809]=30,[810]=60,[811]=120,[812]=120,[813]=15,[814]=30,[815]=30,[816]=30,[817]=60,[818]=30,
 [762]=480,[763]=120,[764]=240,[765]=240,[766]=120,[767]=120,[768]=30,[769]=240,
 [1]=30.25,[2]=30.25,[3]=10.25,[4]=30.25,[5]=10.25,[6]=30.25,[7]=60.25,
 [8]=60.25,[9]=30.25,[11]=60.25,[13]=10.25,[14]=10.25,[20]=240.25,[23]=30.25,
 [24]=30.25,[25]=30.25,[26]=120.25,[27]=60.25,[28]=60.25,[29]=60,[30]=60,
 [31]=60,[32]=60,[36]=90,[37]=60,[46]=60,[54]=10,[78]=15,
 [96]=90,[101]=10,[158]=120,[168]=60,[176]=60,[177]=60,[178]=120,
 [179]=60,[201]=90,[207]=120,[209]=60,[217]=60,[240]=5,[241]=60,
 [245]=10,[252]=15,[262]=60,[268]=0.2,[306]=4,[347]=60,[349]=20,
 [351]=240,[372]=45,[384]=60,[386]=60,[408]=60,[422]=45,[428]=45,
 [475]=60,[477]=60,[491]=120,[492]=60,[511]=60,[514]=60,[515]=60,
 [519]=480,[520]=60,[522]=60,[524]=60,[537]=60,[538]=120,[543]=120,
 [558]=60,[601]=90,[602]=10,[607]=60,[608]=60,[610]=60,[611]=60,
 [612]=60,[613]=120,[614]=90,
 [615]=30,[616]=30,[617]=30,[618]=10,[619]=60,[620]=10,[621]=60,[622]=30,[623]=5,[624]=30,[625]=30,[626]=30,[627]=30,[628]=30,[629]=30,[630]=30,[631]=60,[632]=30,[633]=30,[634]=30,[635]=60,[636]=60,[637]=60,[638]=30,[639]=30,[640]=60,[641]=30,[642]=30,[643]=30,[644]=30,[645]=60,[646]=120,[647]=240,[648]=120,[649]=30,
 [726]=60,[725]=60,[726]=60,[727]=30,[732]=60,[733]=60,[735]=30,[736]=30,[737]=10,[738]=240,[739]=30,[741]=20,[742]=60,[743]=15,[744]=30,[752]=2,[745]=120,[753]=60,[757]=60,[758]=60,[759]=30,[760]=30,[720]=30,[721]=30,[722]=60,[723]=30,[650]=60,[651]=30,[652]=60,[653]=60,[654]=60,[655]=30,[656]=60,[657]=30,[658]=30,[659]=30,[660]=120,[661]=120,[662]=60,
 [663]=30,[664]=30,[665]=60,[666]=60,[667]=60,[668]=30,[669]=30,[670]=120,[671]=60,[672]=30,[673]=30,
 [674]=120,[675]=60,[676]=45,[677]=30,[678]=20,[679]=30,[680]=30,[681]=30,[682]=90,[683]=5,[684]=15,
 [685]=60,[686]=30,[687]=15,[688]=15,[689]=60,[690]=60,[691]=120,[692]=30,[693]=30,[694]=120,[695]=30,[696]=60,[697]=60,
 [698]=60,[699]=60,[700]=60,[701]=60,[702]=60,[703]=30,[704]=60,[705]=60,[706]=60,[707]=30,[708]=60,[709]=60,[710]=60,[711]=60,[712]=60,[713]=60,[714]=60,[715]=60,[716]=60,[717]=60,[718]=60,[719]=14,
}
local list,defs={},{}
local function group(cat,lines)
 for n,mode,name in lines:gmatch("(%d+)([!%.%*%-]) ([^\r\n]+)") do
   local id=tonumber(n)
   assert(not defs[id],n)
   local e={cat,name,get("Effect"..id,(mode=="-" or mode=="*") and 0 or 1,0,1)==1,mode=="!" or mode=="*",id}
   e[6]=lengths[id] or 30;defs[id]=e;list[#list+1]=e
 end
end
group(1,[[
60! Give Sniper Rifle
61! Give RPG
62! Give Grenade
63! Give Molotov
481! Give Minigun
127! Switch to Unarmed
158. Never Tired
538. Infinite Breath
72* Teleport to Top of LS Tower
151- Teleport to Top of LS Tower but with Godmode
157* Teleport to Airport
159* Teleport to Heaven
379* Teleport to Mt Chilliad
35! Invert Current Velocity
37. One Bullet Mags
52! Give Armor
64! Give Health
65! Give A LOT of health
67! Launch Player
71* Kill Player
116! Jump Forward
118* Give infinite ammo
145! Take Damage
150. Godmode
153! Remove Armor
240. Lift Me Up
250! Stop
268- Standstill
315. Hyper Sprint
347. Unlimited Ammo
491. Super Jump
511. Slow Bleeding
543. No Healing
623. Exit Current Vehicle
624. Explosive Bullets
625. Fire Bullets
626. Gravity Guns
663. Portal Guns
664. Portal Snipers
665. Vehicular Bullets
666. Heavy Weapon Recoil
667. Shoot Through Everything
745. Aim Punch
752. Ignite Player
753. Infinite Weapon Range
757. No Range?
758- No Shooting Allowed
759- One Hit KO
761! Switch to Most Inconvenient Weapon
627! Weapons Pack 1
628! Weapons Pack 2
629! Weapons Pack 3
630! Remove All Weapons
643! Jetpack
644. Walk Off
]])
group(2,[[
113! Burst Car Tyres
367! Pop One Tire
200. Flying Cars
206. Perfect Handling
207. Drive on Water
386. WHEELSONLYPLEASE
492- Traffic Explodes when Hit
38! Spawn Jet
87! Spawn Random Car
149! Spawn Maverick
233! Spawn Rhino
373! Spawn Dodo
374! Spawn APC
80! Clean Car
81! Make Car Dirty
82* Explode Car
39. Spinning Traffic
84. Rainbow Traffic
101- Freeze Car
105. No Car Gravity
114! Fix Car
144! Car Speedup
164. Honk Boosting
166- Invisible Cars
209- Lock all Cars
227! Random Car Color
243. Bouncy Cars
244. Slightly Bouncy Cars
245. Very Bouncy Cars
252. LET IT RIP
262. Hover Cars
343! Launch All Cars
346! YELLOW CAR
349. Cruise Control
351. Unlock All Car Doors
358. 10x Car Gravity
359. 2x Car Gravity
426. Magnet Cars
475. Car Godmode
537. Blinking Cars
558. Global Car Godmode
616. Relative Car Gravity
618. Pedal to the Metal
619. Vehicle Comedy Controls
622. Drive Wander
650. You Control Every Car
651. Detach all Car Parts
652. Huge Car Wheels
653. Swinging Car Doors
654. Ghost Cars
655. Very Greasy Tires
656. Vehicle-Mounted Rockets
657. Random Tire Dropping
658. No Car to Car Collision
659! Teleport All Vehicles in Front of You
660. Taxi Bug (Taxis Everywhere)
661. Hydraulics
662. Big Rigs Handling
720. 1% chance of engine damage
721. 1% chance of Explode Car
722. Balloon Pedals
723. Big Car Parts
724! Burst All Cars' Tyres
725. C H O N K Y Cars
726. Car Godmode? :tf:
727. Car Wallhack
728* Delete All Cars
729* Delete Car
730! Explode Random Car
731! Fuck Up Car
732. Global Vehicle OHKO
733. Greasy Tires
734! Ignite Car
735. Need for Speed
736. No Traffic
737- Non-Solid Car
738. Phantom Traffic
739. Random Tire Popping
740! Spawn Sweet's Car
741. Tesla Mode
742. Vehicle OHKO
743. Wheels go brr
744. Remove One Tire
]])
group(3,[[
34. Earthquake
46. Godmode for All Peds
48! Launch All Peds
78. Slow-mo
79. Timelapse
106. No Gravity
139. Inaccurate Peds
140! 4:20AM
141! 4:20PM
143. Game Speedup
165. Gravity Field
168. Forcefield
217- Invisible Peds
220! Clear Weather
228. X2 Gravity
229. X10 Gravity
352! Daytime
353! Nighttime
356. Random Game Speed
368! Rainy Weather
369! Darude
370! Random Weather
408- SUPERHOT
422. Strong Wind
444- Hyper Gravity Field
477. Godmode for Everyone
615! Raining Cars
617! Ignite All Cars
620. Everyone Leaves All Vehicles
621. Fully Simulated Traffic
631. Aimbot Peds
632! Disarm All Peds
638! Everyone Hates You
639! Everyone REALLY Hates You
640. Explosive Peds
641! Teleport All Peds To You
642! Ignite All Peds
648. No Water Collision
668! Give Everyone RPGs
669! Give Everyone Miniguns
670. Mitosis on Ped Death
671. It's Raining Men
672. Everyone Ignores Player
673! Spawn Companion Sweet
746* Explode All Peds
747! Give All Peds Fire Extinguishers
748! Give All Peds Miniguns
749! Give Everyone M4s
750! Give Everyone Random Weapons
751! Give Everyone Snipers
754! Kill All Cops
755! Kill All Nearby Peds
756! Kill Random Ped
760. Ped Wallhack
]])
group(4,[[
601. Color Shifter
602- Mom said it's my turn on the pixel
603. Vertical Scrolling Screen
604. shaggy this isn't weed
605. Horizontal Scrolling Screen
606. Very Low Res Gaming
607. Accurate ENB Simulator
608. Real VR Experience
609. Literal Tunnel Vision
610. See More
611. ScreercS
612. FuuF
613. Is this a JoJo reference?
31. Negative
94. Mirrored
241. Flip Screen
384. Colors
522. Noire
524. Low Res Gaming
1. Portrait Mode
2. DVD Screensaver
3- Blind
6. Anti-Portrait Mode
7. Sleepy Mode
8. RainbowPls
5- Fake Lag
9- Fake Crash
11. Fading Out
27. Virtual Boy
28. Pink
29. Night Vision
30. Piss Filter
32. Creepypasta Mode
36. No HUD
146. Quake Pro
147. Low FOV
201. No Radar
614. Pepega World
519. Heavy Snowfall
520. LSD Trip
544! Fake Mission Failed
545! Fake Mission Passed
633. Tiny Player
634. Large Player
635. Tiny Peds
636. Large Peds
637. Ball Peds
645. GTA 2
646. TrackMania Canyon Camera
685. First Person
686. Free Camera
687. Rolling Camera
688. Spinning Camera
689. Sideways Camera
690. Tilted Camera
691. TrackMania Stadium Camera
692. Mirrored HUD
693. Mirrored World
694. Windows 98 HUD
695. Underwater (Screen Filter)
696. Zoomed In Radar
697. Zoomed Out Radar
698. Nightmare Player
699. Nightmare Peds
700. Spinning Player
701. Spinning Cars
702. Spinning Peds
703. Spinning Buildings
704. Rolling Player
705. Rolling Cars
706. Rolling Peds
707. Rolling Buildings
708. Flat World
709. Tiny World
710. Tall World
711. Flipped World
712. Warping World
713. Inverted World
714. Paper Mario
715. Big Cars
716. Tiny Cars
717. Wide Player
718. Very Wide Player
719. W I D E   C A R L
647. No Visible Water
]])
group(5,[[
54- No Control
96. No Sprinting
132. Steer Bias
133. Steer Bias
169. Disable Left/Right Movement
170. Disable Forward/Backwards Movement
171. Force Acceleration
172. Forced Walk
173- Forced Shoot
174. Forced Aim
175. Forced Look Behind
176. Disable Shooting
177. Disable Aiming
178. Disable Look Behind
179. Disable Brakes
225. Faulty Gas Pedal
226. Half Brakes
230. Shaky Hands
231. Mirrored Controls
269. Crazy Steering
306. Handbrake
354. Reverse Gear
371- No Steering
372. Half Steering
376- Lock Mouse & Right Stick
389. Inverted Steering
428. 8 Bit Steering
514. Delayed Controls
515. Slightly Delayed Controls
516- Stadia Mode
534. Invert Mouse & Right Stick
649. HelixSnake Mode
674. Quake/Half-Life Movement
675. Become a Bouncy Ball
676. Reverse Forcefield
677. Attach Nearest Ped to You
678. Attach to Nearest Car
679. Pinball
680. Beyblades
681. Airbreak
682. Float Above Cars
683. Launch into Narnia
684. No Collision on Foot
]])
group(6,[[
4- Nothing
13. Combo Time
14- OMEGA COMBO TIME
20. 30 Second Timer
22! Reset Effect Cycle
23! 3 Random Effects
24! Clear Active Effects
25! Refill Active Effect Timers
26- Disable Chaos UI
]])
group(4,[[
762. Buttsbot
763. Pepega Text
764. Randomize All Text
765. UwUify
766. W I D E T E X T
767. ThinText
768. Text Physics
769. Neko Text
]])
group(4,[[
770! Forward Game Clock by a Day
771! Reverse Game Clock by a Day
772- Note 7
773. Tryhard Mode
774. "It's easier to aim", they said
775. Is it easier to aim yet?
776. Nightmare fuel
777- Wait this is the wrong city
778. Good luck
779! Quick Sprunk Stop
780. Riolu Mode
781. Too Much Information
782. Goodbye
783. Wrong Way
784* GRUG SMASH
785* I said something nice, not expensive
786. What the fuck
787! You've been struck by
788. Piracy
789. Packet Loss
790. Oh god what have you done
791. Fuck Up World
792. Unaware
793. It's Morbin' Time
794. GIGACHAD
795- You know what to do
796! Why'd you leave the keys upon the
797. RIP HARDER
798. Shoutouts to SimpleFlips
799. Trans Rights
800- Dead or Alive
801* Become Useless
802! Can ya take this piece?
803. WHERE AM I?!?!
804. help
805. Wirtual Mode
806. Which way do I go again?
807. admin he doing it sideways
808. ppHop
809* Very Nice
810- Jenga
811- You playin' with me? Stop playin!
812- Don't try and leave town
813. ZolikaPatch
814. Ohio
815- To Be Continued
816* Become Useful
817. borpaSpin
818. i?u?i u?i?u
]])
group(4,[[
819. Big Buildings
820. Big Objects
821. Flat Buildings
822. Flat Cars
823. Flat Objects
824. Flat Peds
825. Flat Player
826. Flipped Buildings
827. Flipped Cars
828. Flipped Objects
829. Flipped Peds
830. Flipped Player
831. Large World
832. Long Buildings
833. Long Cars
834. Long Objects
835. Long Peds
836. Long Player
837. Paper Buildings
838. Paper Cars
839. Paper Objects
840. Paper Peds
841. Reverse Buildings
842. Reverse Cars
843. Reverse Objects
844. Reverse Peds
845. Reverse Player
846. Rolling Objects
847. Sideways Buildings
848. Spinning Objects
849. Tall Buildings
850. Tall Cars
851. Tall Objects
852. Tall Peds
853. Tall Player
854. Tiny Buildings
855. Tiny Objects
856. Very Tall World
857. Very Wide Buildings
858. Very Wide Cars
859. Very Wide Objects
860. Very Wide Peds
861. Wide Buildings
862. Wide Cars
863. Wide Objects
864. Wide Peds
865. No Crosshair
866. Familiar Chaos UI
867! Create Radar Blip
868! Create Large Radar Blip
869! Create Large Radar Blip... somewhere
870! Create 5 Large Radar Blips... somewhere
]])
group(1,[[
871! Teleport into Closest Seat
872! Teleport to Waypoint
873! Teleport to north blip
874! Void Warp
875. Fake Teleport
876! Teleport to Mt Chilliad? :tf:
877! Teleport to Random Vehicle
878! Teleport All Vehicles to You
879. Teleport + No Replays + L + Ratio
880. Long Void Warp
881! Teleport to Sweet's House
882! Teleport to Random Location
883! Teleport One Oyster Somewhere Else
]])
local menu,enabled,dirty=false,false,false
local active,seq,nextAt,sendAt={},0,0,0
local prev,host,prevTime,received,span
-- The host owns all draws. Keep the last 20 distinct choices across cycle boundaries.
local function history(key)
 local h={key=key,drawn={}}
 local buf=ffi.new("char[4096]")
 local n=kernel.GetEnvironmentVariableA(prefix..key,buf,4096)
 local raw=n>0 and n<4096 and ffi.string(buf) or nil
 if not raw and key=="rotation" and getWorkingDirectory then
   local file=io.open(getWorkingDirectory().."/CoopChaos.rotation","rb")
   if file then raw=file:read(4096);file:close() end
 end
 local last,drawn=(raw or ""):match("^([%d,]*)|([%d,]*)$")
 if last then
   local seen={}
   for token in last:gmatch("%d+") do
     local id=tonumber(token)
     if defs[id] and not seen[id] and #h<20 then h[#h+1]=id;seen[id]=true end
   end
   for token in drawn:gmatch("%d+")do local id=tonumber(token);if defs[id] then h.drawn[id]=true end end
 end
 return h
end
local function persist(h)
 local used={}
 for _,e in ipairs(list)do if h.drawn[e[5]]then used[#used+1]=e[5]end end
 local raw=table.concat(h,",").."|"..table.concat(used,",")
 kernel.SetEnvironmentVariableA(prefix..h.key,raw)
 if h.key=="rotation" and getWorkingDirectory then
   local file=io.open(getWorkingDirectory().."/CoopChaos.rotation","wb")
   if file then file:write(raw);file:close()end
 end
end
local recent=history("rotation")
local personal=get("PersonalChaos",0,0,1)==1
local peers,helloAt,helloState={},0,nil
local personalList,personalAllowed={},{}
local ownCar,needsDriver={},{}
local pending,consumed,order={},{},{}
local function identity(v) return v.id..":"..v.n..":"..v.seed end
local function resetDelivery() pending={};consumed={};order={} end
local function allDriving(driving)
 if not driving then return false end
 for _,peer in pairs(peers)do if not peer.ready or not peer.driving then return false end end
 return true
end
for _,id in ipairs{726,729,731,734,735,737,739,741,742,743,744,720,721,722,723,651,653,656,657,658,661,662,616,618,619,622,113,367,80,81,82,101,105,114,144,164,227,252,349,358,359,475}do ownCar[id]=true end
for _,e in ipairs(list)do
 local cat,id=e[1],e[5]
 if ownCar[id] or cat==5 and ({[132]=1,[133]=1,[171]=1,[179]=1,[225]=1,[226]=1,[269]=1,[306]=1,[354]=1,[371]=1,[372]=1,[389]=1})[id] then needsDriver[id]=true end
 if (id<770) and ((cat==1 and id~=268) or (cat==4 and id<698 and (id<633 or id>637)) or cat==5 or ownCar[id] or id==38 or id==149 or id==233 or id==373 or id==374 or id==346 or id==87) then
  personalAllowed[id]=true
  personalList[#personalList+1]=e
 end
end
local function clearRound()
 active={}
 resetDelivery();for _,p in pairs(peers)do p.active={} end
end
local function remember(id)
 for j=#recent,1,-1 do if recent[j]==id then table.remove(recent,j) end end
 recent[#recent+1]=id
 if #recent>20 then table.remove(recent,1) end
 recent.drawn[id]=true
 persist(recent)
end
local function find(id)
 for _,v in ipairs(active) do if v.id==id then return v end end
end
local function period()return find(20) and 30 or interval end
local function schedule(t)span=period();nextAt=t+span end
local function here(id) return id==867 or id==868 or id==872 or id==873 or id==877 or id==878 end
local function add(id,t,sharedSeed) local seed=sharedSeed or math.random(1,65535)
 if #active>=24 or find(id) then return end
 remember(id)
 seq=seq%65534+1
 local sec=id==875 and 2.5 or id==752 and 2 or (id==544 or id==545) and 5 or id==9 and 2.5 or defs[id][4] and 2 or (duration==0 and defs[id][6] or duration)
 if id==818 and loadAudioStream and getAudioStreamLength then
   local ok,h=pcall(loadAudioStream,getWorkingDirectory().."/../CoopChaos/Meme49/circumflex.mp3")
   if ok and h and h~=0 then
      local valid,d=pcall(getAudioStreamLength,h)
      pcall(releaseAudioStream,h)
      if valid and type(d)=="number" and d>.2 and d<=480 then sec=math.floor(d*1000)/1000 end
   end
 end
 local coords
 if here(id) then
    local x,y,z; if id>=871 then x,y,z=chaosTeleportPosition(id,seed) else x,y,z=chaosRadarPosition() end
    if not x then return end
    coords={}
    for j,v in ipairs{x,y,z}do
      local q=math.floor(v*100+500000.5)
      if not(q>=0 and q<=999999)then return end
      coords[j]=q
    end
 end
 active[#active+1]={coords=coords,id=id,n=seq,seed=seed,untilAt=t+sec,len=sec,fresh=true}
end
local riding,localDriver=false,false
local function choose(t,driving,regular,used,seat)
 local allRiding,anyRiding=seat,seat
 if not personal then
   allRiding,anyRiding=riding,riding
   for _,peer in pairs(peers) do
     allRiding=allRiding and peer.ready and peer.riding
     anyRiding=anyRiding or peer.riding
   end
 end
 local pool={}
 for _,e in ipairs(list)do
    local id=e[5]
    local carOnly=needsDriver[id]
    -- One driver is enough for shared rides. Passengers never issue a second command.
    if (id>=650 or id==618 or id==171) and carOnly and allRiding and not personal then
       local hasDriver=false
       for _,p in pairs(peers)do if p.driving then hasDriver=true end end
       if hasDriver or localDriver then carOnly=false end
    end
    
    if e[3] and ((id~=646 and id~=682 and id~=691) or allRiding) and not ((id==643 or id==644 or id==719 or id==674 or id==675 or id==684) and anyRiding) and (not personal or personalAllowed[id]) and (not regular or e[1]~=6) and (driving or not carOnly) and not find(id) then pool[#pool+1]=id end
 end
 if #pool==0 then return end
 local last,free,unused={},{},{}
 for j,id in ipairs(recent)do last[id]=j end
 local oldest=pool[1]
 for _,id in ipairs(pool)do
    if not last[id] then
       free[#free+1]=id
       if not recent.drawn[id] then unused[#unused+1]=id end
    elseif last[id]<(last[oldest] or math.huge) then oldest=id end
 end
 if #unused>0 then
   free=unused
 elseif #free>0 then
   -- Leave temporarily unavailable vehicle effects and other modes intact.
   for _,id in ipairs(pool)do recent.drawn[id]=nil end
 end
 if used and #free>0 then
    local unique={}
    for _,id in ipairs(free)do if not used[id]then unique[#unique+1]=id end end
    if #unique>0 then free=unique end
 end
 local chosen=#free>0 and free[math.random(#free)] or oldest
 return chosen
end
local function trigger(id,t,driving)
 if not id then return end
 if id>=22 and id<=25 then remember(id) end
 if id==22 then
   -- Explicit reset also clears the recent window. Automatic rollover keeps it.
   for i=#recent,1,-1 do recent[i]=nil end
   recent.drawn={};persist(recent)
 elseif id==24 then clearRound()
 elseif id==25 then for _,v in ipairs(active)do if not defs[v.id][4] then v.untilAt=t+v.len end end
 elseif id==23 then for _=1,3 do local n=choose(t,driving,true);if n then add(n,t) end end
 else add(id,t) end
end
local function packet(t)
 local z={string.format("%d,%d,%d,%d,%d",enabled and 1 or 0,duration,interval,math.max(0,math.floor((nextAt-t)*1000)),span or interval)}
 for _,v in ipairs(active)do z[#z+1]=string.format("%d,%d,%d,%d,%d",v.id,v.n,v.seed,math.floor(v.len*1000),math.min(math.floor(v.len*1000),math.max(0,math.floor((v.untilAt-t)*1000+.00001)))) ; if v.coords then z[#z]=z[#z]..","..table.concat(v.coords,",") end end
 return table.concat(z,";")
end
-- Only the host rolls. Reports come with the sender ID assigned by SA:COOP.
local bit=require("bit")
local gates={}
for _,id in ipairs{797,805,252,349,618,619,656,662,720,721,722,741,743,646,691,306,354,372,428,806}do gates[id]=1 end
for _,id in ipairs{315,665,666,172,674,786}do gates[id]=2 end
for _,id in ipairs{651,653,657,744}do gates[id]=4 end
gates[757]=8;gates[678]=16;gates[783]=32
local function roster(t,reports)
 for j=1,#reports,2 do
  local id,state=reports:byte(j,j+1)
  if state==48 then peers[id]=nil
  elseif state and ((state>=49 and state<=52) or (state>=64 and state<=127)) then
   local p=peers[id] or {active={},recent=history("peer"..id)}
   p.seen=t;p.ready=state~=49;p.driving=state==51;p.riding=p.driving or state==52
   p.cap=state>=64 and state-64 or p.driving and 37 or not p.riding and 2 or 32
   if state>=64 then p.driving=bit.band(p.cap,1)~=0;p.riding=bit.band(p.cap,2)==0 end
   peers[id]=p
  end
 end
 for id,p in pairs(peers)do
  if t-p.seen>5 then peers[id]=nil
  else
   for j=#p.active,1,-1 do if p.active[j].untilAt<=t then table.remove(p.active,j) end end
  end
 end
end
local function rollPersonal(t,driving,manual)
 local common=manual and math.random(1,65535)
 local used={}
 local function roll(car,forced,seat)
  if #active>=24 then return end
  local id=forced or choose(t,car,true,used,seat)
  if id then used[id]=true;add(id,t,common) end
 end
 roll(driving,manual,riding)
 local hostActive,hostRecent=active,recent
 for _,p in pairs(peers)do
  if p.ready or manual then
   active,recent=p.active,p.recent
   roll(p.driving,manual,p.riding)
  end
 end
 active,recent=hostActive,hostRecent
end
local function broadcast(t)
 if not personal then sendState(packet(t));return end
 local mine=active
 for id,p in pairs(peers)do
  active=p.active
  sendState("P"..string.char(id)..packet(t))
 end
 active=mine
end
local function unpackState(msg,t)
 local individual=msg:sub(1,1)=="P"
 if individual then msg=msg:sub(2) end
 if #msg>1019 or msg:find("[^0-9,;]") then return end
 local entries,seen={},{}
 for line in (msg..";"):gmatch("([^;]*);")do
   local row={}
   for token in (line..","):gmatch("([^,]*),")do
     if #token==0 or #token>6 then return end
     row[#row+1]=tonumber(token)
   end
   if #entries>=25 then return end
   if #entries>0 and here(row[1]) then
     if #row~=8 then return end
   elseif #row~=5 then return end
   entries[#entries+1]=row
 end
 local run,d,i,left,cycle=unpack(entries[1])
 if run>1 or d<0 or d>120 or i<5 or i>300 or cycle<5 or cycle>300 or left>cycle*1000 or (run==0 and #entries>1)then return end
 local tmp={}
 for j=2,#entries do
    local id,n,seed,len,ms=unpack(entries[j])
    if (individual and not personalAllowed[id]) or seen[id] or not defs[id] or n>65535 or seed>65535 or len<200 or len>480000 or ms>len then return end
    len=len/1000;seen[id]=true
    local old=find(id)
    local same=old and old.n==n and old.seed==seed
    local deadline=t+ms*.001
    -- Repeated snapshots must not rewind the phase. Allow a genuine timer refill.
    local pausable=gates[id]~=nil
    local paused=pausable and same and ms==old.remaining
    if not pausable and same and old.remaining and ms<=old.remaining then deadline=math.min(deadline,old.untilAt) end
    tmp[#tmp+1]={coords=here(id) and {entries[j][6],entries[j][7],entries[j][8]} or nil,id=id,n=n,seed=seed,len=len,remaining=ms,reversed=same and old.reversed,paused=paused,untilAt=deadline,fresh=(same and old.fresh) or (not same and ms>0)}
 end
 if run==0 or individual~=personal then resetDelivery() end
 for _,v in ipairs(tmp)do
   local key=identity(v)
   if consumed[key]then v.fresh=false end
   if v.fresh and defs[v.id][4] and not pending[key] and #order<64 then
     order[#order+1]=key
     pending[key]={event=v,expires=t+8}
   end
 end
 personal=individual
 enabled=run==1;duration=d;interval=i;nextAt=t+left*.001;span=cycle;received=t;active=tmp;return true
end
local colors={[27]=0x990000cc,[28]=0x66bc44ff,[29]=0x7200ed18,[30]=0x6400eaff}
-- DirectX operations, selected and parameterized by Lua. Use time relative to the host event.
local filters={
 [27]={21,0},[28]={21,1},[30]={21,2},[29]={20},[31]={19},[94]={1},[241]={11},[384]={18,2},
 [520]={18,16},[522]={16},[524]={9,150},[601]={14},[602]={9,8},
 [603]={7},[604]={8},[605]={6},[606]={9,75},[607]={17,4},[608]={2},
 [609]={5},[610]={10},[611]={3},[612]={4},[613]={15}
}
local function sleepy(age,seed)
 local span=2
 while age>=span do
   age=age-span
   seed=(seed*48271)%2147483647
   span=1000/(250+seed%1000)
 end
 return math.floor(255*(1-age/span))
end
local function spectrum(age)
 local p=math.floor(age*1024)%1530
 local function wave(t)
   t=t%1530
   return math.max(0,math.min(255,510-t),t-1275)
 end
 return 0x20000000+wave(p+765)+wave(p+255)*256+wave(p-255)*65536
end
local decoys={"Spawn Air","Teleport to Current Location","Fake Effect","Delete All Camels","Ignite All Burning Peds","Godmode for All Invincible Peds"}
local function caption(e,v,age) if v.id==875 then return "Teleport to Top of LS Tower" end
 if v.id==4 and age<=10 then return decoys[1+v.seed%6] end
 return e[2]
end
local function paint(id,a,len,seed,seq)
 if id==813 then return
 elseif id==815 and a>=3.855 then filter(22,a,30000+seq);overlay(1,0,0,0x38205599)

 end
 local pass=filters[id]
 if pass and filter(pass[1],a,pass[2] or 0) then return end
 if colors[id]then overlay(1,0,0,colors[id])
 elseif id==1 then overlay(2,1/3,1)
 elseif id==6 then overlay(2,1,1/3)
 elseif id==7 then overlay(1,0,0,sleepy(a,seed)*16777216)
 elseif id==3 then overlay(1,0,0,0xff000000)
 elseif id==9 or id==5 then
   -- Hold only the displayed frame. Never stall SA:COOP's network thread.
   filter(22,a,id==9 and seq or 100000+(seq or 0)%8192*2048+math.floor(a*10))

 elseif id==11 then overlay(1,0,0,math.floor(255*a/len)*16777216)
 elseif id==32 then overlay(1,0,0,0x7f0000ff)
 elseif id==8 then overlay(1,0,0,spectrum(a))
 elseif id==520 then
   local p=a*5
   local function c(x)return math.floor(127+125*math.sin(p+x)) end
   overlay(1,0,0,0x66000000+c(0)+c(2)*256+c(4)*65536)
   if id==520 then overlay(2,1,.1+.08*math.sin(p))end
 elseif id==2 then overlay(3,a,seq or 0,"")
 elseif id==519 then
   local intensity=math.min(1.2,a*.1)
   local drift=math.min(.2,a*.01)
   for j=1,math.floor(180*intensity) do
     local layer=j%3
     local phase=j*2.39996+seed*.001
     local wind=(.032+.05*drift)*a+.023*math.sin(.45*a+phase)
     local x=(j*.61803399+wind*(1+layer*.45))%1
     local y=(j*.41421356+a*(.08+.052*layer+.003*(j%11)))%1
     overlay(4,x,y,.85+.82*layer)
   end
 end
end
local textDLL=ffi.load(getWorkingDirectory().."/lib/coopText.dll")
ffi.cdef[[int TextFrame(const void*);]]
local bufText=ffi.new("struct { unsigned mask,seed[8]; float age[8]; }[1]");local tf=bufText[0]
local textLive=false
local soundNames={[787]="truck",[796]="table",[813]="zpatch",[815]="tobecontinued",[818]="circumflex"}
local streams={}
local function memeAudio(t,run)
 for id,name in pairs(soundNames)do
  local v=run and find(id)
  local s=streams[id]
  if id==815 and s and s.h and v and s.n==v.n and getAudioStreamPosition and setAudioStreamPosition and t>=(s.check or 0) then
   s.check=t+.5
   local ok,pos=pcall(getAudioStreamPosition,s.h)
   local age=math.max(0,v.len-v.untilAt+t)
   if ok and type(pos)=="number" and math.abs(pos-age)>.5 and age<3.855 then pcall(setAudioStreamPosition,s.h,age) end
  end
  if s and (not v or s.n~=v.n) then
   if s.h then pcall(releaseAudioStream,s.h) end
   streams[id]=nil;s=nil
  end
  if v and (not s or (not s.h and t>=s.retry)) and loadAudioStream then
   s={n=v.n,retry=t+1};streams[id]=s
   local ok,h=pcall(loadAudioStream,getWorkingDirectory().."/../CoopChaos/Meme49/"..name..".mp3")
   if ok and h and h~=0 then
    s.h=h
    pcall(setAudioStreamVolume,h,id==813 and .15 or id==818 and .65 or .25)
    pcall(setAudioStreamState,h,1)
    if (id==813 or id==815 or id==818) and setAudioStreamPosition then
     pcall(setAudioStreamPosition,h,math.max(0,v.len-v.untilAt+t))
    end
   end
  end
 end
end
local function updateText(t,run,menu)
 memeAudio(t,run and not menu)
 tf.mask=0
 if run then
  for _,v in ipairs(active)do
   local k=v.id-762
   if k>=0 and k<8 and v.untilAt>t then
    tf.mask=tf.mask+2^k
    tf.seed[k]=v.seed
    tf.age[k]=math.max(0,v.len-v.untilAt+t)
   end
  end
 end
 if tf.mask~=0 or textLive then
  if textDLL.TextFrame(bufText)<0 and not textLive then print("CoopText: CFont unavailable")end
  textLive=tf.mask~=0
 end
end
local function step(t,role,ready,driving,msg,owner,reports,seat,caps)
 localDriver=driving
 riding=driving or seat or false
 local timerDelta=math.max(0,t-(prevTime or t))
 local dt=math.min(.1,t-(prevTime or t));prevTime=t
 if role~=prev or host~=owner then
    resetDelivery();peers={};helloAt=0;helloState=nil;personal=role~=2 and get("PersonalChaos",0,0,1)==1
    reply=nil;enabled=resume(role);active={};received=nil;prev=role;host=owner
    duration=get("Duration",0,0,120);interval=get("Interval",30,5,300)
    math.randomseed(math.floor(t*1000));schedule(t);sendAt=0
 end
 local guest=role==2
 if role==1 then roster(t,reports or "") end
 if guest then
  local state=not ready and 1 or caps and string.char(64+caps) or driving and 3 or riding and 4 or 2
  if state~=helloState or t>=helloAt then
   if caps and ready then sendState("H"..(driving and 3 or riding and 4 or 2)) end
   sendState("H"..state);helloState=state;helloAt=t+1.25
  end
 end
 local synced=false
 if guest then
  for _,v in ipairs(active)do
   if v.paused then v.untilAt=t+v.remaining*.001 end
  end
  for packetText in msg:gmatch("[^\n]+")do
   if unpackState(packetText,t)then synced=true end
  end
 end
 for key,expires in pairs(consumed)do if t>=expires then consumed[key]=nil end end
 for j=#order,1,-1 do
  local key=order[j]
  if not pending[key] or t>=pending[key].expires then pending[key]=nil;table.remove(order,j) end
 end
 if guest and (not received or t-received>3.5)then enabled=false;active={};received=nil;resetDelivery() end
 local shown=personal and personalList or list
    local status=role<0 and "Канал зайнятий" or guest and (received and "Гість / синхронізовано" or "Гість / немає даних хоста") or role==1 and "Хост / SA:COOP" or "Локальний режим"

 local cmd=0
 if reply then
    local open,d,i,run,show,action,index,busy,newKey,individual=unpack(reply)
    reply=nil
    if open~=nil then
       if newKey and newKey~=hotkey then hotkey=newKey;save('MenuKey',newKey) end
       if not guest and role>=0 then
          if individual~=nil and individual~=personal then
             personal=individual;save("PersonalChaos",personal and 1 or 0)
             clearRound();schedule(t);sendAt=0;action=0;index=0
          end
          if index>0 then local e=shown[index];e[3]=not e[3];save("Effect"..e[5],e[3] and 1 or 0)end
          if i~=interval or d~=duration then
             dirty=true;duration=d;interval=i;schedule(t);sendAt=0
          end
          cmd=action
          if cmd~=0 and cmd~=-2 then run=true end
          if run~=enabled then
             enabled=run
             kernel.SetEnvironmentVariableA(prefix..role,run and "1" or nil)
             clearRound();schedule(t);sendAt=0
          end
          if dirty and (not busy or not open)then save("Duration",d);save("Interval",i);dirty=false end
       end
       if hud~=show then hud=show;save("HUD",show and 1 or 0)end
    end
    
 end
 -- Publish committed settings before the next render.
 shown=personal and personalList or list
 state={role,duration,interval,enabled,hud,status,shown,hotkey,personal}
 if enabled and ready and not synced then
    for id=13,14 do
       local combo=find(id)
       if combo then
          local extra=math.max(0,math.min(dt,combo.untilAt-t+dt))*span*(id==13 and .3 or .6)
          nextAt=nextAt-extra
       end
    end
 end
 -- Only the host extends shared timers. Passengers can share a driver's effect.
 if not guest and enabled and ready then
    local function extend(events,mask)
       for _,v in ipairs(events)do
          local gate=gates[v.id]
          if v.id==783 and bit.band(mask,32)~=0 then v.started=true end
          if gate and not v.started and bit.band(mask,gate)==0 then
             v.untilAt=math.min(t+v.len,v.untilAt+timerDelta)
          end
       end
    end
    local mask=caps or (driving and 37 or riding and 32 or 2)
    for _,p in pairs(peers)do
       if p.ready then
          if personal then extend(p.active,p.cap) else mask=bit.bor(mask,p.cap) end
       end
    end
    extend(active,mask)
 end
 for i=#active,1,-1 do if active[i].untilAt<=t then table.remove(active,i)end end
 if not guest and role>=0 then
    if not enabled or not ready then schedule(t)
    elseif cmd==-2 then clearRound();schedule(t);sendAt=0
    elseif cmd~=0 or t>=nextAt then
       if personal then rollPersonal(t,driving,cmd>0 and shown[cmd][5] or nil)
       elseif cmd>0 then trigger(list[cmd][5],t,allDriving(driving))
       else local carOK=allDriving(driving);trigger(choose(t,carOK,false),t,carOK) end
       schedule(t);sendAt=0
    end
    if role==1 and t>=sendAt then broadcast(t);sendAt=t+(enabled and .2 or 2)end
 end
 if not enabled or not ready then
    -- Keep only GTA font effects alive in the pause menu. CoopHub uses ImGui.
    updateText(t,enabled and ffi.cast("unsigned char*",0xBA67A4)[0]~=0,true)
    -- Keep unconsumed events until the player is ready or the event expires.
    return
 end
 local protected=find(165) or find(444) or find(150) or find(477) or find(151)
 updateText(t,enabled and ready)
 local function dispatch(v,fresh,age)
    if v.id==783 and caps and bit.band(caps,32)==0 and not v.reversed then return end
    if v.id==783 and not v.reversed then fresh=true;v.reversed=true end
    if v.id>=762 and v.id<=769 then return end
    if (v.id==71 or v.id==752 or v.id==758 or v.id==759) and protected then return end
    if role==0 and (v.id==5 or v.id==9) then
       if v.id==5 or fresh then kernel.Sleep(v.id==5 and 100 or 2500) end
       return
    end
    if v.coords then
      effect(v.id,fresh,v.seed,dt,age,role>0 and not personal,v.len,unpack(v.coords))
    else effect(v.id,fresh,v.seed,dt,age,role>0 and not personal,v.len) end
 end
 -- A one-shot must survive short cutscenes and multiple snapshots per render.
 if guest then
  for _,key in ipairs(order)do
   local item=pending[key]
   local v=item.event
   if not consumed[key] and (driving or not needsDriver[v.id] or v.id==731) then
    dispatch(v,true,0)
    consumed[key]=t+30;pending[key]=nil
   end
  end
 end
 local visible=hud and not find(26) and not find(9) and not find(544) and not find(545)
 for i,v in ipairs(active)do
    local left=v.untilAt-t
    local age=math.max(0,v.len-left)
    local e=defs[v.id]
    if not e[4] or (not guest and v.fresh) then dispatch(v,v.fresh,age)end
    v.fresh=false
    if e[1]==4 and not (role==0 and (v.id==5 or v.id==9)) then paint(v.id,age,v.len,v.seed,v.n)end
 end
 if visible and find(866) then
   overlay(5,0,(nextAt-t)/span,"",#active)
   for i,v in ipairs(active) do
     local left=v.untilAt-t
     overlay(5,i,left/v.len,caption(defs[v.id],v,math.max(0,v.len-left)),#active,defs[v.id][4])
   end
   return
 end
 if visible then overlay(0,0,(nextAt-t)/span,("Наступний ефект через %d с"):format(math.max(0,math.ceil(nextAt-t))))end
 if visible then
 for i,v in ipairs(active)do
    local left=v.untilAt-t
    local age=math.max(0,v.len-left)
    local e=defs[v.id]
    overlay(0,i,left/v.len,caption(e,v,age)..(e[4] and "" or ("   %d с"):format(math.ceil(left))))end
 end
end
return {step=step,hot=function()return hotkey end,draw=function(x,y,d,c)
 if not state then widget(3,"Очікування гри…");return true end
 local current={chaosPanel(x,y,d,c,unpack(state))}
 if current[1]==nil then return true end
 -- Retain pending actions when more than one frame precedes a game tick.
 if reply then
    if current[6]==0 then current[6]=reply[6] end
    if current[7]==0 then current[7]=reply[7] end
 end
 reply=current
 state[2],state[3],state[4],state[5],state[8],state[9]=current[2],current[3],current[4],current[5],current[9],current[10]
 return reply[1]
end}




