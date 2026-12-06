-- Spawnmenu weapon tabs for the SandSwep packs, in the attachment menu's look: every weapons category whose
-- spawnable guns are all SandSweps gets a panel of its own (a search bar, a section per SubCategory, a
-- tile per gun). Click gives the gun, middle click spawns it, right click has the usual options.

local cvEnable = CreateClientConVar("cl_sandswep_spawnmenu", "1", true, false, "SandSwep weapon tabs in the spawnmenu (spawnmenu_reload to apply)", 0, 1)

local ICON_DIR = "sandswep/hud/weapons/icon/"
local TILE_W, TILE_H, GAP = 168, 100, 4
local HEAD_H, BAR_H = 34, 26

surface.CreateFont("SandSpawn_Head", { font = "Roboto Condensed", size = 24, weight = 800 })
surface.CreateFont("SandSpawn_Item", { font = "Roboto", size = 14, weight = 500 })
surface.CreateFont("SandSpawn_Small", { font = "Roboto", size = 13, weight = 500 })

local icons = {}

local function IconFor(class)
    local mat = icons[class]
    if mat ~= nil then return mat or nil end

    if file.Exists("materials/" .. ICON_DIR .. class .. ".vmt", "GAME") then
        mat = Material(ICON_DIR .. class)
    else
        local entry = list.Get("Weapon")[class]
        mat = Material(entry and entry.IconOverride or ("entities/" .. class .. ".png"), "smooth")
        if mat:IsError() then mat = false end
    end

    icons[class] = mat
    return mat or nil
end

local function Style() return SandSwep.AttInternal end

local function OpenTileMenu(class)
    local menu = DermaMenu()

    menu:AddOption("#spawnmenu.menu.copy", function() SetClipboardText(class) end):SetIcon("icon16/page_copy.png")
    menu:AddOption("#spawnmenu.menu.spawn_with_toolgun", function()
        RunConsoleCommand("gmod_tool", "creator")
        RunConsoleCommand("creator_type", "3")
        RunConsoleCommand("creator_name", class)
    end):SetIcon("icon16/brick_add.png")

    local npcGun = menu:AddOption("#spawnmenu.menu.use_as_npc_gun", function() RunConsoleCommand("gmod_npcweapon", class) end)
    npcGun:SetIcon(GetConVarString("gmod_npcweapon") == class and "icon16/monkey_tick.png" or "icon16/monkey.png")

    menu:Open()
end

local function AddTile(layout, class, swep)
    local S = Style()
    local name = string.upper(swep.PrintName or class)

    local tile = layout:Add("DButton")
    tile:SetText("")
    tile:SetSize(TILE_W, TILE_H)
    tile:SetTooltip(swep.PrintName or class)
    tile.SearchText = string.lower((swep.PrintName or "") .. " " .. class)
    tile.Paint = function(self, w, h)
        local hovered = self:IsHovered()
        surface.SetDrawColor(hovered and S.COL_ROW_HI or S.COL_ROW)
        surface.DrawRect(0, 0, w, h)

        local mat = IconFor(class)
        if mat then
            local size = math.min(w - 8, h - 22)
            surface.SetMaterial(mat)
            surface.SetDrawColor(255, 255, 255, 255)
            surface.DrawTexturedRect((w - size) / 2, 2, size, size)
        end

        local label = S.Truncate(name, "SandSpawn_Item", 2, w - 14)
        S.DrawSpaced(label, "SandSpawn_Item", 8, h - 19, hovered and S.COL_TEXT or S.COL_DIM, 2)

        if hovered then
            surface.SetDrawColor(S.COL_RED.r, S.COL_RED.g, S.COL_RED.b, S.COL_RED.a)
            surface.DrawRect(0, 0, 3, h)
        end
    end
    tile.DoClick = function()
        RunConsoleCommand("gm_giveswep", class)
        surface.PlaySound("ui/buttonclickrelease.wav")
    end
    tile.DoMiddleClick = function()
        RunConsoleCommand("gm_spawnswep", class)
        surface.PlaySound("ui/buttonclickrelease.wav")
    end
    tile.DoRightClick = function() OpenTileMenu(class) end

    return tile
end

