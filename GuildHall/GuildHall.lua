-- Single-file addon (3.3.5): WoW only loads GuildHall.lua from this install on some clients.
GuildHall = GuildHall or {}

GuildHall.ADDON_PREFIX = "GHALL"
GuildHall.PROTOCOL_VERSION = 1
GuildHall.capable = false
GuildHall.LOADED = "1.0.7"

local ADDON_PREFIX = "GHALL"

local FRAME_WIDTH = 440
local PAD_X = 16
local ROW_H = 34
local CAP_H = 48
local TITLE_H = 36
local BODY_TOP = 14

GuildHallState = GuildHallState or {
    siteId = nil,
    siteName = nil,
    capacityStrip = nil,
    capacity = {},
    anchors = {},
    placeableRoles = {},
    arrangeMode = false,
}

GuildHallUI = GuildHallUI or {}

function GuildHallState.Reset()
    GuildHallState.siteId = nil
    GuildHallState.siteName = nil
    GuildHallState.capacityStrip = nil
    GuildHallState.capacity = {}
    GuildHallState.anchors = {}
    GuildHallState.placeableRoles = {}
    GuildHallState.arrangeMode = false
end

function GuildHallState.ApplyPayload(payload)
    if not payload or payload == "" then
        return
    end

    local siteName, capStrip, anchorPayload = payload:match("^([^~]*)~([^~]*)~?(.*)$")
    GuildHallState.siteName = siteName ~= "" and siteName or nil
    GuildHallState.capacityStrip = capStrip ~= "" and capStrip or nil

    GuildHallState.anchors = {}
    if anchorPayload and anchorPayload ~= "" then
        for row in string.gmatch(anchorPayload, "[^;]+") do
            local key, label, roleName = row:match("^([^|]*)|([^|]*)|?(.*)$")
            if key then
                table.insert(GuildHallState.anchors, {
                    key = key,
                    label = label,
                    roleName = roleName ~= "" and roleName or nil,
                })
            end
        end
    end
end

local uiFrame
local uiTitleBar
local uiTitle
local uiModeBadge
local uiFlavor
local uiCapContainer
local uiList
local uiCapTiles = {}
local uiRows = {}
local gossipHidePulse

local function Trim(s)
    return (s:gsub("^%s*(.-)%s*$", "%1"))
end

local function CategoryShort(name)
    name = string.lower(name or "")
    if name:sub(-1) == "s" then
        return name:sub(1, -2)
    end
    return name
end

local function ParseCapacityStrip(strip)
    local tiles = {}
    if not strip or strip == "" then
        return tiles
    end

    local normalized = strip:gsub("\194\183", "|"):gsub("·", "|")
    for part in string.gmatch(normalized, "[^|]+") do
        part = Trim(part)
        if part ~= "" then
            local name, used, total = part:match("^(%S+)%s+(%d+)/(%d+)$")
            if name then
                table.insert(tiles, {
                    name = CategoryShort(name),
                    used = tonumber(used),
                    total = tonumber(total),
                })
            end
        end
    end

    return tiles
end

local function CountVacantAnchors()
    local count = 0
    for _, anchor in ipairs(GuildHallState.anchors) do
        if not anchor.roleName then
            count = count + 1
        end
    end
    return count
end

local function HideGossip()
    if GossipFrame then
        if GossipFrame.GossipHide then
            GossipFrame:GossipHide()
        end
        GossipFrame:Hide()
    end
end

local function PulseHideGossip()
    if not gossipHidePulse then
        gossipHidePulse = CreateFrame("Frame")
    end

    gossipHidePulse.ticks = 0
    gossipHidePulse:Show()
    gossipHidePulse:SetScript("OnUpdate", function(self)
        HideGossip()
        self.ticks = self.ticks + 1
        if self.ticks >= 3 then
            self:SetScript("OnUpdate", nil)
            self:Hide()
        end
    end)
end

local function MakeHRule(parent)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetTexture("Interface\\Buttons\\WHITE8X8")
    line:SetVertexColor(0.35, 0.32, 0.26, 0.85)
    line:SetHeight(1)
    return line
