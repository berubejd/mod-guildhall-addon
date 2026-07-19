-- Single-file addon (3.3.5): WoW only loads GuildHall.lua from this install on some clients.
GuildHall = GuildHall or {}

GuildHall.ADDON_PREFIX = "GHALL"
GuildHall.PROTOCOL_VERSION = 1
GuildHall.capable = false
GuildHall.LOADED = "1.0.19"

local ADDON_PREFIX = "GHALL"

local FRAME_WIDTH = 440
local PAD_X = 16
local ROW_H = 34
local CAP_H = 48
local TITLE_H = 36
local BODY_TOP = 14
local LIST_VIEW_MAX = 280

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

local nav = {
    screen = "main", -- main | manage | categories | role-groups | roles | anchor-group | confirm
    mode = nil,      -- place | swap | remove
    anchorKey = nil,
    locationLabel = nil,
    categoryBit = nil,
    page = 0, -- role-list offset while auto-paging browse-roles
    more = false,
    categories = {},
    roles = {},
    roleGroups = {},
    ungroupedRoles = {},
    roleGroup = nil, -- selected role group label, or "_" while loading ungrouped siblings
    expectedRoleGroup = nil,
    anchorGroup = nil,
    rolesLoading = false,
    quote = nil,
    pendingArrange = nil, -- "enter" | "exit" | nil (awaiting action-result)
}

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
            local parts = {}
            for part in string.gmatch(row .. "|", "([^|]*)|") do
                table.insert(parts, part)
            end
            local key = parts[1]
            if key and key ~= "" then
                local roleName = parts[3]
                local group = parts[4]
                table.insert(GuildHallState.anchors, {
                    key = key,
                    label = parts[2] or key,
                    roleName = (roleName and roleName ~= "") and roleName or nil,
                    group = (group and group ~= "") and group or nil,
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
local uiScroll
local uiList
local uiBackBtn
local uiConfirm
local uiCapTiles = {}
local uiRows = {}
local uiConfirmLines = {}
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

local function FindAnchor(key)
    for _, anchor in ipairs(GuildHallState.anchors) do
        if anchor.key == key then
            return anchor
        end
    end
end

local function HideGossip()
    -- Must use the UIPanel path (CloseGossip / HideUIPanel). A raw GossipFrame:Hide()
    -- leaves UIParent's panel layout thinking gossip is still open, which breaks Escape
    -- → ToggleGameMenu after our console has closed (same class of bug as WorldMapFrame).
    if type(CloseGossip) == "function" then
        CloseGossip()
        return
    end
    if GossipFrame and GossipFrame:IsShown() then
        if type(HideUIPanel) == "function" then
            HideUIPanel(GossipFrame)
        else
            GossipFrame:Hide()
        end
    end
end

local function StopPulseHideGossip()
    if gossipHidePulse then
        gossipHidePulse:SetScript("OnUpdate", nil)
        gossipHidePulse:Hide()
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
            StopPulseHideGossip()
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
    if not kind or kind == "count" or kind == "disabled" or not row.actFrame:IsShown() then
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
        if self.disabled then
            return
        end
        self.highlight:SetAlpha(0.28)
        SetActionHover(self, true)
    end)
    row:SetScript("OnLeave", function(self)
        self.highlight:SetAlpha(0)
        SetActionHover(self, false)
    end)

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

    if kind == "count" or kind == "disabled" then
        row.actLabel:SetTextColor(0.58, 0.54, 0.46)
        row.actFrame:SetBackdropBorderColor(0, 0, 0, 0)
        row.actFrame:SetBackdropColor(0, 0, 0, 0)
        return
    end

    row.actLabel:SetTextColor(0.85, 0.70, 0.30)
    SetActionHover(row, false)
end

local function BindRow(row, opts)
    row.disabled = opts.disabled and true or false
    row.ico:SetText(opts.ico or "-")
    row.slot:SetText(opts.slotText or "")
    row.occ:SetText(opts.occText or "")

    if opts.disabled then
        row.slot:SetTextColor(0.45, 0.42, 0.38)
        row.ico:SetTextColor(0.40, 0.38, 0.34)
        row.occ:SetTextColor(0.45, 0.42, 0.38)
    elseif opts.empty then
        row.slot:SetTextColor(0.72, 0.68, 0.60)
        row.ico:SetTextColor(0.55, 0.52, 0.45)
        row.occ:SetTextColor(0.62, 0.58, 0.50)
    elseif opts.arrange then
        row.slot:SetTextColor(0.93, 0.90, 0.82)
        row.ico:SetTextColor(0.85, 0.70, 0.30)
        row.occ:SetTextColor(0.62, 0.58, 0.50)
    else
        row.slot:SetTextColor(0.93, 0.90, 0.82)
        row.ico:SetTextColor(0.55, 0.52, 0.45)
        row.occ:SetTextColor(0.62, 0.58, 0.50)
    end

    SetActionAffordance(row, opts.actText, opts.actKind)

    if opts.onClick and not opts.disabled then
        row:SetScript("OnClick", opts.onClick)
        row:EnableMouse(true)
    else
        row:SetScript("OnClick", nil)
        row:EnableMouse(opts.disabled and true or false)
    end
end

local function ClearRowsFrom(startIndex)
    for i = startIndex, #uiRows do
        uiRows[i]:Hide()
    end
end

local function FitFrameHeight(rowCount, confirmH)
    if confirmH then
        uiScroll:Hide()
        local bodyH = BODY_TOP
            + uiFlavor:GetStringHeight() + 12
            + uiCapContainer:GetHeight() + 14
            + confirmH
            + 18
        local height = math.max(TITLE_H + bodyH, 220)
        height = math.min(height, 560)
        uiFrame:SetHeight(height)
        return
    end

    local contentH = math.max(ROW_H, rowCount * ROW_H)
    local viewH = math.min(contentH, LIST_VIEW_MAX)
    uiList:SetHeight(contentH)
    uiScroll:SetHeight(viewH)
    uiScroll:Show()
    uiScroll:SetVerticalScroll(0)
    local scrollBar = _G[uiScroll:GetName() .. "ScrollBar"]
    if scrollBar then
        if contentH > viewH + 1 then
            scrollBar:Show()
        else
            scrollBar:Hide()
        end
    end

    local bodyH = BODY_TOP
        + uiFlavor:GetStringHeight() + 12
        + uiCapContainer:GetHeight() + 14
        + viewH
        + 18
    local height = math.max(TITLE_H + bodyH, 220)
    height = math.min(height, 560)
    uiFrame:SetHeight(height)
end

local function SetModeBadge(active)
    if active then
        uiModeBadge:SetText("arrange mode")
        uiModeBadge:Show()
        uiModeBadge.bg:Show()
        local w = uiModeBadge:GetStringWidth() + 14
        uiModeBadge.bg:SetSize(w, 18)
    else
        uiModeBadge:Hide()
        uiModeBadge.bg:Hide()
    end
end

local function SetFlavor(text)
    uiFlavor:SetText(text or "")
end

local function ShowBack(show)
    if show then
        uiBackBtn:Show()
    else
        uiBackBtn:Hide()
    end
end

local function HideConfirm()
    uiConfirm:Hide()
    uiScroll:Show()
end

local function ResetConsoleNav()
    nav.screen = "main"
    nav.mode = nil
    nav.anchorKey = nil
    nav.locationLabel = nil
    nav.categoryBit = nil
    nav.page = 0
    nav.more = false
    nav.categories = {}
    nav.roles = {}
    nav.roleGroups = {}
    nav.ungroupedRoles = {}
    nav.roleGroup = nil
    nav.expectedRoleGroup = nil
    nav.anchorGroup = nil
    nav.rolesLoading = false
    nav.quote = nil
    nav.pendingArrange = nil
    if uiConfirm then
        HideConfirm()
    end
end

local function BannerText(code)
    if code == "w" or code == "warn" then
        return "No free slot in this category - this expands your hall's capacity."
    end
    if code == "g" or code == "good" then
        return "Same category - no capacity change."
    end
    if code == "b" then
        return "Insufficient guild bank funds."
    end
    return nil
end

local function StyleBanner(kind, text)
    local banner = uiConfirm.banner
    if not text or text == "" then
        banner:Hide()
        return false
    end

    banner.label:SetText(text)
    if kind == "g" or kind == "good" then
        banner:SetBackdropColor(0.12, 0.22, 0.12, 0.95)
        banner:SetBackdropBorderColor(0.45, 0.65, 0.40, 1)
        banner.label:SetTextColor(0.55, 0.78, 0.45)
    elseif kind == "b" then
        banner:SetBackdropColor(0.28, 0.10, 0.10, 0.95)
        banner:SetBackdropBorderColor(0.75, 0.35, 0.30, 1)
        banner.label:SetTextColor(0.95, 0.55, 0.45)
    else
        -- warn / default
        banner:SetBackdropColor(0.28, 0.18, 0.08, 0.95)
        banner:SetBackdropBorderColor(0.80, 0.58, 0.28, 1)
        banner.label:SetTextColor(0.95, 0.72, 0.35)
    end
    banner:SetHeight(math.max(28, banner.label:GetStringHeight() + 14))
    banner:Show()
    return true
end

local function ShowConfirmPanel(q)
    uiScroll:Hide()
    uiConfirm:Show()
    uiConfirm:SetHeight(240)

    local eyebrow = q.eyebrow
    if (not eyebrow or eyebrow == "") and nav.locationLabel then
        local prefix = "place"
        if q.mode == "swap" then
            prefix = "replace"
        elseif q.mode == "remove" then
            prefix = "remove"
        end
        eyebrow = prefix .. " - " .. nav.locationLabel
    end
    uiConfirm.eyebrow:SetText(eyebrow or "")
    uiConfirm.title:SetText(q.title or "")

    local bannerText = q.bannerText
    if (not bannerText or bannerText == "") and q.bannerKind then
        bannerText = BannerText(q.bannerKind)
    end

    uiConfirm.lines:ClearAllPoints()
    if StyleBanner(q.bannerKind, bannerText) then
        uiConfirm.lines:SetPoint("TOPLEFT", uiConfirm.banner, "BOTTOMLEFT", 0, -10)
    else
        uiConfirm.lines:SetPoint("TOPLEFT", uiConfirm.title, "BOTTOMLEFT", 0, -10)
    end

    local y = -4
    local lineIndex = 1
    for _, line in ipairs(q.lines or {}) do
        local row = uiConfirmLines[lineIndex]
        if not row then
            row = CreateFrame("Frame", nil, uiConfirm.lines)
            row:SetHeight(18)
            row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            row.label:SetPoint("LEFT", 0, 0)
            row.label:SetTextColor(0.72, 0.68, 0.60)
            row.amount = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
            row.amount:SetPoint("RIGHT", 0, 0)
            uiConfirmLines[lineIndex] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, y)
        row:SetPoint("TOPRIGHT", 0, y)
        row.label:SetText(line.label or "")
        row.amount:SetText(line.amount or "")
        if line.amount and string.sub(line.amount, 1, 1) == "+" then
            row.amount:SetTextColor(0.55, 0.75, 0.45)
        else
            row.amount:SetTextColor(0.93, 0.90, 0.82)
        end
        row:Show()
        y = y - 20
        lineIndex = lineIndex + 1
    end
    for i = lineIndex, #uiConfirmLines do
        uiConfirmLines[i]:Hide()
    end

    if q.mode == "remove" or (q.chargeLabel and string.sub(q.chargeLabel, 1, 1) == "+") then
        uiConfirm.totalLabel:SetText("To guild bank")
    else
        uiConfirm.totalLabel:SetText("From guild bank")
    end
    uiConfirm.totalAmount:SetText(q.chargeLabel or "")
    if q.chargeLabel and string.sub(q.chargeLabel, 1, 1) == "+" then
        uiConfirm.totalAmount:SetTextColor(0.55, 0.75, 0.45)
    else
        uiConfirm.totalAmount:SetTextColor(0.93, 0.90, 0.82)
    end
    uiConfirm.lines:SetHeight(math.max(20, (lineIndex - 1) * 20))

    if q.canConfirm then
        uiConfirm.confirmBtn:Enable()
        uiConfirm.confirmBtn:SetAlpha(1)
    else
        uiConfirm.confirmBtn:Disable()
        uiConfirm.confirmBtn:SetAlpha(0.45)
    end

    local confirmH = 150 + math.max(20, (lineIndex - 1) * 20)
    FitFrameHeight(0, confirmH)