local function AddSection(scroll, title, classes)
    local S = Style()
    local section = scroll:Add("DPanel")
    section:Dock(TOP)
    section:DockMargin(0, 0, 0, 10)
    section:SetPaintBackground(false)

    local head = section:Add("DPanel")
    head:Dock(TOP)
    head:SetTall(HEAD_H)
    head.Paint = function(self, w, h)
        local text = string.upper(title)
        S.DrawSpaced(text, "SandSpawn_Head", 2, 2, S.COL_TEXT, 1)
        S.DrawSpaced(section.Count .. "", "SandSpawn_Small", w - 4, 10, S.COL_DIM, 2, true)

        surface.SetDrawColor(S.COL_LINE.r, S.COL_LINE.g, S.COL_LINE.b, 60)
        surface.DrawRect(0, h - 4, w, 1)
    end

    local layout = section:Add("DIconLayout")
    layout:Dock(TOP)
    layout:SetSpaceX(GAP)
    layout:SetSpaceY(GAP)

    section.Tiles = {}
    for _, class in ipairs(classes) do
        section.Tiles[#section.Tiles + 1] = AddTile(layout, class, weapons.GetStored(class))
    end
    section.Count = #section.Tiles
    section.Layout = layout

    section.PerformLayout = function(self)
        layout:SizeToChildren(false, true)
        self:SizeToChildren(false, true)
    end

    return section
end

local function AddSearchBar(root, onChange)
    local S = Style()
    local bar = root:Add("DPanel")
    bar:Dock(TOP)
    bar:SetTall(BAR_H)
    bar:DockMargin(0, 0, 0, 8)
    bar:SetPaintBackground(false)

    local entry = bar:Add("DTextEntry")
    entry:Dock(FILL)
    entry:SetFont("SandSpawn_Item")
    entry:SetUpdateOnType(true)
    entry:SetPlaceholderText("Search")
    entry.Paint = function(self, w, h)
        surface.SetDrawColor(S.COL_ROW)
        surface.DrawRect(0, 0, w, h)
        if self:HasFocus() then
            surface.SetDrawColor(S.COL_RED.r, S.COL_RED.g, S.COL_RED.b, S.COL_RED.a)
            surface.DrawRect(0, h - 2, w, 2)
        end
        self:DrawTextEntryText(S.COL_TEXT, S.COL_RED, S.COL_TEXT)
        if self:GetText() == "" and not self:HasFocus() then
            S.DrawSpaced("SEARCH", "SandSpawn_Item", 6, (h - draw.GetFontHeight("SandSpawn_Item")) / 2, S.COL_DIM, 2)
        end
    end
    entry.OnValueChange = function(_, text) onChange(string.lower(string.Trim(text))) end

    return bar
end

local function BuildPanel(content, category, classes)
    local root = content:Add("DPanel")
    root:SetPaintBackground(false)
    root:DockPadding(8, 8, 8, 8)
    root:Hide()

    local subcats, order = {}, {}
    for _, class in ipairs(classes) do
        local sub = weapons.GetStored(class).SubCategory or "Other"
        if not subcats[sub] then
            subcats[sub] = {}
            order[#order + 1] = sub
        end
        table.insert(subcats[sub], class)
    end
    table.sort(order)

    local scroll
    local sections = {}
    AddSearchBar(root, function(query)
        for _, section in ipairs(sections) do
            local shown = 0
            for _, tile in ipairs(section.Tiles) do
                local match = query == "" or string.find(tile.SearchText, query, 1, true) ~= nil
                tile:SetVisible(match)
                if match then shown = shown + 1 end
            end
            section.Count = shown
            section:SetVisible(shown > 0)
            section.Layout:Layout()
            section:InvalidateLayout()
        end
        scroll:InvalidateLayout()
    end)

    scroll = root:Add("DScrollPanel")
    scroll:Dock(FILL)

    for _, sub in ipairs(order) do
        local list = subcats[sub]
        table.sort(list, function(a, b)
            return (weapons.GetStored(a).PrintName or a) < (weapons.GetStored(b).PrintName or b)
        end)
        sections[#sections + 1] = AddSection(scroll, sub, list)
    end

    return root
end

local function SandCategories()
    local byCat, allSand = {}, {}
    for class, data in pairs(list.Get("Weapon")) do
        if data.Spawnable then
            local cat = data.Category or "Other"
            byCat[cat] = byCat[cat] or {}
            table.insert(byCat[cat], class)
            allSand[cat] = allSand[cat] ~= false and weapons.IsBasedOn(class, "weapon_sand_base")
        end
    end

    for cat in pairs(byCat) do
        if not allSand[cat] then byCat[cat] = nil end
    end

    return byCat
end

hook.Add("PopulateWeapons", "SandSwep_SpawnTabs", function(content, tree)
    if not cvEnable:GetBool() then return end

    -- after the sandbox has made its own category nodes
    timer.Simple(0, function()
        if not IsValid(tree) or not SandSwep.AttInternal then return end

        local cats = SandCategories()
        for _, node in ipairs(tree:Root():GetChildNodes()) do
            local classes = cats[node:GetText()]
            if classes then
                node.DoClick = function(self)
                    if not IsValid(self.SandPanel) then self.SandPanel = BuildPanel(content, self:GetText(), classes) end
                    content:SwitchPanel(self.SandPanel)
                end
            end
        end
    end)
end)
