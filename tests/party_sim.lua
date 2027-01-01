-- Run with Lua 5.2+ (or texlua): texlua tests/party_sim.lua
-- No network, no music files: synthetic byte buffers and a virtual UTC clock.
local source=assert(io.open("music.lua","r")):read("*a")
local clock=1000000
local devices, queue, played, packets={}, {}, {}, {}
local function enqueue(d,at,...)
    queue[#queue+1]={d=d,at=at,args=table.pack(...)}
end
local function pump(to)
    local steps=0
    while true do
        local i
        for j,event in ipairs(queue) do
            if event.at<=to and (not i or event.at<queue[i].at) then i=j end
        end
        if not i then break end
        local event=table.remove(queue,i); clock=event.at
        if coroutine.status(event.d.thread)~="dead" then
            local ok,err=coroutine.resume(event.d.thread,table.unpack(event.args,1,event.args.n))
            assert(ok,err)
        end
        steps=steps+1; assert(steps<100000,"runaway event loop")
    end
    clock=to
end
local function device(id,wireless,w,h,catalog,savedVolume)
    local d={id=id,open={},sound={},stops=0,screen={},files={},timer=0,canceled={},reads=0,urls={},clears=0,blits=0,nextAudio=0}
    devices[#devices+1]=d
    local env=setmetatable({},{__index=_G}); env._G=env
    local modem={
        isWireless=function() return true end,
        open=function(channel) d.open[channel]=true end,
        isOpen=function(channel) return d.open[channel]==true end,
        close=function(channel) d.open[channel]=nil end,
        transmit=function(channel,reply,p)
            packets[#packets+1]=p
            for _,receiver in ipairs(devices) do
                if d~=receiver and receiver.open[channel] and not d.mute and not receiver.mute then
                    enqueue(receiver,clock+10,"modem_message","ender_modem",channel,reply,p,0)
                end
            end
        end,
    }
    local speaker={stop=function() d.stops=d.stops+1; d.nextAudio=0 end,playAudio=function(buffer,vol)
        if d.limitAudio and clock<d.nextAudio then return false end
        if d.limitAudio then
            d.nextAudio=clock+500
            enqueue(d,d.nextAudio,"speaker_audio_empty","speaker")
        end
        d.sound[#d.sound+1]={at=clock,byte=buffer[1],volume=vol,positive=buffer[2],negative=buffer[3]}
        played[#played+1]={id=id,at=clock,byte=buffer[1]}
        return true
    end}
    env.peripheral={
        find=function(t) if t=="speaker" then return speaker end end,
        getNames=function() return wireless and {"speaker","ender_modem"} or {"speaker"} end,
        wrap=function(n) return n=="ender_modem" and modem or speaker end,
    }
    env.require=function(n)
        assert(n=="cc.audio.dfpwm")
        return {make_decoder=function() return function(part) return {part:byte(1),100,-100,127,-128} end end}
    end
    env.colors={black=1,gray=2,lightGray=3,white=4,cyan=5,blue=6,lime=7,red=8,orange=9,yellow=10,toBlit=function(c)return ("0123456789abcdef"):sub(c,c) end}
    env.term={getSize=function()return w,h end,isColor=function()return true end,
        getPaletteColor=function()return 0,0,0 end,setPaletteColor=function()end,
        setCursorPos=function(x,y) d.x=x; d.y=y end,
        setCursorBlink=function() end,setBackgroundColor=function() end,setTextColor=function() end,
        clear=function()d.screen={}; d.clears=d.clears+1 end,write=function(s)
            local row=d.screen[d.y] or string.rep(" ",w)
            d.screen[d.y]=row:sub(1,d.x-1)..s..row:sub(d.x+#s)
        end,
        blit=function(s,fg,bg)
            assert(#s==#fg and #s==#bg,"blit width mismatch")
            d.blits=d.blits+1
            local row=d.screen[d.y] or string.rep(" ",w)
            d.screen[d.y]=row:sub(1,d.x-1)..s..row:sub(d.x+#s)
        end}
    env.print=function(...)d.printed=table.concat({...}," ")end
    env.fs={exists=function()return savedVolume~=nil end,open=function()return {write=function() end,readAll=function()return "mock"end,close=function() end}end}
    env.textutils={serialize=function(data) d.saved=data.volume; return "{}"end,unserialize=function() return {volume=savedVolume,genreCatalogVersion=3}end,unserializeJSON=function()
        local result={}
        for _, name in ipairs(catalog or {"Synthetic A.dfpwm","Synthetic B.dfpwm"}) do
            result[#result+1]={type="file",name=name}
        end
        return result
    end}
    env.http={get=function(url)
        if url:find("api.github",1,true) then return {readAll=function()return "mock"end,close=function()end} end
        local valid=false
        for _, name in ipairs(catalog or {"Synthetic A.dfpwm","Synthetic B.dfpwm"}) do
            local encoded=name:gsub("([^%w%-%._~])",function(c) return string.format("%%%02X",c:byte()) end)
            if url:sub(-#encoded)==encoded then valid=true; break end
        end
        assert(valid,"unexpected URL "..url)
        d.urls[#d.urls+1]=url
        d.reads=d.reads+1
        local pos=0
        return {close=function()end,read=function(n)
            if pos>=120000 then return nil end
            n=math.min(n,120000-pos)
            -- Unique byte at each half-second boundary to verify late join offsets.
            local data=string.char(math.floor(pos/3000)%250+1)..string.rep("\0",n-1)
            pos=pos+n; return data
        end}
    end}
    env.os={epoch=function()return clock end,getComputerID=function()return id end,
        queueEvent=function(...)enqueue(d,clock,...)end,
        startTimer=function(seconds)
            d.timer=d.timer+1
            enqueue(d,clock+math.floor(seconds*1000+0.5),"timer",d.timer)
            return d.timer
        end,cancelTimer=function(t)d.canceled[t]=true end,
        pullEvent=function(filter)
            while true do
                local a=table.pack(coroutine.yield(filter))
                if a[1]=="terminate" then error("Terminated",0) end
                if a[1]~="timer" or not d.canceled[a[2]] then return table.unpack(a,1,a.n) end
            end
        end}
    env.keys={enter=1,up=2,down=3,left=4,right=5,tab=6,pageUp=7,pageDown=8,escape=9,backspace=10}
    env.read=function()
        local _, value=env.os.pullEvent("test_input")
        return value
    end
    env.parallel={waitForAny=function(...)
        local tasks={}
        local function resume(task,...)
            local ok,filter=coroutine.resume(task.co,...)
            assert(ok,filter); task.filter=filter
            return coroutine.status(task.co)=="dead"
        end
        for _,fn in ipairs({...}) do
            local task={co=coroutine.create(fn)}
            tasks[#tasks+1]=task
            if resume(task) then return end
        end
        while true do
            local a=table.pack(coroutine.yield())
            for _,task in ipairs(tasks) do
                if not task.filter or task.filter==a[1] or a[1]=="terminate" then
                    if resume(task,table.unpack(a,1,a.n)) then return end
                end
            end
        end
    end}
    d.thread=coroutine.create(assert(load(source,"music.lua","t",env)))
    local ok,err=coroutine.resume(d.thread); assert(ok,err)
    assert(coroutine.status(d.thread)~="dead",d.printed or "player exited")
    return d
end
local function key(d,ch) enqueue(d,clock,"char",ch); pump(clock) end
local function input(d,s) enqueue(d,clock,"test_input",s); pump(clock) end
local function has(d,s)
    for _,line in pairs(d.screen) do if line:find(s,1,true) then return true end end
    return false
end
local function statePacket(sender)
    for i=#packets,1,-1 do
        local p=packets[i]
        if p.kind=="state" and p.sender==sender then return p end
    end
end
local host=device(11,true,51,19)
local guest=device(22,true,26,20)
local late=device(33,true,51,19)
local alone=device(44,false,26,20)
key(alone,"p"); key(alone,"h")
assert(has(alone,"Connect a wireless"),"missing modem handled")
key(alone,"p"); key(alone," "); pump(clock+5)
assert(#alone.sound>0,"solo playback works without modem")
key(alone,"q")
key(host,"p"); key(host,"h"); pump(clock+100)
local initial=assert(statePacket(11))
assert(initial.track==false and initial.seq==1)
key(guest,"p"); key(guest,"j"); input(guest,initial.code); pump(clock+100)
assert(has(guest,"LISTENING") and has(guest,"2 listening"),"guest joined")
key(host,"p"); key(guest,"p")
-- Host starts a coordinated queue directly from search results.
key(host,"f"); enqueue(host,clock,"paste","Synthetic"); pump(clock)
enqueue(host,clock,"key",1); pump(clock)
key(host," "); pump(clock+50)
local first=assert(statePacket(11))
assert(first.track=="Synthetic A.dfpwm" and first.startAt>clock)
assert(#host.sound==0 and #guest.sound==0,"future start honored")
pump(first.startAt+100)
assert(#host.sound==1 and #guest.sound==1,"both played")
assert(math.abs(host.sound[1].at-guest.sound[1].at)<=50,"host guest start timing")
key(guest,"f"); enqueue(guest,clock,"paste","Synthetic B"); pump(clock)
assert(has(guest,"1 matches"),"guest can search while listening")
enqueue(guest,clock,"key",1); pump(clock)
enqueue(guest,clock,"key",1); pump(clock)
key(guest,"s"); pump(clock+100)
assert(statePacket(11).track==first.track,"guest cannot change or stop host playback")
assert(guest.urls[#guest.urls]:find("Synthetic%%20A"),"guest continues host track")
-- Wait more than two seconds, then third device joins current track.
pump(first.startAt+2300)
key(late,"p"); key(late,"j"); input(late,initial.code); pump(clock+1500)
assert(#late.sound>0 and late.sound[1].byte>1,"late listener catches up to current track")
assert(has(late,"3 listening"),"member count propagated")
-- Host skips. Both listeners must stop old audio and start new together.
enqueue(host,clock,"key",5); pump(clock+100)
local second=assert(statePacket(11))
assert(second.track=="Synthetic B.dfpwm" and second.seq>first.seq)
local h,g,l=#host.sound,#guest.sound,#late.sound
pump(second.startAt+100)
assert(#host.sound==h+1 and #guest.sound==g+1 and #late.sound==l+1,"skip synchronized")
assert(math.abs(host.sound[h+1].at-late.sound[l+1].at)<=50,"late client now synchronized")
key(host,"s"); pump(clock+100)
local stopped=assert(statePacket(11)); assert(stopped.track==false)
h,g,l=#host.sound,#guest.sound,#late.sound
pump(clock+1000)
assert(#host.sound==h and #guest.sound==g and #late.sound==l,"host stop propagated")
-- Guest leaves independently.
key(guest,"p"); key(guest,"l"); pump(clock+1100)
assert(has(guest,"Create party"),"guest left")
assert(statePacket(11).count==2,"guest removed from count")
-- Lost contact returns the guest to solo.
late.mute=true
pump(clock+12000)
assert(has(late,"Create party"),"connection timeout exits party")
assert(statePacket(11).count==1,"stale listener removed")
-- Rejoin and host closes the room.
late.mute=false; key(late,"j"); input(late,initial.code); pump(clock+100)
assert(has(late,"LISTENING"))
key(host,"p"); key(host,"l"); pump(clock+100)
assert(has(late,"Create party"),"host close propagates")
assert(not host.open[43817] and not late.open[43817],"owned modem channels closed")
-- Host-only room progresses naturally at EOF; followers wait instead of
-- independently continuing their own playlists.
key(host,"h"); pump(clock+100)
local newCode=assert(statePacket(11)).code
key(late,"j"); input(late,newCode); pump(clock+100)
key(host,"p"); key(host," "); pump(clock+100)
local a=assert(statePacket(11))
assert(a.track=="Synthetic A.dfpwm")
pump(a.startAt+20500)
local b=assert(statePacket(11))
assert(b.track=="Synthetic B.dfpwm" and b.seq==a.seq+1,"host automatically advances")
pump(b.startAt+100)
assert(host.sound[#host.sound].byte==1 and late.sound[#late.sound].byte==1,"guest follows automatic advance")
key(host,"q"); pump(clock+100)
assert(has(late,"Create party"),"quit announces party end")
for _,p in ipairs(packets) do assert(p.audio==nil and p.url==nil,"no audio or arbitrary URLs in messages") end
print("PASS: solo/no modem, create/join, synchronized start, guest permissions, late join, skip/stop, automatic advance, member leave, timeout, host close, channel cleanup.")

-- Search behavior on wide and pocket screens. No real music files or downloads.
local catalog={"Test Aurora - Bright Sky.dfpwm","Test Orion - Red Sky.dfpwm",
    "Bôa Demo - Violet.dfpwm","Quiet - Moon [Demo].dfpwm"}
local wide=device(51,false,51,19,catalog)
local pocket=device(52,false,26,20,catalog)
local function event(d,...) enqueue(d,clock,...); pump(clock) end
key(wide,"f")
event(wide,"paste","SKY ORION")
assert(has(wide,"Search  (1)") and has(wide,"Red Sky") and not has(wide,"Bright Sky"),"case-insensitive tokens in any order")
event(wide,"key",1) -- Finish entry; must not start playback.
assert(wide.reads==0,"Enter finishes editing without starting music")
event(wide,"key",1) -- Play selected result.
assert(wide.urls[#wide.urls]:find("Test%%20Orion"),"correct filtered result plays")
local playingReads=wide.reads
local playingStops=wide.stops
event(wide,"key",9) -- Escape clears filter, not playback.
assert(has(wide,"All Songs  (4)") and wide.reads==playingReads and wide.stops==playingStops,"clear preserves playback")
key(wide,"f")
event(wide,"paste","[demo]") -- Literal metacharacters must not become Lua patterns.
assert(has(wide,"Search  (1)") and has(wide,"Quiet"),"punctuation search")
key(wide,"q") -- While editing, q is text, not quit.
assert(has(wide,"Search  (0)") and has(wide,"No matching songs"),"live no-results state")
event(wide,"key",10)
assert(has(wide,"Search  (1)"),"backspace updates results")
event(wide,"key",9)
key(wide,"f"); event(wide,"paste","boa")
assert(has(wide,"Search  (1)") and has(wide,"Violet"),"accent-insensitive matching")
event(wide,"key",1)
event(wide,"mouse_click",1,2,4) -- All Songs playlist selection clears search.
assert(has(wide,"All Songs  (4)"),"choosing playlist clears search")
key(wide,"q")
-- Open the pocket Songs tab and click the visible search control.
event(pocket,"mouse_click",1,9,20)
assert(has(pocket,"Search") and not has(pocket,"[F] Find"),"pocket Search control visible")
event(pocket,"mouse_click",1,21,2)
assert(has(pocket,"SEARCH"),"pocket search button opens field")
local clears,blits=pocket.clears,pocket.blits
key(pocket,"s")
assert(pocket.clears==clears and pocket.blits>blits and pocket.blits-blits<20,"search redraws only changed rows")
event(pocket,"paste","ky")
assert(pocket.clears==clears,"search typing must never clear the terminal")
assert(has(pocket,"2 matches") and has(pocket,"Bright Sky") and has(pocket,"Red Sky"),"pocket live search")
event(pocket,"key",1)
event(pocket,"key",3) -- Select second matched song.
event(pocket,"key",1)
assert(pocket.urls[#pocket.urls]:find("Test%%20Orion"),"pocket filtered selection plays correct track")
key(pocket,"f")
event(pocket,"mouse_click",1,22,3)
assert(has(pocket,"All Songs") and not has(pocket,"SEARCH"),"clear button restores complete library")
key(pocket,"q")
print("PASS: desktop and pocket live search, multiple terms, case and accents, literal punctuation, paste, editing and clear, correct selection, playback preservation, and party compatibility.")

-- Volume must affect the actual signed PCM samples, not just the speaker argument.
local volume=device(61,false,26,20,nil,2.7) -- legacy 270% setting
volume.limitAudio=true
event(volume,"mouse_click",1,23,20) -- More settings
assert(has(volume,"100%"),"old above-range setting must clamp to 100%")
key(volume,"+"); assert(has(volume,"100%"),"volume cannot go over 100")
event(volume,"mouse_click",1,24,4); input(volume,"50")
assert(has(volume,"50%") and volume.saved==0.5,"exact volume entry")
key(volume," "); pump(clock+10)
assert(volume.sound[1].volume==1 and volume.sound[1].positive==25 and volume.sound[1].negative==-25,"50% scales signed PCM to quarter amplitude")
local vReads=volume.reads
local vStops=volume.stops
event(volume,"mouse_click",1,24,4); input(volume,"0")
pump(clock+550)
assert(volume.sound[#volume.sound].positive==0 and volume.sound[#volume.sound].negative==0,"0% is silence")
assert(volume.reads==vReads and volume.stops==vStops,"adjusting volume does not restart song")
key(volume,"-"); assert(has(volume,"0%"),"volume cannot go below zero")
event(volume,"mouse_click",1,24,4); input(volume,"100%")
pump(clock+550)
assert(volume.sound[#volume.sound].positive==100 and volume.sound[#volume.sound].negative==-100,"100% restores unscaled samples")
event(volume,"mouse_click",1,24,4); input(volume,"999")
assert(has(volume,"100%"),"invalid percent rejected")
key(volume,"-"); assert(has(volume,"95%") and volume.saved==0.95,"five percentage point adjustment")
key(volume,"q")
-- Host and listener independently adjust digital gain without desynchronizing.
local vh=device(71,true,51,19)
local vg=device(72,true,26,20)
key(vh,"p"); key(vh,"h"); pump(clock+100)
local vcode=assert(statePacket(71)).code
key(vg,"p"); key(vg,"j"); input(vg,vcode); pump(clock+100)
key(vg,"p") -- More settings
event(vg,"mouse_click",1,24,4); input(vg,"50")
key(vh,"p"); key(vh," "); pump(clock+100)
local vp=assert(statePacket(71))
pump(vp.startAt+100)
assert(vh.sound[1].positive==100 and vg.sound[1].positive==25,"party guests have independent digital volume")
assert(vh.sound[1].at==vg.sound[1].at,"volume does not affect synchronized start")
key(vh,"q"); pump(clock+100); key(vg,"q")
print("PASS: digital gain in solo and party playback, 0–100% limits, migration, exact entry, live volume changes without restart, and no search frame clears.")