end

local ShowMain, ShowManage, ShowCategories, ShowRoles, ShowRoleGroups, ShowAnchorGroup, ShowConfirm, GoBack
local RequestRolePage

RequestRolePage = function(offset, groupFilter)
    local msg = string.format("browse-roles:%s:%s:%d:%d:%s",
        nav.mode, nav.anchorKey, nav.categoryBit, offset, tostring(GuildHallState.siteId))
    if groupFilter and groupFilter ~= "" then
        msg = msg .. ":" .. groupFilter
        nav.expectedRoleGroup = groupFilter
    else
        nav.expectedRoleGroup = nil
    end
    GuildHall.Send(msg)
end

local function CollectAnchorGroups()
    local groups = {}
    local seen = {}
    for _, anchor in ipairs(GuildHallState.anchors) do
        if anchor.group and anchor.group ~= "" and not seen[anchor.group] then
            seen[anchor.group] = true
            table.insert(groups, anchor.group)
        end
    end
    return groups
end

ShowMain = function()
    nav.rolesLoading = false
    nav.screen = "main"
    nav.mode = nil
    nav.anchorKey = nil
    nav.anchorGroup = nil
    nav.quote = nil
    HideConfirm()
    ShowBack(false)
    SetFlavor("The hall is yours to shape. Which slot shall we tend to?")

    local site = GuildHallState.siteName or "Guild Hall"
    uiTitle:SetText(site .. " - Hall Steward")
    SetModeBadge(GuildHallState.arrangeMode)
    LayoutCapacityTiles()

    local vacant = CountVacantAnchors()
    local y = 0
    local rowIndex = 1

    local arrangeRow = EnsureRow(rowIndex)
    arrangeRow:ClearAllPoints()
    arrangeRow:SetPoint("TOPLEFT", 0, y)
    arrangeRow:SetPoint("TOPRIGHT", 0, y)
    y = y - ROW_H
    if GuildHallState.arrangeMode then
        BindRow(arrangeRow, {
            arrange = true,
            ico = "*",
            slotText = "Exit arrange mode",
            actText = "active",
            actKind = "manage",
            onClick = function()
                if nav.pendingArrange then
                    return
                end
                nav.pendingArrange = "exit"
                GuildHall.SendExitArrange()
            end,
        })
    else
        BindRow(arrangeRow, {
            arrange = true,
            ico = "*",
            slotText = "Show vacant slots in the hall",
            actText = vacant > 0 and (vacant .. " empty") or "none",
            actKind = "count",
            onClick = function()
                if not GuildHallState.siteId or nav.pendingArrange then
                    return
                end
                -- Badge/mode flip only after action-result:ok (not optimistic).
                nav.pendingArrange = "enter"
                GuildHall.SendEnterArrange(GuildHallState.siteId)
            end,
        })
    end
    arrangeRow:Show()
    rowIndex = rowIndex + 1

    local function BindAnchorRow(anchor)
        local row = EnsureRow(rowIndex)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, y)
        row:SetPoint("TOPRIGHT", 0, y)
        y = y - ROW_H
        local occupied = anchor.roleName ~= nil
        local key = anchor.key
        BindRow(row, {
            empty = not occupied,
            ico = occupied and "=" or "o",
            slotText = anchor.label,
            occText = occupied and ("\194\183 " .. anchor.roleName) or "\194\183 empty",
            actText = occupied and "manage" or "place",
            actKind = occupied and "manage" or "place",
            onClick = function()
                if occupied then
                    ShowManage(key)
                elseif GuildHallState.siteId then
                    nav.mode = "place"
                    nav.anchorKey = key
                    nav.locationLabel = anchor.label
                    GuildHall.Send("browse:place:" .. key .. ":" .. tostring(GuildHallState.siteId))
                end
            end,
        })
        row:Show()
        rowIndex = rowIndex + 1
    end

    local anchorGroups = CollectAnchorGroups()
    if #anchorGroups > 0 then
        for _, groupName in ipairs(anchorGroups) do
            local row = EnsureRow(rowIndex)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, y)
            row:SetPoint("TOPRIGHT", 0, y)
            y = y - ROW_H
            local name = groupName
            BindRow(row, {
                ico = "=",
                slotText = name,
                actText = "open",
                actKind = "place",
                onClick = function()
                    ShowAnchorGroup(name)
                end,
            })
            row:Show()
            rowIndex = rowIndex + 1
        end
        for _, anchor in ipairs(GuildHallState.anchors) do
            if not anchor.group then
                BindAnchorRow(anchor)
            end
        end
    else
        for _, anchor in ipairs(GuildHallState.anchors) do
            BindAnchorRow(anchor)
        end
    end

    ClearRowsFrom(rowIndex)
    FitFrameHeight(rowIndex - 1)
