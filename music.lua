-- MUSIC PLAYER v4 | Advanced Noisy Pocket Computer + desktop support
-- Streams user-managed DFPWM files; playlists are saved on this computer.
local dfpwm = require("cc.audio.dfpwm")
local speaker = peripheral.find("speaker")
if not speaker then print("Connect a CC:Tweaked speaker first."); return end

local REPO = "StarTraveler24/Music"
local API = "https://api.github.com/repos/" .. REPO .. "/contents?ref=main"
local RAW = "https://raw.githubusercontent.com/" .. REPO .. "/main/"
local CONFIG = "/.music_player_v3"
local fallback = {
    "Hes a Pirate.dfpwm",
    "Joji - PIXELATED KISSES.dfpwm",
    "King Von - Armed & Dangerous (Official Video).dfpwm",
    "Rewrite Sonic - cool part - VS Rewrite_ ROUND 2.dfpwm",
    "Bobby Helms - Jingle Bell Rock (Official Video).dfpwm",
    "Wham! - Last Christmas (Official Video).dfpwm"
}
local function clamp(n, lo, hi) return math.max(lo, math.min(hi, n)) end
local function encode(s)
    return (s:gsub("([^%w%-%._~])", function(c)
        return string.format("%%%02X", c:byte())
    end))
end
local function title(file)
    local s = file:sub(1, -7):gsub("%s*%(Official Video%)", "")
    if s == "Hes a Pirate" then return "He's a Pirate" end
    if s == "Rewrite Sonic - cool part - VS Rewrite_ ROUND 2" then
        return "Rewrite Sonic - ROUND 2"
    end
    return s
end
local function holiday(file)
    local s = file:lower()
    for _, word in ipairs({
        "christmas", "xmas", "jingle bell", "santa", "silent night",
        "deck the hall", "winter wonderland", "let it snow", "o holy night",
        "carol of the bells", "rudolph", "frosty the snowman", "feliz navidad",
        "sleigh ride", "holy night", "joy to the world", "little drummer boy",
        "white christmas", "holiday"
    }) do
        if s:find(word, 1, true) then return true end
    end
    return false
end

local config = {lists={}, christmasAdd={}, christmasHide={}, volume=1, shuffle=false, loop="off"}
pcall(function()
    if fs.exists(CONFIG) then
        local h = assert(fs.open(CONFIG, "r"))
        local data = textutils.unserialize(h.readAll()); h.close()
        if type(data) == "table" then
            for _, k in ipairs({"lists","christmasAdd","christmasHide"}) do
                if type(data[k]) == "table" then config[k] = data[k] end
            end
            if type(data.volume) == "number" then config.volume = clamp(data.volume,0,3) end
            config.shuffle = data.shuffle == true
            if data.loop == "all" or data.loop == "one" then config.loop = data.loop end
        end
    end
end)
local message = ""
local function save()
    local ok = pcall(function()
        local h = assert(fs.open(CONFIG, "w"))
        h.write(textutils.serialize(config)); h.close()
    end)
    if not ok then message = "Could not save local settings." end
