# ShikiHub

UI minimalis untuk script Roblox Tower Defense (Delta/Mobile friendly)

## 🎯 Fitur

- **UI Modern**: Design charcoal gelap dengan aksen putih/abu, sudut membulat, animasi halus
- **Mobile Optimized**: Responsive, draggable, dapat diminimize
- **Easy to Use**: Library standalone yang mudah diintegrasikan
- **Lengkap**: Toggle, Input, Dropdown, Button, Log, Tab system, Notify

## 📦 Struktur Project

```
ShikiHub-Project/
├── ShikiUI.lua              # Library standalone (pakai di script lain)
├── examples/
│   ├── NBTD2.lua           # ShikiHub untuk Noob Tower Defense 2
│   └── FNTD_Legacy.lua     # FNTD Legacy dengan ShikiUI
└── README.md
```

## 🚀 Quick Start

### Pakai Library Standalone

```lua
-- Load library
local ShikiUI = loadstring(game:HttpGet("https://raw.githubusercontent.com/YOUR_USERNAME/ShikiHub/main/ShikiUI.lua"))()

-- Buat window
local gui = Instance.new("ScreenGui")
gui.Parent = game:GetService("CoreGui")

local Win = ShikiUI.new({
    Gui = gui,
    Title = "My Script",
    Subtitle = "v1.0",
})

-- Tambah tab & elements
local Tab = Win:AddTab("Main", 1)

Tab:AddToggle({ 
    Name = "Auto Farm", 
    Default = false,
    Callback = function(value) 
        print("Auto Farm:", value) 
    end 
})

Tab:AddButton({ 
    Text = "Execute", 
    Style = "primary",
    Callback = function() 
        print("Button clicked!") 
    end 
})

Win:Select("Main")
```

### Load Script Lengkap

**Noob Tower Defense 2:**
```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/YOUR_USERNAME/ShikiHub/main/examples/NBTD2.lua"))()
```

**FNTD Legacy:**
```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/YOUR_USERNAME/ShikiHub/main/examples/FNTD_Legacy.lua"))()
```

## 📚 API Documentation

### Window

```lua
local Win = ShikiUI.new({
    Gui = screenGui,           -- ScreenGui instance (required)
    Title = "Title",           -- Window title
    Subtitle = "Subtitle",     -- Window subtitle
    Logo = "rbxassetid://...", -- Logo image (optional)
    Width = 560,               -- Window width (default: 560)
    Height = 340,              -- Window height (default: 340)
    OnClose = function() end,  -- Close callback (optional)
})

Win:Select("TabName")          -- Switch to tab
Win:SetTitle("New Title")      -- Update title
Win:SetSubtitle("New Sub")     -- Update subtitle
Win:Hide()                     -- Hide window (show mini button)
Win:Show()                     -- Show window
Win:Notify({                   -- Show notification
    Title = "Success",
    Content = "Task completed!",
    Duration = 3,              -- Seconds (default: 3)
})
Win:Destroy()                  -- Destroy UI
```

### Tab

```lua
local Tab = Win:AddTab("TabName", 1)  -- name, order

Tab:AddSection("Section Title")

local toggle = Tab:AddToggle({
    Name = "Toggle Name",
    Description = "Optional description",  -- (optional)
    Default = false,
    Callback = function(value) end,
})
-- toggle.Set(value, silent)
-- toggle.Get()

local input = Tab:AddInput({
    Name = "Input Name",
    Description = "Optional description",  -- (optional)
    Default = "default value",
    Numeric = false,                       -- true = numbers only
    Integer = false,                       -- true = round to integer
    Min = 0,                              -- (optional, for Numeric)
    Max = 100,                            -- (optional, for Numeric)
    Width = 124,                          -- Input width (default: 124)
    Placeholder = "Enter text...",        -- (optional)
    Callback = function(value) end,
})
-- input.Set(value, silent)
-- input.Get()
-- input.Box (TextBox instance)

local dropdown = Tab:AddDropdown({
    Name = "Dropdown",
    Description = "Optional description",  -- (optional)
    Options = { "Option1", "Option2", "Option3" },
    Default = "Option1",
    Format = function(v) return v end,    -- (optional) format display
    Callback = function(value) end,
})
-- dropdown.Set(value, silent)
-- dropdown.Get()

Tab:AddButton({
    Text = "Button Text",
    Style = "primary",  -- nil | "primary" (white) | "danger" (red)
    Callback = function() end,
})

Tab:AddButtons({
    { Text = "Button 1", Style = "primary", Callback = function() end },
    { Text = "Button 2", Style = "danger", Callback = function() end },
})

Tab:AddParagraph({
    Title = "Title",
    Content = "Long text content...",
})

Tab:AddInfo({
    Name = "Label",
    Value = function() return "Dynamic Value" end,  -- Auto-updated every 0.5s
})

local log = Tab:AddLog({
    Height = 140,  -- Log height (default: 140)
    Max = 60,      -- Max lines (default: 60)
})
log.Add("Log message", Color3.new(1, 1, 1))  -- text, color (optional)
log.Clear()

Tab:AddImage({
    Image = "rbxassetid://...",
    Height = 150,              -- (optional)
    Aspect = 1.28,            -- width/height ratio (optional)
    Caption = "Image caption", -- (optional)
})

local textBox = Tab:AddTextBox({
    Placeholder = "Enter text...",
    Default = "",
})
-- textBox.Text

local frame = Tab:AddFrame(80)  -- height
-- frame is ScrollingFrame, add custom elements inside
```

## 🎮 Game Support

### Noob Tower Defense 2 (NBTD2)
- Record/Play macro (Place, Upgrade, Sell, Target)
- Auto Start, Auto Replay, Auto Speed
- Auto Vote difficulty
- Sell All @ Wave
- Auto Summon, Auto Skip
- Auto Ability
- Auto Crate opener

### FNTD Legacy
- Record/Play macro (Place, Upgrade, Sell, Target)
- Auto Vote Speed, Auto Play Again
- Auto Sell All @ Wave
- Auto Enchant dengan target selection
- Auto Claim playtime & quest rewards
- Anti AFK
- Anchor-based positioning

## 🛠️ Development

### Struktur ShikiUI Library

- **Theme**: Color palette (Window, Panel, Card, Accent, etc)
- **Font**: Gotham family (Regular, Medium, Bold)
- **Animations**: TweenService (Fast: 0.16s, Slow: 0.3s)
- **Components**: Window, Tab, Toggle, Input, Dropdown, Button, Log, etc
- **Utilities**: Drag, Search, Auto-refresh, Notifications

### Extend ShikiUI

Tambah komponen baru:

```lua
function Tab:AddCustomElement(options)
    local card = self:_card(height, searchKey)
    -- Build your element
    return elementObject
end
```

## 📝 Notes

- **Executor**: Butuh executor dengan support `writefile`, `readfile`, `hookmetamethod` (untuk record)
- **Mobile**: UI dioptimalkan untuk layar kecil dengan draggable interface
- **Delta**: Ditest di Delta executor (Android)

## 📄 License

Free to use & modify. Credit appreciated but not required.

## 🔗 Links

- **GitHub**: [YOUR_USERNAME/ShikiHub](https://github.com/YOUR_USERNAME/ShikiHub)
- **Discord**: (optional)

---

Made with ❤️ for Roblox Tower Defense community