end

local function EnsureCapTile(index)
    local tile = uiCapTiles[index]
    if tile then
        return tile
    end

    tile = CreateFrame("Frame", nil, uiCapContainer)
    tile:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 8,
        edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    tile:SetBackdropColor(0.12, 0.11, 0.09, 0.85)
    tile:SetBackdropBorderColor(0.45, 0.40, 0.30, 0.95)

    tile.label = tile:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    tile.label:SetPoint("TOPLEFT", 8, -7)
    tile.label:SetPoint("TOPRIGHT", -8, -7)
    tile.label:SetJustifyH("LEFT")
    tile.label:SetTextColor(0.62, 0.58, 0.50)

    tile.value = tile:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    tile.value:SetPoint("BOTTOMLEFT", 8, 7)
    tile.value:SetPoint("BOTTOMRIGHT", -8, 7)
    tile.value:SetJustifyH("LEFT")

    uiCapTiles[index] = tile
    return tile
end

local function LayoutCapacityTiles()
    local tiles = ParseCapacityStrip(GuildHallState.capacityStrip)
    local count = math.max(#tiles, 1)
    local gap = 6
    local innerW = FRAME_WIDTH - (PAD_X * 2)
    local tileWidth = math.floor((innerW - gap * (count - 1)) / count)

    for i, data in ipairs(tiles) do
        local tile = EnsureCapTile(i)
        tile:ClearAllPoints()
        tile:SetSize(tileWidth, CAP_H)
        tile:SetPoint("TOPLEFT", uiCapContainer, "TOPLEFT", (i - 1) * (tileWidth + gap), 0)
        tile.label:SetText(data.name)
        tile.value:SetText(string.format("%d / %d", data.used, data.total))
        if data.total > 0 and data.used >= data.total then
            tile.value:SetTextColor(0.85, 0.62, 0.30)
        else
            tile.value:SetTextColor(0.95, 0.92, 0.85)
        end
        tile:Show()
    end

    for i = #tiles + 1, #uiCapTiles do
        uiCapTiles[i]:Hide()
    end

    uiCapContainer:SetHeight(#tiles > 0 and CAP_H or 1)
end

local function SetActionHover(row, hovering)
    local kind = row.actKind
    if not kind or kind == "count" or not row.actFrame:IsShown() then
        return
    end

    if hovering then
        row.actFrame:SetBackdropBorderColor(0.70, 0.55, 0.25, 1)
        row.actFrame:SetBackdropColor(0.10, 0.09, 0.07, 0.55)
    else
        row.actFrame:SetBackdropBorderColor(0, 0, 0, 0)
        row.actFrame:SetBackdropColor(0, 0, 0, 0)
    end
end

local function EnsureRow(index)
    local row = uiRows[index]
    if row then
        return row
    end

    row = CreateFrame("Button", nil, uiList)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp")

    row.highlight = row:CreateTexture(nil, "BACKGROUND")
    row.highlight:SetAllPoints()
    row.highlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row.highlight:SetBlendMode("ADD")
    row.highlight:SetAlpha(0)
    row:SetScript("OnEnter", function(self)
        self.highlight:SetAlpha(0.28)
        SetActionHover(self, true)
    end)
    row:SetScript("OnLeave", function(self)
        self.highlight:SetAlpha(0)
        SetActionHover(self, false)
    end)

    -- ASCII markers only: WotLK Friz does not render most unicode glyphs.
    row.ico = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.ico:SetPoint("LEFT", 2, 0)
    row.ico:SetWidth(16)
    row.ico:SetJustifyH("CENTER")
    row.ico:SetTextColor(0.55, 0.52, 0.45)

    row.slot = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.slot:SetPoint("LEFT", row.ico, "RIGHT", 6, 0)
    row.slot:SetJustifyH("LEFT")

    row.occ = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.occ:SetPoint("LEFT", row.slot, "RIGHT", 4, 0)
    row.occ:SetJustifyH("LEFT")
    row.occ:SetTextColor(0.62, 0.58, 0.50)

    -- Visual affordance only; the whole row is the click target.
    row.actFrame = CreateFrame("Frame", nil, row)
    row.actFrame:SetHeight(20)
    row.actFrame:SetPoint("RIGHT", -2, 0)
    row.actFrame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 8,
        edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    row.actFrame:SetBackdropColor(0, 0, 0, 0)
    row.actFrame:SetBackdropBorderColor(0, 0, 0, 0)
    row.actFrame:EnableMouse(false)

    row.actLabel = row.actFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.actLabel:SetPoint("CENTER", 0, 0)

    row.divider = MakeHRule(row)
    row.divider:SetPoint("BOTTOMLEFT", 0, 0)
    row.divider:SetPoint("BOTTOMRIGHT", 0, 0)

    uiRows[index] = row
    return row
end

local function SetActionAffordance(row, text, kind)
    row.actKind = kind
    if not text or text == "" then
        row.actFrame:Hide()
        return
    end

    row.actLabel:SetText(text)
    local width = math.max(44, row.actLabel:GetStringWidth() + 14)
    row.actFrame:SetWidth(width)
    row.actFrame:Show()

    if kind == "count" then
        -- Mockup: vacant-row count is plain text, not a button.
        row.actLabel:SetTextColor(0.58, 0.54, 0.46)
        row.actFrame:SetBackdropBorderColor(0, 0, 0, 0)
        row.actFrame:SetBackdropColor(0, 0, 0, 0)
        return
    end

    row.actLabel:SetTextColor(0.85, 0.70, 0.30)
    SetActionHover(row, false)
end

local function BindRow(row, opts)
    row.ico:SetText(opts.ico or "-")
    row.slot:SetText(opts.slotText or "")
    row.occ:SetText(opts.occText or "")

    if opts.empty then
        row.slot:SetTextColor(0.72, 0.68, 0.60)
        row.ico:SetTextColor(0.55, 0.52, 0.45)
    elseif opts.arrange then
        row.slot:SetTextColor(0.93, 0.90, 0.82)
        row.ico:SetTextColor(0.85, 0.70, 0.30)
    else
        row.slot:SetTextColor(0.93, 0.90, 0.82)
        row.ico:SetTextColor(0.55, 0.52, 0.45)
    end

    SetActionAffordance(row, opts.actText, opts.actKind)

    if opts.onClick then
        row:SetScript("OnClick", opts.onClick)
        row:EnableMouse(true)
    else
        row:SetScript("OnClick", nil)
        row:EnableMouse(false)
    end
end

local function FitFrameHeight(rowCount)
    local listH = math.max(ROW_H, rowCount * ROW_H)
    local bodyH = BODY_TOP
        + uiFlavor:GetStringHeight() + 12
        + uiCapContainer:GetHeight() + 14
        + listH
        + 18
    local height = TITLE_H + bodyH
    height = math.max(height, 220)
    height = math.min(height, 560)
    uiFrame:SetHeight(height)
    uiList:SetHeight(listH)
end

local function SetModeBadge(active)
    if active then
        uiModeBadge:SetText("arrange mode")
        uiModeBadge:Show()
        uiModeBadge.bg:Show()
    else
        uiModeBadge:Hide()
        uiModeBadge.bg:Hide()
    end
end

local function InitConsoleUI()
    uiFrame = CreateFrame("Frame", "GuildHallConsoleFrame", UIParent)
    uiFrame:SetSize(FRAME_WIDTH, 360)
    uiFrame:SetPoint("CENTER")
    uiFrame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    uiFrame:SetBackdropColor(0.08, 0.07, 0.06, 0.96)
    uiFrame:SetBackdropBorderColor(0.45, 0.40, 0.32, 1)
    uiFrame:EnableMouse(true)
    uiFrame:SetMovable(true)
    uiFrame:SetFrameStrata("DIALOG")
    uiFrame:RegisterForDrag("LeftButton")
    uiFrame:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    uiFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    uiFrame:Hide()

    -- Title bar strip (mockup .titlebar)
    uiTitleBar = CreateFrame("Frame", nil, uiFrame)
    uiTitleBar:SetPoint("TOPLEFT", 3, -3)
    uiTitleBar:SetPoint("TOPRIGHT", -3, -3)
    uiTitleBar:SetHeight(TITLE_H)
    uiTitleBar:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        tile = true,
        tileSize = 16,
    })
    uiTitleBar:SetBackdropColor(0.14, 0.13, 0.11, 1)

    local titleRule = MakeHRule(uiFrame)
    titleRule:SetPoint("TOPLEFT", 3, -(TITLE_H + 2))
    titleRule:SetPoint("TOPRIGHT", -3, -(TITLE_H + 2))

    uiTitle = uiTitleBar:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    uiTitle:SetPoint("LEFT", 12, 0)
    uiTitle:SetJustifyH("LEFT")
    uiTitle:SetText("Hall Steward")

    local closeBtn = CreateFrame("Button", nil, uiTitleBar, "UIPanelCloseButton")
    closeBtn:SetPoint("RIGHT", 2, 1)
    closeBtn:SetScale(0.85)
    closeBtn:SetScript("OnClick", function()
        uiFrame:Hide()
    end)

    uiModeBadge = uiTitleBar:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    uiModeBadge:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
    uiModeBadge:SetTextColor(0.58, 0.54, 0.46)
    uiModeBadge.bg = CreateFrame("Frame", nil, uiTitleBar)
    uiModeBadge.bg:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 8,
        edgeSize = 8,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    uiModeBadge.bg:SetBackdropColor(0.10, 0.09, 0.07, 0.9)
    uiModeBadge.bg:SetBackdropBorderColor(0.40, 0.36, 0.28, 1)
    uiModeBadge.bg:SetPoint("CENTER", uiModeBadge, "CENTER", 0, 0)
    uiModeBadge.bg:SetFrameLevel(uiTitleBar:GetFrameLevel())
    uiModeBadge:SetDrawLayer("OVERLAY")
    SetModeBadge(false)

    uiFlavor = uiFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    uiFlavor:SetPoint("TOPLEFT", PAD_X, -(TITLE_H + BODY_TOP))
    uiFlavor:SetWidth(FRAME_WIDTH - PAD_X * 2)
    uiFlavor:SetJustifyH("LEFT")
    uiFlavor:SetTextColor(0.72, 0.68, 0.60)
    uiFlavor:SetText("The hall is yours to shape. Which slot shall we tend to?")

    uiCapContainer = CreateFrame("Frame", nil, uiFrame)
    uiCapContainer:SetPoint("TOPLEFT", uiFlavor, "BOTTOMLEFT", 0, -12)
    uiCapContainer:SetSize(FRAME_WIDTH - PAD_X * 2, CAP_H)

    uiList = CreateFrame("Frame", nil, uiFrame)
    uiList:SetPoint("TOPLEFT", uiCapContainer, "BOTTOMLEFT", 0, -14)
    uiList:SetWidth(FRAME_WIDTH - PAD_X * 2)

    local listTop = MakeHRule(uiFrame)
    listTop:SetPoint("BOTTOMLEFT", uiList, "TOPLEFT", 0, 1)
    listTop:SetPoint("BOTTOMRIGHT", uiList, "TOPRIGHT", 0, 1)

    function GuildHallUI.OpenConsole(siteId)
        GuildHallState.siteId = siteId
        uiTitle:SetText("Hall Steward")
        SetModeBadge(GuildHallState.arrangeMode)
        LayoutCapacityTiles()
        FitFrameHeight(1)
        uiFrame:Show()
        PulseHideGossip()
        GuildHall.SendRequestState(siteId)
    end

    function GuildHallUI.Refresh()
        if not uiFrame:IsShown() then
            return
        end

        local site = GuildHallState.siteName or "Guild Hall"
        uiTitle:SetText(site .. " - Hall Steward")
        SetModeBadge(GuildHallState.arrangeMode)
        if uiModeBadge:IsShown() then
            local w = uiModeBadge:GetStringWidth() + 14
            uiModeBadge.bg:SetSize(w, 18)
        end

        LayoutCapacityTiles()

        local vacant = CountVacantAnchors()
        local y = 0
        local rowIndex = 1

        local arrangeRow = EnsureRow(rowIndex)
        arrangeRow:ClearAllPoints()
        arrangeRow:SetPoint("TOPLEFT", 0, y)
        arrangeRow:SetPoint("TOPRIGHT", 0, y)
        y = y - ROW_H
        BindRow(arrangeRow, {
            arrange = true,
            ico = "*",
            slotText = "Show vacant slots in the hall",
            occText = "",
            actText = vacant > 0 and (vacant .. " empty") or "none",
            actKind = "count",
            onClick = function()
                if GuildHallState.siteId then
                    GuildHallState.arrangeMode = true
                    SetModeBadge(true)
                    local w = uiModeBadge:GetStringWidth() + 14
                    uiModeBadge.bg:SetSize(w, 18)
                    GuildHall.SendEnterArrange(GuildHallState.siteId)
                end
            end,
        })
        arrangeRow:Show()
        rowIndex = rowIndex + 1

        for _, anchor in ipairs(GuildHallState.anchors) do
            local row = EnsureRow(rowIndex)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, y)
            row:SetPoint("TOPRIGHT", 0, y)
            y = y - ROW_H

            local occupied = anchor.roleName ~= nil
            BindRow(row, {
                empty = not occupied,
                ico = occupied and "=" or "o",
                slotText = anchor.label,
                occText = occupied and ("\194\183 " .. anchor.roleName) or "\194\183 empty",
                actText = occupied and "manage" or "place",
                actKind = occupied and "manage" or "place",
                onClick = function()
                    if occupied then
                        -- manage flow wired in M-M3b
                    elseif GuildHallState.siteId then
                        GuildHall.SendIntent("place-menu", anchor.key)
                    end
                end,
            })
            row:Show()
            rowIndex = rowIndex + 1
        end

        for i = rowIndex, #uiRows do
            uiRows[i]:Hide()
        end

        FitFrameHeight(rowIndex - 1)
    end

    function GuildHallUI.OnActionResult(payload)
        if payload:match("^ok") then
            if GuildHallState.siteId then
                GuildHall.SendRequestState(GuildHallState.siteId)
            end
            return
        end

        local err = payload:match("^error:(.*)$") or payload
        if DEFAULT_CHAT_FRAME then
            DEFAULT_CHAT_FRAME:AddMessage("Guild Hall: " .. err, 1.0, 0.3, 0.3)
        end
    end

    GuildHall.consoleReady = true
