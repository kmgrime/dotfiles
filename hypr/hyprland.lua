-- Hyprland 0.57+ Lua configuration
-- Portable across Arch Linux and Fedora (with matching Hyprland 0.57+ & Quickshell 0.3+)

------------------
---- MONITORS ----
------------------

hl.monitor({
    output   = "eDP-1",
    mode     = "preferred",
    position = "auto",
    scale    = 1.25,
})

hl.monitor({
    output    = "DP-2",
    mode      = "2560x1440@300",
    position  = "0x560",
    scale     = 1,
})

hl.monitor({
    output    = "DP-4",
    mode      = "preferred",
    position  = "-1440x0",
    scale     = 1,
    transform = 3,
})

hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

---------------------
---- MY PROGRAMS ----
---------------------

local terminal = "ghostty"
local menu     = "qs ipc call launcher toggle"

-------------------
---- AUTOSTART ----
-------------------

hl.on("hyprland.start", function()
    hl.exec_cmd("sh -c 'dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE DISPLAY && systemctl --user start hyprland-session.target hyprpolkitagent.service'")
    hl.exec_cmd("qs")
    hl.exec_cmd("hyprpaper")
    hl.exec_cmd("hypridle")
end)

hl.on("hyprland.shutdown", function()
    hl.exec_cmd("systemctl --user stop hyprland-session.target")
end)

-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

-----------------------
---- LOOK AND FEEL ----
-----------------------

-- Rose Pine Main palette
-- base: #191724, surface: #1f1d2e, overlay: #26233a, rose: #ebbcba, iris: #c4a7e7
hl.config({
    general = {
        gaps_in     = 0,
        gaps_out    = 0,
        border_size = 2,

        col = {
            active_border   = { colors = { "rgba(ebbcbaee)", "rgba(c4a7e7ee)" }, angle = 45 },
            inactive_border = "rgba(26233aaa)",
        },

        resize_on_border = false,
        allow_tearing    = false,
        layout           = "dwindle",
    },

    decoration = {
        rounding       = 10,
        rounding_power = 2,

        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        shadow = {
            enabled      = false,
            range        = 4,
            render_power = 3,
            color        = "rgba(191724ee)",
        },

        blur = {
            enabled  = false,
            size     = 3,
            passes   = 1,
            vibrancy = 0.1696,
        },
    },

    animations = {
        enabled = true,
    },
})

-- Default curves & springs
hl.curve("easeOutQuint",   { type = "bezier", points = { { 0.23, 1 },    { 0.32, 1 } } })
hl.curve("easeInOutCubic", { type = "bezier", points = { { 0.65, 0.05 }, { 0.36, 1 } } })
hl.curve("linear",         { type = "bezier", points = { { 0, 0 },       { 1, 1 } } })
hl.curve("almostLinear",   { type = "bezier", points = { { 0.5, 0.5 },   { 0.75, 1 } } })
hl.curve("quick",          { type = "bezier", points = { { 0.15, 0 },    { 0.1, 1 } } })
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 238.1191, damping = 24.21279333 })

