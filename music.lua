-- MUSIC PLAYER v9 | Reliable volume, flicker-free UI, search, and listening parties
-- Streams user-managed DFPWM files; playlists are saved on this computer.
local dfpwm = require("cc.audio.dfpwm")
local speaker = peripheral.find("speaker")
if not speaker then print("Connect a CC:Tweaked speaker first."); return end

local REPO = "StarTraveler24/Music"
local API = "https://api.github.com/repos/" .. REPO .. "/contents?ref=main"
local RAW = "https://raw.githubusercontent.com/" .. REPO .. "/main/"
local CONFIG = "/.music_player_v3"
local fallback = {
    "Andy Williams - Its the Most Wonderful Time of the Year (Official Audio).dfpwm",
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
    local s = file:sub(1, -7):gsub("%s*%(Official Video%)", ""):gsub("%s*%(Official Audio%)", "")
    if s == "Hes a Pirate" then return "He's a Pirate" end
    s=s:gsub("^Andy Williams %- Its the", "Andy Williams - It's the")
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
        "white christmas", "holiday", "most wonderful time of the year"
    }) do
        if s:find(word, 1, true) then return true end
    end
    return false
end

local config = {lists={}, christmasAdd={}, christmasHide={}, volume=1, shuffle=false, loop="off", genreCatalogVersion=0, sortBy="title"}
pcall(function()
    if fs.exists(CONFIG) then
        local h = assert(fs.open(CONFIG, "r"))
        local data = textutils.unserialize(h.readAll()); h.close()
        if type(data) == "table" then
            for _, k in ipairs({"lists","christmasAdd","christmasHide"}) do
                if type(data[k]) == "table" then config[k] = data[k] end
            end
            if type(data.genreCatalogVersion) == "number" then config.genreCatalogVersion = data.genreCatalogVersion end
            if type(data.volume) == "number" and data.volume==data.volume then config.volume = clamp(math.floor(data.volume*100+0.5)/100,0,1) end
            if data.sortBy == "artist" then config.sortBy = "artist" end
            config.shuffle = data.shuffle == true
            if data.loop == "all" or data.loop == "one" then config.loop = data.loop end
        end
    end
end)
-- Preserve saved playlist membership when repository filenames are corrected.
local renamedTracks = {
    ["Blue Moon - Frank Sinatra.dfpwm"] = "Frank Sinatra - Blue Moon.dfpwm",
    ["I Don't Want To Set The World On Fire-The Ink Spots.dfpwm"] = "The Ink Spots - I Don't Want to Set the World on Fire.dfpwm",
    ["Anything Goes.dfpwm"] = "Cole Porter - Anything Goes.dfpwm",
    ["Big Iron.dfpwm"] = "Marty Robbins - Big Iron.dfpwm",
    ["The Wanderer.dfpwm"] = "Dion - The Wanderer.dfpwm",
    ["Uranium Fever.dfpwm"] = "Elton Britt - Uranium Fever.dfpwm",
    ["Everything In Its Right Place.dfpwm"] = "Radiohead - Everything in Its Right Place.dfpwm",
    ["Homeless in Heathrow.dfpwm"] = "Fartbarf - Homeless in Heathrow.dfpwm",
    ["ATWA - System of a Down.dfpwm"] = "System of a Down - ATWA.dfpwm",
    ["Aerials - System of a Down.dfpwm"] = "System of a Down - Aerials.dfpwm",
    ["Back in Black - ACDC.dfpwm"] = "ACDC - Back in Black.dfpwm",
    ["Cant Hold Us - Mackle More.dfpwm"] = "Macklemore & Ryan Lewis - Can't Hold Us.dfpwm",
    ["Duvet - boa.dfpwm"] = "bôa - Duvet.dfpwm",
    ["Hypnotise - System of a Down.dfpwm"] = "System of a Down - Hypnotize.dfpwm",
    ["Sombody I Used to Know -KimbraGotye .dfpwm"] = "Gotye feat. Kimbra - Somebody That I Used to Know.dfpwm",
    ["Super massive black hole - Muse.dfpwm"] = "Muse - Supermassive Black Hole.dfpwm",
    ["Teenagers - My Chemical Romance.dfpwm"] = "My Chemical Romance - Teenagers.dfpwm",
    ["Toxicity - System of a Down.dfpwm"] = "System of a Down - Toxicity.dfpwm",
    ["Wicked Game - Chris Isaak.dfpwm"] = "Chris Isaak - Wicked Game.dfpwm",
    ["Zombie - The Cranberries.dfpwm"] = "The Cranberries - Zombie.dfpwm",
}
local function migrateTrackIds(ids)
    for old, new in pairs(renamedTracks) do
        if ids[old] ~= nil then
            if ids[new] == nil then ids[new] = ids[old] end
            ids[old] = nil
        end
    end
end
for _, ids in pairs(config.lists) do
    if type(ids) == "table" then migrateTrackIds(ids) end
end
migrateTrackIds(config.christmasAdd)
migrateTrackIds(config.christmasHide)
local message = ""
local function save()
    local ok = pcall(function()
        local h = assert(fs.open(CONFIG, "w"))
        h.write(textutils.serialize(config)); h.close()
    end)
    if not ok then message = "Could not save local settings." end