end

ShowAnchorGroup = function(groupName)
    nav.rolesLoading = false
    nav.screen = "anchor-group"
    nav.anchorGroup = groupName
    nav.mode = nil
    nav.anchorKey = nil
    nav.quote = nil
    HideConfirm()
    ShowBack(true)
    SetFlavor(groupName)
    LayoutCapacityTiles()

    local y = 0
    local rowIndex = 1
    for _, anchor in ipairs(GuildHallState.anchors) do
        if anchor.group == groupName then
            local row = EnsureRow(rowIndex)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, y)
            row:SetPoint("TOPRIGHT", 0, y)
            y = y - ROW_H
            local occupied = anchor.roleName ~= nil
            local key = anchor.key
            BindRow(row, {
                empty = not occupied,
                ico = occupied and "=" or "o",
                slotText = anchor.label,
                occText = occupied and ("\194\183 " .. anchor.roleName) or "\194\183 empty",
                actText = occupied and "manage" or "place",
                actKind = occupied and "manage" or "place",
                onClick = function()
                    if occupied then
                        ShowManage(key)
                    elseif GuildHallState.siteId then
                        nav.mode = "place"
                        nav.anchorKey = key
                        nav.locationLabel = anchor.label
                        GuildHall.Send("browse:place:" .. key .. ":" .. tostring(GuildHallState.siteId))
                    end
                end,
            })
            row:Show()
            rowIndex = rowIndex + 1
        end
    end

    ClearRowsFrom(rowIndex)
    FitFrameHeight(rowIndex - 1)
