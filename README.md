# ComputerCraft Music Player — v9

A standalone CC:Tweaked music player with local playlists, individual volume,
live song search, and optional synchronized listening parties.

## Update

On every participating computer, exit the old player, then:

```text
wget https://raw.githubusercontent.com/StarTraveler24/Music/main/music.lua music_v9.lua
music_v9
```

If the file already exists, delete or rename that file before downloading again.
Existing saved playlists and preferences in `/.music_player_v3` are preserved.

## Volume

Volume runs from **0% (mute) to 100% (full volume)**, with 100% as the
default on a fresh installation. Older settings above 100% are clamped.

Use the − / + controls or keyboard shortcuts to adjust by five percentage
points. Click the percentage (or the volume row in pocket More settings) to
enter any value from 0 to 100. The player adjusts the amplitude of the actual
decoded audio samples, keeping the speaker's range setting fixed. At 50%, sample
amplitude is 25% of full scale; this curved fader makes lower settings easier to
hear. Short half-second buffers mean a change takes effect as new audio is
queued, without restarting the song. Each party member retains their own volume.

## Search songs

- Press **F** from the player, or click **Search** on the pocket Songs tab
  / **[F] Search** on desktop.
- Type any part of a song title or artist. Results update while you type.
  Search is case-insensitive, supports common accented letters and accepts
  multiple words in any order. Pasting and Backspace work too. The interface
  updates only changed rows instead of clearing the screen while typing.
- Press **Enter** once to finish entering text. Select a result and press
  Enter again (or click Play) to play it. The resulting queue contains the
  matching tracks. Press F to edit your search.
- Click **[X]** or press **Escape** to clear search. Selecting a playlist also
  clears it. Filtering does not change stored playlists or interrupt a song
  that is already playing. Party guests can browse results while the host
  retains playback control.

## Listening parties

Each device needs its own speaker, access to the existing music library, and a
wireless modem visible as a ComputerCraft peripheral. Use Ender Modems for
long-distance connections on the same Minecraft server. Ordinary wireless
modems are limited by their range and dimension. If a pocket computer cannot
expose both a speaker and modem at once, use hardware/upgrade combinations
that provide both, or an Advanced Computer. Solo playback still works without
a modem.

1. On the host, open **More → Listening party** on a pocket computer, or press
   **P** on either screen size.
2. Choose **Create party** (H). Share the displayed code, including the host ID
   and hyphen, with your friends.
3. On each friend's updated player, open the party page, choose **Join party**
   (J), and enter the complete code.
4. Return to the normal music page using **P** or **Back**. The host selects
   tracks, starts playback, skips, stops, shuffles, and sets repeat as usual.
   Listeners follow the host, but each can adjust their own volume.
5. Use **L** or **Leave party** to leave independently. The host can end the
   party for everyone. Quitting the host also ends the party.

If the host starts a party while already playing solo, the current track
restarts so everyone shares the same timeline. A late listener catches up at the
next audio block rather than playing a separate copy from the beginning.

The host schedules track changes about four seconds ahead. Party messages
contain only a track identifier, timing, and membership metadata. Each player
uses its existing library source; no audio is retransmitted between modems. Only
tracks present in the listener's library are accepted. If a track is missing,
refresh the library and leave/rejoin. The player does not accept arbitrary
audio URLs from other computers.

Parties are best-effort synchronization, not sample-perfect audio. Minecraft
server ticks, HTTP delays, speaker buffering, client sound latency and network
lag can cause audible differences, especially if two speakers are next to each
other. Speakers must be audible to their respective players and both the
computer and speaker must remain loaded. Members time out after roughly 10
seconds without contact. Party codes are for coordination, not cryptographic
authentication; other computers listening on the modem channel could observe
or spoof them. Only use with trusted players. The implementation uses a fixed
modem channel (43817) and limits room membership to 65 total devices.

## Test

Run `lua tests/party_sim.lua` (Lua 5.2 or later) or
`texlua tests/party_sim.lua` from the repository root. The test simulates
independent computers, a shared clock, modems, and synthetic audio buffers.
It does not download or use songs. It also tests search on desktop and pocket layouts, including input, selection and compatibility with listening parties.

In-game validation is still needed with two actual speakers and modems:
compare playback starts, late joins, next track, stop, leaving, and loss
of connection. Keep the devices within modem range or use Ender Modems.
