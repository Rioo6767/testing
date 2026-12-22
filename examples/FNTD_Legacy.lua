local SRC = [==[
-- FNTD Legacy (Delta). Data: folder FNTD_Legacy
local VERSION = "1.19.10"
local CONFIG = {
    Folder = "FNTD_Legacy",
    CashGetter = nil,        -- contoh: function() return game.Players.LocalPlayer.leaderstats.Money.Value end
    WaveGetter = nil,        -- contoh: function() return game.ReplicatedStorage.Values.Wave.Value end
    TowerContainer = nil,    -- contoh: workspace.Towers (opsional, mempercepat scan)
    AutoexecPaths = { "autoexec/FNTD_Legacy.lua" }, -- (opsional) lokasi stub autoexec yang dicoba ditulis; sesuaikan dengan executor Anda, kosongkan { } untuk menonaktifkan
    EnchantDelay = 1.0,      -- jeda (detik) antar enchant otomatis
    EnchantMaxRolls = 300,   -- batas jumlah enchant per sesi UI (pengaman agar resource tidak habis)
    EnchantReadRadius = 0.5,  -- jarak maksimum (rasio layar) label enchant dari tombol ENCHANT
    PlayAgainClickUI = true, -- true = Auto Play Again klik tombol YES di layar dulu, baru memanggil remote
    ClaimInterval = 120,     -- jeda (detik) antar percobaan auto claim playtime reward
    Users = {},              -- override CONFIG per akun, contoh: Users = { [123456789] = { AnchorName = "Map" }, ["NamaAkun"] = { SellSuccessByCash = false } }
    WaitMapReady = true,     -- true = makro menunggu sinyal MapReady (map selesai dimuat) sebelum mulai
    MapReadyTimeout = 45,    -- batas tunggu MapReady (detik)
    SniffInvoke = true,      -- true = catat juga panggilan RemoteFunction (InvokeServer) untuk diagnosa; matikan jika game bermasalah
    MoveCharacter = true,    -- false = matikan total fitur jalan ke tower (mengabaikan tombol di tab Kontrol)
    WalkTimeout = 25,        -- batas waktu (detik) berjalan ke lokasi per step
    AnchorName = nil,        -- contoh: "Map" (nama objek di workspace sebagai patokan posisi peta; nil = auto)
    SellSuccessByCash = true,  -- true = Sell juga dianggap sukses jika cash naik (refund). Matikan jika sering salah catat
    EndKeywords = { "play again", "victory", "defeat", "game over", "you win", "you lose", "you lost", "mission complete", "mission failed" },
    VoteKeywords = { "choose game", "choose night" }, -- teks layar vote map
    EndRemoteWords = { "gameend", "matchend", "gameover", "victory", "defeat" },
}
local genv = (getgenv and getgenv()) or _G
if genv.TDMacro_Cleanup then pcall(genv.TDMacro_Cleanup) end
if genv.FNTD_Cleanup then pcall(genv.FNTD_Cleanup) end
if not game:IsLoaded() then game.Loaded:Wait() end
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local LP = Players.LocalPlayer or Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
do
 local ov = CONFIG.Users and (CONFIG.Users[LP.UserId] or CONFIG.Users[LP.Name])
 if type(ov) == "table" then for k, v in pairs(ov) do CONFIG[k] = v end end
end
local unpack = table.unpack or unpack
local ALIVE = true
local conns = {}
local checkcaller = checkcaller or function() return false end
local hasFS = (writefile and readfile and isfile and isfolder and makefolder and listfiles and delfile) and true or false
local state = {
 cash = 0, wave = 0,
 spend = 0, spendLog = {}, claimed = 0, ignoreSpendUntil = 0, lastDropAt = 0, mapReady = false, wave1At = 0,
 matchId = 1,
 recording = false, playing = false, loopRunning = false,
 speedVoted = false,
 ended = false, endedAt = 0, remoteEnded = false, playAgainTries = 0, lastPlayAgain = 0,
 loaded = nil, rec = nil, queue = {}, busy = false, recent = {}, seen = {}, selling = false, autoSellMatch = 0, haltMatch = 0,
 progress = "-",
}
local cfg = {
 autoSpeed = false, autoPlayAgain = false, autoRejoin = false, selected = nil,
 walkToTower = true, antiAfk = true, autoExec = true, autoClaim = true, autoClaimQuest = true, autoEnchant = false, enchantTargets = {}, autoSell = false, autoSellWave = 151,
 autoVote = false, voteMap = "1", voteNight = 1, voteDiff = 1,
 voteMode = "normal", endlessPick = 2,
}
local ourGui, uiAddLog, uiRefresh, uiRefreshList
local logLines = {}
local function settingsPath() return CONFIG.Folder .. "/_settings_" .. tostring(LP.UserId) .. ".json" end
local function logPath() return CONFIG.Folder .. "/log_" .. tostring(LP.UserId) .. ".txt" end
local function fmtNum(n)
 local s = tostring(math.floor(n or 0))
 local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
 return out
end
local function Log(msg, fileOnly)
 local line = ("[%s] [W%d | $%s] %s"):format(os.date("%H:%M:%S"), state.wave, fmtNum(state.cash), tostring(msg))
 if appendfile then pcall(appendfile, logPath(), line .. "\n") end
 if fileOnly then return end
 print("[FNTD Legacy] " .. line)
 logLines[#logLines + 1] = line
 if #logLines > 300 then table.remove(logLines, 1) end
 if uiAddLog then pcall(uiAddLog, line) end
end
local function parseNum(s)
 if type(s) ~= "string" then return nil end
 s = (s:gsub(",", ""))
 local n, suf, rest = s:match("(%d+%.?%d*)%s*([KkMmBb]?)(%a?)")
 n = tonumber(n)
 if not n then return nil end
 if rest and rest ~= "" then suf = "" end
 local mul = ({ k = 1e3, m = 1e6, b = 1e9 })[(suf or ""):lower()] or 1
 return n * mul
end
local function toNum(v)
 if type(v) == "number" then return v end
 if type(v) == "string" then return parseNum(v) end
 return nil
end
local function guiVisible(o)
 local cur = o
 while cur and cur ~= game do
  if cur:IsA("GuiObject") then
   if not cur.Visible then return false end
  elseif cur:IsA("ScreenGui") then
   if not cur.Enabled then return false end
  end
  cur = cur.Parent
 end
 return true
end
local function isOurs(o)
 return ourGui and o:IsDescendantOf(ourGui)
end
local CASH_NAMES = { "Cash", "Money", "Coins", "Gold" }
local WAVE_NAMES = { "Wave", "CurrentWave", "Round" }
local function detectCashGui()
 local pg = LP:FindFirstChild("PlayerGui")
 if pg then
  for _, o in ipairs(pg:GetDescendants()) do
   if (o:IsA("TextLabel") or o:IsA("TextButton")) and not isOurs(o) then
    local ln = o.Name:lower()
    if (ln:find("cash") or ln:find("money") or ln:find("coin")) and not o:GetFullName():lower():find("boost") and not o.Text:lower():match("^%s*x%d") and parseNum(o.Text) then
     return function() return parseNum(o.Text) end, o:GetFullName()
    end
   end
  end
 end
end
local function describeCashLabels()
 local out = {}
 local pg = LP:FindFirstChild("PlayerGui")
 if pg then
  for _, o in ipairs(pg:GetDescendants()) do
   if (o:IsA("TextLabel") or o:IsA("TextButton")) and not isOurs(o) and o.Text:match("^%s*%$") and guiVisible(o) then
    out[#out + 1] = o:GetFullName() .. "=" .. o.Text
    if #out >= 6 then break end
   end
  end
 end
 return table.concat(out, " | ")
end
local function detectCash()
 local ls = LP:FindFirstChild("leaderstats")
 for _, n in ipairs(CASH_NAMES) do
  local v = ls and ls:FindFirstChild(n)
  if v and v:IsA("ValueBase") then
   return function() return toNum(v.Value) end, "leaderstats." .. n, v
  end
 end
 for _, n in ipairs(CASH_NAMES) do
  if LP:GetAttribute(n) ~= nil then
   return function() return toNum(LP:GetAttribute(n)) end, "Player attribute " .. n
  end
  local v = LP:FindFirstChild(n)
  if v and v:IsA("ValueBase") then
   return function() return toNum(v.Value) end, "Player." .. n, v
  end
 end
 return detectCashGui()
end
local function detectWave()
 for _, root in ipairs({ RS, workspace, LP }) do
  for _, n in ipairs(WAVE_NAMES) do
   if root:GetAttribute(n) ~= nil then
    return function() return tonumber(root:GetAttribute(n)) end, root.Name .. " attribute " .. n
   end
   local v = root:FindFirstChild(n, true)
   if v and v:IsA("ValueBase") then
    return function() return tonumber(v.Value) end, v:GetFullName()
   end
  end
 end
 local pg = LP:FindFirstChild("PlayerGui")
 if pg then
  local function waveFromText(t)
   return tonumber(t:match("[Ww][Aa][Vv][Ee]%D*(%d+)"))
  end
  for _, o in ipairs(pg:GetDescendants()) do
   if (o:IsA("TextLabel") or o:IsA("TextButton")) and not isOurs(o) then
    if o.Name:lower():find("wave") and waveFromText(o.Text) then
     return function() return waveFromText(o.Text) end, o:GetFullName()
    end
   end
  end
  for _, o in ipairs(pg:GetDescendants()) do
   if (o:IsA("TextLabel") or o:IsA("TextButton")) and not isOurs(o) then
    if o.Text:match("^%s*[Ww]ave%s*:?%s*%d+") then
     return function() return waveFromText(o.Text) end, o:GetFullName()
    end
   end
  end
 end
end
local function newMatch(reason)
 state.matchId = state.matchId + 1
 state.speedVoted = false
 state.ended = false
 state.remoteEnded = false
 state.playAgainTries = 0
 state.ignoreSpendUntil = os.clock() + 1.5
 state.claimed = state.spend
 Log("=== Match baru (" .. reason .. ") ===")
end
local function setWave(w)
 if w == state.wave then return end
 if w >= 1 and state.wave < 1 then state.wave1At = os.clock() end
 if w <= 0 and state.wave > 0 then state.mapReady = false end
 if w < state.wave and w <= 1 then
  state.wave = w
  newMatch("wave reset")
 else
  state.wave = w
  Log("Wave " .. w)
 end
end
local function claimSpend(base)
 local s = math.max(base, state.claimed) + 1
 if state.spend >= s then
  if s == state.spend and os.clock() - state.lastDropAt < 0.45 then return nil end
  state.claimed = s
  return state.spendLog[s] or 1
 end
 return nil
end
local R = {}
local remoteKind = {}
local hookOK = false
local function getRemote(...)
 local cur = RS
 for _, n in ipairs({ ... }) do
  if not cur then return nil end
  cur = cur:WaitForChild(n, 8)
 end
 return cur
end
local function getnil()
 local ok, r = pcall(getnilinstances)
 if ok and type(r) == "table" then return r end
 return {}
end
local function towerRoot()
 if CONFIG.TowerContainer then return CONFIG.TowerContainer end
 for _, n in ipairs({ "Towers", "Tower", "Units" }) do
  local f = workspace:FindFirstChild(n)
  if f then return f end
 end
 return workspace
end
local function collect(name)
 local out = {}
 pcall(function()
  for _, o in ipairs(getnil()) do
   if o.Name == name and (o:IsA("Model") or o:IsA("BasePart")) then out[#out + 1] = o end
  end
 end)
 pcall(function()
  for _, o in ipairs(towerRoot():GetDescendants()) do
   if o.Name == name and o:IsA("Model") then out[#out + 1] = o end
  end
 end)
 return out
end
local function collectSet(name)
 local set = {}
 for _, o in ipairs(collect(name)) do set[o] = true end
 return set
end
local function getPivot(o)
 local ok, p = pcall(function()
  if o:IsA("Model") then return o:GetPivot().Position end
  return o.Position
 end)
 if ok and typeof(p) == "Vector3" then return p end
 return nil
end
local function alive(o)
 if typeof(o) ~= "Instance" then return false end
 local ok, parent = pcall(function() return o.Parent end)
 if not ok then return false end
 if parent then return true end
 return (pcall(function() o.Parent = nil end))
end
local SIG_NAMES = { level = true, upgrade = true, upgradelevel = true, upgrades = true, lvl = true, tier = true }
local function signature(inst)
 local parts = {}
 pcall(function()
  for k, v in pairs(inst:GetAttributes()) do
   if SIG_NAMES[k:lower()] then parts[#parts + 1] = k .. "=" .. tostring(v) end
  end
  for _, c in ipairs(inst:GetChildren()) do
   if c:IsA("ValueBase") and SIG_NAMES[c.Name:lower()] then
    parts[#parts + 1] = c.Name .. "=" .. tostring(c.Value)
   end
  end
 end)
 table.sort(parts)
 return table.concat(parts, ";")
end
local ANCHOR_NAMES = { "map", "currentmap", "maps", "stage", "arena", "level", "waypoints", "path", "paths", "spawns", "spawn" }
local function instPos(o)
 if not o then return nil end
 if o:IsA("Model") then
  local ok, p = pcall(function() return o:GetPivot().Position end)
  if ok and typeof(p) == "Vector3" then return p end
 end
 local ok, p = pcall(function()
  local sum, n = Vector3.new(0, 0, 0), 0
  for _, d in ipairs(o:GetDescendants()) do
   if d:IsA("BasePart") then
    sum = sum + d.Position
    n = n + 1
    if n >= 60 then break end
   end
  end
  if n > 0 then return sum / n end
 end)
 if ok and typeof(p) == "Vector3" then return p end
 return nil
end
local function anchorCandidates()
 local out = {}
 local tr = CONFIG.TowerContainer
 for _, c in ipairs(workspace:GetChildren()) do
  local ln = c.Name:lower()
  if ln ~= "camera" and ln ~= "terrain" and (c:IsA("Model") or c:IsA("Folder"))
   and not Players:GetPlayerFromCharacter(c) and not isOurs(c) and c ~= tr
   and ln ~= "towers" and ln ~= "tower" and ln ~= "units" and ln ~= "enemies" then
   out[#out + 1] = c
  end
 end
 return out
end
local function pickAnchor()
 if CONFIG.AnchorName then
  local c = workspace:FindFirstChild(CONFIG.AnchorName)
  if c then return c, instPos(c) end
 end
 local cands = anchorCandidates()
 for _, nm in ipairs(ANCHOR_NAMES) do
  for _, c in ipairs(cands) do
   if c.Name:lower() == nm then return c, instPos(c) end
  end
 end
 return nil
end
local function describeCands()
 local t = {}
 for i, c in ipairs(anchorCandidates()) do
  if i > 10 then break end
  local p = instPos(c)
  t[#t + 1] = p and ("%s(%.0f,%.0f,%.0f)"):format(c.Name, p.X, p.Y, p.Z) or c.Name
 end
 return table.concat(t, "; ")
end
local function charPos()
 local ch = LP.Character
 local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
 return hrp and hrp.Position
end
local ZERO = Vector3.new(0, 0, 0)
local function anchorDelta(st)
 local a = st.anchor
 if not a then return ZERO end
 local inst = workspace:FindFirstChild(a.name)
 local cur = inst and instPos(inst)
 if not cur then
  Log("[ANCHOR] Anchor '" .. tostring(a.name) .. "' tidak ditemukan saat play, posisi dipakai apa adanya")
  return ZERO
 end
 local d = cur - Vector3.new(a.p[1], a.p[2], a.p[3])
 if d.Magnitude < 1 then return ZERO end
 Log(("[ANCHOR] Peta bergeser (%.1f, %.1f, %.1f) dari rekaman, posisi disesuaikan"):format(d.X, d.Y, d.Z))
 return d
end
local function hdist(a, b)
 local d = a - b
 return math.sqrt(d.X * d.X + d.Z * d.Z)
end
local function followPath(hum, hrp, target, deadline)
 local PathfindingService = game:GetService("PathfindingService")
 local path = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = true })
 local ok = pcall(function() path:ComputeAsync(hrp.Position, target) end)
 if not ok or path.Status ~= Enum.PathStatus.Success then return false end
 for _, wp in ipairs(path:GetWaypoints()) do
  if os.clock() > deadline or not ALIVE or not state.playing then return false end
  if wp.Action == Enum.PathWaypointAction.Jump then hum.Jump = true end
  hum:MoveTo(wp.Position)
  local t1 = os.clock()
  while os.clock() - t1 < 2 and hdist(hrp.Position, wp.Position) > 3 do task.wait(0.1) end
 end
 return true
end
local function walkTo(target, stopDist, timeout)
 local ch = LP.Character
 local hum = ch and ch:FindFirstChildOfClass("Humanoid")
 local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
 if not (hum and hrp) or hum.Health <= 0 then return false end
 local myMatch = state.matchId
 local t0 = os.clock()
 local usedPath = false
 local lastPos, lastMoved = hrp.Position, os.clock()
 hum:MoveTo(target)
 while os.clock() - t0 < timeout do
  if not ALIVE or not state.playing or state.matchId ~= myMatch or hum.Health <= 0 then return false end
  if hdist(hrp.Position, target) <= stopDist then
   hum:MoveTo(hrp.Position)
   return true
  end
  if (hrp.Position - lastPos).Magnitude > 1 then
   lastPos, lastMoved = hrp.Position, os.clock()
  elseif os.clock() - lastMoved > 1.5 then
   if not usedPath then
    usedPath = true
    followPath(hum, hrp, target, t0 + timeout)
   else
    hum.Jump = true
   end
   lastPos, lastMoved = hrp.Position, os.clock()
  end
  hum:MoveTo(target)
  task.wait(0.1)
 end
 return hdist(hrp.Position, target) <= stopDist + 2
end
local S
local function newSession() S = { towers = {}, instToId = {} } end
newSession()
local function register(id, inst)
 local t = S.towers[id]
 if not t then return end
 t.insts[inst] = true
 S.instToId[inst] = id
end
local function diffNew(name, baseline, pos)
 local out = {}
 for _, o in ipairs(collect(name)) do
  if not baseline[o] and not S.instToId[o] then
   local p = getPivot(o)
   if (not p) or (not pos) or (p - pos).Magnitude <= 15 then out[#out + 1] = o end
  end
 end
 return out
end
local function idOfInst(inst)
 local id = S.instToId[inst]
 if id then return id end
 local p = getPivot(inst)
 if p then
  local best, bd
  for i, t in ipairs(S.towers) do
   if t.name == inst.Name and not t.sold then
    local d = (t.pos - p).Magnitude
    if d <= 15 and (not bd or d < bd) then best, bd = i, d end
   end
  end
  if best then register(best, inst) return best end
 end
 return nil
end
local function snapAlive()
 local snap = {}
 for inst, id in pairs(S.instToId) do
  if alive(inst) then snap[inst] = id end
 end
 return snap
end
local function anyDied(snap, id)
 for inst, i in pairs(snap) do
  if i == id and not alive(inst) then return true end
 end
 return false
end
local function pickInst(t, preferNil)
 local nilPick, parPick
 for inst in pairs(t.insts) do
  if alive(inst) then
   if inst.Parent == nil then nilPick = nilPick or inst else parPick = parPick or inst end
  end
 end
 if preferNil == false then return parPick or nilPick end
 return nilPick or parPick
end
local function resolveTower(id, preferNil)
 local t = S.towers[id]
 if not t then return nil end
 for inst in pairs(t.insts) do
  if not alive(inst) then t.insts[inst] = nil; S.instToId[inst] = nil end
 end
 local p = pickInst(t, preferNil)
 if p then return p end
 for _, o in ipairs(collect(t.name)) do
  if not S.instToId[o] and alive(o) then
   local pv = getPivot(o)
   if pv and (pv - t.pos).Magnitude <= 15 then register(id, o) end
  end
 end
 return pickInst(t, preferNil)
end
local function pollUntil(timeout, fn)
 local t0 = os.clock()
 while os.clock() - t0 < timeout do
  local r = fn()
  if r then return r end
  task.wait(0.15)
 end
 return fn()
end
local function sellGone(inst, snap, id, cashBase, inWorld)
 if anyDied(snap, id) or (not alive(inst)) then return true end
 if inWorld then
  local ok, inGame = pcall(function() return inst:IsDescendantOf(game) end)
  if ok and not inGame then return true end
 end
 if CONFIG.SellSuccessByCash and state.cash > cashBase + 0.5 then return true end
 return false
end
local function encodeArg(v)
 local tv = typeof(v)
 if tv == "string" or tv == "number" or tv == "boolean" then return v, true end
 if tv == "Vector3" then return { _t = "V3", v = { v.X, v.Y, v.Z } }, true end
 if tv == "Vector2" then return { _t = "V2", v = { v.X, v.Y } }, true end
 if tv == "CFrame" then return { _t = "CF", v = { v:GetComponents() } }, true end
 if tv == "Color3" then return { _t = "C3", v = { v.R, v.G, v.B } }, true end
 if tv == "Instance" then
  local ok, path = pcall(function() return v:GetFullName() end)
  local okP, par = pcall(function() return v.Parent end)
  if ok and okP and par ~= nil then return { _t = "I", path = path }, true end
  return { _t = "X", info = "Instance(nil-parent)" }, false
 end
 return { _t = "X", info = tv }, false
end
local function describeArg(v)
 local tv = typeof(v)
 if tv == "string" then return 'string("' .. v .. '")' end
 if tv == "number" or tv == "boolean" then return tv .. "(" .. tostring(v) .. ")" end
 if tv == "Vector3" then return ("Vector3(%.1f, %.1f, %.1f)"):format(v.X, v.Y, v.Z) end
 if tv == "Vector2" then return ("Vector2(%.1f, %.1f)"):format(v.X, v.Y) end
 if tv == "CFrame" then local pp = v.Position return ("CFrame(%.1f, %.1f, %.1f)"):format(pp.X, pp.Y, pp.Z) end
 if tv == "Instance" then
  local ok, n = pcall(function() return v:GetFullName() end)
  return "Instance(" .. (ok and n or "?") .. (v.Parent == nil and ", nil-parent" or "") .. ")"
 end
 return tv
end
local function decodeArg(v)
 if type(v) == "table" and v._t then
  if v._t == "V3" then return Vector3.new(unpack(v.v)) end
  if v._t == "V2" then return Vector2.new(unpack(v.v)) end
  if v._t == "CF" then return CFrame.new(unpack(v.v)) end
  if v._t == "C3" then return Color3.new(unpack(v.v)) end
  if v._t == "I" then
   local cur = game
   for part in tostring(v.path):gmatch("[^%.]+") do
    cur = cur and cur:FindFirstChild(part)
   end
   return cur
  end
  return nil
 end
 return v
end
local function processEvent(ev)
 local rec = state.rec
 if not rec then return end
 if ev.kind == "place" then
  local pos = ev.cf.Position
  local newI = {}
  local ok = pollUntil(3, function()
   newI = diffNew(ev.name, ev.baseline, pos)
   return #newI > 0
  end)
  local cost
  if ok then
   cost = pollUntil(0.8, function() return claimSpend(ev.baseSpend) end)
  else
   cost = claimSpend(ev.baseSpend)
   ok = cost ~= nil
  end
  if not ok then
   Log("[X] Place " .. ev.name .. " GAGAL (tidak dicatat)")
   return
  end
  task.wait(0.35)
  local id = #S.towers + 1
  S.towers[id] = { name = ev.name, pos = pos, insts = {} }
  for _, o in ipairs(newI) do register(id, o) end
  for _, o in ipairs(diffNew(ev.name, ev.baseline, pos)) do register(id, o) end
  cost = (type(cost) == "number") and cost or 0
  local prePack = {}
  for _, e in ipairs(ev.pre or {}) do
   local encArgs, allOk, descs = {}, true, {}
   local n = e.args.n or #e.args
   for i = 1, n do
    local enc, okEnc = encodeArg(e.args[i])
    encArgs[i] = enc
    if not okEnc then allOk = false end
    descs[i] = describeArg(e.args[i])
   end
   Log(("[REC] Sebelum place: %s (%s)%s"):format(e.path, table.concat(descs, ", "), allOk and "" or " [argumen tidak bisa disimpan, dilewati]"))
   if allOk then prePack[#prePack + 1] = { path = e.path, args = encArgs, n = n } end
  end
  if #(ev.pre or {}) == 0 then Log("[REC] Tidak ada remote lain sebelum place (6 detik terakhir)") end
  rec.steps[#rec.steps + 1] = {
   t = "place", id = id, name = ev.name, cf = { ev.cf:GetComponents() },
   wave = ev.wave, cash = ev.cash, cost = cost,
   ex = (ev.extra and #ev.extra > 0) and ev.extra or nil, exn = ev.extra and #ev.extra or 0, pre = (#prePack > 0) and prePack or nil,
  }
  Log(("[REC] #%d Place %s (%.1f, %.1f, %.1f) cost $%s"):format(#rec.steps, ev.name, pos.X, pos.Y, pos.Z, fmtNum(cost)))
  Log("[REC] Place args: " .. table.concat(ev.argInfo or {}, ", "))
  do
   local a, apos = pickAnchor()
   if a and apos then
    rec.steps[#rec.steps].anchor = { name = a.Name, p = { apos.X, apos.Y, apos.Z } }
    Log(("[ANCHOR] Record: %s (%.1f, %.1f, %.1f)"):format(a.Name, apos.X, apos.Y, apos.Z))
   else
    Log("[ANCHOR] Record: anchor peta tidak terdeteksi. Kandidat: " .. describeCands())
   end
   local cp = charPos()
   if cp then
    Log(("[POS] Karakter di (%.1f, %.1f, %.1f), jarak ke CFrame %.1f"):format(cp.X, cp.Y, cp.Z, (cp - pos).Magnitude))
   end
  end
  if ev.skipped and ev.skipped > 0 then
   Log(("[!] %d argumen place tidak bisa disimpan (mis. Instance), posisi bisa tidak sesuai"):format(ev.skipped))
  end
  local first = newI[1]
  local pv0 = first and getPivot(first)
  if pv0 then
   Log(("[POS] Record: CFrame (%.1f, %.1f, %.1f) | tower muncul di (%.1f, %.1f, %.1f)"):format(pos.X, pos.Y, pos.Z, pv0.X, pv0.Y, pv0.Z))
  end
  return
 end
 local id = idOfInst(ev.inst)
 if not id then
  Log("[X] " .. ev.kind .. ": tower tidak dikenal (bukan hasil place saat record) - tidak dicatat")
  return
 end
 local tname = S.towers[id].name
 if ev.kind == "upgrade" then
  local cost
  local ok = pollUntil(2.5, function()
   local c = claimSpend(ev.baseSpend)
   if c then cost = c return true end
   local s = signature(ev.inst)
   return ev.baseSig ~= "" and s ~= ev.baseSig
  end)
  if not ok then
   Log(("[X] Upgrade %s #%d GAGAL (tidak dicatat)"):format(tname, id))
   return
  end
  rec.steps[#rec.steps + 1] = { t = "upgrade", id = id, nilArg = ev.nilArg, wave = ev.wave, cash = ev.cash, cost = cost or 0 }
  Log(("[REC] #%d Upgrade %s (tower #%d) cost $%s"):format(#rec.steps, tname, id, fmtNum(cost or 0)))
 elseif ev.kind == "sell" then
  local ok = pollUntil(4, function()
   return sellGone(ev.inst, ev.snap, id, ev.cashBase, ev.inWorld)
  end)
  if not ok then
   Log(("[X] Sell %s #%d GAGAL (tidak dicatat)"):format(tname, id))
   return
  end
  S.towers[id].sold = true
  rec.steps[#rec.steps + 1] = { t = "sell", id = id, nilArg = ev.nilArg, wave = ev.wave, cash = ev.cash, cost = 0 }
  Log(("[REC] #%d Sell %s (tower #%d)"):format(#rec.steps, tname, id))
 elseif ev.kind == "target" then
  rec.steps[#rec.steps + 1] = { t = "target", id = id, nilArg = ev.nilArg, wave = ev.wave, cash = ev.cash, cost = 0 }
  Log(("[REC] #%d Target %s (tower #%d)"):format(#rec.steps, tname, id))
 end
end
local PRE_SKIP = { "vote", "speed", "playagain", "ping" }
local SEEN_SKIP = { "move", "mouse", "camera", "ping", "heartbeat", "cursor", "look" }
local function noteOther(remote, args, method)
 local ok, path = pcall(function() return remote:GetFullName() end)
 if not ok then return end
 local lp = path:lower()
 local now = os.clock()
 if (method == nil or method == "FireServer") and lp:sub(-12) == "misc.enchant" then
  state.enchantArgs = args
  state.enchantCaptures = (state.enchantCaptures or 0) + 1
  Log("[ENCHANT] Unit ditangkap dari klik manual")
 end
 if (method == nil or method == "FireServer") and lp:find("mapready", 1, true) and not state.mapReady then
  state.mapReady = true
  if state.wave >= 1 and state.wave1At > 0 then
   Log(("[EVENT] MapReady terdeteksi (%.0f detik setelah Wave 1)"):format(now - state.wave1At))
  else
   Log("[EVENT] MapReady terdeteksi (sebelum Wave 1)")
  end
 end
 local spam = false
 for _, k in ipairs(SEEN_SKIP) do if lp:find(k, 1, true) then spam = true break end end
 if not spam then
  local e = state.seen[path]
  if not e then e = { n = 0 }; state.seen[path] = e end
  e.n, e.t, e.args, e.m = e.n + 1, now, args, method or "FireServer"
 end
 if method == "InvokeServer" then return end
 for _, k in ipairs(PRE_SKIP) do if lp:find(k, 1, true) then return end end
 if not (state.recording and remote:IsDescendantOf(RS)) then return end
 local r = state.recent
 for i = #r, 1, -1 do
  if r[i].remote == remote then
   if now - r[i].t < 0.25 then
    r[i].t, r[i].args = now, args
    return
   end
   break
  end
 end
 r[#r + 1] = { t = now, remote = remote, path = path, args = args }
 while #r > 40 do table.remove(r, 1) end
end
local function dumpSeen()
 local list = {}
 for path, e in pairs(state.seen) do list[#list + 1] = { path = path, e = e } end
 table.sort(list, function(x, y) return x.e.t > y.e.t end)
 if #list == 0 then Log("[SNIFF] Tidak ada remote lain yang terlihat") return end
 for i = 1, math.min(#list, 20) do
  local e = list[i].e
  local d = {}
  for k = 1, (e.args and (e.args.n or #e.args) or 0) do d[k] = describeArg(e.args[k]) end
  Log(("[SNIFF] %s x%d [%s] (%s)"):format(list[i].path, e.n, e.m == "InvokeServer" and "Invoke" or "Fire", table.concat(d, ", ")))
 end
end
local function snapshotPre()
 local now, out, seen = os.clock(), {}, {}
 local r = state.recent
 for i = #r, 1, -1 do
  local e = r[i]
  if now - e.t <= 6 and not seen[e.remote] then
   seen[e.remote] = true
   table.insert(out, 1, e)
  end
 end
 while #out > 8 do table.remove(out, 1) end
 return out
end
genv.FNTD_Handler = function(remote, args, method)
 local kind = remoteKind[remote]
 if not kind or (method and method ~= "FireServer") then noteOther(remote, args, method) return end
 if not state.recording then return end
 local ev = { kind = kind, wave = state.wave, cash = state.cash, cashBase = state.cash, baseSpend = state.spend }
 ev.char = charPos()
 if kind == "place" then
  local name, cf = args[1], args[2]
  if type(name) ~= "string" or typeof(cf) ~= "CFrame" then return end
  ev.name, ev.cf = name, cf
  ev.extra, ev.skipped, ev.argInfo = {}, 0, {}
  local n = args.n or #args
  for i = 1, n do ev.argInfo[i] = describeArg(args[i]) end
  for i = 3, n do
   local enc, okEnc = encodeArg(args[i])
   ev.extra[#ev.extra + 1] = enc
   if not okEnc then ev.skipped = ev.skipped + 1 end
  end
  ev.baseline = collectSet(name)
  ev.pre = snapshotPre()
 else
  local inst = args[1]
  if typeof(inst) ~= "Instance" then return end
  ev.inst = inst
  ev.inWorld = inst:IsDescendantOf(game)
  ev.nilArg = (inst.Parent == nil)
  ev.baseSig = signature(inst)
  ev.snap = snapAlive()
 end
 state.queue[#state.queue + 1] = ev
end
local function installHook()
 if not (hookmetamethod and getnamecallmethod) then return genv.FNTD_HookInstalled and true or false end
 local function layer(methods)
  local old
  local fn = function(self, ...)
   local m = getnamecallmethod()
   if methods[m] then
    local h = genv.FNTD_Handler
    if h and not checkcaller() then
     local args = table.pack(...)
     task.defer(h, self, args, m)
    end
   end
   if setnamecallmethod then pcall(setnamecallmethod, m) end
   return old(self, ...)
  end
  old = hookmetamethod(game, "__namecall", newcclosure and newcclosure(fn) or fn)
 end
 if not genv.FNTD_HookInstalled then
  layer({ FireServer = true })
  genv.FNTD_HookInstalled = true
 end
 if CONFIG.SniffInvoke and not genv.FNTD_InvokeHooked then
  layer({ InvokeServer = true })
  genv.FNTD_InvokeHooked = true
 end
 return true
end
local function startRecord()
 if state.recording then return end
 if not (R.Summon and R.Upgrade and R.Sell and R.Target) then
  Log("[!] Remote tower belum ketemu, Record tidak bisa dimulai") return
 end
 if not hookOK then
  Log("[!] Executor tidak mendukung hookmetamethod, Record tidak bisa") return
 end
 if state.playing then
  state.playing = false
  Log("[PLAY] dihentikan karena Record dimulai")
 end
 newSession()
 state.queue = {}
 state.recent = {}
 state.rec = { steps = {} }
 state.recording = true
 Log("[REC] Record dimulai. Place/Upgrade/Sell/Target yang BERHASIL akan dicatat.")
 Log("[ANCHOR] Record kandidat: " .. describeCands())
 if uiRefresh then uiRefresh() end
end
local function stopRecord()
 if not state.recording then return end
 state.recording = false
 if uiRefresh then uiRefresh() end
 task.spawn(function()
  local t0 = os.clock()
  while (#state.queue > 0 or state.busy) and os.clock() - t0 < 8 do task.wait(0.1) end
  local rec = state.rec
  state.loaded = { name = "(belum disimpan)", steps = rec.steps }
  Log(("[REC] Record selesai: %d step. Simpan di tab Makro."):format(#rec.steps))
  dumpSeen()
  if uiRefresh then uiRefresh() end
 end)
end
task.spawn(function()
 while ALIVE do
  local ev = table.remove(state.queue, 1)
  if ev then
   state.busy = true
   local nBefore = state.rec and #state.rec.steps or 0
   local ok, err = pcall(processEvent, ev)
   if state.rec and #state.rec.steps > nBefore then
    local stp = state.rec.steps[#state.rec.steps]
    if ev.char then stp.char = { ev.char.X, ev.char.Y, ev.char.Z } end
    if not stp.anchor then
     local a, ap = pickAnchor()
     if a and ap then stp.anchor = { name = a.Name, p = { ap.X, ap.Y, ap.Z } } end
    end
   end
   if not ok then Log("[!] Error record: " .. tostring(err)) end
   state.busy = false
  else
   task.wait(0.05)
  end
 end
end)
local function execPlace(st, ctx)
 if not ctx.cf then ctx.cf = CFrame.new(unpack(st.cf)) + (ctx.delta or anchorDelta(st)) end
 local cf = ctx.cf
 local pos = cf.Position
 if not ctx.baseline then ctx.baseline = collectSet(st.name) end
 local late = diffNew(st.name, ctx.baseline, pos)
 local ok = #late > 0
 local baseSpend = state.spend
 if not ok then
  ctx.try = (ctx.try or 0) + 1
  local mode = (ctx.try - 1) % 3
  ctx.mode = mode
  local extra, n = {}, 0
  local total = st.exn or (st.ex and #st.ex) or 0
  if mode ~= 2 then
   for i = 1, total do
    local val = decodeArg(st.ex and st.ex[i])
    if val ~= nil or mode == 0 then
     n = n + 1
     extra[n] = val
    end
   end
  end
  if mode == 0 and st.pre then
   for _, e in ipairs(st.pre) do
    local rem = decodeArg({ _t = "I", path = e.path })
    if rem and rem:IsA("RemoteEvent") then
     local a, na = {}, (e.n or #e.args)
     for i = 1, na do a[i] = decodeArg(e.args[i]) end
     pcall(function() rem:FireServer(unpack(a, 1, na)) end)
     Log("[SEND] pre-remote " .. e.path)
     task.wait(0.1)
    else
     Log("[!] pre-remote tidak ditemukan: " .. tostring(e.path))
    end
   end
  end
  local desc = { describeArg(st.name), describeArg(cf) }
  for i = 1, n do desc[#desc + 1] = describeArg(extra[i]) end
  Log(("[SEND] Place mode %d: %s"):format(mode, table.concat(desc, ", ")))
  R.Summon:FireServer(st.name, cf, unpack(extra, 1, n))
  ok = pollUntil(2.5, function()
   local n = diffNew(st.name, ctx.baseline, pos)
   if #n > 0 then late = n return true end
   return false
  end)
  if not ok and claimSpend(baseSpend) then ok = true end
 else
  claimSpend(baseSpend)
 end
 if not ok then
  Log(("[!] Place %s: perintah terkirim tapi tower tidak muncul & cash tidak turun (mode %s, cash=$%s, biaya rekaman=$%s, jarak karakter=%s)"):format(
   st.name, tostring(ctx.mode), fmtNum(state.cash), fmtNum(st.cost or 0),
   charPos() and ("%.1f"):format((charPos() - pos).Magnitude) or "?"))
  return false
 end
 S.towers[st.id] = S.towers[st.id] or { name = st.name, pos = pos, insts = {} }
 for _, o in ipairs(late) do register(st.id, o) end
 task.wait(0.35)
 local later = diffNew(st.name, ctx.baseline, pos)
 for _, o in ipairs(later) do register(st.id, o) end
 claimSpend(baseSpend)
 if ctx.mode ~= nil then Log(("[PLACE] Berhasil dengan mode %d"):format(ctx.mode)) end
 local first = late[1] or later[1]
 local pv = first and getPivot(first)
 if pv then
  Log(("[POS] Play: target (%.1f, %.1f, %.1f) | tower muncul di (%.1f, %.1f, %.1f) | selisih %.1f stud"):format(
   pos.X, pos.Y, pos.Z, pv.X, pv.Y, pv.Z, (pv - pos).Magnitude))
 end
 return true
end
local function execUpgrade(st, ctx)
 local inst = resolveTower(st.id, st.nilArg)
 if not inst then Log("[!] Upgrade: tower #" .. st.id .. " belum ketemu, menunggu...") return false end
 if ctx.baseSig == nil then ctx.baseSig = signature(inst) end
 if ctx.baseSig ~= "" and signature(inst) ~= ctx.baseSig then return true end
 local baseSpend = state.spend
 R.Upgrade:FireServer(inst)
 return pollUntil(2, function()
  if claimSpend(baseSpend) then return true end
  return ctx.baseSig ~= "" and signature(inst) ~= ctx.baseSig
 end) and true or false
end
local function execSell(st, ctx)
 local inst = resolveTower(st.id, st.nilArg)
 if not inst then
  if ctx.fired then return true end
  Log("[!] Sell: tower #" .. st.id .. " tidak ketemu, menunggu...")
  return false
 end
 local snap = snapAlive()
 local cashBase = state.cash
 local inWorld = inst:IsDescendantOf(game)
 R.Sell:FireServer(inst)
 ctx.fired = true
 local ok = pollUntil(3, function()
  return sellGone(inst, snap, st.id, cashBase, inWorld)
 end)
 if ok then
  S.towers[st.id].sold = true
  return true
 end
 return false
end
local function execTarget(st, ctx)
 local inst = resolveTower(st.id, st.nilArg)
 if not inst then Log("[!] Target: tower #" .. st.id .. " belum ketemu, menunggu...") return false end
 R.Target:FireServer(inst)
 task.wait(0.2)
 return true
end
local function approach(st, ctx)
 ctx.delta = ctx.delta or anchorDelta(st)
 local target, stop
 if st.t == "place" and st.cf then
  target = (ctx.cf and ctx.cf.Position) or (CFrame.new(unpack(st.cf)).Position + ctx.delta)
  stop = 2.5
 else
  local inst = resolveTower(st.id, st.nilArg)
  local pv = inst and getPivot(inst)
  if pv then target, stop = pv, 4 end
 end
 if not target and st.char then
  target, stop = Vector3.new(st.char[1], st.char[2], st.char[3]) + ctx.delta, 4
 end
 if not target then return end
 local cp = charPos()
 if cp and hdist(cp, target) > stop + 1.5 then
  Log(("[WALK] Karakter berjalan ke (%.1f, %.1f, %.1f), jarak %.0f stud"):format(target.X, target.Y, target.Z, hdist(cp, target)))
  local okW = walkTo(target, stop, CONFIG.WalkTimeout or 25)
  local cp2 = charPos()
  if okW then
   Log(("[WALK] Sampai (jarak ke target %.1f stud)"):format(cp2 and hdist(cp2, target) or -1))
  else
   Log("[!] [WALK] Belum sampai (timeout/terhalang), step tetap dicoba")
  end
  task.wait(0.2)
 end
end
local EXEC = { place = execPlace, upgrade = execUpgrade, sell = execSell, target = execTarget }
local function runMacro(macro, myMatch)
 newSession()
 local total = #macro.steps
 local function aborted()
  return (not ALIVE) or (not state.playing) or state.matchId ~= myMatch or state.haltMatch == myMatch
 end
 Log(("[PLAY] Mulai makro '%s' (%d step)"):format(tostring(macro.name), total))
 Log("[ANCHOR] Play kandidat: " .. describeCands())
 if CONFIG.WaitMapReady and not state.mapReady and state.wave <= 1
  and state.wave1At > 0 and os.clock() - state.wave1At < 60 then
  local t0, lastWait = os.clock(), 0
  while not aborted() and not state.mapReady and os.clock() - t0 < (CONFIG.MapReadyTimeout or 45) do
   if os.clock() - lastWait > 8 then
    lastWait = os.clock()
    Log("[WAIT] Menunggu sinyal MapReady (map selesai dimuat)...")
   end
   task.wait(0.25)
  end
  if not state.mapReady and not aborted() then
   Log("[!] MapReady tidak terdeteksi, makro tetap dijalankan")
  end
 end
 for i, st in ipairs(macro.steps) do
  if aborted() then return "abort" end
  local label = ("%s%s"):format(st.t, st.name and (" " .. st.name) or (" #" .. tostring(st.id)))
  state.progress = ("%d/%d  %s"):format(i, total, label)
  local lastLog = 0
  while not aborted() do
   if state.wave >= (st.wave or 0) and state.cash >= (st.cost or 0) then break end
   if os.clock() - lastLog > 8 then
    lastLog = os.clock()
    Log(("[WAIT] Step %d/%d %s: butuh wave>=%d & cash>=$%s"):format(i, total, label, st.wave or 0, fmtNum(st.cost or 0)))
   end
   task.wait(0.1)
  end
  if aborted() then return "abort" end
  local ctx, attempts = {}, 0
  while not aborted() do
   attempts = attempts + 1
   if cfg.walkToTower and CONFIG.MoveCharacter ~= false then pcall(approach, st, ctx) end
   local okRun, res = pcall(EXEC[st.t], st, ctx)
   if okRun and res then
    Log(("[OK] [%d/%d] %s%s"):format(i, total, label, (st.cost and st.cost > 0) and (" ($" .. fmtNum(st.cost) .. ")") or ""))
    break
   end
   if not okRun then Log("[!] Error step: " .. tostring(res)) end
   if attempts % 4 == 1 then
    Log(("[RETRY] Step %d/%d %s belum berhasil, menunggu cash/ulang (percobaan %d)"):format(i, total, label, attempts))
   end
   task.wait(0.5)
   while not aborted() and state.cash < (st.cost or 0) do task.wait(0.1) end
  end
 end
 if aborted() then return "abort" end
 state.progress = ("selesai (%d/%d)"):format(total, total)
 Log("[PLAY] Makro selesai untuk match ini. Menunggu match berikutnya...")
 return "done"
end
local function playLoop()
 while ALIVE and state.playing do
  local m = state.loaded
  if not m or #m.steps == 0 then
   Log("[!] Tidak ada makro. Record atau Muat dulu.")
   state.playing = false
   if uiRefresh then uiRefresh() end
   break
  end
  while ALIVE and state.playing and genv.FNTD_WaveKnown and state.wave < 1 do task.wait(0.25) end
  if not (ALIVE and state.playing) then break end
  local myMatch = state.matchId
  local res = runMacro(m, myMatch)
  if res == "done" or state.haltMatch == myMatch then
   while ALIVE and state.playing and state.matchId == myMatch do task.wait(0.25) end
  end
  task.wait(0.3)
 end
end
local function stopPlay()
 if not state.playing then return end
 state.playing = false
 Log("[PLAY] Dihentikan.")
 if uiRefresh then uiRefresh() end
end
local function startPlay()
 if state.playing then return end
 if state.recording then Log("[!] Hentikan Record dulu") return end
 if not state.loaded or #state.loaded.steps == 0 then
  Log("[!] Belum ada makro. Record atau Muat dulu.") return
 end
 if not (R.Summon and R.Upgrade and R.Sell and R.Target) then
  Log("[!] Remote tower belum ketemu") return
 end
 state.playing = true
 Log("[PLAY] Aktif. Makro akan jalan di match ini / match berikutnya.")
 if uiRefresh then uiRefresh() end
 if not state.loopRunning then
  state.loopRunning = true
  task.spawn(function()
   local ok, err = pcall(playLoop)
   if not ok then Log("[!] Error playLoop: " .. tostring(err)) end
   state.loopRunning = false
  end)
 end
end
local OWNER_KEYS = { owner = true, ownerid = true, player = true, playername = true, userid = true, placedby = true, ownername = true }
local function ownedByOther(inst)
 local known, mine = false, false
 local function check(v)
  known = true
  if v == LP or v == LP.UserId or v == LP.Name or tostring(v) == tostring(LP.UserId) then mine = true end
 end
 pcall(function()
  for k, v in pairs(inst:GetAttributes()) do
   if OWNER_KEYS[k:lower()] then check(v) end
  end
  for _, c in ipairs(inst:GetChildren()) do
   if c:IsA("ValueBase") and OWNER_KEYS[c.Name:lower()] then check(c.Value) end
  end
 end)
 return known and not mine
end
local function knownTowerNames()
 local set = {}
 local m = state.loaded
 if m then
  for _, st in ipairs(m.steps) do
   if st.t == "place" and st.name then set[st.name] = true end
  end
 end
 for _, t in ipairs(S.towers) do if t.name then set[t.name] = true end end
 return set
end
local function collectAllTowers()
 local groups = {}
 local names = knownTowerNames()
 local function add(inst)
  if not alive(inst) or ownedByOther(inst) then return end
  local pos = getPivot(inst)
  for _, g in ipairs(groups) do
   if g.name == inst.Name and pos and g.pos and (g.pos - pos).Magnitude <= 3 then
    g.insts[#g.insts + 1] = inst
    return
   end
  end
  groups[#groups + 1] = { name = inst.Name, pos = pos, insts = { inst } }
 end
 local root = towerRoot()
 if root ~= workspace then
  for _, c in ipairs(root:GetChildren()) do
   if c:IsA("Model") then
    add(c)
   elseif c:IsA("Folder") and not (Players:FindFirstChild(c.Name) and c.Name ~= LP.Name) then
    for _, d in ipairs(c:GetChildren()) do
     if d:IsA("Model") then add(d) end
    end
   end
  end
 else
  for _, o in ipairs(workspace:GetDescendants()) do
   if o:IsA("Model") and names[o.Name] then add(o) end
  end
 end
 for _, o in ipairs(getnil()) do
  if names[o.Name] and (o:IsA("Model") or o:IsA("BasePart")) then add(o) end
 end
 return groups
end
local function detectArgNil()
 local m = state.loaded
 local t, f = 0, 0
 if m then
  for _, st in ipairs(m.steps) do
   if st.nilArg == true then t = t + 1 elseif st.nilArg == false then f = f + 1 end
  end
 end
 if t + f == 0 then return true end
 return t >= f
end
local function trySell(inst)
 local cashBase = state.cash
 local inWorld = inst.Parent ~= nil
 R.Sell:FireServer(inst)
 return pollUntil(2, function()
  if not alive(inst) then return true end
  if inWorld and not inst:IsDescendantOf(game) then return true end
  return state.cash > cashBase + 0.5
 end) and true or false
end
local function nilArgById()
 local map = {}
 local m = state.loaded
 if m then
  for _, st in ipairs(m.steps) do
   if st.id and st.nilArg ~= nil and map[st.id] == nil then map[st.id] = st.nilArg end
  end
 end
 return map
end
local function groupAlreadySold(g)
 for _, inst in ipairs(g.insts) do
  local id = S.instToId[inst]
  if id and S.towers[id] and S.towers[id].sold then return true end
 end
 return false
end
local function sellAllTowers(reason)
 if state.selling then return end
 if not R.Sell then Log("[!] [AUTOSELL] Remote Sell belum ketemu") return end
 state.selling = true
 local myMatch = state.matchId
 local preferNil = detectArgNil()
 Log("[AUTOSELL] Mulai sell semua tower (" .. tostring(reason) .. ")")
 local sold1, failed1, missing1 = 0, 0, 0
 local nilMap = nilArgById()
 local ids = {}
 for id in pairs(S.towers) do ids[#ids + 1] = id end
 table.sort(ids)
 for pass = 1, 2 do
  failed1, missing1 = 0, 0
  for _, id in ipairs(ids) do
   if not ALIVE or state.matchId ~= myMatch then break end
   local t = S.towers[id]
   if t and not t.sold then
    local want = nilMap[id]
    if want == nil then want = preferNil end
    local inst = resolveTower(id, want)
    if not inst then
     missing1 = missing1 + 1
    else
     local ok = trySell(inst)
     if not ok then
      local alt = resolveTower(id, not want)
      if alt and alt ~= inst then ok = trySell(alt) end
     end
     if ok then t.sold = true; sold1 = sold1 + 1 else failed1 = failed1 + 1 end
     task.wait(0.1)
    end
   end
  end
  if failed1 == 0 then break end
 end
 Log(("[AUTOSELL] Fase 1 (tower makro): %d terjual, %d gagal, %d tidak ditemukan"):format(sold1, failed1, missing1))
 local sold2, failed2 = 0, 0
 for pass = 1, 3 do
  if not ALIVE or state.matchId ~= myMatch then break end
  local groups = {}
  for _, g in ipairs(collectAllTowers()) do
   if not groupAlreadySold(g) then groups[#groups + 1] = g end
  end
  if #groups == 0 then break end
  Log(("[AUTOSELL] Fase 2 pass %d: %d tower tersisa"):format(pass, #groups))
  failed2 = 0
  for _, g in ipairs(groups) do
   if not ALIVE or state.matchId ~= myMatch then break end
   local order = {}
   for _, inst in ipairs(g.insts) do order[#order + 1] = inst end
   table.sort(order, function(a, b)
    local an, bn = (a.Parent == nil), (b.Parent == nil)
    if an == bn then return false end
    if preferNil then return an else return not an end
   end)
   local ok = false
   for _, inst in ipairs(order) do
    ok = trySell(inst)
    if ok then break end
   end
   if ok then sold2 = sold2 + 1 else failed2 = failed2 + 1 end
   task.wait(0.1)
  end
  if failed2 == 0 then break end
 end
 Log(("[AUTOSELL] Fase 2 (pemindaian): %d terjual, %d gagal"):format(sold2, failed2))
 Log(("[AUTOSELL] Selesai: total %d terjual, %d gagal"):format(sold1 + sold2, failed1 + failed2))
 state.selling = false
 if uiRefresh then uiRefresh() end
end
task.spawn(function()
 while ALIVE do
  task.wait(1)
  pcall(function()
   if not cfg.autoSell or state.selling then return end
   if state.autoSellMatch == state.matchId then return end
   local w = tonumber(cfg.autoSellWave) or 0
   if w > 0 and state.wave >= w then
    state.autoSellMatch = state.matchId
    state.haltMatch = state.matchId
    task.spawn(sellAllTowers, "wave " .. state.wave)
   end
  end)
 end
end)
local function sanitize(n)
 n = tostring(n or "")
 n = n:gsub("[^%w_%- ]", "")
 n = n:gsub("^%s+", "")
 n = n:gsub("%s+$", "")
 return n
end
local function ensureFolder()
 if hasFS and not isfolder(CONFIG.Folder) then makefolder(CONFIG.Folder) end
end
local function pathOf(name) return CONFIG.Folder .. "/" .. name .. ".json" end
local function saveSettings()
 if not hasFS then return end
 pcall(function()
  ensureFolder()
  writefile(settingsPath(), HttpService:JSONEncode(cfg))
 end)
end
local function loadSettings()
 if not hasFS then return end
 pcall(function()
  ensureFolder()
  local p = settingsPath()
  local legacy = CONFIG.Folder .. "/_settings.json"
  if not isfile(p) and isfile(legacy) then
   writefile(p, readfile(legacy))
  end
  if isfile(p) then
   local d = HttpService:JSONDecode(readfile(p))
   for k, v in pairs(d) do
    if cfg[k] ~= nil or k == "selected" then cfg[k] = v end
   end
  end
 end)
end
local function listMacros()
 local out = {}
 if not hasFS then return out end
 pcall(function()
  ensureFolder()
  for _, f in ipairs(listfiles(CONFIG.Folder)) do
   local n = f:match("([^/\\]+)%.json$")
   if n and n:sub(1, 1) ~= "_" then out[#out + 1] = n end
  end
 end)
 table.sort(out)
 return out
end
local function saveMacro(name)
 name = sanitize(name)
 if not hasFS then Log("[!] Executor tidak punya file system, tidak bisa Save") return end
 if name == "" then Log("[!] Isi nama makro dulu") return end
 local m = state.loaded
 if not m or #m.steps == 0 then Log("[!] Tidak ada makro untuk disimpan") return end
 local ok, err = pcall(function()
  ensureFolder()
  writefile(pathOf(name), HttpService:JSONEncode({ version = 1, name = name, steps = m.steps }))
 end)
 if not ok then Log("[!] Gagal simpan: " .. tostring(err)) return end
 m.name = name
 cfg.selected = name
 saveSettings()
 Log(("[SAVE] Makro '%s' disimpan (%d step)"):format(name, #m.steps))
 if uiRefreshList then uiRefreshList() end
 if uiRefresh then uiRefresh() end
end
local function loadMacro(name)
 name = sanitize(name)
 if not hasFS then Log("[!] Executor tidak punya file system") return false end
 if name == "" or not isfile(pathOf(name)) then Log("[!] Makro tidak ditemukan: " .. name) return false end
 local ok, data = pcall(function() return HttpService:JSONDecode(readfile(pathOf(name))) end)
 if not ok or type(data) ~= "table" or type(data.steps) ~= "table" then
  Log("[!] File makro rusak: " .. name) return false
 end
 state.loaded = { name = name, steps = data.steps }
 cfg.selected = name
 saveSettings()
 Log(("[LOAD] Makro '%s' dimuat (%d step)"):format(name, #data.steps))
 if uiRefresh then uiRefresh() end
 return true
end
local function deleteMacro(name)
 name = sanitize(name)
 if not hasFS or name == "" or not isfile(pathOf(name)) then Log("[!] Makro tidak ditemukan: " .. name) return end
 pcall(delfile, pathOf(name))
 if cfg.selected == name then cfg.selected = nil; saveSettings() end
 Log("[DEL] Makro dihapus: " .. name)
 if uiRefreshList then uiRefreshList() end
end
local DIFF_NAMES = { "Easy", "Medium", "Hard", "Impossible", "Nightmare" }
local ENDLESS_ID = "99"
local function sendVote()
 local r = getRemote("Remotes", "Main", "Vote")
 if not r then Log("[!] Remote Vote tidak ditemukan") return end
 if cfg.voteMode == "endless" then
  local pick = math.clamp(math.floor(tonumber(cfg.endlessPick) or 2), 1, 9)
  r:FireServer(ENDLESS_ID, pick, 1)
  Log(("[VOTE] Endless | Map %d"):format(pick))
  return
 end
 local night = math.clamp(math.floor(tonumber(cfg.voteNight) or 1), 1, 6)
 local diff = math.clamp(math.floor(tonumber(cfg.voteDiff) or 1), 1, 5)
 r:FireServer(tostring(cfg.voteMap or "1"), night, diff)
 Log(("[VOTE] Normal | Map %s | Night %d | %s"):format(tostring(cfg.voteMap), night, DIFF_NAMES[diff]))
end
local guiCache = { endText = nil, vote = false, t = 0 }
local function scanGui()
 local pg = LP:FindFirstChild("PlayerGui")
 if not pg then return nil, false end
 local endText, vote, n = nil, false, 0
 for _, o in ipairs(pg:GetDescendants()) do
  n = n + 1
  if n % 400 == 0 then task.wait() end
  if (o:IsA("TextLabel") or o:IsA("TextButton")) and o.Text ~= "" and #o.Text <= 40 and not isOurs(o) then
   local t = o.Text:lower()
   if not endText then
    for _, k in ipairs(CONFIG.EndKeywords) do
     if t:find(k, 1, true) and guiVisible(o) then endText = o.Text break end
    end
   end
   if not vote then
    for _, k in ipairs(CONFIG.VoteKeywords) do
     if t:find(k, 1, true) and guiVisible(o) then vote = true break end
    end
   end
  end
  if endText and vote then break end
 end
 return endText, vote
end
local function refreshGuiCache()
 if os.clock() - guiCache.t < 2.4 then return end
 guiCache.t = os.clock()
 guiCache.endText, guiCache.vote = scanGui()
end
local function votePresent() refreshGuiCache() return guiCache.vote end
local function endPresentText() refreshGuiCache() return guiCache.endText end
local ENCH_VARIANTS = { "Damage I", "Damage II", "Damage III", "Range I", "Range II", "Range III", "Speed I", "Speed II", "Speed III", "Boss Killer", "Withered", "Puppets Nightmare", "Shadow" }
local ROMAN_TIER = { i = "I", ii = "II", iii = "III", ["1"] = "I", ["2"] = "II", ["3"] = "III" }
local function plainLower(t) return (tostring(t):gsub("<[^>]->", ""):lower():gsub("[^%a]", "")) end
local function matchEnchant(text)
 local t = tostring(text or ""):gsub("<[^>]->", "")
 t = t:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
 if t == "boss killer" then return "Boss Killer" end
 if t == "withered" then return "Withered" end
 if t == "puppets nightmare" or t == "puppet's nightmare" then return "Puppets Nightmare" end
 if t == "shadow" then return "Shadow" end
 local kind, tier = t:match("^(%a+)%s+([ivx%d]+)")
 if (kind == "damage" or kind == "range" or kind == "speed") and ROMAN_TIER[tier] then
  return kind:sub(1, 1):upper() .. kind:sub(2) .. " " .. ROMAN_TIER[tier]
 end
 return nil
end
local ench = { rolls = 0, open = false, last = "-", same = 0, hinted = false }
local enchUI
local function viewMax()
 local cam = workspace.CurrentCamera
 local vp = cam and cam.ViewportSize or Vector2.new(1000, 500)
 return math.max(vp.X, vp.Y)
end
local function findEnchantUI()
 if enchUI and enchUI.btn.Parent and guiVisible(enchUI.btn) then return enchUI.btn end
 enchUI = nil
 local pg = LP:FindFirstChild("PlayerGui")
 if not pg then return nil end
 local btn, title, n = nil, nil, 0
 local names = {}
 for _, o in ipairs(pg:GetDescendants()) do
  n = n + 1
  if n % 500 == 0 then task.wait() end
  if (o:IsA("TextButton") or o:IsA("TextLabel")) and #o.Text > 0 and #o.Text <= 40 and not isOurs(o) and guiVisible(o) then
   local pl = plainLower(o.Text)
   if pl == "enchant" and not btn then btn = o
   elseif pl == "enchants" and not title then title = o
   elseif #names < 30 and matchEnchant(o.Text) then names[#names + 1] = o end
  end
 end
 if not btn then return nil end
 local ok = title ~= nil
 if not ok then
  local maxD = (CONFIG.EnchantReadRadius or 0.5) * viewMax()
  local bpos = btn.AbsolutePosition + btn.AbsoluteSize / 2
  for _, o in ipairs(names) do
   if (o.AbsolutePosition + o.AbsoluteSize / 2 - bpos).Magnitude <= maxD then ok = true break end
  end
 end
 if not ok then return nil end
 enchUI = { btn = btn, title = title or btn }
 return btn
end
local function inChances(o)
 local p = o.Parent
 while p and p ~= game do
  if p.Name:lower():find("chance") then return true end
  p = p.Parent
 end
 return false
end
local function readEnchant()
 local btn = findEnchantUI()
 if not btn then return nil, nil end
 local maxD = (CONFIG.EnchantReadRadius or 0.5) * viewMax()
 local bpos = btn.AbsolutePosition + btn.AbsoluteSize / 2
 local anc = btn.Parent
 for _ = 1, 8 do
  if not anc or anc:IsA("PlayerGui") then break end
  local best, bd
  for _, o in ipairs(anc:GetDescendants()) do
   if o ~= btn and (o:IsA("TextLabel") or o:IsA("TextButton")) and guiVisible(o) then
    local m = matchEnchant(o.Text)
    if m and not inChances(o) then
     local d = (o.AbsolutePosition + o.AbsoluteSize / 2 - bpos).Magnitude
     if o.Name == "Enchant" then d = d - 1e6 end
     if d <= maxD and (not bd or d < bd) then best, bd = m, d end
    end
   end
  end
  if best then return best, btn end
  anc = anc.Parent
 end
 return nil, btn
end
local function describeEnchantCands(btn)
 local out = {}
 local maxD = (CONFIG.EnchantReadRadius or 0.5) * viewMax()
 local bpos = btn.AbsolutePosition + btn.AbsoluteSize / 2
 local anc = btn.Parent
 for _ = 1, 3 do if anc and anc.Parent and not anc.Parent:IsA("PlayerGui") then anc = anc.Parent end end
 if anc then
  for _, o in ipairs(anc:GetDescendants()) do
   if (o:IsA("TextLabel") or o:IsA("TextButton")) and #o.Text > 0 and #o.Text <= 24 and guiVisible(o)
    and (o.AbsolutePosition + o.AbsoluteSize / 2 - bpos).Magnitude <= maxD then
    out[#out + 1] = o.Name .. "=" .. o.Text
    if #out >= 10 then break end
   end
  end
 end
 return table.concat(out, " | ")
end
local function enchantStop(reason, success)
 cfg.autoEnchant = false
 saveSettings()
 Log("[ENCHANT] " .. (success and "SELESAI: " or "Berhenti: ") .. reason)
 if success then
  pcall(function()
   game:GetService("StarterGui"):SetCore("SendNotification", { Title = "FNTD Legacy", Text = "Enchant didapat: " .. reason, Duration = 8 })
  end)
 end
 if uiRefresh then uiRefresh() end
end
local function enchantTick()
 local btn = findEnchantUI()
 if not btn then
  if ench.open then
   ench.open = false
   state.enchantArgs = nil
   ench.rolls, ench.same, ench.hinted = 0, 0, false
   Log("[ENCHANT] UI enchant ditutup" .. (cfg.autoEnchant and ". Buka lagi dan tekan ENCHANT sekali untuk melanjutkan" or ""))
  end
  return
 end
 if not ench.open then Log("[ENCHANT] UI enchant terbuka") end
 ench.open = true
 if not cfg.autoEnchant then return end
 local targets = 0
 for _ in pairs(cfg.enchantTargets) do targets = targets + 1 end
 if targets == 0 then enchantStop("belum ada target enchant yang dipilih") return end
 if not state.enchantArgs then
  if not ench.hinted then
   ench.hinted = true
   Log("[ENCHANT] UI enchant terdeteksi. Tekan tombol ENCHANT sekali secara manual agar skrip mengenali unitnya")
  end
  return
 end
 local cur = readEnchant()
 if not cur then
  enchantStop("tidak bisa membaca enchant saat ini. Kandidat label: " .. describeEnchantCands(btn))
  return
 end
 ench.last = cur
 if cfg.enchantTargets[cur] then enchantStop(cur, true) return end
 if ench.rolls >= (CONFIG.EnchantMaxRolls or 300) then enchantStop("batas " .. ench.rolls .. " enchant tercapai") return end
 local r = getRemote("Remotes", "Misc", "Enchant")
 if not r then enchantStop("remote Enchant tidak ditemukan") return end
 local args = state.enchantArgs
 r:FireServer(unpack(args, 1, args.n or #args))
 ench.rolls = ench.rolls + 1
 local t0, new = os.clock(), nil
 repeat
  task.wait(0.2)
  new = (readEnchant())
 until (new and new ~= cur) or os.clock() - t0 > 2.5 or not cfg.autoEnchant
 if new and new ~= cur then ench.same = 0 else ench.same = ench.same + 1 end
 if new then ench.last = new end
 Log(("[ENCHANT] Roll #%d: %s"):format(ench.rolls, new or cur))
 if new and cfg.enchantTargets[new] then enchantStop(new, true) return end
 if ench.same >= 6 then enchantStop("hasil tidak berubah 6x berturut-turut (resource habis atau ditolak server?)") return end
 task.wait(CONFIG.EnchantDelay or 1)
end
local function enchantStatusText()
 local names = {}
 for _, v in ipairs(ENCH_VARIANTS) do if cfg.enchantTargets[v] then names[#names + 1] = v end end
 local tgt = #names == 0 and "(belum dipilih)" or (#names <= 3 and table.concat(names, ", ") or (#names .. " target dipilih"))
 return ("Target: %s\nUI: %s | Klik: %d | Unit: %s | Roll: %d\nTerakhir: %s"):format(
  tgt, ench.open and "terbuka" or "tertutup", state.enchantCaptures or 0, state.enchantArgs and "siap" or "belum", ench.rolls, ench.last)
end
local function shortPath(o)
 local parts, cur = {}, o
 for _ = 1, 4 do
  if not cur or cur == game then break end
  table.insert(parts, 1, cur.Name)
  cur = cur.Parent
 end
 return table.concat(parts, ".")
end
local function enchantDiag()
 Log(("[DIAG] Hook terpasang: %s | klik ENCHANT tertangkap: %d | unit siap: %s"):format(
  tostring(genv.FNTD_HookInstalled), state.enchantCaptures or 0, tostring(state.enchantArgs ~= nil)))
 if state.enchantArgs then
  local d = {}
  for i = 1, (state.enchantArgs.n or #state.enchantArgs) do d[i] = describeArg(state.enchantArgs[i]) end
  Log("[DIAG] Argumen Enchant: " .. table.concat(d, ", "))
 end
 local r = getRemote("Remotes", "Misc", "Enchant")
 Log("[DIAG] Remote Enchant: " .. (r and r:GetFullName() or "TIDAK ADA"))
 local pg = LP:FindFirstChild("PlayerGui")
 if not pg then return end
 local found, names, n = {}, {}, 0
 for _, o in ipairs(pg:GetDescendants()) do
  n = n + 1
  if n % 500 == 0 then task.wait() end
  if (o:IsA("TextLabel") or o:IsA("TextButton")) and not isOurs(o) and #o.Text > 0 and #o.Text <= 40 and guiVisible(o) then
   if o.Text:lower():find("enchant", 1, true) and #found < 10 then found[#found + 1] = shortPath(o) .. "='" .. o.Text .. "'" end
   local m = matchEnchant(o.Text)
   if m and #names < 10 then names[#names + 1] = shortPath(o) .. "='" .. o.Text .. "'->" .. m end
  end
 end
 Log("[DIAG] Label berisi 'enchant': " .. (#found > 0 and table.concat(found, " | ") or "tidak ada"))
 Log("[DIAG] Label nama enchant: " .. (#names > 0 and table.concat(names, " | ") or "tidak ada"))
 local cur, btn = readEnchant()
 Log(("[DIAG] UI terdeteksi: %s | enchant terbaca: %s"):format(tostring(btn ~= nil), tostring(cur)))
end
task.spawn(function()
 while ALIVE do
  pcall(enchantTick)
  task.wait(cfg.autoEnchant and 0.5 or 2)
 end
end)


-- ========== SHIKIUI LIBRARY ==========
local ShikiUI = (function()
    --[[
        ShikiUI v1.0 - library UI minimalis untuk Roblox (Delta/Mobile)
        Gaya   : charcoal gelap, aksen putih/abu, sudut sedikit membulat, animasi halus, tanpa ornamen.
        Font   : Gotham (bawaan Roblox). Tidak memakai emoji; ikon bisa ditambahkan lewat teks sendiri.

        Contoh:
            local Lib = loadstring(readfile("ShikiUI.lua"))()
            local Win = Lib.new({
                Gui = screenGui, Title = "ShikiHub", Subtitle = "Noob Tower Defense 2",
                Logo = assetId (opsional), OnClose = function() end,
            })
            local Tab = Win:AddTab("Macro", 1)
            Tab:AddSection("Rekaman")
            local tg = Tab:AddToggle({ Name = "Auto Play", Description = "opsional", Default = false,
                                       Callback = function(v) end })          -- tg.Set(v, silent), tg.Get()
            Tab:AddInput({ Name = "Jarak", Numeric = true, Min = 3, Max = 100, Integer = true, Default = 12,
                           Callback = function(v) end })                      -- input.Set(v, silent), input.Box
            Tab:AddDropdown({ Name = "Speed", Options = { 0, 2, 3 }, Default = 0,
                              Format = function(v) return v == 0 and "Off" or "x" .. v end, Callback = function(v) end })
            Tab:AddButtons({ { Text = "Record", Style = "danger" }, { Text = "Play", Style = "primary" } })
            Tab:AddParagraph({ Title = "Catatan", Content = "teks panjang..." })
            Tab:AddInfo({ Name = "Wave", Value = function() return 5 end })    -- nilai diperbarui otomatis
            local log = Tab:AddLog({ Height = 140 }); log.Add("teks", Color3.new(1, 1, 1))
            Win:Select("Macro"); Win:Notify({ Title = "Halo", Content = "UI siap" }); Win:Destroy()
    ]]
    local TweenService = game:GetService("TweenService")
    local UserInputService = game:GetService("UserInputService")

    local Lib = {}
    Lib.__index = Lib
    local Tab = {}
    Tab.__index = Tab

    Lib.Theme = {
        Window    = Color3.fromRGB(23, 23, 25),
        Panel     = Color3.fromRGB(31, 31, 34),
        Card      = Color3.fromRGB(42, 42, 46),
        CardHover = Color3.fromRGB(50, 50, 55),
        Field     = Color3.fromRGB(26, 26, 29),
        Stroke    = Color3.fromRGB(68, 68, 75),
        Text      = Color3.fromRGB(240, 240, 243),
        Sub       = Color3.fromRGB(148, 148, 157),
        Accent    = Color3.fromRGB(236, 236, 240),
        AccentText = Color3.fromRGB(22, 22, 24),
        Off       = Color3.fromRGB(76, 76, 83),
        Danger    = Color3.fromRGB(222, 98, 98),
    }
    Lib.Font = {}
    pcall(function()
        Lib.Font.R = Font.fromEnum(Enum.Font.Gotham)
        Lib.Font.M = Font.fromEnum(Enum.Font.GothamMedium)
        Lib.Font.B = Font.fromEnum(Enum.Font.GothamBold)
    end)
    Lib.Fast = TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
    Lib.Slow = TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

    -- ---------- util ----------
    local function tw(o, props, info)
        pcall(function() TweenService:Create(o, info or Lib.Fast, props):Play() end)
    end

    local function new(class, props, parent)
        props = props or {}
        local o = Instance.new(class)
        for k, v in pairs(props) do o[k] = v end
        if o:IsA("GuiObject") then o.BorderSizePixel = 0 end
        if o:IsA("GuiButton") then o.AutoButtonColor = false end
        if props.FontFace == nil and Lib.Font.M
        and (o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox")) then
            pcall(function() o.FontFace = Lib.Font.M end)
        end
        if parent then o.Parent = parent end
        return o
    end

    local function corner(o, r) return new("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o) end
    local function stroke(o, color, tr)
        return new("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Color = color or Lib.Theme.Stroke,
            Transparency = tr or 0.5, Thickness = 1,
        }, o)
    end
    local function text(parent, props)
        props.BackgroundTransparency = 1
        props.TextColor3 = props.TextColor3 or Lib.Theme.Text
        props.TextSize = props.TextSize or 13
        props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
        return new("TextLabel", props, parent)
    end

    Lib.Create, Lib.Round, Lib.Outline, Lib.Tween = new, corner, stroke, tw

    function Lib:_drag(handle, target, onTap)
        local dragging, startIn, startPos, moved = false, nil, nil, false
        handle.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
                dragging, moved, startIn, startPos = true, false, i.Position, target.Position
                i.Changed:Connect(function()
                    if i.UserInputState == Enum.UserInputState.End then
                        dragging = false
                        if not moved and onTap then onTap() end
                    end
                end)
            end
        end)
        self.conns[#self.conns + 1] = UserInputService.InputChanged:Connect(function(i)
            if dragging and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
                local d = i.Position - startIn
                if d.Magnitude > 6 then moved = true end
                if moved then
                    target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                                                startPos.Y.Scale, startPos.Y.Offset + d.Y)
                end
            end
        end)
    end

    -- ---------- window ----------
    function Lib.new(opts)
        opts = opts or {}
        local T = Lib.Theme
        local self = setmetatable({ tabs = {}, conns = {}, binds = {}, Options = opts, Alive = true }, Lib)
        local W, H = opts.Width or 560, opts.Height or 340
        local gui = opts.Gui

        local root = new("Frame", {
            Name = "ShikiUI", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.fromOffset(W, H), BackgroundColor3 = T.Window, Active = true,
        }, gui)
        corner(root, 10)
        stroke(root, T.Stroke, 0.55)
        local cam = workspace.CurrentCamera
        local vp = cam and cam.ViewportSize or Vector2.new(800, 400)
        local fit = math.max(0.5, math.min(1, (vp.X - 16) / W, (vp.Y - 16) / H))
        local scale = new("UIScale", { Scale = fit * 0.94 }, root)
        tw(scale, { Scale = fit }, Lib.Slow)
        self.Root, self.Scale, self.Fit = root, scale, fit

        -- header
        local header = new("Frame", { Size = UDim2.new(1, 0, 0, 48), BackgroundTransparency = 1, Active = true }, root)
        local x = 14
        if opts.Logo then
            new("ImageLabel", {
                Position = UDim2.fromOffset(10, 4), Size = UDim2.fromOffset(51, 40), BackgroundTransparency = 1,
                Image = opts.Logo, ScaleType = Enum.ScaleType.Fit,
            }, header)
            x = 68
        end
        self.TitleLabel = text(header, {
            Position = UDim2.fromOffset(x, 7), Size = UDim2.new(1, -(x + 100), 0, 18), Text = opts.Title or "Window",
            TextSize = 15, FontFace = Lib.Font.B,
        })
        self.SubLabel = text(header, {
            Position = UDim2.fromOffset(x, 26), Size = UDim2.new(1, -(x + 100), 0, 14), Text = opts.Subtitle or "",
            TextSize = 10, TextColor3 = T.Sub, FontFace = Lib.Font.R,
        })
        local function hbtn(txt, xoff)
            local b = new("TextButton", {
                AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, xoff, 0.5, 0), Size = UDim2.fromOffset(30, 30),
                BackgroundTransparency = 1, Text = txt, TextColor3 = T.Sub, TextSize = 14,
            }, header)
            b.MouseEnter:Connect(function() tw(b, { TextColor3 = T.Text }) end)
            b.MouseLeave:Connect(function() tw(b, { TextColor3 = T.Sub }) end)
            return b
        end
        local minB, closeB = hbtn("â€”", -46), hbtn("âœ•", -12)
        new("Frame", { Position = UDim2.fromOffset(0, 48), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = T.Stroke, BackgroundTransparency = 0.6 }, root)
        self:_drag(header, root)

        -- tombol mini (saat window disembunyikan)
        local mini = new("TextButton", {
            Position = UDim2.fromOffset(12, 70), Size = UDim2.fromOffset(52, 52), BackgroundColor3 = T.Window,
            Text = opts.Logo and "" or string.sub(opts.Title or "S", 1, 1), TextColor3 = T.Text, TextSize = 18,
            FontFace = Lib.Font.B, Visible = false,
        }, gui)
        corner(mini, 12)
        stroke(mini, T.Stroke, 0.35)
        if opts.Logo then
            new("ImageLabel", {
                AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(44, 44),
                BackgroundTransparency = 1, Image = opts.Logo, ScaleType = Enum.ScaleType.Fit,
            }, mini)
        end
        self.Mini = mini
        function self:Show()
            root.Visible, mini.Visible = true, false
            scale.Scale = fit * 0.94
            tw(scale, { Scale = fit }, Lib.Slow)
        end
        function self:Hide() root.Visible, mini.Visible = false, true end
        self:_drag(mini, mini, function() self:Show() end)
        minB.MouseButton1Click:Connect(function() self:Hide() end)

        local armed = 0
        closeB.MouseButton1Click:Connect(function()
            if tick() - armed > 3 then
                armed = tick()
                closeB.Text = "?"
                tw(closeB, { TextColor3 = T.Danger })
                task.delay(3, function()
                    if closeB.Parent then closeB.Text = "âœ•" tw(closeB, { TextColor3 = T.Sub }) end
                end)
                return
            end
            if opts.OnClose then opts.OnClose() else self:Destroy() end
        end)

        -- sidebar
        local side = new("Frame", { Position = UDim2.fromOffset(10, 56), Size = UDim2.fromOffset(142, H - 66), BackgroundTransparency = 1 }, root)
        local sbox = new("TextBox", {
            Size = UDim2.new(1, 0, 0, 32), BackgroundColor3 = T.Window, Text = "", PlaceholderText = "Search",
            PlaceholderColor3 = T.Sub, TextColor3 = T.Text, TextSize = 12, ClearTextOnFocus = false,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, side)
        corner(sbox, 8)
        local sst = stroke(sbox, T.Stroke, 0.5)
        new("UIPadding", { PaddingLeft = UDim.new(0, 12) }, sbox)
        sbox.Focused:Connect(function() tw(sst, { Color = T.Text, Transparency = 0.2 }) end)
        sbox.FocusLost:Connect(function() tw(sst, { Color = T.Stroke, Transparency = 0.5 }) end)
        sbox:GetPropertyChangedSignal("Text"):Connect(function() self:_search() end)
        self.SearchBox = sbox
        self.TabList = new("ScrollingFrame", {
            Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 1, -40), BackgroundTransparency = 1,
            ScrollBarThickness = 0, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        }, side)
        new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, self.TabList)

        -- panel konten
        self.PanelFrame = new("Frame", {
            Position = UDim2.fromOffset(162, 56), Size = UDim2.new(1, -172, 1, -66), BackgroundColor3 = T.Panel,
            ClipsDescendants = true,
        }, root)
        corner(self.PanelFrame, 10)

        -- pembaruan nilai berkala (AddInfo / Bind)
        task.spawn(function()
            while self.Alive do
                for _, f in ipairs(self.binds) do pcall(f) end
                task.wait(0.5)
            end
        end)
        return self
    end

    function Lib:Bind(fn) self.binds[#self.binds + 1] = fn end
    function Lib:SetTitle(t) self.TitleLabel.Text = t end
    function Lib:SetSubtitle(t) if self.SubLabel.Text ~= t then self.SubLabel.Text = t end end

    function Lib:_search()
        local q = string.lower(self.SearchBox.Text or "")
        local tab = self.tabs[self.Current]
        if not tab then return end
        for _, r in ipairs(tab.rows) do
            r.frame.Visible = (q == "" or string.find(r.key, q, 1, true) ~= nil)
        end
    end

    function Lib:Select(name)
        local T = Lib.Theme
        self.Current = name
        for n, t in pairs(self.tabs) do
            local on = (n == name)
            t.Page.Visible = on
            tw(t.Btn, { BackgroundTransparency = on and 0 or 1 })
            tw(t.BtnStroke, { Transparency = on and 0.35 or 1 })
            tw(t.Label, { TextColor3 = on and T.Text or T.Sub })
            if on then
                t.Page.Position = UDim2.fromOffset(10, 20)
                tw(t.Page, { Position = UDim2.fromOffset(10, 10) }, Lib.Slow)
            end
        end
        self:_search()
    end

    function Lib:AddTab(name, order)
        local T = Lib.Theme
        local tab = setmetatable({ Window = self, Name = name, rows = {}, n = 0 }, Tab)
        tab.Page = new("ScrollingFrame", {
            Position = UDim2.fromOffset(10, 10), Size = UDim2.new(1, -20, 1, -20), BackgroundTransparency = 1,
            ScrollBarThickness = 2, ScrollBarImageColor3 = T.Stroke, CanvasSize = UDim2.new(),
            AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = false,
        }, self.PanelFrame)
        new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, tab.Page)
        new("UIPadding", { PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 4) }, tab.Page)
        tab.Btn = new("TextButton", {
            LayoutOrder = order or 99, Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = T.Window,
            BackgroundTransparency = 1, Text = "",
        }, self.TabList)
        corner(tab.Btn, 8)
        tab.BtnStroke = stroke(tab.Btn, T.Stroke, 1)
        tab.Label = text(tab.Btn, { Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -16, 1, 0), Text = name, TextColor3 = T.Sub, TextSize = 13 })
        tab.Btn.MouseEnter:Connect(function()
            if self.Current ~= name then tw(tab.Label, { TextColor3 = T.Text }) end
        end)
        tab.Btn.MouseLeave:Connect(function()
            if self.Current ~= name then tw(tab.Label, { TextColor3 = T.Sub }) end
        end)
        tab.Btn.MouseButton1Click:Connect(function() self:Select(name) end)
        self.tabs[name] = tab
        return tab
    end

    -- notifikasi kecil di kanan bawah
    function Lib:Notify(o)
        local T = Lib.Theme
        o = o or {}
        if not self.NotifyHolder then
            self.NotifyHolder = new("Frame", {
                AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -14, 1, -14), Size = UDim2.fromOffset(240, 0),
                AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
            }, self.Options.Gui)
            new("UIListLayout", {
                Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Bottom,
                SortOrder = Enum.SortOrder.LayoutOrder,
            }, self.NotifyHolder)
        end
        local card = new("Frame", {
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T.Card,
            BackgroundTransparency = 1,
        }, self.NotifyHolder)
        corner(card, 8)
        local st = stroke(card, T.Stroke, 1)
        new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, card)
        new("UIListLayout", { Padding = UDim.new(0, 2) }, card)
        local t1 = text(card, { Size = UDim2.new(1, 0, 0, 16), Text = o.Title or "", TextSize = 13, FontFace = Lib.Font.B, TextTransparency = 1 })
        local t2 = text(card, {
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Text = o.Content or "", TextSize = 11,
            TextColor3 = T.Sub, TextWrapped = true, FontFace = Lib.Font.R, TextTransparency = 1,
        })
        tw(card, { BackgroundTransparency = 0 })
        tw(st, { Transparency = 0.5 })
        tw(t1, { TextTransparency = 0 })
        tw(t2, { TextTransparency = 0 })
        task.delay(o.Duration or 3, function()
            tw(card, { BackgroundTransparency = 1 })
            tw(st, { Transparency = 1 })
            tw(t1, { TextTransparency = 1 })
            tw(t2, { TextTransparency = 1 })
            task.wait(0.25)
            pcall(function() card:Destroy() end)
        end)
    end

    function Lib:Destroy()
        self.Alive = false
        for _, c in ipairs(self.conns) do pcall(function() c:Disconnect() end) end
        pcall(function() self.Root:Destroy() end)
        pcall(function() self.Mini:Destroy() end)
        pcall(function() if self.NotifyHolder then self.NotifyHolder:Destroy() end end)
    end

    -- ---------- elemen ----------
    function Tab:_card(height, key)
        local T = Lib.Theme
        self.n = self.n + 1
        local card = new("Frame", { LayoutOrder = self.n, Size = UDim2.new(1, 0, 0, height), BackgroundColor3 = T.Card }, self.Page)
        corner(card, 8)
        self.rows[#self.rows + 1] = { frame = card, key = string.lower(key or "") }
        return card
    end

    local function hoverable(card)
        local T = Lib.Theme
        card.MouseEnter:Connect(function() tw(card, { BackgroundColor3 = T.CardHover }) end)
        card.MouseLeave:Connect(function() tw(card, { BackgroundColor3 = T.Card }) end)
    end

    local function rowText(card, name, desc, rightW, height)
        local T = Lib.Theme
        local pad = (rightW or 50) + 22
        text(card, {
            Position = UDim2.fromOffset(12, desc and 6 or 0), Size = UDim2.new(1, -pad, 0, desc and 18 or height),
            Text = name or "", TextSize = 13, TextTruncate = Enum.TextTruncate.AtEnd,
        })
        if desc then
            text(card, {
                Position = UDim2.fromOffset(12, 25), Size = UDim2.new(1, -pad, 0, 16), Text = desc, TextSize = 10,
                TextColor3 = T.Sub, FontFace = Lib.Font.R, TextTruncate = Enum.TextTruncate.AtEnd,
            })
        end
    end

    function Tab:AddSection(title)
        local T = Lib.Theme
        self.n = self.n + 1
        local l = text(self.Page, {
            LayoutOrder = self.n, Size = UDim2.new(1, 0, 0, 20), Text = string.upper(title or ""), TextSize = 10,
            TextColor3 = T.Sub, FontFace = Lib.Font.B,
        })
        self.rows[#self.rows + 1] = { frame = l, key = string.lower(title or "") }
        return l
    end

    function Tab:AddToggle(o)
        local T = Lib.Theme
        local h = o.Description and 48 or 38
        local card = self:_card(h, (o.Name or "") .. " " .. (o.Description or ""))
        hoverable(card)
        rowText(card, o.Name, o.Description, 44, h)
        local track = new("Frame", {
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(40, 22),
            BackgroundColor3 = T.Off,
        }, card)
        corner(track, 11)
        local knob = new("Frame", { Position = UDim2.fromOffset(3, 3), Size = UDim2.fromOffset(16, 16), BackgroundColor3 = T.Text }, track)
        corner(knob, 8)
        local state = false
        local obj = {}
        local function paint(v, instant)
            local g1 = { BackgroundColor3 = v and T.Accent or T.Off }
            local g2 = { Position = v and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3), BackgroundColor3 = v and T.AccentText or T.Text }
            if instant then
                for k, val in pairs(g1) do track[k] = val end
                for k, val in pairs(g2) do knob[k] = val end
            else
                tw(track, g1)
                tw(knob, g2)
            end
        end
        function obj.Set(v, silent)
            state = v and true or false
            paint(state, silent)
            if not silent and o.Callback then pcall(o.Callback, state) end
        end
        function obj.Get() return state end
        local click = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "" }, card)
        click.MouseButton1Click:Connect(function() obj.Set(not state) end)
        if o.Default then obj.Set(true, true) end
        return obj
    end

    function Tab:AddInput(o)
        local T = Lib.Theme
        local w = o.Width or (o.Numeric and 64 or 124)
        local h = o.Description and 48 or 38
        local card = self:_card(h, (o.Name or "") .. " " .. (o.Description or ""))
        rowText(card, o.Name, o.Description, w, h)
        local box = new("TextBox", {
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(w, 26),
            BackgroundColor3 = T.Field, Text = tostring(o.Default == nil and "" or o.Default),
            PlaceholderText = o.Placeholder or "", PlaceholderColor3 = T.Sub, TextColor3 = T.Text, TextSize = 12,
            ClearTextOnFocus = false,
        }, card)
        corner(box, 6)
        local st = stroke(box, T.Stroke, 0.5)
        box.Focused:Connect(function() tw(st, { Color = T.Text, Transparency = 0.2 }) end)
        local obj = { Box = box, Value = o.Default }
        box.FocusLost:Connect(function()
            tw(st, { Color = T.Stroke, Transparency = 0.5 })
            local v = box.Text
            if o.Numeric then
                local n = tonumber((v:gsub(",", ".")))
                if n == nil then box.Text = tostring(obj.Value == nil and "" or obj.Value) return end
                if o.Min then n = math.max(o.Min, n) end
                if o.Max then n = math.min(o.Max, n) end
                if o.Integer then n = math.floor(n) end
                v = n
            end
            obj.Value = v
            box.Text = tostring(v)
            if o.Callback then pcall(o.Callback, v) end
        end)
        function obj.Set(v, silent)
            obj.Value = v
            box.Text = tostring(v == nil and "" or v)
            if not silent and o.Callback then pcall(o.Callback, v) end
        end
        function obj.Get() return obj.Value end
        return obj
    end

    -- kotak teks selebar kartu (mis. nama file)
    function Tab:AddTextBox(o)
        local T = Lib.Theme
        o = o or {}
        local card = self:_card(40, o.Placeholder or "textbox")
        local box = new("TextBox", {
            Position = UDim2.fromOffset(8, 7), Size = UDim2.new(1, -16, 0, 26), BackgroundColor3 = T.Field,
            Text = o.Default or "", PlaceholderText = o.Placeholder or "", PlaceholderColor3 = T.Sub, TextColor3 = T.Text,
            TextSize = 12, ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left,
        }, card)
        corner(box, 6)
        local st = stroke(box, T.Stroke, 0.5)
        new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, box)
        box.Focused:Connect(function() tw(st, { Color = T.Text, Transparency = 0.2 }) end)
        box.FocusLost:Connect(function() tw(st, { Color = T.Stroke, Transparency = 0.5 }) end)
        return box
    end

    function Tab:AddDropdown(o)
        local T = Lib.Theme
        local opts = o.Options or {}
        local base = o.Description and 48 or 38
        local card = self:_card(base, (o.Name or "") .. " " .. (o.Description or ""))
        card.ClipsDescendants = true
        rowText(card, o.Name, o.Description, 120, base)
        local function fmt(v) return o.Format and o.Format(v) or tostring(v) end
        local valueLbl = text(card, {
            AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -32, 0, 0), Size = UDim2.fromOffset(96, base),
            Text = "", TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = T.Sub, TextSize = 12,
        })
        local arrow = text(card, {
            AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.fromOffset(16, base),
            Text = "â–¾", TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = T.Sub, TextSize = 12,
        })
        local list = new("Frame", { Position = UDim2.fromOffset(8, base), Size = UDim2.new(1, -16, 0, #opts * 28), BackgroundTransparency = 1 }, card)
        new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, list)
        local obj, current, open = {}, o.Default, false
        local buttons = {}
        local function mark()
            valueLbl.Text = fmt(current)
            for i, b in ipairs(buttons) do
                b.TextColor3 = (opts[i] == current) and T.Text or T.Sub
            end
        end
        local function toggleOpen(v)
            open = v
            tw(card, { Size = UDim2.new(1, 0, 0, base + (v and (#opts * 28 + 8) or 0)) })
            tw(arrow, { Rotation = v and 180 or 0 })
        end
        for i, v in ipairs(opts) do
            local b = new("TextButton", {
                LayoutOrder = i, Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, Text = fmt(v),
                TextColor3 = T.Sub, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
            }, list)
            new("UIPadding", { PaddingLeft = UDim.new(0, 6) }, b)
            b.MouseEnter:Connect(function() if opts[i] ~= current then tw(b, { TextColor3 = T.Text }) end end)
            b.MouseLeave:Connect(function() if opts[i] ~= current then tw(b, { TextColor3 = T.Sub }) end end)
            b.MouseButton1Click:Connect(function()
                current = v
                mark()
                toggleOpen(false)
                if o.Callback then pcall(o.Callback, v) end
            end)
            buttons[i] = b
        end
        local head = new("TextButton", { Size = UDim2.new(1, 0, 0, base), BackgroundTransparency = 1, Text = "" }, card)
        head.MouseButton1Click:Connect(function() toggleOpen(not open) end)
        head.MouseEnter:Connect(function() tw(card, { BackgroundColor3 = T.CardHover }) end)
        head.MouseLeave:Connect(function() tw(card, { BackgroundColor3 = T.Card }) end)
        function obj.Set(v, silent)
            current = v
            mark()
            if not silent and o.Callback then pcall(o.Callback, v) end
        end
        function obj.Get() return current end
        mark()
        return obj
    end

    -- baris tombol sejajar. Style: nil | "primary" (putih) | "danger" (teks merah)
    function Tab:AddButtons(defs)
        local T = Lib.Theme
        self.n = self.n + 1
        local holder = new("Frame", { LayoutOrder = self.n, Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1 }, self.Page)
        new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8) }, holder)
        local n, out, key = #defs, {}, ""
        for i, d in ipairs(defs) do
            local primary = d.Style == "primary"
            local base = primary and T.Accent or T.Card
            local b = new("TextButton", {
                Size = UDim2.new(1 / n, -math.floor(8 * (n - 1) / n), 1, 0), BackgroundColor3 = base, Text = d.Text,
                TextColor3 = primary and T.AccentText or (d.Style == "danger" and T.Danger or T.Text), TextSize = 13,
            }, holder)
            corner(b, 8)
            b.MouseEnter:Connect(function() tw(b, { BackgroundColor3 = primary and Color3.fromRGB(255, 255, 255) or T.CardHover }) end)
            b.MouseLeave:Connect(function() tw(b, { BackgroundColor3 = base }) end)
            b.MouseButton1Down:Connect(function() tw(b, { BackgroundColor3 = primary and T.Sub or T.Off }) end)
            b.MouseButton1Up:Connect(function() tw(b, { BackgroundColor3 = base }) end)
            if d.Callback then b.MouseButton1Click:Connect(d.Callback) end
            out[i] = b
            key = key .. " " .. string.lower(d.Text)
        end
        self.rows[#self.rows + 1] = { frame = holder, key = key }
        return out
    end

    function Tab:AddButton(d) return self:AddButtons({ d })[1] end

    function Tab:AddParagraph(o)
        local T = Lib.Theme
        self.n = self.n + 1
        local card = new("Frame", {
            LayoutOrder = self.n, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T.Card,
        }, self.Page)
        corner(card, 8)
        new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10) }, card)
        new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, card)
        text(card, { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 16), Text = o.Title or "", TextSize = 13, FontFace = Lib.Font.B })
        text(card, {
            LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Text = o.Content or "",
            TextSize = 11, TextColor3 = T.Sub, TextWrapped = true, FontFace = Lib.Font.R,
        })
        self.rows[#self.rows + 1] = { frame = card, key = string.lower((o.Title or "") .. " " .. (o.Content or "")) }
    end

    -- baris informasi: nama di kiri, nilai (fungsi) di kanan, diperbarui otomatis
    function Tab:AddInfo(o)
        local T = Lib.Theme
        local card = self:_card(34, o.Name or "")
        text(card, { Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0.5, -12, 1, 0), Text = o.Name or "", TextSize = 12, TextColor3 = T.Sub })
        local v = text(card, {
            AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0.5, -12, 1, 0), Text = "-",
            TextXAlignment = Enum.TextXAlignment.Right, TextSize = 13, FontFace = Lib.Font.B, TextTruncate = Enum.TextTruncate.AtEnd,
        })
        self.Window:Bind(function() v.Text = tostring(o.Value()) end)
    end

    function Tab:AddImage(o)
        local T = Lib.Theme
        local h = o.Height or 150
        local card = self:_card(h, "")
        local ih = h - (o.Caption and 30 or 16)
        new("ImageLabel", {
            AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(ih * (o.Aspect or 1.28), ih),
            BackgroundTransparency = 1, Image = o.Image or "", ScaleType = Enum.ScaleType.Fit,
        }, card)
        if o.Caption then
            text(card, {
                AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -6), Size = UDim2.new(1, -16, 0, 14),
                Text = o.Caption, TextSize = 10, TextColor3 = T.Sub, FontFace = Lib.Font.R, TextXAlignment = Enum.TextXAlignment.Center,
            })
        end
    end

    -- wadah bergulir kosong (mis. daftar file); mengembalikan ScrollingFrame
    function Tab:AddFrame(height)
        local T = Lib.Theme
        local card = self:_card(height or 80, "")
        local sf = new("ScrollingFrame", {
            Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 1, -12), BackgroundTransparency = 1,
            ScrollBarThickness = 2, ScrollBarImageColor3 = T.Stroke, CanvasSize = UDim2.new(),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
        }, card)
        new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, sf)
        return sf
    end

    function Tab:AddLog(o)
        local T = Lib.Theme
        o = o or {}
        local card = self:_card(o.Height or 140, "log")
        local sf = new("ScrollingFrame", {
            Position = UDim2.fromOffset(8, 6), Size = UDim2.new(1, -16, 1, -12), BackgroundTransparency = 1,
            ScrollBarThickness = 2, ScrollBarImageColor3 = T.Stroke, CanvasSize = UDim2.new(),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
        }, card)
        new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, sf)
        local obj, lines, order = {}, {}, 0
        function obj.Add(t, color)
            order = order + 1
            local l = text(sf, {
                LayoutOrder = order, Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Text = tostring(t),
                TextSize = 11, TextColor3 = color or T.Text, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
                FontFace = Lib.Font.R,
            })
            lines[#lines + 1] = l
            if #lines > (o.Max or 60) then
                local old = table.remove(lines, 1)
                pcall(function() old:Destroy() end)
            end
            task.defer(function() pcall(function() sf.CanvasPosition = Vector2.new(0, 1e6) end) end)
        end
        function obj.Clear()
            for _, l in ipairs(lines) do pcall(function() l:Destroy() end) end
            lines = {}
        end
        return obj
    end

    return Lib
end)()

-- ========== UI FERDI DENGAN SHIKIUI ==========
local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.DisplayOrder = "FNTD_ShikiUI", false, 9999
pcall(function() gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling end)
do
    local done = false
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then gui.Parent = h done = true end
    end
    if not done then
        pcall(function() gui.Parent = game:GetService("CoreGui") end)
        if not gui.Parent then gui.Parent = LP:WaitForChild("PlayerGui") end
    end
end
ourGui = gui

local Win = ShikiUI.new({
    Gui = gui, Title = "FNTD Legacy", Subtitle = "v" .. VERSION,
    OnClose = function()
        if genv.FNTD_Cleanup then genv.FNTD_Cleanup() end
    end,
})

-- Tab Kontrol
local TabControl = Win:AddTab("Kontrol", 1)
TabControl:AddSection("Rekaman & Play")

local recBtn, playBtn
local btnRec = TabControl:AddButtons({
    { Text = "REC", Style = "danger", Callback = function()
        if state.recording then stopRecord() else startRecord() end
    end },
    { Text = "PLAY", Style = "primary", Callback = function()
        if state.playing then stopPlay() else startPlay() end
    end },
})
recBtn, playBtn = btnRec[1], btnRec[2]

TabControl:AddInfo({ Name = "Makro", Value = function()
    local m = state.loaded
    return m and tostring(m.name) or "-"
end })
TabControl:AddInfo({ Name = "Steps", Value = function()
    local m = state.loaded
    return m and #m.steps or 0
end })
TabControl:AddInfo({ Name = "Progress", Value = function()
    return state.progress
end })

TabControl:AddSection("Fitur Auto")

local tgSpeed = TabControl:AddToggle({ Name = "Auto Vote Speed (W1)", Default = cfg.autoSpeed,
    Callback = function(v) cfg.autoSpeed = v saveSettings() end })
local tgPlayAgain = TabControl:AddToggle({ Name = "Auto Play Again", Default = cfg.autoPlayAgain,
    Callback = function(v) cfg.autoPlayAgain = v saveSettings() end })
local tgRejoin = TabControl:AddToggle({ Name = "Auto Play saat Rejoin", Default = cfg.autoRejoin,
    Callback = function(v) cfg.autoRejoin = v saveSettings() end })
local tgWalk = TabControl:AddToggle({ Name = "Jalan ke Tower dulu", Default = cfg.walkToTower,
    Callback = function(v) cfg.walkToTower = v saveSettings() end })
local tgAntiAfk = TabControl:AddToggle({ Name = "Anti AFK", Default = cfg.antiAfk,
    Callback = function(v) cfg.antiAfk = v saveSettings() end })
local tgAutoExec = TabControl:AddToggle({ Name = "Auto Execute", Default = cfg.autoExec,
    Callback = function(v) cfg.autoExec = v saveSettings() end })
local tgClaim = TabControl:AddToggle({ Name = "Auto Claim Playtime", Default = cfg.autoClaim,
    Callback = function(v) cfg.autoClaim = v saveSettings() end })
local tgQuest = TabControl:AddToggle({ Name = "Auto Claim Quest", Default = cfg.autoClaimQuest,
    Callback = function(v) cfg.autoClaimQuest = v saveSettings() end })

-- Tab Makro
local TabMacro = Win:AddTab("Makro", 2)
TabMacro:AddSection("Simpan/Muat")

local nameBox = TabMacro:AddTextBox({ Placeholder = "Nama makro", Default = cfg.selected or "" })
local uiSelected = cfg.selected

TabMacro:AddButtons({
    { Text = "Simpan", Style = "primary", Callback = function()
        saveMacro(nameBox.Text ~= "" and nameBox.Text or uiSelected or "untitled")
    end },
    { Text = "Muat", Callback = function()
        loadMacro(uiSelected or nameBox.Text)
    end },
    { Text = "Hapus", Style = "danger", Callback = function()
        deleteMacro(uiSelected or nameBox.Text)
    end },
})

TabMacro:AddSection("Daftar Makro")
local listFrame = TabMacro:AddFrame(180)

uiRefreshList = function()
    for _, c in ipairs(listFrame:GetChildren()) do 
        if c:IsA("TextButton") then c:Destroy() end 
    end
    local macros = listMacros()
    for i, n in ipairs(macros) do
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, -10, 0, 28)
        b.BackgroundColor3 = (n == uiSelected) and Color3.fromRGB(88, 101, 242) or Color3.fromRGB(42, 42, 46)
        b.TextColor3 = Color3.fromRGB(240, 240, 243)
        b.Text = n
        b.Font = Enum.Font.GothamMedium
        b.TextSize = 12
        b.BorderSizePixel = 0
        b.LayoutOrder = i
        b.Parent = listFrame
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
        b.MouseButton1Click:Connect(function()
            uiSelected = n
            cfg.selected = n
            saveSettings()
            nameBox.Text = n
            uiRefreshList()
        end)
    end
end

-- Tab Vote
local TabVote = Win:AddTab("Vote", 3)
TabVote:AddSection("Vote Map")

local tgVote = TabVote:AddToggle({ Name = "Auto Vote Map", Default = cfg.autoVote,
    Callback = function(v) cfg.autoVote = v saveSettings() end })

local ddMode = TabVote:AddDropdown({ Name = "Mode", Options = { "normal", "endless" }, Default = cfg.voteMode,
    Format = function(v) return v == "normal" and "Normal" or "Endless" end,
    Callback = function(v) cfg.voteMode = v saveSettings() end })

local inMap = TabVote:AddInput({ Name = "Map ID", Default = cfg.voteMap, Width = 100,
    Callback = function(v) cfg.voteMap = tostring(v) saveSettings() end })
local inNight = TabVote:AddInput({ Name = "Night", Numeric = true, Integer = true, Min = 1, Max = 6, Default = cfg.voteNight,
    Callback = function(v) cfg.voteNight = v saveSettings() end })
local ddDiff = TabVote:AddDropdown({ Name = "Difficulty", Options = {1,2,3,4,5}, Default = cfg.voteDiff,
    Format = function(v) return ({"Easy","Medium","Hard","Impossible","Nightmare"})[v] end,
    Callback = function(v) cfg.voteDiff = v saveSettings() end })

local inEndless = TabVote:AddInput({ Name = "Endless Map", Numeric = true, Integer = true, Min = 1, Max = 9, Default = cfg.endlessPick,
    Callback = function(v) cfg.endlessPick = v saveSettings() end })

TabVote:AddButton({ Text = "Vote Sekarang", Style = "primary", Callback = function() 
    task.spawn(sendVote) 
end })

-- Tab Sell
local TabSell = Win:AddTab("Sell", 4)
TabSell:AddSection("Auto Sell All")

local tgSell = TabSell:AddToggle({ Name = "Auto Sell All", Default = cfg.autoSell,
    Callback = function(v) cfg.autoSell = v saveSettings() end })
local inSellWave = TabSell:AddInput({ Name = "Di Wave", Numeric = true, Integer = true, Min = 1, Default = cfg.autoSellWave,
    Callback = function(v) cfg.autoSellWave = v saveSettings() end })

TabSell:AddButton({ Text = "Sell Semua Sekarang", Style = "danger", Callback = function()
    state.haltMatch = state.matchId
    task.spawn(sellAllTowers, "manual")
end })

TabSell:AddParagraph({ Title = "Info", Content = "Saat wave mencapai nilai yang ditentukan, semua tower akan dijual otomatis." })

-- Tab Enchant
local TabEnch = Win:AddTab("Ench", 5)
TabEnch:AddSection("Auto Enchant")

local tgEnch = TabEnch:AddToggle({ Name = "Auto Enchant", Default = cfg.autoEnchant,
    Callback = function(v) 
        cfg.autoEnchant = v 
        ench.rolls, ench.same, ench.hinted = 0, 0, false
        saveSettings() 
    end })

TabEnch:AddButton({ Text = "Diagnosa", Callback = function() 
    task.spawn(enchantDiag) 
end })

TabEnch:AddSection("Target Enchant")
local ENCH_VARIANTS = { "Damage I", "Damage II", "Damage III", "Range I", "Range II", "Range III", 
    "Speed I", "Speed II", "Speed III", "Boss Killer", "Withered", "Puppets Nightmare", "Shadow" }
for _, name in ipairs(ENCH_VARIANTS) do
    TabEnch:AddToggle({ Name = name, Default = cfg.enchantTargets[name] or false,
        Callback = function(v) 
            cfg.enchantTargets[name] = v or nil 
            saveSettings() 
        end })
end

-- Tab Log
local TabLog = Win:AddTab("Log", 6)
local logWidget = TabLog:AddLog({ Height = 260, Max = 100 })
TabLog:AddButtons({
    { Text = "Bersihkan", Callback = function() 
        logWidget.Clear()
        logLines = {}
    end },
    { Text = "Salin Log", Callback = function()
        if setclipboard then
            setclipboard(table.concat(logLines, "\n"))
            Log("Log disalin ke clipboard")
        else
            Log("[!] setclipboard tidak tersedia")
        end
    end },
})

uiAddLog = function(line)
    local col = Color3.fromRGB(240, 240, 243)
    if line:find("%[X%]") or line:find("%[!%]") then 
        col = Color3.fromRGB(255, 120, 110)
    elseif line:find("%[OK%]") or line:find("%[REC%]") then 
        col = Color3.fromRGB(120, 230, 150)
    elseif line:find("%[WAIT%]") or line:find("%[RETRY%]") then 
        col = Color3.fromRGB(255, 210, 110) 
    end
    logWidget.Add(line, col)
end

-- Isi log yang sudah ada
for _, line in ipairs(logLines) do uiAddLog(line) end

uiRefresh = function()
    if state.recording then
        recBtn.Text = "STOP REC"
        recBtn.BackgroundColor3 = Color3.fromRGB(255, 70, 70)
    else
        recBtn.Text = "REC"
        recBtn.BackgroundColor3 = ShikiUI.Theme.Danger
    end
    
    if state.playing then
        playBtn.Text = "STOP"
        playBtn.BackgroundColor3 = Color3.fromRGB(70, 200, 110)
    else
        playBtn.Text = "PLAY"
        playBtn.BackgroundColor3 = ShikiUI.Theme.Accent
    end
    
    Win:SetSubtitle(("v%s | W%d | $%s%s"):format(
        VERSION, state.wave, fmtNum(state.cash),
        state.recording and " | REC" or (state.playing and " | PLAY" or "")
    ))
end

Win:Select("Kontrol")
uiRefreshList()
uiRefresh()

genv.FNTD_Cleanup = function()
 ALIVE = false
 genv.FNTD_Beat = 0
 state.recording, state.playing = false, false
 genv.FNTD_Handler = nil
 for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
 if gui then pcall(function() gui:Destroy() end) end
end
do
 local okVU, VirtualUser = pcall(function() return game:GetService("VirtualUser") end)
 if okVU and VirtualUser then
  local function ping()
   pcall(function()
    VirtualUser:CaptureController()
    VirtualUser:ClickButton2(Vector2.new(0, 0))
   end)
  end
  conns[#conns + 1] = LP.Idled:Connect(function()
   if not cfg.antiAfk then return end
   ping()
   Log("[AFK] Roblox mendeteksi idle, input virtual dikirim")
  end)
  task.spawn(function()
   while ALIVE do
    for _ = 1, 300 do
     if not ALIVE then return end
     task.wait(1)
    end
    if cfg.antiAfk then
     ping()
     Log("[AFK] ping berkala", true)
    end
   end
  end)
 else
  Log("[!] VirtualUser tidak tersedia, Anti AFK tidak berfungsi")
 end
end
genv.FNTD_Version = VERSION
Log("=== SESSION START (script dijalankan) v" .. VERSION .. " ===", true)
Log("FNTD Legacy v" .. VERSION .. " siap. UI diminimize otomatis - tap ikon 'FN' untuk membuka.")
Log(("Akun: %s (%d) | setting: %s"):format(LP.Name, LP.UserId, settingsPath()))
if not hasFS then Log("[!] File system tidak tersedia: Save/Load tidak jalan") end
task.spawn(function()
 local hk = installHook()
 R.Summon = getRemote("Remotes", "Towers", "SummonTower")
 R.Upgrade = getRemote("Remotes", "Towers", "Upgrade")
 R.Sell = getRemote("Remotes", "Towers", "Sell")
 R.Target = getRemote("Remotes", "Towers", "Target")
 local missing = {}
 for _, n in ipairs({ "Summon", "Upgrade", "Sell", "Target" }) do
  if not R[n] then missing[#missing + 1] = n end
 end
 if #missing > 0 then
  hookOK = hk
  Log("[!] Remote tower tidak ketemu: " .. table.concat(missing, ", ") .. (hk and " (normal di lobi; hook tetap aktif untuk fitur lain)" or ""))
 else
  remoteKind[R.Summon] = "place"
  remoteKind[R.Upgrade] = "upgrade"
  remoteKind[R.Sell] = "sell"
  remoteKind[R.Target] = "target"
  hookOK = hk
  Log(hookOK and "Remote tower OK, hook record aktif (standby)." or "[!] hookmetamethod tidak ada, Record tidak bisa dipakai")
 end
 pcall(watchEndRemotes)
 if cfg.autoRejoin then
  if cfg.selected and cfg.selected ~= "" then
   Log("Auto Play saat rejoin: memuat makro '" .. cfg.selected .. "'")
   if loadMacro(cfg.selected) then
    startPlay()
   else
    Log("[!] Auto Play rejoin gagal: makro '" .. cfg.selected .. "' tidak bisa dimuat")
   end
  else
   Log("[!] Auto Play rejoin aktif tapi belum ada makro yang dipilih/disimpan")
  end
 end
end)
task.spawn(function()
 local lastRebuild, lastHB = 0, os.clock()
 while ALIVE do
  task.wait(1)
  pcall(function()
   if gui and gui.Parent and gui.Enabled == false then gui.Enabled = true end
   local bad = (not gui) or (not gui.Parent) or (not gui:IsDescendantOf(game))
   if bad then
    if os.clock() - lastRebuild < 15 then parentIdx = parentIdx % 3 + 1 end
    lastRebuild = os.clock()
    local wasOpen = false
    pcall(function() wasOpen = main and main.Visible end)
    local ok, err = pcall(buildUI, wasOpen)
    Log(ok and "[!] UI sempat hilang, dibuat ulang otomatis" or ("[!] Gagal buat ulang UI: " .. tostring(err)))
   end
   if os.clock() - lastHB > 30 then
    lastHB = os.clock()
    Log(("hb aktif rec=%s play=%s match=%d"):format(tostring(state.recording), tostring(state.playing), state.matchId), true)
   end
  end)
 end
end)
task.spawn(function()
 while ALIVE do
  genv.FNTD_Beat = tick()
  task.wait(1)
 end
end)
local questNoted = false
local function claimAllQuests()
 local ok, r = pcall(function()
  return RS:WaitForChild("Remotes", 5):WaitForChild("Quests", 5):WaitForChild("Claim", 5)
 end)
 if not ok or not r then
  Log("[!] [QUEST] Remote Quests.Claim tidak ditemukan", questNoted)
  questNoted = true
  return
 end
 for i = 1, 5 do
  if not ALIVE or not cfg.autoClaimQuest then return end
  task.spawn(function()
   local okI, res = pcall(function() return r:InvokeServer(i) end)
   Log(("[QUEST] #%d -> %s"):format(i, okI and tostring(res) or "error"), true)
  end)
  task.wait(0.5)
 end
 Log("[QUEST] Claim quest reward 1-5 dikirim", questNoted)
 questNoted = true
end
local claimNoted = false
local function claimAllGifts()
 local ok, r = pcall(function()
  return RS:WaitForChild("Remotes", 5):WaitForChild("Misc", 5):WaitForChild("FreeGift", 5)
 end)
 if not ok or not r then
  Log("[!] [CLAIM] Remote FreeGift tidak ditemukan", claimNoted)
  claimNoted = true
  return
 end
 for i = 1, 12 do
  if not ALIVE or not cfg.autoClaim then return end
  r:FireServer(i)
  task.wait(0.4)
 end
 Log("[CLAIM] Claim playtime reward 1-12 dikirim", claimNoted)
 claimNoted = true
end
task.spawn(function()
 task.wait(10)
 while ALIVE do
  if cfg.autoClaim then pcall(claimAllGifts) end
  if cfg.autoClaimQuest then pcall(claimAllQuests) end
  for _ = 1, (CONFIG.ClaimInterval or 120) do
   if not ALIVE then return end
   task.wait(1)
  end
 end
end)
local SCRIPT_FILE = CONFIG.Folder .. "/FNTD_Legacy.lua"
local function loaderStr()
 return ('local g=(getgenv and getgenv()) or _G if g.FNTD_Beat and tick()-g.FNTD_Beat<6 then return end local ok,d=pcall(function() return game:GetService("HttpService"):JSONDecode(readfile("%s")) end) if ok and type(d)=="table" and d.autoExec==false then return end if not game:IsLoaded() then game.Loaded:Wait() end loadstring(readfile("%s"))()'):format(settingsPath(), SCRIPT_FILE)
end
local autoExecNoted = false
local function applyAutoExec()
 if not cfg.autoExec or not hasFS then return end
 pcall(function()
  local src = genv.FNTD_SRC
  if type(src) == "string" and #src > 1000 then
   ensureFolder()
   if not (isfile(SCRIPT_FILE) and readfile(SCRIPT_FILE) == src) then
    writefile(SCRIPT_FILE, src)
    Log("[AUTOEXEC] Salinan skrip disimpan ke " .. SCRIPT_FILE)
   end
  end
 end)
 if not isfile(SCRIPT_FILE) then
  if not autoExecNoted then
   autoExecNoted = true
   Log("[!] [AUTOEXEC] Salinan skrip tidak ada. Jalankan skrip lewat file yang dibungkus loader, atau simpan sebagai " .. SCRIPT_FILE)
  end
  return
 end
 if queue_on_teleport then pcall(queue_on_teleport, loaderStr()) end
 for _, path in ipairs(CONFIG.AutoexecPaths or {}) do
  pcall(function()
   local dir = path:match("^(.*)/[^/]+$")
   if dir and dir ~= "" and dir ~= ".." and not isfolder(dir) then makefolder(dir) end
   writefile(path, loaderStr())
  end)
 end
 if not autoExecNoted then
  autoExecNoted = true
  Log("[AUTOEXEC] Aktif: skrip dimuat ulang setelah teleport/Play Again")
 end
end
conns[#conns + 1] = LP.OnTeleport:Connect(function(st)
 Log("Teleport state: " .. tostring(st), true)
 genv.FNTD_Beat = 0
 applyAutoExec()
end)
task.spawn(function()
 local last
 while ALIVE do
  if cfg.autoExec ~= last then
   local prev = last
   last = cfg.autoExec
   if last then
    pcall(applyAutoExec)
   elseif prev ~= nil then
    Log("[AUTOEXEC] OFF: skrip tidak dimuat otomatis setelah teleport/restart")
   end
  end
  task.wait(2)
 end
end)
conns[#conns + 1] = Players.PlayerRemoving:Connect(function(pl)
 if pl == LP then Log("LocalPlayer keluar dari game", true) end
end)
]==]
local g = (getgenv and getgenv()) or _G
g.FNTD_SRC = SRC
local f, err = loadstring(SRC)
if not f then warn("[FNTD Legacy] gagal memuat skrip: " .. tostring(err)) return end
f()