end

InitConsoleUI()

local function SplitAddonPrefix(prefix, message)
    if prefix and prefix ~= "" then
        return prefix, message
    end

    if not message then
        return prefix, message
    end

    local tab = string.find(message, "\t", 1, true)
    if not tab then
        return prefix, message
    end

    return string.sub(message, 1, tab - 1), string.sub(message, tab + 1)
end

local function OpenConsoleSite(siteId)
    if not siteId then
        return false
    end

    if GuildHallUI.OpenConsole then
        PulseHideGossip()
        GuildHallUI.OpenConsole(siteId)
        return true
    end

    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("Guild Hall: console UI not loaded.", 1.0, 0.2, 0.2)
    end
    return false
end

function GuildHall.Send(msg)
    if not msg or msg == "" then
        return
    end

    if IsInGuild() then
        SendAddonMessage(ADDON_PREFIX, msg, "GUILD")
    else
        SendAddonMessage(ADDON_PREFIX, msg, "WHISPER", UnitName("player"))
    end
end

function GuildHall.SendHello()
    GuildHall.Send("hello:" .. tostring(GuildHall.PROTOCOL_VERSION))
end

function GuildHall.SendRequestState(siteId)
    GuildHall.Send("request-state:" .. tostring(siteId))
end

function GuildHall.SendEnterArrange(siteId)
    GuildHall.Send("enter-arrange:" .. tostring(siteId))