end

ShowManage = function(anchorKey)
    local anchor = FindAnchor(anchorKey)
    if not anchor then
        return
    end

    nav.rolesLoading = false
    nav.screen = "manage"
    nav.mode = nil
    nav.anchorKey = anchorKey
    nav.locationLabel = anchor.label
    nav.quote = nil
    HideConfirm()
    ShowBack(true)
    SetFlavor("Manage " .. anchor.label)
    LayoutCapacityTiles()

    local y = 0
    local rowIndex = 1

    local replaceRow = EnsureRow(rowIndex)
    replaceRow:ClearAllPoints()
    replaceRow:SetPoint("TOPLEFT", 0, y)
    replaceRow:SetPoint("TOPRIGHT", 0, y)
    y = y - ROW_H
    BindRow(replaceRow, {
        ico = "=",
        slotText = "Replace with...",
        actText = "replace",
        actKind = "manage",
        onClick = function()
            nav.mode = "swap"
            GuildHall.Send("browse:swap:" .. anchorKey .. ":" .. tostring(GuildHallState.siteId))
        end,
    })
    replaceRow:Show()
    rowIndex = rowIndex + 1

    local removeRow = EnsureRow(rowIndex)
    removeRow:ClearAllPoints()
    removeRow:SetPoint("TOPLEFT", 0, y)
    removeRow:SetPoint("TOPRIGHT", 0, y)
    y = y - ROW_H
    BindRow(removeRow, {
        empty = true,
        ico = "o",
        slotText = "Remove furnishing",
        actText = "remove",
        actKind = "place",
        onClick = function()
            nav.mode = "remove"
            GuildHall.Send("quote:remove:" .. anchorKey .. ":" .. tostring(GuildHallState.siteId))
        end,
    })
    removeRow:Show()
    rowIndex = rowIndex + 1

    ClearRowsFrom(rowIndex)
    FitFrameHeight(rowIndex - 1)
end

ShowCategories = function()
    nav.rolesLoading = false
    nav.screen = "categories"
    HideConfirm()
    ShowBack(true)
    local verb = nav.mode == "swap" and "Replace at " or "Place at "
    SetFlavor(verb .. (nav.locationLabel or "slot"))
    LayoutCapacityTiles()

    local y = 0
    local rowIndex = 1
    for _, cat in ipairs(nav.categories) do
        local row = EnsureRow(rowIndex)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, y)
        row:SetPoint("TOPRIGHT", 0, y)
        y = y - ROW_H
        local bit = cat.bit
        BindRow(row, {
            ico = "=",
            slotText = cat.name,
            actText = "choose",
            actKind = "place",
            onClick = function()
                nav.categoryBit = bit
                nav.page = 0
                nav.roles = {}
                nav.roleGroups = {}
                nav.ungroupedRoles = {}
                nav.roleGroup = nil
                nav.rolesLoading = true
                RequestRolePage(0)
            end,
        })
        row:Show()
        rowIndex = rowIndex + 1
    end

    ClearRowsFrom(rowIndex)
    FitFrameHeight(rowIndex - 1)
end

local function BindRoleRow(role, rowIndex, y)
    local row = EnsureRow(rowIndex)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, y)
    row:SetPoint("TOPRIGHT", 0, y)

    local disabled = role.flag == "broke" or role.flag == "prereq"
    local actText = role.costLabel
    if role.flag == "broke" then
        actText = "insufficient funds"
    end

    local roleId = role.id
    BindRow(row, {
        disabled = disabled,
        empty = disabled,
        ico = disabled and "o" or "=",
        slotText = role.name,
        actText = actText,
        actKind = disabled and "disabled" or "place",
        onClick = function()
            -- Abandon any in-flight browse so late nav-roles cannot yank confirm.
            nav.rolesLoading = false
            nav.expectedRoleGroup = nil
            if nav.screen == "role-groups" then
                nav.roleGroup = nil
            end
            GuildHall.Send(string.format("quote:%s:%s:%d:%s",
                nav.mode, nav.anchorKey, roleId, tostring(GuildHallState.siteId)))
        end,
    })
    row:Show()
    return y - ROW_H