end
-- Seed editable genre playlists once, preserving any existing custom membership.
-- Christmas remains the existing automatic holiday playlist.
local genreDefaults = {
    ["Metal & Rock"] = {
        "ACDC - Back in Black.dfpwm",
        "Avenged Sevenfold - Hail To The King [Official Music Video].dfpwm",
        "System Of A Down - I-E-A-I-A-I-O .dfpwm",
        "System of a Down - ATWA.dfpwm",
        "System of a Down - Aerials.dfpwm",
        "System of a Down - Hypnotize.dfpwm",
        "System of a Down - Toxicity.dfpwm",
    },
    ["Alternative Rock"] = {
        "Radiohead - Everything in Its Right Place.dfpwm",
        "Imagine Dragons - Bones (Official Music Video).dfpwm",
        "Muse - Supermassive Black Hole.dfpwm",
        "My Chemical Romance - Teenagers.dfpwm",
        "Måneskin - OFF MY FACE.dfpwm",
        "Stuck In the Sound - Lets Go [Official Video].dfpwm",
        "The Cranberries - Zombie.dfpwm",
        "bôa - Duvet.dfpwm",
    },
    ["Pop & Chill"] = {
        "Chris Isaak - Wicked Game.dfpwm",
        "Faouzia - Unethical (MAPHRA Vocal Cover).dfpwm",
        "Gotye feat. Kimbra - Somebody That I Used to Know.dfpwm",
        "Joji - PIXELATED KISSES.dfpwm",
        "Vanessa Carlton - A Thousand Miles.dfpwm",
    },
    ["Hip-Hop"] = {
        "Gorillaz - Feel Good Inc..dfpwm",
        "King Von - Armed & Dangerous (Official Video).dfpwm",
        "Macklemore & Ryan Lewis - Can't Hold Us.dfpwm",
        "Twenty One Pilots - Stressed Out (Lyrics).dfpwm",
    },
    ["Dance & Electronic"] = {
        "Gorillaz - DARE.dfpwm",
        "Fartbarf - Homeless in Heathrow.dfpwm",
        "Moliy , Silent Addy - Shake it to the max (Official Lyrics)..dfpwm",
    },
    ["Oldies"] = {
        "Ray Charles - Hit The Road Jack (Official Lyrics Video).dfpwm",
        "Tennessee Ernie Ford - 16 Tons.dfpwm",
    },
    ["Soundtracks"] = {
        "Hes a Pirate.dfpwm",
        "Rewrite Sonic - cool part - VS Rewrite_ ROUND 2.dfpwm",
        "Theme from Black Sails.dfpwm",
    },
    ["Traditional"] = {
        "Erika A German WW2 marching song.dfpwm",
        "Hava Nagila No Singing.dfpwm",
        "Havah Nagilah (Live).dfpwm",
    },
    ["Unsorted"] = {
        "Cold Steel.dfpwm",
        "I Aint the One.dfpwm",
        "pompa.dfpwm",
    },
}
local function seedGenres(defaults)
    for name, files in pairs(defaults) do
        local target = name
        for existing, ids in pairs(config.lists) do
            if type(existing) == "string" and type(ids) == "table"
                and existing:lower() == name:lower() then
                target = existing
                break
            end
        end
        if type(config.lists[target]) ~= "table" then config.lists[target] = {} end
        for _, file in ipairs(files) do
            config.lists[target][file] = true
        end
    end
end
if config.genreCatalogVersion < 1 then
    seedGenres(genreDefaults)
    config.genreCatalogVersion = 1
    save()
end
local genreAdditions = {
    ["Oldies"] = {
        "Cole Porter - Anything Goes.dfpwm",
        "Frank Sinatra - Blue Moon.dfpwm",
        "Dean Martin - Ain't That A Kick In The Head.dfpwm",
        "The Ink Spots - I Don't Want to Set the World on Fire.dfpwm",
        "The Ink Spots - It's All Over But The Crying.dfpwm",
        "Marty Robbins - Big Iron.dfpwm",
        "Elton Britt - Uranium Fever.dfpwm",
        "John Denver - Take Me Home, Country Roads.dfpwm",
        "Dion - The Wanderer.dfpwm",
    },
    ["Fallout Radio"] = {
        "Cole Porter - Anything Goes.dfpwm",
        "Frank Sinatra - Blue Moon.dfpwm",
        "Dean Martin - Ain't That A Kick In The Head.dfpwm",
        "The Ink Spots - I Don't Want to Set the World on Fire.dfpwm",
        "The Ink Spots - It's All Over But The Crying.dfpwm",
        "Marty Robbins - Big Iron.dfpwm",
        "Elton Britt - Uranium Fever.dfpwm",
        "Dion - The Wanderer.dfpwm",
        "Tennessee Ernie Ford - 16 Tons.dfpwm",
    },
    ["Country & Western"] = {
        "Marty Robbins - Big Iron.dfpwm",
        "Elton Britt - Uranium Fever.dfpwm",
        "John Denver - Take Me Home, Country Roads.dfpwm",
        "Tennessee Ernie Ford - 16 Tons.dfpwm",
    },
    ["Jazz & Swing"] = {
        "Cole Porter - Anything Goes.dfpwm",
        "Frank Sinatra - Blue Moon.dfpwm",
        "Dean Martin - Ain't That A Kick In The Head.dfpwm",
        "The Ink Spots - I Don't Want to Set the World on Fire.dfpwm",
        "The Ink Spots - It's All Over But The Crying.dfpwm",
    },
}
if config.genreCatalogVersion < 2 then
    seedGenres(genreAdditions)
    config.genreCatalogVersion = 2
    save()