end

function GuildHall.SendExitArrange()
    GuildHallState.arrangeMode = false
    GuildHall.Send("exit-arrange")
    if GuildHallUI.Refresh and uiFrame and uiFrame:IsShown() then
        GuildHallUI.Refresh()
    end
end

function GuildHall.SendIntent(kind, payload)
    GuildHall.Send(kind .. ":" .. (payload or ""))
end

function GuildHall.TryOpenButlerConsole()
    if not GuildHall.capable then
        return
    end

    PulseHideGossip()

    if GuildHall.pendingSiteId then
        local siteId = GuildHall.pendingSiteId
        GuildHall.pendingSiteId = nil
        OpenConsoleSite(siteId)
        return
    end

    if uiFrame and not uiFrame:IsShown() then
        GuildHall.Send("request-open")
    end
end

local function HandleServerMessage(msg)
    local cmd, rest = msg:match("^([^:]+):?(.*)$")
    if cmd == "hello-ok" then
        GuildHall.capable = true
        return
    end
    if cmd == "hello-reject" then
        GuildHall.capable = false
        return
    end
    if cmd == "open-console" then
        local siteId = tonumber(rest)
        if siteId then
            GuildHall.pendingSiteId = siteId
            OpenConsoleSite(siteId)
        end
        return
    end
    if cmd == "console-state" then
        GuildHallState.ApplyPayload(rest)
        if GuildHallUI.Refresh then
            GuildHallUI.Refresh()
        end
        return
    end
    if cmd == "action-result" then
        if GuildHallUI.OnActionResult then
            GuildHallUI.OnActionResult(rest)
        elseif DEFAULT_CHAT_FRAME and rest and rest:match("^error:") then
            DEFAULT_CHAT_FRAME:AddMessage("Guild Hall: " .. rest, 1.0, 0.3, 0.3)
        end
    end