end

ShowRoleGroups = function()
    nav.screen = "role-groups"
    -- Leaving a named group (or ungrouped load) must not leave roleGroup set;
    -- confirm cancel uses it to choose ShowRoles vs ShowRoleGroups.
    nav.roleGroup = nil
    HideConfirm()
    ShowBack(true)
    local verb = nav.mode == "swap" and "Replace at " or "Place at "
    SetFlavor(verb .. (nav.locationLabel or "slot"))
    LayoutCapacityTiles()

    local y = 0
    local rowIndex = 1
    for _, groupName in ipairs(nav.roleGroups) do
        local row = EnsureRow(rowIndex)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, y)
        row:SetPoint("TOPRIGHT", 0, y)
        y = y - ROW_H
        local name = groupName
        BindRow(row, {
            ico = "=",
            slotText = name,
            actText = "choose",
            actKind = "place",
            onClick = function()
                -- roleGroup is set only when nav-roles lands and ShowRoles runs,
                -- so an intervening ungrouped quote cannot misroute confirm cancel.
                nav.page = 0
                nav.roles = {}
                nav.rolesLoading = true
                RequestRolePage(0, name)
            end,
        })
        row:Show()
        rowIndex = rowIndex + 1
    end
    for _, role in ipairs(nav.ungroupedRoles) do
        y = BindRoleRow(role, rowIndex, y)
        rowIndex = rowIndex + 1
    end

    ClearRowsFrom(rowIndex)
    FitFrameHeight(rowIndex - 1)
end

ShowRoles = function()
    nav.screen = "roles"
    HideConfirm()
    ShowBack(true)
    local verb = nav.mode == "swap" and "Replace with " or "Place "
    SetFlavor(verb .. "a role at " .. (nav.locationLabel or "slot"))
    LayoutCapacityTiles()

    local y = 0
    local rowIndex = 1
    for _, role in ipairs(nav.roles) do
        y = BindRoleRow(role, rowIndex, y)
        rowIndex = rowIndex + 1
    end

    ClearRowsFrom(rowIndex)
    FitFrameHeight(rowIndex - 1)
end

ShowConfirm = function()
    local q = nav.quote
    if not q then
        return
    end
    nav.screen = "confirm"
    ShowBack(true)
    SetFlavor("")
    LayoutCapacityTiles()
    ShowConfirmPanel(q)
end