-- Default animations, with sideways sliding workspaces
hl.animation({ leaf = "global",        enabled = true, speed = 10,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true, speed = 5.39, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true, speed = 4.79, spring = "easy" })
hl.animation({ leaf = "windowsIn",     enabled = true, speed = 4.1,  spring = "easy",         style = "popin 87%" })
hl.animation({ leaf = "windowsOut",    enabled = true, speed = 1.49, bezier = "linear",       style = "popin 87%" })
hl.animation({ leaf = "fadeIn",        enabled = true, speed = 1.73, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut",       enabled = true, speed = 1.46, bezier = "almostLinear" })
hl.animation({ leaf = "fade",          enabled = true, speed = 3.03, bezier = "quick" })
hl.animation({ leaf = "layers",        enabled = true, speed = 3.81, bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",      enabled = true, speed = 4,    bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true, speed = 1.5,  bezier = "linear",       style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true, speed = 1.79, bezier = "almostLinear" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.39, bezier = "almostLinear" })
hl.animation({ leaf = "workspaces",    enabled = true, speed = 4,    bezier = "easeOutQuint", style = "slide" })
hl.animation({ leaf = "workspacesIn",  enabled = true, speed = 4,    bezier = "easeOutQuint", style = "slide" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 4,    bezier = "easeOutQuint", style = "slide" })
hl.animation({ leaf = "zoomFactor",    enabled = true, speed = 7,    bezier = "quick" })

hl.config({
    dwindle = {
        preserve_split = true,
    },

    master = {
        new_status = "master",
    },

    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo   = true,
    },

    layers = {
        allow_new_top_layers_over_existing_fullscreen = true,
    },

    xwayland = {
        force_zero_scaling = true,
    },
})

---------------
---- INPUT ----
---------------

hl.config({
    input = {
        kb_layout      = "no",
        kb_variant     = "",
        kb_model       = "",
        kb_options     = "",
        kb_rules       = "",
        follow_mouse   = 1,
        sensitivity    = 0,
        natural_scroll = true,

        touchpad = {
            natural_scroll = true,
        },
    },
})

---------------------
---- KEYBINDINGS ----
---------------------

local mainMod = "SUPER"

hl.bind(mainMod .. " + Return", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + Q",      hl.dsp.window.close())
hl.bind(mainMod .. " + M",     hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))
hl.bind(mainMod .. " + V",     hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + space", hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. " + P",     hl.dsp.window.pseudo())
hl.bind(mainMod .. " + J",     hl.dsp.layout("togglesplit"))
hl.bind(mainMod .. " + L",     hl.dsp.exec_cmd("qs -n -p \"$HOME/.config/quickshell-lock\""))

-- Move focus with mainMod + arrow keys
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

-- Switch workspaces with mainMod + [0-9]
-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
    local key = i % 10
    hl.bind(mainMod .. " + " .. key,         hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- Special workspace (scratchpad)
hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + ALT + S",   hl.dsp.window.move({ workspace = "special:magic" }))

-- Screenshot (region -> clipboard + ~/Pictures/Screenshots)
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.exec_cmd("$HOME/.config/hypr/screenshot.sh"))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Multimedia & brightness keys
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("sh -c 'qs ipc call osd brightness \"$(brightnessctl -m -e4 -n2 set 5%+ | cut -d, -f4 | tr -d %)\"'"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("sh -c 'qs ipc call osd brightness \"$(brightnessctl -m -e4 -n2 set 5%- | cut -d, -f4 | tr -d %)\"'"), { locked = true, repeating = true })
hl.bind("XF86KbdBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -d '*::kbd_backlight' set 1+"), { locked = true, repeating = true })
hl.bind("XF86KbdBrightnessDown", hl.dsp.exec_cmd("brightnessctl -d '*::kbd_backlight' set 1-"), { locked = true, repeating = true })
hl.bind("XF86Display",           hl.dsp.exec_cmd("qs ipc call osd display"), { locked = true })

hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true })

--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- Keep numbered workspaces on the primary monitor only.
for i = 1, 10 do
    hl.workspace_rule({ workspace = tostring(i), monitor = "DP-2" })
end

-- Give the secondary monitor a single persistent placeholder workspace.
hl.workspace_rule({
    workspace  = "name:secondary",
    monitor    = "DP-4",
    default    = true,
    persistent = true,
})

hl.window_rule({
    name           = "suppress-maximize-events",
    match          = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    name = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})

hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },
    move  = "20 monitor_h-120",
    float = true,
})

hl.window_rule({
    name  = "float-lutris",
    match = { class = "^(net\\.lutris\\.Lutris|lutris)$" },
    float = true,
})

hl.window_rule({
    name  = "float-battlenet",
    match = { class = "^[Bb]attle\\.net\\.exe$" },
    float = true,
})

hl.window_rule({
    name       = "wow-fullscreen",
    match      = { class = "^[Ww]ow\\.exe$" },
    fullscreen = true,
})

-- Hide Battle.net while a WoW client is running, then restore it when WoW closes.
-- Hyprland has no minimize action for Wayland windows, so use a hidden special workspace.
local battlenet_restore_workspace = nil

local function is_wow_window(win)
    return win and (win.class or ""):lower() == "wow.exe"
end

local function get_battlenet_windows()
    local found = {}
    for _, win in ipairs(hl.get_windows()) do
        if (win.class or ""):lower() == "battle.net.exe" then
            found[#found + 1] = win
        end
    end
    return found
end

local function any_wow_running(except_address)
    for _, win in ipairs(hl.get_windows()) do
        if is_wow_window(win) and win.address ~= except_address then
            return true
        end
    end
    return false
end

local function hide_battlenet()
    for _, win in ipairs(get_battlenet_windows()) do
        local ws = win.workspace
        local wsname = ws and ws.name or nil
        if wsname and not wsname:match("^special:") then
            battlenet_restore_workspace = wsname
        end
        if wsname ~= "special:battlenet" then
            hl.dispatch(hl.dsp.window.move({
                window    = win,
                workspace = "special:battlenet",
                follow    = false,
            }))
        end
    end
end

local function restore_battlenet(closed_address)
    if any_wow_running(closed_address) then
        return
    end
    local target = battlenet_restore_workspace or "3"
    for _, win in ipairs(get_battlenet_windows()) do
        local ws = win.workspace
        if ws and ws.name == "special:battlenet" then
            hl.dispatch(hl.dsp.window.move({
                window    = win,
                workspace = target,
                follow    = false,
            }))
        end
    end
    battlenet_restore_workspace = nil
end

hl.on("window.open", function(win)
    if is_wow_window(win) then
        hide_battlenet()
    end
end)

hl.on("window.class", function(win)
    if is_wow_window(win) then
        hide_battlenet()
    end
end)

hl.on("window.close", function(win)
    if is_wow_window(win) then
        restore_battlenet(win.address)
    end
end)

-- Disable fade animation on slurp selection overlay so grim never captures a fading tint
hl.layer_rule({
    name    = "slurp-no-anim",
    match   = { namespace = "^selection$" },
    no_anim = true,
})