end

local function OnAddonPayload(prefix, message)
    prefix, message = SplitAddonPrefix(prefix, message)
    if prefix ~= ADDON_PREFIX or not message or message == "" then
        return
    end
    HandleServerMessage(message)
end

local rx = CreateFrame("Frame")
rx:RegisterEvent("CHAT_MSG_ADDON")
rx:RegisterEvent("CHAT_MSG_WHISPER")
rx:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "CHAT_MSG_ADDON" then
        OnAddonPayload(arg1, arg2)
        return
    end

    if event == "CHAT_MSG_WHISPER" then
        local msg, language = arg1, arg3
        if language == -1 or (msg and string.find(msg, ADDON_PREFIX, 1, true) == 1) then
            OnAddonPayload("", msg)
        end
    end
end)

local boot = CreateFrame("Frame")

local function TryHello()
    if GuildHall.capable then
        return
    end
    GuildHall.SendHello()
end

boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("GUILD_ROSTER_UPDATE")
boot:RegisterEvent("GOSSIP_SHOW")
boot:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        TryHello()
        return
    end

    if event == "GUILD_ROSTER_UPDATE" and IsInGuild() then
        TryHello()
        return
    end

    if event == "GOSSIP_SHOW" then
        GuildHall.TryOpenButlerConsole()
    end
end)

SLASH_GuildHallDEBUG1 = "/ghdebug"
SlashCmdList["GuildHallDEBUG"] = function()
    DEFAULT_CHAT_FRAME:AddMessage(string.format(
        "GuildHall loaded=%s ready=%s capable=%s frame=%s shown=%s",
        tostring(GuildHall.LOADED),
        tostring(GuildHall.consoleReady),
        tostring(GuildHall.capable),
        tostring(uiFrame),
        tostring(uiFrame and uiFrame:IsShown())
    ))
end

if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100Guild Hall|r v1.0.7 loaded.", 1.0, 1.0, 1.0)
end