end
-- Consolidate the original default playlists without discarding their saved edits.
-- User-created playlists with other names are not touched.
local consolidatedGenres = {
    ["Rock & Metal"] = {"Metal & Rock", "Alternative Rock"},
    ["Pop & Modern"] = {"Pop & Chill", "Hip-Hop", "Dance & Electronic", "Unsorted"},
    ["Classics & Themes"] = {"Oldies", "Fallout Radio", "Country & Western", "Jazz & Swing", "Soundtracks", "Traditional"},
}
if config.genreCatalogVersion < 3 then
    for name, sources in pairs(consolidatedGenres) do
        local target = name
        for existing, ids in pairs(config.lists) do
            if type(existing) == "string" and type(ids) == "table"
                and existing:lower() == name:lower() then
                target = existing
                break
            end
        end
        if type(config.lists[target]) ~= "table" then config.lists[target] = {} end
        local retire = {}
        for existing, ids in pairs(config.lists) do
            if type(existing) == "string" and type(ids) == "table" and existing ~= target then
                for _, source in ipairs(sources) do
                    if existing:lower() == source:lower() then
                        for file, included in pairs(ids) do
                            if included then config.lists[target][file] = true end
                        end
                        retire[#retire+1] = existing
                        break
                    end
                end
            end
        end
        for _, existing in ipairs(retire) do config.lists[existing] = nil end
    end
    config.genreCatalogVersion = 3
    save()
end
local songs, libraryState = {}, "Loading"
local function splitTrack(song)
    if not song then return "", "" end
    local artist, name=song.name:match("^(.-) %- (.+)$")
    if artist then return artist,name end
    return "",song.name
end
local function sortKey(s)
    return (s:lower():gsub("ô","o"):gsub("å","a"):gsub("Å","a"):gsub("Ô","o"))
end
local function sortSongs()
    table.sort(songs, function(a,b)
        local aa, at = splitTrack(a)
        local ba, bt = splitTrack(b)
        local ak = sortKey(config.sortBy == "artist" and (aa ~= "" and aa or at) or at)
        local bk = sortKey(config.sortBy == "artist" and (ba ~= "" and ba or bt) or bt)
        if ak ~= bk then return ak < bk end
        local an, bn = sortKey(a.name), sortKey(b.name)
        if an ~= bn then return an < bn end
        return a.id < b.id
    end)
end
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
        sortSongs()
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
-- Search is a temporary global library view, never a saved playlist.
local searchQuery, searchEditing = nil, false
local function searchKey(value)
    return sortKey(value):gsub("é","e"):gsub("É","e"):gsub("è","e"):gsub("È","e")
        :gsub("ä","a"):gsub("Ä","a"):gsub("ö","o"):gsub("Ö","o")
        :gsub("ü","u"):gsub("Ü","u"):gsub("ñ","n"):gsub("Ñ","n")
        :gsub("á","a"):gsub("Á","a"):gsub("í","i"):gsub("Í","i")
        :gsub("ó","o"):gsub("Ó","o"):gsub("ú","u"):gsub("Ú","u")
end
local function visibleTracks()
    if searchQuery==nil then return tracks(view) end
    local result={}
    local words={}
    for word in searchKey(searchQuery):gmatch("%S+") do words[#words+1]=word end
    for _, song in ipairs(songs) do
        local name,match=searchKey(song.name),true
        for _, word in ipairs(words) do
            if not name:find(word,1,true) then match=false; break end
        end
        if match then result[#result+1]=song end
    end
    return result
end

local queue, queueIndex, queueName = {}, 0, ""
local current, previous, state = nil, nil, "STOPPED"
local revision, running = 0, true
local function uiUpdate() os.queueEvent("music_render") end
-- Party packets carry only a library track ID and playback clock, never audio.
-- All devices use their own existing library and speaker.
local PARTY_PROTOCOL, PARTY_CHANNEL = "mcnet.music.party.v1", 43817
local PARTY_TIMEOUT, PARTY_LEAD = 10000, 4000
local party = {role="solo", members={}, count=1}
local function nowMs() return os.epoch("utc") end
local function partySend(kind, fields)
    if not party.modem or not party.code then return false end
    local packet={protocol=PARTY_PROTOCOL, code=party.code, kind=kind, sender=os.getComputerID()}
    for k,v in pairs(fields or {}) do packet[k]=v end
    local ok=pcall(party.modem.transmit,PARTY_CHANNEL,PARTY_CHANNEL,packet)
    return ok
end
local function partyOpen()
    local candidate, candidateName
    for _, n in ipairs(peripheral.getNames()) do
        local m=peripheral.wrap(n)
        if m and m.isWireless and m.transmit and m.open and m.isOpen and m.close then
            local ok, wireless=pcall(m.isWireless)
            if ok and wireless then
                candidate,candidateName=m,n
                if n:lower():find("ender",1,true) then break end
            end
        end
    end
    if not candidate then return false, "Connect a wireless or Ender Modem." end
    local wasOpen
    local ok=pcall(function()
        wasOpen=candidate.isOpen(PARTY_CHANNEL)
        candidate.open(PARTY_CHANNEL)
    end)
    if not ok then return false,"Could not open party modem." end
    party.modem,party.modemName,party.ownsChannel=candidate,candidateName,not wasOpen
    return true
end
local function partyClose()
    if party.modem and party.ownsChannel then pcall(party.modem.close,PARTY_CHANNEL) end
    party={role="solo",members={},count=1}
end
local function hostUpdate()
    if party.role~="host" then return end
    party.seq=party.seq+1
    party.track=current and current.id or false
    party.startAt=current and nowMs()+PARTY_LEAD or 0
end
local function partyAllowed()
    if party.role=="guest" or party.role=="joining" then
        message="Host controls playback. Leave to play solo."
        uiUpdate()
        return false
    end
    return true
end

local function nextRevision()
    revision=revision+1
    os.queueEvent("music_command")
    uiUpdate()
end
local function stop()
    current=nil
    state="STOPPED"
    speaker.stop()
    hostUpdate()
    nextRevision()
end
local function startIndex(i)
    if not queue[i] then stop(); return end
    queueIndex=i; current=queue[i]; previous=current
    state="CONNECTING"; message=""
    speaker.stop()
    hostUpdate()
    nextRevision()
end
local function shuffleTail(first)
    for i=#queue,first+1,-1 do
        local j=math.random(first,i)
        queue[i],queue[j]=queue[j],queue[i]
    end
end
local function playSelected()
    if not partyAllowed() then return end
    local t=visibleTracks()
    if not t[selected] then message="No song selected."; return end
    queue=t; queueName=searchQuery~=nil and "Search results" or view
    local index=selected
    if config.shuffle then
        queue[1],queue[index]=queue[index],queue[1]
        shuffleTail(2); index=1
    end
    startIndex(index)
end
local function skip(dir, automatic)
    if not partyAllowed() then return end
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

local function leaveParty(notify)
    if notify~=false then
        if party.role=="host" then partySend("closed")
        elseif party.role=="guest" then partySend("leave") end
    end
    partyClose()
    stop()
    queue,queueIndex,queueName={},0,""
end
local function createParty()
    if party.role~="solo" then return end
    local ok,why=partyOpen()
    if not ok then message=why; return end
    party.role="host"
    -- Host ID makes simultaneous room codes from different devices distinct.
    party.code=tostring(os.getComputerID()).."-"..string.format("%06d",math.random(0,999999))
    party.seq=0
    party.count=1
    if current then startIndex(queueIndex) else hostUpdate(); nextRevision() end
    message="Share this code with your friends."
end
local function joinParty(code)
    if party.role~="solo" then return end
    local host=code:match("^(%d+)%-%d%d%d%d%d%d$")
    if not host or #code>20 then message="Enter the host's full party code."; return end
    if tonumber(host)==os.getComputerID() then message="Use a different device to join."; return end
    local ok,why=partyOpen()
    if not ok then message=why; return end
    stop()
    party.role,party.code,party.host="joining",code,tonumber(host)
    party.lastSeen=nowMs()
    party.seq=-1
    partySend("join")
    message="Finding party..."
end
local function snapshot()
    if party.role~="host" then return end
    local n=1
    for id,seen in pairs(party.members) do
        if nowMs()-seen>PARTY_TIMEOUT then party.members[id]=nil else n=n+1 end
    end
    party.count=n
    partySend("state",{seq=party.seq,track=party.track,startAt=party.startAt,count=n})
end
local function acceptSnapshot(p)
    if p.sender~=party.host or type(p.seq)~="number" or p.seq<0 or p.seq%1~=0
        or p.seq>1e9 or p.seq<party.seq or type(p.startAt)~="number"
        or p.startAt~=p.startAt or p.startAt>nowMs()+30000
        or (p.track~=false and (type(p.track)~="string" or #p.track>255 or p.startAt<=0)) then return end
    party.lastSeen=nowMs()
    party.role="guest"
    if type(p.count)=="number" and p.count>=1 and p.count<=10000 then party.count=math.floor(p.count) end
    if p.seq==party.seq then return end
    party.seq,party.track,party.startAt=p.seq,p.track,p.startAt
    speaker.stop()
    current=nil
    queue,queueIndex,queueName={},0,"Party"
    state="WAITING"
    message=""
    if p.track then
        for _, song in ipairs(songs) do
            if song.id==p.track then current=song; break end
        end
        if current then
            queue,queueIndex={current},1
            previous=current
            state="SYNCING"
        else
            message="Track unavailable. Refresh library, then rejoin."
        end
    end
    nextRevision()
end
local function partyNetwork()
    local timer=os.startTimer(1)
    while running do
        local e,a,b,c,p=os.pullEvent()
        if party.role=="host" and e=="music_command" then
            snapshot()
        elseif e=="modem_message" and party.role~="solo" and a==party.modemName
            and b==PARTY_CHANNEL and type(p)=="table" and p.protocol==PARTY_PROTOCOL
            and p.code==party.code and type(p.sender)=="number" and p.sender%1==0
            and p.sender>=0 and p.sender~=os.getComputerID() then
            if party.role=="host" then
                if p.kind=="join" or p.kind=="presence" then
                    local fresh=not party.members[p.sender]
                    -- Bound member storage, and answer repeat joins on the normal heartbeat.
                    if not fresh or party.count<65 then
                        party.members[p.sender]=nowMs()
                        if fresh then snapshot(); uiUpdate() end
                    end
                elseif p.kind=="leave" then
                    party.members[p.sender]=nil; snapshot(); uiUpdate()
                end
            elseif p.sender==party.host then
                if p.kind=="state" then acceptSnapshot(p); uiUpdate()
                elseif p.kind=="closed" then leaveParty(false); message="Host ended the party."; uiUpdate() end
            end
        elseif e=="timer" and a==timer then
            timer=os.startTimer(1)
            if party.role=="host" then snapshot(); uiUpdate()
            elseif party.role=="joining" or party.role=="guest" then
                if nowMs()-party.lastSeen>PARTY_TIMEOUT then
                    local wasJoining=party.role=="joining"
                    leaveParty(false)
                    message=wasJoining and "Party not found. Check code and modem." or "Party connection lost."
                    uiUpdate()
                else partySend(party.role=="joining" and "join" or "presence") end
            end
        elseif e=="peripheral_detach" and party.role~="solo" and a==party.modemName then
            leaveParty(false); message="Party modem disconnected."; uiUpdate()
        end
    end
end

-- DFPWM stores eight samples per byte at 48 kHz (6,000 bytes/s).
-- Schedule half-second blocks against the server's UTC clock. Late listeners
-- skip to the next block boundary instead of starting the whole song over.
local PARTY_BYTES, PARTY_BLOCK_MS = 3000, 500
-- Set a fixed speaker gain/range; attenuate the signed PCM samples ourselves.
-- This works even when the speaker's volume argument is treated as an audio
-- source setting instead of a per-buffer gain. A squared fader curve makes
-- mid/low settings more audible as a change (50% -> 25% sample amplitude).
-- Preserve the unscaled buffer so a volume change while waiting to queue can
-- be applied from the original, without compounding attenuation.
local function queueAudio(buffer,token)
    local scaled,lastVolume
    while running and token==revision do
        local volume=config.volume
        if lastVolume~=volume then
            if volume>=1 then
                scaled=buffer
            else
                scaled={}
                local gain=volume*volume
                for i=1,#buffer do
                    local v=buffer[i]*gain
                    scaled[i]=v>=0 and math.floor(v+0.5) or math.ceil(v-0.5)
                end
            end
            lastVolume=volume
        end
        if speaker.playAudio(scaled,1) then return true end
        os.pullEvent()
    end
    return false
end

local function waitUntil(when,token)
    while running and token==revision and nowMs()<when do
        local timer=os.startTimer(math.max(0.05,(when-nowMs())/1000))
        while running and token==revision do
            local e,id=os.pullEvent()
            if e=="timer" and id==timer then break end
        end
        if os.cancelTimer then os.cancelTimer(timer) end
    end
    return running and token==revision
end
local function syncPlayback(response,token,startAt)
    local decoder=dfpwm.make_decoder()
    local offset=0
    local started=false
    local function discardTo(target)
        while token==revision and offset<target do
            local part=response.read(math.min(16384,target-offset))
            if not part or #part==0 then return false end
            offset=offset+#part
            -- Warm the DFPWM decoder using a small tail at the new position.
            if offset==target then decoder(part:sub(-1000)) end
        end
        return token==revision
    end
    local function catchUp()
        local blocks=math.max(0,math.ceil((nowMs()-startAt+150)/PARTY_BLOCK_MS))
        local target=blocks*PARTY_BYTES
        if target>offset then return discardTo(target) end
        return true
    end
    state="SYNCING"; uiUpdate()
    if nowMs()>startAt and not catchUp() then return end
    while running and token==revision do
        local due=startAt+offset/6
        if nowMs()>due+750 then
            speaker.stop()
            started=false
            decoder=dfpwm.make_decoder()
            if not catchUp() then return end
            due=startAt+offset/6
        end
        local chunk=response.read(PARTY_BYTES)
        if not chunk or #chunk==0 then
            waitUntil(due+100,token)
            return
        end
        local buffer=decoder(chunk)
        -- Only queue a little early to avoid cumulative buffer lead.
        if not waitUntil(due-(started and 100 or 0),token) then return end
        if not queueAudio(buffer,token) then return end
        if not running or token~=revision then return end
        if state~="PLAYING" then state="PLAYING"; uiUpdate() end
        started=true
        offset=offset+#chunk
    end
end

-- The playback worker and GUI receive the same events through parallel.
-- Volume changes apply to the next audio buffer; stop/next interrupt the queue.
local function worker()
    while running do
        if not current then
            os.pullEvent("music_command")
        else
            local song, token = current, revision
            local syncAt=party.role~="solo" and party.startAt or nil
            local response
            local ok, err=pcall(function()
                local why
                response,why=http.get(song.url,nil,true)
                if not response then error(why or "Unable to load song") end
                if token~=revision then return end
                if syncAt then syncPlayback(response,token,syncAt); return end
                state="PLAYING"; uiUpdate()
                local decoder=dfpwm.make_decoder()
                while token==revision do
                    -- Match party's shorter half-second buffers: changing the
                    -- fader takes effect promptly on the next accepted buffer.
                    local chunk=response.read(PARTY_BYTES)
                    if not chunk or #chunk==0 then break end
                    local buffer=decoder(chunk)
                    if not queueAudio(buffer,token) then break end
                end
                if token==revision then
                    -- Let the last queued samples finish, but remain interruptible.
                    local timer=os.startTimer(1.1)
                    while token==revision do
                        local e,id=os.pullEvent()
                        if e=="timer" and id==timer then break end
                    end
                end
            end)
            if response then pcall(response.close) end
            if token==revision then
                if party.role=="guest" then
                    state="WAITING"
                    if not ok then message="Playback failed: "..tostring(err) end
                    uiUpdate()
                    -- Only a new host sequence (or leaving) advances this listener.
                    while running and token==revision do os.pullEvent("music_command") end
                elseif not ok then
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
local pocketPage="now"
local listCursor=1
local oldPalette={}
if colored and W<38 and term.getPaletteColor and term.setPaletteColor then
    local elegant={
        [C.black]=0x0E171E,[C.gray]=0x1B2B35,[C.lightGray]=0x99AAB3,
        [C.white]=0xE8F0F1,[C.cyan]=0x5AD7C6,[C.blue]=0x294B58,[C.lime]=0xA1D9B1,
        [C.red]=0x294B58,[C.orange]=0x447B82,[C.yellow]=0x5AD7C6
    }
    for color,rgb in pairs(elegant) do
        oldPalette[color]={term.getPaletteColor(color)}
        term.setPaletteColor(color,rgb)
    end
end
local function cut(s,w)
    s=tostring(s or "")
    if w<=0 then return "" end
    if #s<=w then return s end
    if w<=3 then return s:sub(1,w) end
    return s:sub(1,w-3).."..."
end
-- Render into a small text/color frame, then blit only rows that changed.
-- This avoids clearing the whole screen when a search character or a party
-- heartbeat arrives. Prompts continue to use the physical terminal directly.
local frame,previousFrame
local function beginFrame()
    frame={}
    local blank=string.rep(" ",W)
    local fg=string.rep(colors.toBlit(P.text),W)
    local bg=string.rep(colors.toBlit(P.bg),W)
    for y=1,H do frame[y]={blank,fg,bg} end
end
local function flushFrame()
    for y,row in ipairs(frame) do
        local old=previousFrame and previousFrame[y]
        if not old or row[1]~=old[1] or row[2]~=old[2] or row[3]~=old[3] then
            term.setCursorPos(1,y)
            term.blit(row[1],row[2],row[3])
        end
    end
    previousFrame,frame=frame,nil
end
local function draw(x,y,s,fg,bg,width)
    if y<1 or y>H or x<1 or x>W then return end
    local n=math.min(width or #tostring(s),W-x+1)
    if n<1 then return end
    s=cut(s,n)
    if width then s=s..string.rep(" ",n-#s) end
    fg,bg=fg or P.text,bg or P.bg
    if frame then
        local row=frame[y]
        local len=#s
        local function replace(value,part) return value:sub(1,x-1)..part..value:sub(x+len) end
        row[1]=replace(row[1],s)
        row[2]=replace(row[2],string.rep(colors.toBlit(fg),len))
        row[3]=replace(row[3],string.rep(colors.toBlit(bg),len))
    else
        term.setCursorPos(x,y); term.setTextColor(fg)
        term.setBackgroundColor(bg); term.write(s)
    end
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
    searchQuery,searchEditing=nil,false
    view=name; selected=1; songScroll=0; message=""; pocketPage="songs"
end
local function beginSearch()
    if searchQuery==nil then
        chooseView("All Songs")
        searchQuery=""
    end
    pocketPage="songs"
    searchEditing=true
    message=""
end
local function clearSearch()
    chooseView("All Songs")
end
local function editSearch(value)
    searchQuery=value:sub(1,96)
    selected,songScroll=1,0
    message=""
end
local function searchBackspace()
    if #searchQuery==0 then return end
    local i=#searchQuery
    -- Remove one complete UTF-8 character when a pasted name uses accents.
    while i>1 and searchQuery:byte(i)>=128 and searchQuery:byte(i)<192 do i=i-1 end
    editSearch(searchQuery:sub(1,i-1))
end
local function prompt(label, options)
    previousFrame=nil -- The prompt overwrites the terminal outside the frame.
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
    local song=visibleTracks()[selected]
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
    local song=visibleTracks()[selected]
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
    if not partyAllowed() then return end
    if current then stop() else playSelected() end
end
local function setVolumePercent(percent)
    config.volume=clamp(math.floor(percent+0.5),0,100)/100
    save()
    -- Wake a blocked playback worker so it can recalculate the pending PCM
    -- buffer with the new gain. Do not stop/restart the current track.
    os.queueEvent("music_volume")
end
local function changeVolume(delta)
    setVolumePercent(config.volume*100+delta)
end
local function promptVolume()
    local value=prompt("Set volume (0-100%)")
    if value=="" then return end
    local percent=tonumber((value:gsub("%%$","")))
    if not percent or percent~=percent or percent<0 or percent>100 then
        message="Enter a volume from 0 to 100."
        return
    end
    setVolumePercent(percent)
end
local function toggleShuffle()
    config.shuffle=not config.shuffle
    if current and config.shuffle then shuffleTail(queueIndex+1) end
    save()
end
local function toggleSort()
    local old = visibleTracks()[selected]
    config.sortBy = config.sortBy == "title" and "artist" or "title"
    sortSongs()
    selected, songScroll = 1, 0
    if old then
        for i, song in ipairs(visibleTracks()) do
            if song.id == old.id then selected = i; songScroll = math.max(0, i-1); break end
        end
    end
    save(); message = "Sorted by "..config.sortBy
end
local function toggleLoop()
    config.loop=({off="all",all="one",one="off"})[config.loop]; save()
end
local side, top, rows, listRows=0,0,0,0
local function setPage(page)
    searchEditing=false
    pocketPage=page
    message=""
    if page=="lists" then
        for i,n in ipairs(names()) do
            if n==view then listCursor=i; break end
        end
    end
end
local function playAndShow()
    playSelected()
    if current then searchEditing=false; pocketPage="now" end
end
local function hit(x,y,w,action)
    buttons[#buttons+1]={x=x,y=y,w=w,act=action}
end
local function center(y,label,fg,bg)
    label=cut(label,W-2)
    draw(math.max(1,math.floor((W-#label)/2)+1),y,label,fg,bg)
end
local function clearLink(x,y,label,action,fg)
    draw(x,y,label,fg or P.text)
    hit(x,y,#label,action)
end
local function centeredLink(y,label,action,fg)
    label=cut(label,W-2)
    clearLink(math.floor((W-#label)/2)+1,y,label,action,fg)
end
local function wrapTitle(s,maxWidth)
    if #s<=maxWidth then return s,"" end
    local breakAt
    for i=1,math.min(#s,maxWidth+1) do
        if s:sub(i,i)==" " then breakAt=i end
    end
    if not breakAt or breakAt<4 then breakAt=maxWidth+1 end
    local a=s:sub(1,breakAt-1)
    local b=s:sub(breakAt):gsub("^%s+","")
    return a,cut(b,maxWidth)
end
local art={
    "    11111    ",
    "  112222211  ",
    " 12211111221 ",
    "1221133311221",
    " 12211111221 ",
    "  112222211  ",
    "    11111    "
}
-- Dedicated terminal palette slots for record art. The UI keeps its own colors.
-- Resolve collisions in the current library, so the first 16 tracks get unique themes.
local discThemes={
    {0x722F3B,0xDF5A62,0xFFD6A5}, -- rose
    {0x275D44,0x55BD80,0xD6F5B7}, -- evergreen
    {0x634822,0xE6B354,0xFFF0AF}, -- gold
    {0x244968,0x62A9DF,0xD7EEFF}, -- sapphire
    {0x523D72,0xA483E5,0xE8D9FF}, -- violet
    {0x723E25,0xE88B52,0xFFE1B8}, -- copper
    {0x255C5C,0x4FC1B1,0xD6FFF0}, -- turquoise
    {0x64294A,0xE06DA8,0xFFD9EA}, -- magenta
    {0x464E26,0xA8BE59,0xEEF7BB}, -- olive
    {0x32415A,0x819ECD,0xE8F0FF}, -- slate
    {0x6B393D,0xE89A93,0xFFF1E6}, -- coral
    {0x3C4973,0x8D8AED,0xE5E2FF}, -- indigo
    {0x325541,0x80CFAE,0xE7FFF0}, -- mint
    {0x625673,0xC7A6D9,0xFFF0FF}, -- lavender
    {0x6C5332,0xD9C09C,0xFFF6D9}, -- champagne
    {0x5B6540,0xCEDA8A,0xF4FFDF}  -- lime
}
local lastDiscTheme
local function themeIndex(id)
    local hash=0
    for i=1,#id do hash=(hash*31+id:byte(i))%65521 end
    return hash%#discThemes+1
end
local function recordTheme(song)
    if not song then return nil end
    local used={}
    for _, entry in ipairs(songs) do
        local index=themeIndex(entry.id)
        local tries=0
        while used[index] and tries<#discThemes do
            index=index%#discThemes+1
            tries=tries+1
        end
        used[index]=true
        if entry.id==song.id then return index end
    end
    return themeIndex(song.id)
end
local function recordArt(song)
    local first=H>=20 and 1 or 2
    local last=H>=20 and #art or #art-1
    local colorMap={["1"]=P.panel,["2"]=P.selected,["3"]=P.accent}
    if colored and oldPalette[C.red] and oldPalette[C.orange] and oldPalette[C.yellow] then
        local index=recordTheme(song)
        if index then
            if index~=lastDiscTheme then
                local theme=discThemes[index]
                term.setPaletteColor(C.red,theme[1])
                term.setPaletteColor(C.orange,theme[2])
                term.setPaletteColor(C.yellow,theme[3])
                lastDiscTheme=index
            end
            colorMap={["1"]=C.red,["2"]=C.orange,["3"]=C.yellow}
        end
    end
    local x0=math.floor((W-#art[1])/2)+1
    for i=first,last do
        for j=1,#art[i] do
            local ch=art[i]:sub(j,j)
            if colorMap[ch] then draw(x0+j-1,3+i-first," ",P.text,colorMap[ch]) end
        end
    end
end
local function nav()
    local pages={{"Now","now"},{"Songs","songs"},{"Lists","lists"},{"More","more"}}
    local x=1
    for i,item in ipairs(pages) do
        local w=math.floor(W*i/4)-math.floor(W*(i-1)/4)
        local active=pocketPage==item[2]
        local label=item[1]
        draw(x,H,"",P.text,active and P.panel or P.bg,w)
        local start=x+math.floor((w-#label)/2)
        draw(start,H,label,active and P.accent or P.muted,active and P.panel or P.bg)
        local page=item[2]
        hit(x,H,w,function() setPage(page) end)
        x=x+w
    end
end
local function pocketHeader(label,right)
    draw(2,1,label,P.accent)
    if right then draw(math.max(#label+3,W-#right),1,right,P.muted) end
end
local function scrollControls(count,offset,visible,change)
    if count>visible then
        clearLink(2,H-4,"< Prev",function() change(-visible) end,P.muted)
        clearLink(W-5,H-4,"Next >",function() change(visible) end,P.muted)
        local range=(offset+1).."-"..math.min(offset+visible,count)
        center(H-4,range,P.muted)
    end
end
local function openPartyPage()
    searchEditing=false
    pocketPage="party"; message=""
end
local function closePartyPage()
    pocketPage="more"; message=""
end
local function promptJoin()
    local code=prompt("Join party - enter code")
    if code~="" then joinParty(code) end
    pocketPage="party"
end
local function renderParty()
    draw(1,1," LISTENING PARTY",P.accent,P.panel,W)
    clearLink(2,3,"< Back",closePartyPage,P.muted)
    if party.role=="solo" then
        center(5,"Listen together",P.text)
        centeredLink(7,"[H] Create party",createParty,P.accent)
        centeredLink(9,"[J] Join party",promptJoin,P.accent)
        center(11,"Wireless modem required",P.muted)
        if H>=16 then center(12,"Ender modem for distance",P.muted) end
    else
        center(5,party.role=="host" and "HOSTING" or party.role=="guest" and "LISTENING" or "CONNECTING",P.accent)
        center(6,"Party code:",P.muted)
        center(7,party.code,P.text)
        center(9,party.role=="joining" and "Waiting for host..." or tostring(party.count).." listening",P.positive)
        center(10,current and current.name or "Waiting for a track",P.text)
        if H>=16 then center(11,party.role=="host" and "You control the queue" or "Host controls playback",P.muted) end
        centeredLink(math.min(13,H-3),party.role=="host" and "[L] End party" or "[L] Leave party",function()
            leaveParty()
            message="Party closed. Solo mode."
        end,P.accent)
    end
    if message~="" then center(H-2,message,P.muted) end
    center(H,"P Back  |  Q Quit",P.muted)
end

local function searchField(x,y,width)
    local fieldWidth=width-5
    local value=searchQuery or ""
    local prefix="> "
    local cursor=searchEditing and "_" or ""
    local room=math.max(1,fieldWidth-#prefix-#cursor)
    if value=="" and not searchEditing then value="Type to search" end
    if #value>room then value=value:sub(-room) end
    draw(x,y,prefix..value..cursor,P.text,P.panel,fieldWidth)
    hit(x,y,fieldWidth,beginSearch)
    draw(x+fieldWidth+1,y,"[X]",P.accent,P.bg,3)
    hit(x+fieldWidth+1,y,3,clearSearch)
end
local function renderPocket()
    side=0
    top=4
    rows=math.max(1,math.floor((H-8)/2))
    listRows=math.max(1,H-8)
    local t=visibleTracks()
    local list=names()
    selected=clamp(selected,1,math.max(1,#t))
    songScroll=clamp(songScroll,0,math.max(0,#t-rows))
    listCursor=clamp(listCursor,1,#list)
    listScroll=clamp(listScroll,0,math.max(0,#list-listRows))

    if pocketPage=="now" then
        pocketHeader(party.role=="solo" and "NOW PLAYING" or "PARTY / NOW",current and (state=="PLAYING" and "PLAY" or state=="WAITING" and "WAIT" or "SYNC") or "READY")
        local song=current or t[selected] or previous
        recordArt(song)
        local artist,name=splitTrack(song)
        local a,b=wrapTitle(name~="" and name or "Choose a song",W-4)
        center(H-9,a,P.text)
        center(H-8,b,P.text)
        center(H-7,artist,P.muted)
        local context=party.role~="solo" and ((party.role=="host" and "Host" or "Party").." - "..party.count.." listening")
            or (current and (queueName.."  "..queueIndex.."/"..#queue) or ((searchQuery~=nil and "Search" or view).."  "..#t.." tracks"))
        center(H-6,context,P.muted)
        clearLink(3,H-4,"|<",function() skip(-1,false) end,P.accent)
        local label=current and " STOP " or " PLAY "
        local x=math.floor((W-#label)/2)+1
        draw(x,H-4,label,P.selectedText,P.selected)
        hit(x,H-4,#label,toggle)
        clearLink(W-3,H-4,">|",function() skip(1,false) end,P.accent)
        if state=="CONNECTING" or state=="SYNCING" then center(H-3,"Synchronizing...",P.muted) end
        if message~="" then center(H-2,message,P.muted) end

    elseif pocketPage=="songs" then
        pocketHeader(searchQuery~=nil and "SEARCH" or "SONGS",tostring(#t))
        if searchQuery~=nil then
            draw(2,2,#t.." matches",P.muted,P.bg,W-2)
            searchField(2,3,W-2)
        else
            draw(2,2,view,P.muted,P.bg,W-9)
            clearLink(W-6,2,"Search",beginSearch,P.accent)
        end
        if #t==0 then center(7,searchQuery~=nil and "No matching songs" or "No songs in playlist",P.muted) end
        for i=1,rows do
            local idx=songScroll+i
            local song=t[idx]
            if song then
                local y=top+(i-1)*2
                local active=idx==selected
                local playing=current and current.id==song.id
                local artist,name=splitTrack(song)
                draw(2,y,playing and ">" or active and ">" or " ",playing and P.positive or P.accent)
                draw(4,y,name,active and P.accent or P.text,P.bg,W-4)
                draw(4,y+1,artist,P.muted,P.bg,W-4)
                for yy=y,y+1 do
                    hit(1,yy,W,function()
                        if selected==idx then playAndShow() else selected=idx; message="" end
                    end)
                end
            end
        end
        scrollControls(#t,songScroll,rows,function(n) songScroll=songScroll+n end)
        clearLink(2,H-3,"Play",playAndShow,P.accent)
        clearLink(10,H-3,"+ Add",addSelected)
        clearLink(W-7,H-3,"Remove",removeSelected,P.muted)
        if message~="" then center(H-2,message,P.muted) end

    elseif pocketPage=="lists" then
        pocketHeader("PLAYLISTS",tostring(#list))
        draw(2,2,"Choose a collection",P.muted)
        for i=1,listRows do
            local idx=listScroll+i
            local name=list[idx]
            if name then
                local y=top+i-1
                local count=tostring(#tracks(name))
                local active=idx==listCursor or name==view
                draw(2,y,name==view and ">" or " ",P.accent)
                draw(4,y,name,active and P.accent or P.text,P.bg,W-#count-5)
                draw(W-#count,y,count,P.muted)
                hit(1,y,W,function() listCursor=idx; chooseView(name) end)
            end
        end
        scrollControls(#list,listScroll,listRows,function(n) listScroll=listScroll+n end)
        centeredLink(H-3,"+ New playlist",createList,P.accent)
        if message~="" then center(H-2,message,P.muted) end

    else
        pocketHeader("SETTINGS",libraryState)
        draw(2,4,"Volume (tap %)",P.text)
        draw(W-5,4,math.floor(config.volume*100+0.5).."%",P.accent)
        hit(1,4,W,promptVolume)
        clearLink(2,5,"- Lower",function() changeVolume(-5) end,P.muted)
        clearLink(W-8,5,"Raise +",function() changeVolume(5) end,P.muted)
        draw(2,7,"Shuffle",P.text)
        draw(W-4,7,config.shuffle and "ON" or "OFF",config.shuffle and P.accent or P.muted)
        hit(1,7,W,toggleShuffle)
        draw(2,9,"Repeat",P.text)
        draw(W-4,9,config.loop:upper(),config.loop~="off" and P.accent or P.muted)
        hit(1,9,W,toggleLoop)
        draw(2,11,"Sort by",P.text)
        local sortLabel = config.sortBy == "artist" and "ARTIST" or "TITLE"
        draw(W-#sortLabel,11,sortLabel,P.accent)
        hit(1,11,W,toggleSort)
        clearLink(2,12,"Refresh library",refresh,P.accent)
        clearLink(2,13,party.role=="solo" and "Listening party >" or "Party: "..party.role.." >",openPartyPage,P.accent)
        clearLink(2,14,"Quit player",function() running=false; leaveParty() end,P.muted)
        if message~="" then center(H-2,message,P.muted) end
    end
    nav()
end
local function renderContent()
    if pocketPage=="party" and W>=24 and H>=14 then renderParty(); return end
    if W>=24 and H>=18 and W<38 then renderPocket(); return end
    if W<38 or H<14 then
        draw(1,1,"Music v9",P.accent)
        draw(1,3,"Screen too small. Need 24x18.")
        draw(1,4,"Press Q to quit.")
        return
    end
    side=math.min(17,math.max(12,math.floor(W*0.31)))
    top=4; rows=H-10; listRows=rows
    local contentX=side+2
    local contentWidth=W-side-1
    local list=names(); local t=visibleTracks()
    selected=clamp(selected,1,math.max(1,#t))
    songScroll=clamp(songScroll,0,math.max(0,#t-rows))
    listScroll=clamp(listScroll,0,math.max(0,#list-listRows))
    draw(1,1,party.role=="solo" and " MUSIC / PLAYER" or " MUSIC / PARTY",P.accent,P.panel,W)
    local status=party.role~="solo" and (party.role:upper().." / "..party.count) or (libraryState.."  "..#songs.." tracks")
    draw(W-#status,1,status,P.positive,P.panel)
    draw(1,2," PLAYLISTS",P.muted,P.bg,side)
    draw(contentX,2,(searchQuery~=nil and "Search" or view).."  ("..#t..")",P.accent,P.bg,contentWidth)
    draw(1,3,string.rep("-",side),P.line)
    if searchQuery~=nil then searchField(contentX,3,contentWidth)
    else
        draw(contentX,3,string.rep("-",contentWidth),P.line)
        clearLink(contentX,3,"[F] Search",beginSearch,P.accent)
    end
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
    if #t==0 then draw(contentX,top,searchQuery~=nil and "No matching songs." or "No songs in playlist.",P.muted,P.bg,contentWidth) end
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
    x=button(x,H-3,"-",function() changeVolume(-5) end)
    x=button(x,H-3,math.floor(config.volume*100+0.5).."%",promptVolume)
    x=button(x,H-3,"+",function() changeVolume(5) end)
    x=1
    x=button(x,H-2,config.shuffle and "Shuffle ON" or "Shuffle OFF",toggleShuffle,config.shuffle)
    x=button(x,H-2,"Loop "..config.loop:upper(),toggleLoop,config.loop~="off")
    x=button(x,H-2,"Quit",function() running=false; leaveParty() end)
    draw(1,H-1,message~="" and message or (current and "Queue: "..queueName.." "..queueIndex.."/"..#queue or "Click a song, then Play."),P.muted,P.bg,W)
    draw(1,H,"[F] Search  [P] Party  [A] Sort  Q Quit",P.muted,P.bg,W)
    hit(1,H,10,beginSearch)
    hit(13,H,9,openPartyPage)
    hit(24,H,8,toggleSort)
end
local function render()
    W,H=term.getSize()
    buttons={}
    term.setCursorBlink(false)
    beginFrame()
    renderContent()
    flushFrame()
end
local function moveSong(delta)
    local n=#visibleTracks()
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
            searchEditing=false
            for _, hit in ipairs(buttons) do
                if c==hit.y and b>=hit.x and b<hit.x+hit.w then hit.act(); break end
            end
        elseif e=="mouse_scroll" then
            if (W<38 and pocketPage=='lists') or (W>=38 and b<=side) then listScroll=listScroll+a elseif W>=38 or pocketPage=='songs' then songScroll=songScroll+a end
        elseif e=="key" then
            if searchEditing then
                if a==keys.enter then searchEditing=false
                elseif a==keys.escape then clearSearch()
                elseif a==keys.backspace then searchBackspace()
                elseif a==keys.up or a==keys.down then
                    searchEditing=false; moveSong(a==keys.up and -1 or 1)
                end
            elseif a==keys.escape and searchQuery~=nil and pocketPage~="party" then clearSearch()
            elseif pocketPage=="party" then
                if a==keys.escape or a==keys.tab then closePartyPage() end
            elseif W<38 and pocketPage=="lists" and (a==keys.up or a==keys.down or a==keys.pageUp or a==keys.pageDown) then
                local delta=(a==keys.up and -1) or (a==keys.down and 1)
                    or (a==keys.pageUp and -listRows) or listRows
                listCursor=clamp(listCursor+delta,1,#names())
                if listCursor<=listScroll then listScroll=listCursor-1 end
                if listCursor>listScroll+listRows then listScroll=listCursor-listRows end
            elseif W<38 and pocketPage=="lists" and a==keys.enter then chooseView(names()[listCursor])
            elseif a==keys.up then moveSong(-1)
            elseif a==keys.down then moveSong(1)
            elseif a==keys.pageUp then moveSong(-rows)
            elseif a==keys.pageDown then moveSong(rows)
            elseif a==keys.enter then
                if W<38 then if pocketPage=="now" then toggle() else playAndShow() end else playSelected() end
            elseif a==keys.tab then
                if W<38 then setPage(({now="songs",songs="lists",lists="more",more="now"})[pocketPage]) else cycleList() end
            elseif a==keys.left then skip(-1,false)
            elseif a==keys.right then skip(1,false) end
        elseif e=="paste" and searchEditing then
            editSearch(searchQuery..a:gsub("[%c]"," "))
        elseif e=="char" then
            local ch=a:lower()
            if searchEditing then editSearch(searchQuery..a)
            elseif ch=="q" then running=false; leaveParty()
            elseif ch=="p" then
                if pocketPage=="party" then closePartyPage() else openPartyPage() end
            elseif pocketPage=="party" then
                if ch=="h" and party.role=="solo" then createParty()
                elseif ch=="j" and party.role=="solo" then promptJoin()
                elseif ch=="l" and party.role~="solo" then leaveParty(); message="Party closed. Solo mode." end
            elseif ch=="f" then beginSearch()
            elseif ch=="s" then if partyAllowed() then stop() end
            elseif ch=="l" and W<38 then setPage("lists")
            elseif ch=="a" then toggleSort()
            elseif ch=="r" then refresh()
            elseif ch=="n" then createList()
            elseif ch=="a" then addSelected()
            elseif ch=="d" then removeSelected()
            elseif ch==" " then toggle()
            elseif ch=="+" or ch=="=" then changeVolume(5)
            elseif ch=="-" then changeVolume(-5) end
        end
        if running and (e=="mouse_click" or e=="mouse_scroll" or e=="key"
            or e=="char" or e=="paste" or e=="term_resize" or e=="music_render") then render() end
    end
end

term.setBackgroundColor(P.bg); term.setTextColor(P.text); term.clear()
term.setCursorPos(1,1); print("Loading music library...")
loadSongs()
local ok, err=pcall(function() parallel.waitForAny(gui,worker,partyNetwork) end)
if party.role~="solo" then leaveParty() end
speaker.stop()
for color,rgb in pairs(oldPalette) do pcall(term.setPaletteColor,color,rgb[1],rgb[2],rgb[3]) end
term.setBackgroundColor(colors.black); term.setTextColor(colors.white)
term.clear(); term.setCursorPos(1,1)
if not ok and tostring(err)~="Terminated" then print("Music player error: "..tostring(err))
else print("Music player closed.") end

