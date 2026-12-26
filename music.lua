-- CC:Tweaked Music Player v2
-- Automatically lists DFPWM files from your Music repository.
local dfpwm = require("cc.audio.dfpwm")
local speaker = peripheral.find("speaker")
if not speaker then
    print("No speaker connected!")
    return
end

local repo = "StarTraveler24/Music"
local api = "https://api.github.com/repos/" .. repo .. "/contents?ref=main"
local raw = "https://raw.githubusercontent.com/" .. repo .. "/main/"

local fallback = {
    "Hes a Pirate.dfpwm",
    "Joji - PIXELATED KISSES.dfpwm",
    "King Von - Armed & Dangerous (Official Video).dfpwm",
    "Rewrite Sonic - cool part - VS Rewrite_ ROUND 2.dfpwm",
    "Bobby Helms - Jingle Bell Rock (Official Video).dfpwm",
    "Wham! - Last Christmas (Official Video).dfpwm"
}

local function encodePath(name)
    return (name:gsub("([^%w%-%._~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

local function displayName(file)
    local name = file:sub(1, -7):gsub("%s*%(Official Video%)", "")
    if name == "Hes a Pirate" then return "He's a Pirate" end
    if name == "Rewrite Sonic - cool part - VS Rewrite_ ROUND 2" then
        return "Rewrite Sonic - ROUND 2"
    end
    return name
end

local songs = {}
local libraryStatus = ""
local function sortSongs(list)
    table.sort(list, function(a, b)
        return a.name:lower() < b.name:lower()
    end)
end

local function loadSongs()
    local ok, list = pcall(function()
        local response, err = http.get(api, {
            ["Accept"] = "application/vnd.github+json",
            ["User-Agent"] = "CC-Tweaked-Music-Player"
        })
        if not response then error(err or "GitHub unavailable") end
        local body = response.readAll()
        response.close()
        local files = textutils.unserializeJSON(body)
        if type(files) ~= "table" or files.message then
            error("Invalid GitHub response")
        end
        local found = {}
        for _, file in ipairs(files) do
            if file.type == "file" and type(file.name) == "string"
                and file.name:lower():match("%.dfpwm$") then
                found[#found + 1] = {
                    name = displayName(file.name),
                    url = raw .. encodePath(file.name)
                }
            end
        end
        return found
    end)

    if ok then
        songs = list
        libraryStatus = #songs .. " songs | Live library"
    else
        if #songs == 0 then
            for _, file in ipairs(fallback) do
                songs[#songs + 1] = {
                    name = displayName(file),
                    url = raw .. encodePath(file)
                }
            end
        end
        libraryStatus = #songs .. " songs | Saved list"
    end
    sortSongs(songs)
end

local function heading()
    term.clear()
    term.setCursorPos(1, 1)
    print("==========================")
    print("       MUSIC PLAYER")
    print("==========================")
end

local function fit(s, width)
    if #s <= width then return s end
    if width <= 3 then return s:sub(1, width) end
    return s:sub(1, width - 3) .. "..."
end

local function playSong(song)
    heading()
    print("")
    print("Now Playing:")
    print(song.name)
    print("")
    print("Press S to stop and return.")
    print("")

    local response, err = http.get(song.url, nil, true)
    if not response then
        print("Failed to connect!")
        print(err or "Unknown error")
        print("Press Enter to return.")
        read()
        return
    end

    local stopped = false
    local decoder = dfpwm.make_decoder()
    local success, problem = pcall(function()
        parallel.waitForAny(
            function()
                while true do
                    local chunk = response.read(16 * 1024)
                    if not chunk then break end
                    local buffer = decoder(chunk)
                    while not speaker.playAudio(buffer) do
                        os.pullEvent("speaker_audio_empty")
                    end
                end
                -- Briefly allow the final queued audio to drain.
                -- A timeout avoids hanging if the speaker event already fired.
                local timer = os.startTimer(3)
                while true do
                    local event, id = os.pullEvent()
                    if event == "timer" and id == timer then break end
                end
            end,
            function()
                while true do
                    local _, char = os.pullEvent("char")
                    if char:lower() == "s" then
                        stopped = true
                        return
                    end
                end
            end
        )
    end)

    response.close()
    if stopped or not success then speaker.stop() end
    if not success then
        if tostring(problem) == "Terminated" then error(problem, 0) end
        print("Playback error: " .. tostring(problem))
    elseif stopped then
        return
    else
        print("Song finished!")
    end
    print("Press Enter to return.")
    read()
end

loadSongs()
local page = 1

while true do
    heading()
    local width, height = term.getSize()
    local perPage = math.max(1, height - 11)
    local pages = math.max(1, math.ceil(#songs / perPage))
    page = math.min(page, pages)
    print(fit(libraryStatus, width))
    print("")
    local first = (page - 1) * perPage + 1
    local last = math.min(#songs, first + perPage - 1)
    for i = first, last do
        print(fit(i .. ". " .. songs[i].name, width))
    end
    if #songs == 0 then print("No songs found.") end
    print("")
    if pages > 1 then
        print("Page " .. page .. "/" .. pages .. " | N/P")
    end
    print("R. Refresh songs")
    print("Q. Quit")
    write("Choose song: ")
    local choice = read():lower()
    if choice == "q" then
        speaker.stop()
        term.clear()
        term.setCursorPos(1, 1)
        print("Music player closed.")
        return
    elseif choice == "r" then
        heading()
        print("Refreshing music library...")
        loadSongs()
        page = 1
    elseif choice == "n" then
        page = math.min(pages, page + 1)
    elseif choice == "p" then
        page = math.max(1, page - 1)
    else
        local number = tonumber(choice)
        if number and songs[number] then
            playSong(songs[number])
        else
            print("Invalid selection.")
            sleep(1)
        end
    end
end
