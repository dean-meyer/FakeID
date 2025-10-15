-- Prepends [MainName] to messages before Blizzard sends them.

local ADDON = ...
local MAX_CHAT_BYTES = 255

-- =========================
-- SavedVariables + Defaults
-- =========================
local DEFAULTS = {
  mainName = "",
  enabled  = true,
 toggles  = {
    SAY = false, PARTY = false, RAID = false, INSTANCE_CHAT = false,
    GUILD = true, YELL = false, WHISPER = false, CHANNEL = true,
  },
  channelIds = {},
  channelIdDefault = false,
}

local function applyDefaults(db, defs)
  if type(db) ~= "table" then db = {} end
  if db.mainName == nil then db.mainName = defs.mainName end
  if db.enabled  == nil then db.enabled  = defs.enabled  end

  if type(db.toggles) ~= "table" then db.toggles = {} end
  for k,v in pairs(defs.toggles) do
    if db.toggles[k] == nil then db.toggles[k] = v end
  end

  if type(db.channelIds) ~= "table" then db.channelIds = {} end
  if db.channelIdDefault == nil then db.channelIdDefault = defs.channelIdDefault end
  return db
end

FakeIDDB = applyDefaults(FakeIDDB, DEFAULTS)

-- =========================
-- Helpers
-- =========================
local function PlayerFullName()
  local name, realm = UnitFullName("player")
  return realm and realm ~= "" and (name .. "-" .. realm) or name
end

local function IsOnMain()
  if (FakeIDDB.mainName or "") == "" then return false end
  local function short(n) return (n and n:match("^[^-]+")) or n end
  local me   = (short(PlayerFullName()) or ""):lower()
  local main = (short(FakeIDDB.mainName) or ""):lower()
  return me == main
end

local function onoff(b) return b and "ON" or "OFF" end

local function ChannelAllowed(chatType, channelId)
  local t = FakeIDDB.toggles or {}
  if chatType ~= "CHANNEL" then
    return t[chatType]
  end
  if not t.CHANNEL then return false end
  local id = tonumber(channelId or 0) or 0
  local specific = (FakeIDDB.channelIds or {})[id]
  if specific ~= nil then
    return specific
  end
  return FakeIDDB.channelIdDefault == true
end