GoBack = function()
    if nav.screen == "confirm" then
        if nav.mode == "remove" then
            ShowManage(nav.anchorKey)
        elseif nav.roleGroup and nav.roleGroup ~= "_" then
            ShowRoles()
        elseif #nav.roleGroups > 0 then
            ShowRoleGroups()
        else
            ShowRoles()
        end
        return
    end
    if nav.screen == "roles" then
        nav.rolesLoading = false
        nav.expectedRoleGroup = nil
        if #nav.roleGroups > 0 then
            nav.roleGroup = nil
            ShowRoleGroups()
        else
            ShowCategories()
        end
        return
    end
    if nav.screen == "role-groups" then
        nav.rolesLoading = false
        ShowCategories()
        return
    end
    if nav.screen == "categories" then
        if nav.mode == "swap" then
            ShowManage(nav.anchorKey)
        elseif nav.anchorGroup then
            ShowAnchorGroup(nav.anchorGroup)
        else
            ShowMain()
        end
        return
    end
    if nav.screen == "manage" then
        if nav.anchorGroup then
            ShowAnchorGroup(nav.anchorGroup)
        else
            ShowMain()
        end
        return
    end
    if nav.screen == "anchor-group" then
        nav.anchorGroup = nil
        ShowMain()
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
    uiFrame:SetFrameLevel(100)
    uiFrame:RegisterForDrag("LeftButton")
    uiFrame:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    uiFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    uiFrame:SetScript("OnHide", function()
        StopPulseHideGossip()
        -- If gossip was dismissed while the console was up, ensure panel state is clean
        -- so the next Escape can open GameMenuFrame.
        HideGossip()
        ResetConsoleNav()
    end)
    -- Escape closes this frame like Blizzard panels / other addons.
    -- Do not EnableKeyboard+OnKeyDown: that can swallow Escape after hide on 3.3.5.
    local specialName = uiFrame:GetName()
    local alreadySpecial = false
    for i = 1, #UISpecialFrames do
        if UISpecialFrames[i] == specialName then
            alreadySpecial = true
            break
        end
    end
    if not alreadySpecial then
        table.insert(UISpecialFrames, specialName)
    end
    uiFrame:Hide()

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

    uiBackBtn = CreateFrame("Button", nil, uiFrame)
    uiBackBtn:SetSize(60, 18)
    uiBackBtn:SetPoint("TOPRIGHT", -14, -(TITLE_H + 8))
    uiBackBtn.label = uiBackBtn:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    uiBackBtn.label:SetPoint("RIGHT", 0, 0)
    uiBackBtn.label:SetText("< Back")
    uiBackBtn.label:SetTextColor(0.85, 0.70, 0.30)
    uiBackBtn:SetScript("OnClick", GoBack)
    uiBackBtn:Hide()

    uiFlavor = uiFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    uiFlavor:SetPoint("TOPLEFT", PAD_X, -(TITLE_H + BODY_TOP))
    uiFlavor:SetWidth(FRAME_WIDTH - PAD_X * 2 - 70)
    uiFlavor:SetJustifyH("LEFT")
    uiFlavor:SetTextColor(0.72, 0.68, 0.60)
    uiFlavor:SetText("The hall is yours to shape. Which slot shall we tend to?")

    uiCapContainer = CreateFrame("Frame", nil, uiFrame)
    uiCapContainer:SetPoint("TOPLEFT", uiFlavor, "BOTTOMLEFT", 0, -12)
    uiCapContainer:SetSize(FRAME_WIDTH - PAD_X * 2, CAP_H)

    uiScroll = CreateFrame("ScrollFrame", "GuildHallConsoleScroll", uiFrame, "UIPanelScrollFrameTemplate")
    uiScroll:SetPoint("TOPLEFT", uiCapContainer, "BOTTOMLEFT", 0, -14)
    uiScroll:SetSize(FRAME_WIDTH - PAD_X * 2 - 22, LIST_VIEW_MAX)

    uiList = CreateFrame("Frame", "GuildHallConsoleScrollChild", uiScroll)
    uiList:SetSize(FRAME_WIDTH - PAD_X * 2 - 22, LIST_VIEW_MAX)
    uiScroll:SetScrollChild(uiList)

    local listTop = MakeHRule(uiFrame)
    listTop:SetPoint("BOTTOMLEFT", uiScroll, "TOPLEFT", 0, 1)
    listTop:SetPoint("BOTTOMRIGHT", uiScroll, "TOPRIGHT", 22, 1)

    uiConfirm = CreateFrame("Frame", nil, uiFrame)
    uiConfirm:SetPoint("TOPLEFT", uiCapContainer, "BOTTOMLEFT", 0, -14)
    uiConfirm:SetWidth(FRAME_WIDTH - PAD_X * 2)
    uiConfirm:Hide()

    uiConfirm.eyebrow = uiConfirm:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    uiConfirm.eyebrow:SetPoint("TOPLEFT", 0, 0)
    uiConfirm.eyebrow:SetTextColor(0.58, 0.54, 0.46)

    uiConfirm.title = uiConfirm:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    uiConfirm.title:SetPoint("TOPLEFT", uiConfirm.eyebrow, "BOTTOMLEFT", 0, -6)
    uiConfirm.title:SetWidth(FRAME_WIDTH - PAD_X * 2)
    uiConfirm.title:SetJustifyH("LEFT")

    uiConfirm.banner = CreateFrame("Frame", nil, uiConfirm)
    uiConfirm.banner:SetPoint("TOPLEFT", uiConfirm.title, "BOTTOMLEFT", 0, -8)
    uiConfirm.banner:SetWidth(FRAME_WIDTH - PAD_X * 2)
    uiConfirm.banner:SetHeight(32)
    uiConfirm.banner:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 8,
        edgeSize = 10,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    uiConfirm.banner.label = uiConfirm.banner:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    uiConfirm.banner.label:SetPoint("TOPLEFT", 8, -7)
    uiConfirm.banner.label:SetPoint("TOPRIGHT", -8, -7)
    uiConfirm.banner.label:SetJustifyH("LEFT")
    uiConfirm.banner:Hide()

    uiConfirm.lines = CreateFrame("Frame", nil, uiConfirm)
    uiConfirm.lines:SetPoint("TOPLEFT", uiConfirm.banner, "BOTTOMLEFT", 0, -10)
    uiConfirm.lines:SetWidth(FRAME_WIDTH - PAD_X * 2)
    uiConfirm.lines:SetHeight(40)

    uiConfirm.totalRule = MakeHRule(uiConfirm)
    uiConfirm.totalRule:SetPoint("TOPLEFT", uiConfirm.lines, "BOTTOMLEFT", 0, -6)
    uiConfirm.totalRule:SetPoint("TOPRIGHT", uiConfirm.lines, "BOTTOMRIGHT", 0, -6)

    uiConfirm.totalLabel = uiConfirm:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    uiConfirm.totalLabel:SetPoint("TOPLEFT", uiConfirm.totalRule, "BOTTOMLEFT", 0, -8)
    uiConfirm.totalAmount = uiConfirm:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    uiConfirm.totalAmount:SetPoint("TOPRIGHT", uiConfirm.totalRule, "BOTTOMRIGHT", 0, -8)

    uiConfirm.confirmBtn = CreateFrame("Button", nil, uiConfirm, "UIPanelButtonTemplate")
    uiConfirm.confirmBtn:SetSize(120, 22)
    uiConfirm.confirmBtn:SetPoint("TOPLEFT", uiConfirm.totalLabel, "BOTTOMLEFT", 0, -14)
    uiConfirm.confirmBtn:SetText("Confirm")
    uiConfirm.confirmBtn:SetScript("OnClick", function()
        local q = nav.quote
        if not q or not q.canConfirm or not GuildHallState.siteId then
            return
        end
        if q.mode == "place" then
            GuildHall.Send(string.format("place:%s:%d:%s", q.anchorKey, q.roleId, tostring(GuildHallState.siteId)))
        elseif q.mode == "swap" then
            GuildHall.Send(string.format("swap:%s:%d:%s", q.anchorKey, q.roleId, tostring(GuildHallState.siteId)))
        elseif q.mode == "remove" then
            GuildHall.Send(string.format("remove:%s:%s", q.anchorKey, tostring(GuildHallState.siteId)))
        end
    end)

    function GuildHallUI.OpenConsole(siteId)
        GuildHallState.siteId = siteId
        ResetConsoleNav()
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
        -- Never yank the officer off a browse/confirm screen for a background state push.
        if nav.screen == "main" then
            ShowMain()
        elseif nav.screen == "manage" and nav.anchorKey then
            -- Keep manage open; only refresh capacity chrome.
            LayoutCapacityTiles()
            local site = GuildHallState.siteName or "Guild Hall"
            uiTitle:SetText(site .. " - Hall Steward")
        else
            LayoutCapacityTiles()
            local site = GuildHallState.siteName or "Guild Hall"
            uiTitle:SetText(site .. " - Hall Steward")
        end
    end

    function GuildHallUI.OnNavCategories(payload)
        -- mode~anchor~location~bit:name;...
        local mode, anchor, location, catPayload = payload:match("^([^~]*)~([^~]*)~([^~]*)~?(.*)$")
        nav.mode = mode
        nav.anchorKey = anchor
        nav.locationLabel = location
        nav.categories = {}
        if catPayload and catPayload ~= "" then
            for part in string.gmatch(catPayload, "[^;]+") do
                local bit, name = part:match("^(%d+):(.*)$")
                if bit then
                    table.insert(nav.categories, { bit = tonumber(bit), name = name })
                end
            end
        end
        ShowCategories()
    end

    function GuildHallUI.OnNavRoleGroups(payload)
        -- mode~anchor~cat~GroupA;GroupB;...
        -- Ignore after Back / category abandon (rolesLoading cleared).
        if not nav.rolesLoading then
            return
        end

        local mode, anchor, cat, groupPayload =
            payload:match("^([^~]*)~([^~]*)~([^~]*)~?(.*)$")
        local catBit = tonumber(cat)
        if mode ~= nav.mode or anchor ~= nav.anchorKey or catBit ~= nav.categoryBit then
            return
        end

        nav.roleGroups = {}
        nav.ungroupedRoles = {}
        nav.roleGroup = nil
        if groupPayload and groupPayload ~= "" then
            for name in string.gmatch(groupPayload, "[^;]+") do
                if name ~= "" then
                    table.insert(nav.roleGroups, name)
                end
            end
        end

        ShowRoleGroups()
        -- Flat sibling ungrouped roles for this category.
        if nav.rolesLoading then
            RequestRolePage(0, "_")
        end
    end

    function GuildHallUI.OnNavRoles(payload)
        -- mode~anchor~cat~offset~more~groupFilter~id|name|cost|flag;...
        -- Drop stale pages from an abandoned / superseded browse-roles fetch.
        if not nav.rolesLoading then
            return
        end

        local mode, anchor, cat, offset, more, groupFilter, rolePayload =
            payload:match("^([^~]*)~([^~]*)~([^~]*)~([^~]*)~([^~]*)~([^~]*)~?(.*)$")
        local catBit = tonumber(cat)
        local startOffset = tonumber(offset) or 0
        if mode ~= nav.mode or anchor ~= nav.anchorKey or catBit ~= nav.categoryBit then
            return
        end

        -- Match echoed filter to the in-flight request (drops late "_" after a group pick).
        local expected = nav.expectedRoleGroup or ""
        local received = groupFilter or ""
        if expected ~= received then
            return
        end

        local loadingUngrouped = received == "_"
        local targetList = loadingUngrouped and nav.ungroupedRoles or nav.roles

        nav.page = startOffset
        nav.more = more == "1"

        if startOffset == 0 then
            if loadingUngrouped then
                nav.ungroupedRoles = {}
                targetList = nav.ungroupedRoles
            else
                nav.roles = {}
                targetList = nav.roles
            end
        end

        local added = 0
        if rolePayload and rolePayload ~= "" then
            for part in string.gmatch(rolePayload, "[^;]+") do
                local id, name, cost, flag = part:match("^([^|]*)|([^|]*)|([^|]*)|?(.*)$")
                if id then
                    table.insert(targetList, {
                        id = tonumber(id),
                        name = name,
                        costLabel = cost,
                        flag = flag ~= "" and flag or "ok",
                    })
                    added = added + 1
                end
            end
        end

        if nav.more and nav.rolesLoading then
            RequestRolePage(startOffset + added, received ~= "" and received or nil)
            return
        end

        nav.rolesLoading = false
        nav.more = false
        nav.page = 0
        if loadingUngrouped then
            -- Only refresh the group picker if the officer is still on it.
            if nav.screen == "role-groups" then
                ShowRoleGroups()
            end
        elseif nav.screen == "categories" or nav.screen == "role-groups" or nav.screen == "roles" then
            -- categories: flat category with no group step
            -- role-groups / roles: named group fetch completed
            nav.roleGroup = received ~= "" and received or nil
            ShowRoles()
        end
    end

    function GuildHallUI.OnQuote(payload)
        -- Compact: mode~anchor~roleId~title~banner~lines~charge~canConfirm
        local parts = {}
        if payload and payload ~= "" then
            for part in string.gmatch(payload .. "~", "([^~]*)~") do
                table.insert(parts, part)
            end
        end

        if #parts < 8 then
            if DEFAULT_CHAT_FRAME then
                DEFAULT_CHAT_FRAME:AddMessage(
                    "Guild Hall: confirm payload incomplete (" .. tostring(#parts) .. " fields).",
                    1.0, 0.3, 0.3)
            end
            return
        end

        local mode = parts[1]
        local anchor = parts[2]
        local roleId = parts[3]
        local title = parts[4]
        local bannerKind = parts[5]
        local lines = parts[6]
        local charge = parts[7]
        local canConfirm = parts[8]

        local parsedLines = {}
        if lines and lines ~= "" then
            for part in string.gmatch(lines, "[^;]+") do
                local label, amount = part:match("^([^|]*)|?(.*)$")
                if label then
                    table.insert(parsedLines, { label = label, amount = amount })
                end
            end
        end

        if not mode or mode == "" or not title or title == "" then
            if DEFAULT_CHAT_FRAME then
                DEFAULT_CHAT_FRAME:AddMessage("Guild Hall: confirm UI failed to parse.", 1.0, 0.3, 0.3)
            end
            return
        end

        nav.mode = mode
        nav.anchorKey = anchor
        nav.quote = {
            mode = mode,
            anchorKey = anchor,
            roleId = tonumber(roleId) or 0,
            title = title,
            bannerKind = bannerKind,
            lines = parsedLines,
            chargeLabel = charge,
            canConfirm = canConfirm == "1",
        }
        ShowConfirm()
    end

    local function ClearArrangeModeUi()
        nav.pendingArrange = nil
        GuildHallState.arrangeMode = false
        SetModeBadge(false)
        if nav.screen == "main" and uiFrame and uiFrame:IsShown() then
            ShowMain()
        end
    end

    function GuildHallUI.CloseConsole()
        -- Ownership teardown: hide without refreshing main (ClearArrangeModeUi would ShowMain).
        nav.pendingArrange = nil
        GuildHallState.Reset()
        SetModeBadge(false)
        if uiFrame and uiFrame:IsShown() then
            uiFrame:Hide()
        else
            ResetConsoleNav()
        end
    end

    function GuildHallUI.OnArrangeEnded()
        -- Server ended arrange (timeout, last wisp placed, gossip exit, etc.).
        ClearArrangeModeUi()
    end

    function GuildHallUI.OnActionResult(payload)
        if payload:match("^ok") then
            if nav.pendingArrange == "enter" then
                nav.pendingArrange = nil
                GuildHallState.arrangeMode = true
                SetModeBadge(true)
                if nav.screen == "main" and uiFrame and uiFrame:IsShown() then
                    ShowMain()
                end
                return
            end
            if nav.pendingArrange == "exit" then
                ClearArrangeModeUi()
                return
            end

            -- place/swap/remove confirms land here; other oks must not yank browse.
            if nav.screen == "confirm" then
                ShowMain()
            elseif nav.screen == "main" and uiFrame and uiFrame:IsShown() then
                ShowMain()
            end
            return
        end

        -- Browse failures must not leave auto-paging stuck waiting for nav-roles.
        nav.rolesLoading = false
        local arrangePending = nav.pendingArrange
        if arrangePending == "enter" then
            GuildHallState.arrangeMode = false
            SetModeBadge(false)
        end
        nav.pendingArrange = nil

        local err = payload:match("^error:(.*)$") or payload
        if DEFAULT_CHAT_FRAME then
            DEFAULT_CHAT_FRAME:AddMessage("Guild Hall: " .. err, 1.0, 0.3, 0.3)
        end
        if arrangePending and nav.screen == "main" and uiFrame and uiFrame:IsShown() then
            ShowMain()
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
    -- arrangeMode / badge clear on action-result:ok (see OnActionResult).
    GuildHall.Send("exit-arrange")
end

function GuildHall.SendIntent(kind, payload)
    GuildHall.Send(kind .. ":" .. (payload or ""))
end

function GuildHall.TryOpenButlerConsole()
    -- Only react when the server already targeted this butler interaction.
    -- Never hide gossip or send request-open for brokers / random NPCs.
    if not GuildHall.capable or not GuildHall.pendingSiteId then
        return
    end

    local siteId = GuildHall.pendingSiteId
    GuildHall.pendingSiteId = nil
    PulseHideGossip()
    OpenConsoleSite(siteId)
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
            -- Open immediately from the addon message; GOSSIP_SHOW only assists
            -- when the whisper arrives first and gossip is still on screen.
            PulseHideGossip()
            OpenConsoleSite(siteId)
            GuildHall.pendingSiteId = nil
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
    if cmd == "nav-categories" then
        if GuildHallUI.OnNavCategories then
            GuildHallUI.OnNavCategories(rest)
        end
        return
    end
    if cmd == "nav-role-groups" then
        if GuildHallUI.OnNavRoleGroups then
            GuildHallUI.OnNavRoleGroups(rest)
        end
        return
    end
    if cmd == "nav-roles" then
        if GuildHallUI.OnNavRoles then
            GuildHallUI.OnNavRoles(rest)
        end
        return
    end
    if cmd == "quote" then
        if GuildHallUI.OnQuote then
            GuildHallUI.OnQuote(rest)
        end
        return
    end
    if cmd == "action-result" then
        if GuildHallUI.OnActionResult then
            GuildHallUI.OnActionResult(rest)
        elseif DEFAULT_CHAT_FRAME and rest and rest:match("^error:") then
            DEFAULT_CHAT_FRAME:AddMessage("Guild Hall: " .. rest, 1.0, 0.3, 0.3)
        end
        return
    end
    if cmd == "arrange-end" then
        if GuildHallUI.OnArrangeEnded then
            GuildHallUI.OnArrangeEnded()
        else
            GuildHallState.arrangeMode = false
        end
        return
    end
    if cmd == "close-console" then
        if GuildHallUI.CloseConsole then
            GuildHallUI.CloseConsole()
        elseif uiFrame then
            uiFrame:Hide()
            GuildHallState.Reset()
            GuildHallState.arrangeMode = false
        end
        return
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
        "GuildHall loaded=%s ready=%s capable=%s screen=%s frame=%s shown=%s",
        tostring(GuildHall.LOADED),
        tostring(GuildHall.consoleReady),
        tostring(GuildHall.capable),
        tostring(nav.screen),
        tostring(uiFrame),
        tostring(uiFrame and uiFrame:IsShown())
    ))
end

if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100Guild Hall|r v1.0.19 loaded.", 1.0, 1.0, 1.0)
end