end
local songs, libraryState = {}, "Loading"
local function loadSongs()
    local ok, files = pcall(function()
        local r, err = http.get(API, {["Accept"]="application/vnd.github+json",
            ["User-Agent"]="CC-Tweaked-Music-Player"})
        if not r then error(err or "GitHub unavailable") end
        local data = r.readAll(); r.close()
        local result = textutils.unserializeJSON(data)
        if type(result) ~= "table" or result.message then error("Invalid response") end
        local names = {}
        for _, item in ipairs(result) do
            if item.type == "file" and type(item.name) == "string"
                and item.name:lower():match("%.dfpwm$") then
                names[#names+1] = item.name
            end
        end
        return names
    end)
    if ok or #songs == 0 then
        songs = {}
        for _, file in ipairs(ok and files or fallback) do
            songs[#songs+1] = {id=file, name=title(file), url=RAW..encode(file)}
        end
        table.sort(songs, function(a,b) return a.name:lower()<b.name:lower() end)
    end
    libraryState = ok and "LIVE" or "CACHED"
    return ok
end
local function names()
    local out = {"All Songs","Christmas"}
    for n, ids in pairs(config.lists) do
        if type(n)=="string" and type(ids)=="table" then out[#out+1]=n end
    end
    table.sort(out, function(a,b)
        if a=="All Songs" then return b~="All Songs" end
        if b=="All Songs" then return false end
        if a=="Christmas" then return b~="Christmas" end
        if b=="Christmas" then return false end
        return a:lower()<b:lower()
    end)
    return out
end
local function tracks(name)
    local out = {}
    for _, song in ipairs(songs) do
        local included = name=="All Songs"
        if name=="Christmas" then
            included=(holiday(song.id) or config.christmasAdd[song.id])
                and not config.christmasHide[song.id]
        elseif config.lists[name] then
            included=config.lists[name][song.id]
        end
        if included then out[#out+1]=song end
    end
    return out
end

local view, selected, songScroll, listScroll = "All Songs", 1, 0, 0
local queue, queueIndex, queueName = {}, 0, ""
local current, previous, state = nil, nil, "STOPPED"
local revision, running = 0, true
local function uiUpdate() os.queueEvent("music_render") end
local function nextRevision()
    revision=revision+1
    os.queueEvent("music_command")
    uiUpdate()
end
local function stop()
    current=nil
    state="STOPPED"
    speaker.stop()
    nextRevision()
end
local function startIndex(i)
    if not queue[i] then stop(); return end
    queueIndex=i; current=queue[i]; previous=current
    state="CONNECTING"; message=""
    speaker.stop()
    nextRevision()
end
local function shuffleTail(first)
    for i=#queue,first+1,-1 do
        local j=math.random(first,i)
        queue[i],queue[j]=queue[j],queue[i]
    end
end
local function playSelected()
    local t=tracks(view)
    if not t[selected] then message="No song selected."; return end
    queue=t; queueName=view
    local index=selected
    if config.shuffle then
        queue[1],queue[index]=queue[index],queue[1]
        shuffleTail(2); index=1
    end
    startIndex(index)
end
local function skip(dir, automatic)
    if not current then
        if not automatic then playSelected() end
        return
    end
    if automatic and config.loop=="one" then startIndex(queueIndex); return end
    local nextIndex=queueIndex+dir
    if nextIndex<1 or nextIndex>#queue then
        if not automatic or config.loop=="all" then
            nextIndex=nextIndex<1 and #queue or 1
        else stop(); return end
    end
    startIndex(nextIndex)
end

-- The playback worker and GUI receive the same events through parallel.
-- Volume changes apply to the next audio buffer; stop/next interrupt the queue.
local function worker()
    while running do
        if not current then
            os.pullEvent("music_command")
        else
            local song, token = current, revision
            local response
            local ok, err=pcall(function()
                local why
                response,why=http.get(song.url,nil,true)
                if not response then error(why or "Unable to load song") end
                if token~=revision then return end
                state="PLAYING"; uiUpdate()
                local decoder=dfpwm.make_decoder()
                while token==revision do
                    local chunk=response.read(16384)
                    if not chunk or #chunk==0 then break end
                    local buffer=decoder(chunk)
                    while token==revision do
                        if speaker.playAudio(buffer,config.volume) then break end
                        os.pullEvent()
                    end
                end
                if token==revision then
                    -- Let the last queued samples finish, but remain interruptible.
                    local timer=os.startTimer(3)
                    while token==revision do
                        local e,id=os.pullEvent()
                        if e=="timer" and id==timer then break end
                    end
                end
            end)
            if response then pcall(response.close) end
            if token==revision then
                if not ok then
                    stop(); message="Playback failed: "..tostring(err); uiUpdate()
                else
                    skip(1,true)
                end
            end
        end
    end
end

-- Terminal GUI (mouse + keyboard). All drawing is clipped to the screen.
local C=colors
local colored=term.isColor()
local P={
    bg=C.black, panel=colored and C.gray or C.black,
    muted=C.lightGray, line=C.gray, text=C.white,
    accent=colored and C.cyan or C.white,
    selected=colored and C.blue or C.lightGray,
    selectedText=colored and C.white or C.black,
    positive=colored and C.lime or C.white
}
local W,H=term.getSize()
local buttons={}
local pocketLists=false
local listCursor=1
local function cut(s,w)
    s=tostring(s or "")
    if w<=0 then return "" end
    if #s<=w then return s end
    if w<=3 then return s:sub(1,w) end
    return s:sub(1,w-3).."..."
end
local function draw(x,y,s,fg,bg,width)
    if y<1 or y>H or x<1 or x>W then return end
    local n=math.min(width or #tostring(s),W-x+1)
    if n<1 then return end
    s=cut(s,n)
    if width then s=s..string.rep(" ",n-#s) end
    term.setCursorPos(x,y); term.setTextColor(fg or P.text)
    term.setBackgroundColor(bg or P.bg); term.write(s)
end
local function button(x,y,label,action,active)
    local text=" "..label.." "
    if x+#text-1<=W and y>=1 and y<=H then
        draw(x,y,text,active and P.selectedText or P.text,
            active and P.selected or P.panel)
        buttons[#buttons+1]={x=x,y=y,w=#text,act=action}
    end
    return x+#text+1
end
local function chooseView(name)
    view=name; selected=1; songScroll=0; message=""; pocketLists=false
end
local function prompt(label, options)
    term.setBackgroundColor(P.bg); term.setTextColor(P.text); term.clear()
    draw(2,2,label,P.accent)
    local y=4
    if options then
        for i,n in ipairs(options) do
            if y>H-3 then break end
            draw(2,y,i..". "..n,P.text); y=y+1
        end
    end
    draw(2,H-2,"Enter a name or number:",P.muted)
    term.setCursorPos(2,H-1); term.setTextColor(P.text)
    local s=read()
    return s and s:match("^%s*(.-)%s*$") or ""
end
local function createList()
    local n=prompt("Create playlist")
    if n=="" then return end
    if #n>30 then message="Playlist names: max 30 characters."; return end
    for _, old in ipairs(names()) do
        if old:lower()==n:lower() then message="Playlist already exists."; return end
    end
    config.lists[n]={}; save(); chooseView(n); message="Playlist created."
end
local function addSelected()
    local song=tracks(view)[selected]
    if not song then message="Select a song first."; return end
    local available=names(); table.remove(available,1)
    local answer=prompt("Add selected song to playlist",available)
    if answer=="" then return end
    local dest=available[tonumber(answer) or 0]
    if not dest then
        for _, n in ipairs(available) do if n:lower()==answer:lower() then dest=n end end
    end
    if not dest then message="Playlist not found."; return end
    if dest=="Christmas" then
        config.christmasAdd[song.id]=true; config.christmasHide[song.id]=nil
    else config.lists[dest][song.id]=true end
    save(); message="Added to "..dest
end
local function removeSelected()
    local song=tracks(view)[selected]
    if view=="All Songs" or not song then message="Select a song in a playlist."; return end
    if view=="Christmas" then
        config.christmasAdd[song.id]=nil; config.christmasHide[song.id]=true
    else config.lists[view][song.id]=nil end
    save(); message="Removed from playlist."
end
local function refresh()
    message="Refreshing library..."; uiUpdate()
    if loadSongs() then message="Song library updated." else message="GitHub unavailable; using saved list." end
end
local function toggle()
    if current then stop() else playSelected() end
end
local function changeVolume(delta)
    config.volume=clamp(math.floor((config.volume+delta)*10+0.5)/10,0,3); save()
end
local function toggleShuffle()
    config.shuffle=not config.shuffle
    if current and config.shuffle then shuffleTail(queueIndex+1) end
    save()
end
local function toggleLoop()
    config.loop=({off="all",all="one",one="off"})[config.loop]; save()
end
local side, top, rows, listRows=0,0,0,0
local function splitTrack(song)
    if not song then return "", "" end
    local artist, name=song.name:match("^(.-) %- (.+)$")
    if artist then return artist,name end
    return "",song.name
end
local function showLists()
    pocketLists=not pocketLists
    if pocketLists then
        for i,n in ipairs(names()) do
            if n==view then listCursor=i; break end
        end
    end
    message=""
end
local function renderPocket()
    side=0
    top=5
    rows=math.max(1,math.floor((H-12)/2))
    listRows=math.max(1,H-12)
    local t=tracks(view)
    local list=names()
    selected=clamp(selected,1,math.max(1,#t))
    songScroll=clamp(songScroll,0,math.max(0,#t-rows))
    listCursor=clamp(listCursor,1,#list)
    listScroll=clamp(listScroll,0,math.max(0,#list-listRows))

    draw(1,1," MUSIC",P.accent,P.panel,W)
    local live=libraryState.." "..#songs
    draw(math.max(8,W-#live),1,live,P.positive,P.panel)
    local x=1
    x=button(x,2,pocketLists and "Songs" or "Lists",showLists,pocketLists)
    x=button(x,2,"Refresh",refresh)
    x=button(x,2,"Quit",function() running=false; stop() end)

    draw(1,3,pocketLists and " YOUR PLAYLISTS" or (" "..view.." ("..#t..")"),
        P.accent,P.bg,W)
    draw(1,4,string.rep("-",W),P.line)

    if pocketLists then
        for i=1,listRows do
            local idx=listScroll+i
            local name=list[idx]
            if name then
                local y=top+i-1
                local count=tostring(#tracks(name))
                local active=idx==listCursor
                local fg=active and P.selectedText or P.text
                local bg=active and P.selected or P.panel
                draw(1,y,(name==view and "* " or "  ")..cut(name,W-#count-4),fg,bg,W)
                draw(W-#count,y,count,fg,bg)
                buttons[#buttons+1]={x=1,y=y,w=W,act=function()
                    listCursor=idx; chooseView(name)
                end}
            end
        end
    else
        if #t==0 then draw(2,top,"No songs in playlist",P.muted,P.bg,W-2) end
        for i=1,rows do
            local idx=songScroll+i
            local song=t[idx]
            if song then
                local y=top+(i-1)*2
                local active=idx==selected
                local playing=current and current.id==song.id
                local artist,name=splitTrack(song)
                local bg=active and P.selected or (i%2==0 and P.panel or P.bg)
                local fg=active and P.selectedText or P.text
                draw(1,y,(playing and ">" or " ").." "..name,fg,bg,W)
                draw(1,y+1,"  "..(artist~="" and artist or "Instrumental / Other"),
                    active and P.selectedText or P.muted,bg,W)
                for yy=y,y+1 do
                    buttons[#buttons+1]={x=1,y=yy,w=W,act=function()
                        if selected==idx then playSelected() else selected=idx end
                    end}
                end
            end
        end
    end
    local count=pocketLists and #list or #t
    local offset=pocketLists and listScroll or songScroll
    local visible=pocketLists and listRows or rows
    local function scroll(n)
        if pocketLists then listScroll=listScroll+n else songScroll=songScroll+n end
    end
    x=1
    x=button(x,H-7,"Up",function() scroll(-visible) end)
    x=button(x,H-7,"Down",function() scroll(visible) end)
    local range=count==0 and "0/0" or ((offset+1).."-"..math.min(offset+visible,count).."/"..count)
    draw(W-#range,H-7,range,P.muted)
    x=1
    if pocketLists then
        x=button(x,H-6,"+ New",createList)
        x=button(x,H-6,"Back",showLists)
    else
        x=button(x,H-6,"+ Add",addSelected)
        x=button(x,H-6,"Remove",removeSelected)
    end
    local artist,name=splitTrack(current or previous)
    local status=current and state or "STOPPED"
    draw(1,H-5," "..status..(artist~="" and " | "..artist or ""),
        current and P.positive or P.muted,P.panel,W)
    draw(1,H-4," "..(name~="" and name or "Choose a song"),P.text,P.panel,W)
    x=1
    x=button(x,H-3,"|<",function() skip(-1,false) end)
    x=button(x,H-3,current and "STOP" or "PLAY",toggle,current~=nil)
    x=button(x,H-3,">|",function() skip(1,false) end)
    x=1
    x=button(x,H-2,"-",function() changeVolume(-0.1) end)
    local vol=math.floor(config.volume*100+0.5).."%"
    draw(x,H-2,"Vol "..vol,P.text,P.bg,12)
    x=button(x+12,H-2,"+",function() changeVolume(0.1) end)
    x=1
    x=button(x,H-1,config.shuffle and "Shuffle ON" or "Shuffle OFF",toggleShuffle,config.shuffle)
    x=button(x,H-1,"Loop:"..config.loop:upper(),toggleLoop,config.loop~="off")
    draw(1,H,message~="" and message or (pocketLists and "Tap a playlist" or "Tap song, then PLAY"),P.muted,P.bg,W)
end
local function render()
    W,H=term.getSize(); buttons={}
    term.setBackgroundColor(P.bg); term.clear(); term.setCursorBlink(false)
    if W>=24 and H>=18 and W<38 then renderPocket(); return end
    if W<38 or H<14 then
        draw(1,1,"Music v4",P.accent)
        draw(1,3,"Screen too small. Need 24x18.")
        draw(1,4,"Press Q to quit.")
        return
    end
    side=math.min(17,math.max(12,math.floor(W*0.31)))
    top=4; rows=H-10; listRows=rows
    local contentX=side+2
    local contentWidth=W-side-1
    local list=names(); local t=tracks(view)
    selected=clamp(selected,1,math.max(1,#t))
    songScroll=clamp(songScroll,0,math.max(0,#t-rows))
    listScroll=clamp(listScroll,0,math.max(0,#list-listRows))
    draw(1,1," MUSIC / PLAYER",P.accent,P.panel,W)
    local status=libraryState.."  "..#songs.." tracks"
    draw(W-#status,1,status,P.positive,P.panel)
    draw(1,2," PLAYLISTS",P.muted,P.bg,side)
    draw(contentX,2,view.."  ("..#t..")",P.accent,P.bg,contentWidth)
    draw(1,3,string.rep("-",side),P.line)
    draw(contentX,3,string.rep("-",contentWidth),P.line)
    for i=1,rows do
        local y=top+i-1
        local name=list[listScroll+i]
        if name then
            draw(1,y,(name==view and "> " or "  ")..name,
                name==view and P.selectedText or P.text,
                name==view and P.selected or P.panel,side)
            buttons[#buttons+1]={x=1,y=y,w=side,act=function() chooseView(name) end}
        else draw(1,y,"",P.text,P.panel,side) end
        local idx=songScroll+i; local s=t[idx]
        if s then
            local prefix=current and current.id==s.id and "> " or "  "
            local active=idx==selected
            draw(contentX,y,prefix..s.name,active and P.selectedText or P.text,
                active and P.selected or P.bg,contentWidth)
            buttons[#buttons+1]={x=contentX,y=y,w=contentWidth,act=function()
                if selected==idx then playSelected() else selected=idx end
            end}
        end
    end
    if #t==0 then draw(contentX,top,"No songs in playlist.",P.muted,P.bg,contentWidth) end
    local y=H-6
    local x=1
    x=button(x,y,"+ New",createList)
    x=button(x,y,"Add",addSelected)
    x=button(x,y,"Remove",removeSelected)
    x=button(x,y,"Refresh",refresh)
    draw(1,H-5,string.rep("-",W),P.line)
    draw(1,H-4,(current and " "..state..": " or " STOPPED: ")..(current and current.name or previous and previous.name or "Choose a song"),
        current and P.positive or P.muted,P.panel,W)
    x=1
    x=button(x,H-3,"|<",function() skip(-1,false) end)
    x=button(x,H-3,current and "STOP" or "PLAY",toggle,current~=nil)
    x=button(x,H-3,">|",function() skip(1,false) end)
    x=button(x,H-3,"-",function() changeVolume(-0.1) end)
    x=button(x,H-3,math.floor(config.volume*100+0.5).."%",function() changeVolume(0) end)
    x=button(x,H-3,"+",function() changeVolume(0.1) end)
    x=1
    x=button(x,H-2,config.shuffle and "Shuffle ON" or "Shuffle OFF",toggleShuffle,config.shuffle)
    x=button(x,H-2,"Loop "..config.loop:upper(),toggleLoop,config.loop~="off")
    x=button(x,H-2,"Quit",function() running=false; stop() end)
    draw(1,H-1,message~="" and message or (current and "Queue: "..queueName.." "..queueIndex.."/"..#queue or "Click a song, then Play."),P.muted,P.bg,W)
    draw(1,H,"Enter Play | S Stop | Tab Lists | Q Quit",P.muted,P.bg,W)
end
local function moveSong(delta)
    local n=#tracks(view)
    selected=clamp(selected+delta,1,math.max(1,n))
    if selected<=songScroll then songScroll=selected-1 end
    if selected>songScroll+rows then songScroll=selected-rows end
end
local function cycleList()
    local list=names()
    for i,n in ipairs(list) do
        if n==view then
            local j=i%#list+1; chooseView(list[j])
            if j<=listScroll then listScroll=j-1 end
            if j>listScroll+listRows then listScroll=j-listRows end
            return
        end
    end
end
local function gui()
    render()
    while running do
        local e,a,b,c=os.pullEvent()
        if e=="mouse_click" and a==1 then
            for _, hit in ipairs(buttons) do
                if c==hit.y and b>=hit.x and b<hit.x+hit.w then hit.act(); break end
            end
        elseif e=="mouse_scroll" then
            if (W<38 and pocketLists) or (W>=38 and b<=side) then listScroll=listScroll+a else songScroll=songScroll+a end
        elseif e=="key" then
            if W<38 and pocketLists and (a==keys.up or a==keys.down or a==keys.pageUp or a==keys.pageDown) then
                local delta=(a==keys.up and -1) or (a==keys.down and 1)
                    or (a==keys.pageUp and -listRows) or listRows
                listCursor=clamp(listCursor+delta,1,#names())
                if listCursor<=listScroll then listScroll=listCursor-1 end
                if listCursor>listScroll+listRows then listScroll=listCursor-listRows end
            elseif W<38 and pocketLists and a==keys.enter then chooseView(names()[listCursor])
            elseif a==keys.up then moveSong(-1)
            elseif a==keys.down then moveSong(1)
            elseif a==keys.pageUp then moveSong(-rows)
            elseif a==keys.pageDown then moveSong(rows)
            elseif a==keys.enter then playSelected()
            elseif a==keys.tab then cycleList()
            elseif a==keys.left then skip(-1,false)
            elseif a==keys.right then skip(1,false) end
        elseif e=="char" then
            local ch=a:lower()
            if ch=="q" then running=false; stop()
            elseif ch=="s" then stop()
            elseif ch=="l" and W<38 then showLists()
            elseif ch=="r" then refresh()
            elseif ch=="n" then createList()
            elseif ch=="a" then addSelected()
            elseif ch=="d" then removeSelected()
            elseif ch==" " then toggle()
            elseif ch=="+" or ch=="=" then changeVolume(0.1)
            elseif ch=="-" then changeVolume(-0.1) end
        end
        if running and (e=="mouse_click" or e=="mouse_scroll" or e=="key"
            or e=="char" or e=="term_resize" or e=="music_render") then render() end
    end
end

term.setBackgroundColor(P.bg); term.setTextColor(P.text); term.clear()
term.setCursorPos(1,1); print("Loading music library...")
loadSongs()
local ok, err=pcall(function() parallel.waitForAny(gui,worker) end)
speaker.stop()
term.setBackgroundColor(colors.black); term.setTextColor(colors.white)
term.clear(); term.setCursorPos(1,1)
if not ok and tostring(err)~="Terminated" then print("Music player error: "..tostring(err))
else print("Music player closed.") end