local function BuildTagged(msg)
  local main = FakeIDDB.mainName or ""
  if main == "" then return msg end
  local tag = "[" .. main .. "] "
  if msg:find("%[" .. main:gsub("(%W)","%%%1") .. "%]") then
    return msg
  end
  local bytes = #msg + #tag
  if bytes > MAX_CHAT_BYTES then
    msg = msg:sub(1, #msg - (bytes - MAX_CHAT_BYTES))
  end
  return tag .. msg
end

-- =========================
-- Slash alias parsing
-- Returns (chatType, message, channelId|nil) or nil if not a supported channel slash.
-- =========================
local function ParseChannelSlash(txt)
  if not txt or txt == "" or txt:sub(1,1) ~= "/" then return nil end

  -- /1 Hello → CHANNEL id=1
  local idprefix, rest = txt:match("^/(%d+)%s+(.*)")
  if idprefix and rest and rest ~= "" then
    local id = tonumber(idprefix)
    if id and id > 0 then
      return "CHANNEL", rest, id
    end
  end

  -- Word aliases
  local alias, msg = txt:match("^/(%a+)%s+(.*)")
  if not alias then return nil end
  alias = alias:lower()
  if not msg or msg == "" then return nil end

  if alias == "s" or alias == "say" then
    return "SAY", msg
  elseif alias == "p" or alias == "party" then
    return "PARTY", msg
  elseif alias == "raid" or alias == "ra" then
    return "RAID", msg
  elseif alias == "i" or alias == "instance" or alias == "bg" then
    return "INSTANCE_CHAT", msg
  elseif alias == "g" or alias == "guild" then
    return "GUILD", msg
  elseif alias == "y" or alias == "yell" then
    return "YELL", msg
  end
  return nil
end

-- =========================
-- Prehook OnEnterPressed
-- =========================
local function PrehookEditBox(eb)
  if not eb or eb.__FakeID_Hooked then return end
  eb.__FakeID_Hooked = true

  local original = eb:GetScript("OnEnterPressed")

  eb:SetScript("OnEnterPressed", function(self)
    local function finish() if original then original(self) end end

    if not (FakeIDDB.enabled and (FakeIDDB.mainName or "") ~= "" and not IsOnMain()) then
      return finish()
    end

    local txt = self:GetText() or ""
    if txt == "" then return finish() end

    -- Normalize supported slash commands first
    local slashType, slashMsg, slashChannelId = ParseChannelSlash(txt)
    if slashType then
      if not ChannelAllowed(slashType, slashChannelId) then
        return finish()
      end
      if slashType == "CHANNEL" then
        self:SetAttribute("chatType", "CHANNEL")
        self:SetAttribute("channelTarget", slashChannelId)
        self:SetText(BuildTagged(slashMsg))
        ChatEdit_UpdateHeader(self)
        return finish()
      end
      self:SetAttribute("chatType", slashType)
      self:SetAttribute("tellTarget", nil)
      self:SetAttribute("channelTarget", nil)
      self:SetText(BuildTagged(slashMsg))
      ChatEdit_UpdateHeader(self)
      return finish()
    end

    -- Not a handled slash, so use current header
    local chatType = self:GetAttribute("chatType") or "SAY"

    if chatType == "WHISPER" then
      if txt:sub(1,1) ~= "/" and ChannelAllowed("WHISPER") then
        local tagged = BuildTagged(txt)
        if tagged ~= txt then
          self:SetText(tagged)
          ChatEdit_UpdateHeader(self)
        end
      end
      return finish()
    end

    local channelId = (chatType == "CHANNEL") and self:GetAttribute("channelTarget") or nil
    if txt:sub(1,1) ~= "/" and ChannelAllowed(chatType, channelId) then
      local tagged = BuildTagged(txt)
      if tagged ~= txt then
        self:SetText(tagged)
        ChatEdit_UpdateHeader(self)
      end
    end
    return finish()
  end)
end

-- =========================
-- Reset helpers
-- These are here for testing purposes for now, need to clean up later
-- =========================
local function ResetAll(keepMain)
  local main = keepMain and (FakeIDDB.mainName or "") or ""
  local newdb = { mainName = main }
  FakeIDDB = applyDefaults(newdb, DEFAULTS)
end

local function ResetChannelsOnly()
  FakeIDDB.toggles = nil
  FakeIDDB = applyDefaults(FakeIDDB, DEFAULTS)
end

local function ResetIdsOnly()
  FakeIDDB.channelIds = {}
end

local function ResetMain()
  FakeIDDB.mainName = ""
end

-- =========================
-- Slash Commands
-- =========================
SLASH_FAKEID1 = "/fakeid"
SlashCmdList.FAKEID = function(msg)
  local cmd, rest = (msg or ""):match("^(%S+)%s*(.-)$")
  cmd = cmd and cmd:lower() or ""

  -- Set main name
  if cmd == "set" and rest ~= "" then
    FakeIDDB.mainName = rest
    FakeIDDB = applyDefaults(FakeIDDB, DEFAULTS)
    print("|cff00ff00FakeID:|r main set to:", rest)

  -- Master on/off (aliases of enable/disable)
  elseif cmd == "on" or cmd == "enable" then
    FakeIDDB.enabled = true;  print("|cff00ff00FakeID enabled.|r")

  elseif cmd == "off" or cmd == "disable" then
    FakeIDDB.enabled = false; print("|cffff0000FakeID disabled.|r")

  -- Channel handling
  elseif cmd == "channel" then
    local which, state = rest:match("^(%S+)%s+(%S+)$")
    if not which or not state then
      print("Usage: /fakeid channel <SAY|PARTY|RAID|INSTANCE_CHAT|GUILD|YELL|WHISPER|CHANNEL> on|off")
      return
    end
    which = which:upper()
    if (FakeIDDB.toggles or {})[which] == nil then
      print("Unknown channel type:", which)
      return
    end
    FakeIDDB.toggles[which] = (state:lower() == "on" or state:lower() == "true")
    print(string.format("FakeID: %s -> %s", which, onoff(FakeIDDB.toggles[which])))

  -- Handle channels by number 
  elseif cmd == "channelid" then
    -- Explicit per-numbered-channel override
    local which, state = rest:match("^(%S+)%s+(%S+)$")
    local id = tonumber(which)
    if not id or not state then
      print("Usage: /fakeid channelid <number> on|off")
      return
    end
    FakeIDDB.channelIds = FakeIDDB.channelIds or {}
    FakeIDDB.channelIds[id] = (state:lower() == "on" or state:lower() == "true")
    local name = select(2, GetChannelName(id)) or ("Channel " .. id)
    print(string.format("FakeID: channel %d (%s) -> %s", id, name,
      onoff(FakeIDDB.channelIds[id])))

  -- Reset the channel IDs    
  elseif cmd == "channelidreset" then
    -- Remove explicit override; falls back to default (OFF, unless you change channelIdDefault)
    local which = rest:match("^(%S+)$")
    local id = tonumber(which)
    if not id then
      print("Usage: /fakeid channelidreset <number>")
      return
    end
    if FakeIDDB.channelIds then FakeIDDB.channelIds[id] = nil end
    local name = select(2, GetChannelName(id)) or ("Channel " .. id)
    print(string.format("FakeID: channel %d (%s) -> FOLLOW (DEFAULT=%s)", id, name, onoff(FakeIDDB.channelIdDefault)))

  -- Reset stuff
  elseif cmd == "reset" then
    local scope = (rest or ""):lower()
    if scope == "" or scope == "all" then
      ResetAll(true)  -- keep main by default
      print("|cff00ff00FakeID:|r settings reset (kept main).")
    elseif scope == "channels" or scope == "toggles" then
      ResetChannelsOnly()
      print("|cff00ff00FakeID:|r channel toggles reset.")
    elseif scope == "ids" or scope == "channelids" then
      ResetIdsOnly()
      print("|cff00ff00FakeID:|r per-channel-ID overrides cleared.")
    elseif scope == "main" then
      ResetMain()
      print("|cff00ff00FakeID:|r main cleared.")
    elseif scope == "hard" or scope == "factory" then
      ResetAll(false) -- full factory reset
      print("|cff00ff00FakeID:|r factory reset (main cleared).")
    else
      print("Usage: /fakeid reset [all|channels|ids|main|hard]")
    end

  -- List the channels  
  elseif cmd == "channels" or cmd == "toggles" or cmd == "" then
    print("|cff00ff00FakeID toggles:|r")
    for k,v in pairs(FakeIDDB.toggles or {}) do
      print(string.format("  %s: %s", k, onoff(v)))
    end
    print(string.format("|cff00ff00Numbered channel default (no override):|r %s", onoff(FakeIDDB.channelIdDefault)))
    print("|cff00ff00Per-numbered-channel overrides:|r")
    for id, val in pairs(FakeIDDB.channelIds or {}) do
      local name = select(2, GetChannelName(id)) or ("Channel " .. id)
      print(string.format("  %d (%s): %s", id, name, onoff(val)))
    end
    if (FakeIDDB.mainName or "") ~= "" then
      print(("Main: [%s]  |  Status: %s"):format(FakeIDDB.mainName, FakeIDDB.enabled and "ENABLED" or "DISABLED"))
    else
      print("Main: (not set)  |  Status:", FakeIDDB.enabled and "ENABLED" or "DISABLED")
      print("Set with: /fakeid set YourMainName")
    end

  -- If nothing else print what's currently setup  
  else
    print("|cff00ff00FakeID usage:|r")
    print("/fakeid on | /fakeid off                 - master switch")
    print("/fakeid set <YourMainName>               - set your main")
    print("/fakeid channel <TYPE> on|off            - toggle SAY, PARTY, GUILD, RAID, INSTANCE_CHAT, YELL, WHISPER, CHANNEL")
    print("/fakeid channelid <number> on|off        - toggle a specific numbered channel")
    print("/fakeid channelidreset <number>          - remove per-ID override (back to default)")
    print("/fakeid reset [all|channels|ids|main|hard]")
    print("/fakeid channels                         - show current settings")
  end
end

-- =========================
-- Init when loading in 
-- =========================
local function PrehookAllChatFrames()
  for i = 1, NUM_CHAT_WINDOWS do
    local eb = _G["ChatFrame"..i.."EditBox"]
    if eb then PrehookEditBox(eb) end
  end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    FakeIDDB = applyDefaults(FakeIDDB, DEFAULTS)
  elseif event == "PLAYER_LOGIN" then
    PrehookAllChatFrames()
    hooksecurefunc("FCF_OpenNewWindow", function()
      C_Timer.After(0, function() PrehookAllChatFrames() end)
    end)

    if (FakeIDDB.mainName or "") == "" then
      print("|cff00ff00FakeID:|r set your main with |cffffff00/fakeid set YourMainName|r")
    else
      print(("|cff00ff00FakeID:|r tagging active. Main=[%s]. Numbered channels MASTER=%s, DEFAULT=%s."):format(
        FakeIDDB.mainName,
        onoff((FakeIDDB.toggles or {}).CHANNEL),
        onoff(FakeIDDB.channelIdDefault)))
    end
  end
end)
