local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Dispatcher = require("dispatcher")
local FileManager = require("apps/filemanager/filemanager")
local Font = require("ui/font")
local UIManager = require("ui/uimanager")
local InputDialog = require("ui/widget/inputdialog")
local PathChooser = require("ui/widget/pathchooser")
local FileChooser = require("ui/widget/filechooser")
local SortWidget = require("ui/widget/sortwidget")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local Screen = require("device").screen
local _ = require("gettext")
local T = require("ffi/util").template

local _plugin_dir = (debug.getinfo(1, "S").source or ""):match("^@?(.+)/[^/]+$") or "."
local ok_meta, meta = pcall(dofile, _plugin_dir .. "/_meta.lua")
local VERSION = (ok_meta and type(meta) == "table" and meta.version) or require("_meta").version

local SettingsManager = {}

local function groupMenuItems(items)
    local nested, actions, checkboxes = {}, {}, {}
    for __, item in ipairs(items) do
        if item.sub_item_table or item.sub_item_table_func then
            table.insert(nested, item)
        elseif item.checked_func then
            table.insert(checkboxes, item)
        else
            table.insert(actions, item)
        end
    end
    for __, item in ipairs(actions) do
        table.insert(nested, item)
    end
    for __, item in ipairs(checkboxes) do
        table.insert(nested, item)
    end
    return nested
end

local function groupFeatureMenuItems(items)
    local master_toggle = table.remove(items, 1)
    local grouped = groupMenuItems(items)
    table.insert(grouped, 1, master_toggle)
    return grouped
end

local function groupFeatureMenuItemsWithTrailingItem(items)
    local trailing_item = table.remove(items)
    local grouped = groupFeatureMenuItems(items)
    table.insert(grouped, trailing_item)
    return grouped
end

local function deepFill(dst, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then
                dst[k] = {}
            end
            deepFill(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local function checkboxItem(self, tree, key, text, plugin, enabled_func)
    return {
        text = _(text),
        checked_func = function()
            return tree[key] == true
        end,
        enabled_func = enabled_func,
        callback = function()
            tree[key] = tree[key] ~= true
            self:save()
            if plugin then
                plugin:refresh()
            end
        end,
    }
end

local function choiceItem(self, tree, key, text, choices, plugin, enabled_func)
    local items = {}
    for __, choice in ipairs(choices) do
        local value = choice.value
        local label = choice.label
        table.insert(items, {
            text = _(label),
            checked_func = function()
                return tree[key] == value
            end,
            callback = function()
                tree[key] = value
                self:save()
                if plugin then
                    plugin:refresh()
                end
            end,
        })
    end
    return {
        text = _(text),
        enabled_func = enabled_func,
        sub_item_table = items,
    }
end

local function numberItem(self, tree, key, text, plugin, opts)
    opts = opts or {}
    local min = opts.min or 0
    local max = opts.max or 100
    return {
        text = _(text),
        keep_menu_open = true,
        enabled_func = opts.enabled_func,
        callback = function(touchmenu)
            local dlg
            dlg = InputDialog:new {
                title = _(text),
                input = tostring(tree[key]),
                hint = opts.hint or _("Enter a number"),
                buttons = {
                    {
                        {
                            text = _("Cancel"),
                            callback = function()
                                UIManager:close(dlg)
                            end,
                        },
                        {
                            text = _("Set"),
                            is_enter_default = true,
                            callback = function()
                                local val = tonumber(dlg:getInputText())
                                if val and val >= min and val <= max then
                                    tree[key] = val
                                    self:save()
                                    UIManager:close(dlg)
                                    if touchmenu then
                                        touchmenu:updateItems()
                                    end
                                    if plugin then
                                        plugin:refresh()
                                    end
                                end
                            end,
                        },
                    },
                },
            }
            UIManager:show(dlg)
            dlg:onShowKeyboard()
        end,
    }
end

local function iconNameItem(self, tree, key, text, plugin)
    return {
        text_func = function()
            if tree[key] ~= "" then
                return T(_("%1: %2"), _(text), tree[key])
            end
            return _(text)
        end,
        callback = function(touchmenu)
            local dialog
            dialog = InputDialog:new {
                title = _(text),
                input = tree[key],
                hint = T(
                    _("Place %1.svg or %1.png in %2, then enter %1 with or without the extension."),
                    "my_icon",
                    DataStorage:getDataDir() .. "/icons"
                ),
                buttons = {
                    {
                        {
                            text = _("Cancel"),
                            callback = function()
                                UIManager:close(dialog)
                            end,
                        },
                        {
                            text = _("Set"),
                            is_enter_default = true,
                            callback = function()
                                tree[key] = dialog:getInputText() or ""
                                self:save()
                                UIManager:close(dialog)
                                if touchmenu then
                                    touchmenu:updateItems()
                                end
                                if plugin then
                                    plugin:refresh()
                                end
                            end,
                        },
                    },
                },
            }
            UIManager:show(dialog)
            dialog:onShowKeyboard()
        end,
    }
end

local function colorItem(self, tree, key, text, plugin, opts)
    opts = opts or {}
    return {
        text = _(text),
        keep_menu_open = true,
        enabled_func = opts.enabled_func,
        callback = function(touchmenu)
            local dlg
            dlg = InputDialog:new {
                title = _(text),
                input = tree[key] or "#000000",
                hint = _("Color as #RRGGBB, e.g. #4CAF50"),
                buttons = {
                    {
                        {
                            text = _("Cancel"),
                            callback = function()
                                UIManager:close(dlg)
                            end,
                        },
                        {
                            text = _("Set"),
                            is_enter_default = true,
                            callback = function()
                                local val = dlg:getInputText():gsub("%s+", "")
                                if
                                    val:match("^#[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]$")
                                then
                                    tree[key] = val
                                    if opts.rgb_key then
                                        tree[opts.rgb_key] = {
                                            tonumber(val:sub(2, 3), 16),
                                            tonumber(val:sub(4, 5), 16),
                                            tonumber(val:sub(6, 7), 16),
                                        }
                                    end
                                    self:save()
                                    UIManager:close(dlg)
                                    if touchmenu then
                                        touchmenu:updateItems()
                                    end
                                    if plugin then
                                        plugin:refresh()
                                    end
                                end
                            end,
                        },
                    },
                },
            }
            UIManager:show(dlg)
            dlg:onShowKeyboard()
        end,
    }
end

function SettingsManager:new()
    local o = {}
    setmetatable(o, self)
    self.__index = self
    return o
end

function SettingsManager:init()
    self.settings_file = DataStorage:getSettingsDir() .. "/visual_overhaul.lua"
end

function SettingsManager:load()
    self:init()
    local ok, saved = pcall(dofile, self.settings_file)
    if ok and type(saved) == "table" then
        if saved.enabled == nil then
            saved.enabled = not (saved.enabled_modules and saved.enabled_modules.coverbrowser == false)
            saved.enabled_modules = saved.enabled_modules or {}
            saved.enabled_modules.coverbrowser = true
        end
        local had_quick_settings = saved.extras and saved.extras.quick_settings
        local had_filemanager_titlebar = saved.extras and saved.extras.filemanager_titlebar
        local pages_badge = saved.coverbrowser and saved.coverbrowser.pages_badge
        if pages_badge and pages_badge.move_from_border ~= nil then
            pages_badge.x_offset = pages_badge.x_offset or pages_badge.move_from_border
            pages_badge.y_offset = pages_badge.y_offset or pages_badge.move_from_border
        end
        local folder_covers = saved.coverbrowser and saved.coverbrowser.folder_covers
        if folder_covers and folder_covers.folder_name_position == nil and folder_covers.name_centered ~= nil then
            folder_covers.folder_name_position = folder_covers.name_centered and "center" or "top"
        end
        deepFill(saved, self:loadDefaults())
        if not had_quick_settings then
            local legacy = G_reader_settings:readSetting("quick_settings_panel")
            if type(legacy) == "table" then
                deepFill(legacy, saved.extras.quick_settings)
                saved.extras.quick_settings = legacy
            end
        end
        if not had_filemanager_titlebar then
            local legacy = G_reader_settings:readSetting("filemanager_title_bar")
            if type(legacy) == "table" then
                deepFill(legacy, saved.extras.filemanager_titlebar)
                saved.extras.filemanager_titlebar = legacy
            end
        end
        local cb = saved.coverbrowser
        if cb then
            if cb.percent_badge and cb.percent_badge.text_size and cb.percent_badge.text_size < 6 then
                cb.percent_badge.text_size = math.floor(20 * cb.percent_badge.text_size)
            end
            if cb.pages_badge and cb.pages_badge.font_size and cb.pages_badge.font_size < 6 then
                cb.pages_badge.font_size = math.floor(10 * cb.pages_badge.font_size)
            end
        end
        self.settings = saved
    else
        self:loadDefaults()
        local legacy = G_reader_settings:readSetting("quick_settings_panel")
        if type(legacy) == "table" then
            deepFill(legacy, self.settings.extras.quick_settings)
            self.settings.extras.quick_settings = legacy
        end
        legacy = G_reader_settings:readSetting("filemanager_title_bar")
        if type(legacy) == "table" then
            deepFill(legacy, self.settings.extras.filemanager_titlebar)
            self.settings.extras.filemanager_titlebar = legacy
        end
    end
end

function SettingsManager:loadDefaults()
    self.settings = {
        enabled = true,
        enabled_modules = {
            navbar = true,
            coverbrowser = true,
            collection_star = true,
            hide_pagination = true,
            hide_collection_star = true,
        },
        navbar = {
            size = "medium",
            show_labels = true,
            label_font_size = 14,
            show_top_border = true,
            show_top_gap = false,
            show_in_standalone = true,
            colored = false,
            active_color_index = 0,
            active_tab_styling = true,
            active_tab_bold = true,
            active_tab_underline = true,
            underline_above = true,
            books_label = "Books",
            manga_action = "rakuyomi",
            manga_folder = "",
            news_action = "quickrss",
            news_folder = "",
            show_tabs = {
                books = true,
                manga = false,
                news = false,
                continue = true,
                history = true,
                favorites = true,
                collections = true,
                zlib = false,
                annas = false,
                appstore = false,
                opds = false,
                exit = false,
                page_left = false,
                page_right = false,
                sleep = false,
                restart = false,
                stats = false,
            },
            tab_order = {
                "page_left",
                "books",
                "manga",
                "news",
                "continue",
                "history",
                "favorites",
                "collections",
                "zlib",
                "annas",
                "appstore",
                "opds",
                "exit",
                "sleep",
                "restart",
                "stats",
				"page_right",
            },
            custom_tabs = {},
        },
        collection_star = {
            size = 20,
            x_offset = 6,
            y_offset = 6,
            position = "top_right",
            use_background_circle = true,
            background_color = "#000000",
        },
        extras = {
            ui_font_name = "Noto Sans",
            hide_last_visited_underline = true,
            hide_up_folder = true,
            hide_empty_folders = true,
            auto_menu_size = true,
            incognito_enabled = true,
            menu_text = {
                replace_underscores = true,
                restore_articles = true,
            },
            page_subtitles = {
                filemanager = true,
                use_shortcut_names = true,
                pathchooser = true,
                history = true,
                collections = true,
            },
            quick_settings = {
                enabled = true,
                custom_icon_enabled = false,
                custom_icon_name = "",
                button_order = {
                    "wifi",
                    "night",
                    "rotate",
                    "usb",
                    "search",
                    "quickrss",
                    "cloud",
                    "zlibrary",
                    "calibre",
                    "notion",
                    "streak",
                    "opds",
                    "restart",
                    "exit",
                    "sleep",
                    "screenshot",
                },
                show_buttons = {
                    wifi = true,
                    night = true,
                    rotate = true,
                    usb = true,
                    search = false,
                    quickrss = false,
                    cloud = false,
                    zlibrary = false,
                    calibre = false,
                    notion = false,
                    streak = false,
                    opds = false,
                    restart = true,
                    exit = true,
                    sleep = true,
                    screenshot = true,
                },
                show_frontlight = true,
                show_warmth = true,
                open_on_start = false,
            },
            exclude_folders = {
                enabled = false,
            },
            series_folders = {
                enabled = true,
            },
            browser_double_tap = {
                enabled = false,
                timeout_ms = 500,
            },
            filemanager_titlebar = {
                enabled = false,
                show = {
                    wifi = true,
                    memory = false,
                    storage = false,
                    custom_text = false,
                    clock = true,
                    battery = true,
                    frontlight = false,
                    frontlight_warmth = false,
                    up_time = false,
                    awake_time = false,
                    suspend_time = false,
                },
                order = {
                    "wifi",
                    "memory",
                    "storage",
                    "custom_text",
                    "clock",
                    "battery",
                    "frontlight",
                    "frontlight_warmth",
                    "up_time",
                    "awake_time",
                    "suspend_time",
                },
                custom_text = "KOReader",
                separator = "dot",
                separator_space = 1,
                separator_custom = "*",
                show_path = true,
                auto_refresh_clock = true,
                wifi_show_disabled = false,
                frontlight_show_off = true,
                bold = false,
            },
        },
        coverbrowser = {
            rounded_corners = {
                enabled = true,
                size = 15,
                border_width = 0.5,
                border_color = "#000000",
            },
            cover_aspect_ratio = {
                ratio_w = 2,
                ratio_h = 3,
                stretch_limit = 50,
                fill = false,
            },
            stretch_covers = {
                enabled = false,
            },
            series_indicator = {
                style = "badge", -- "off" | "badge" | "bar"
                font_size = 11,
                border_thickness = 1,
                border_corner_radius = 9,
                text_color = "#000000",
                border_color = "#000000",
                background_color = "#E7E7E7",
            },
            faded_finished = {
                enabled = true,
                fading_amount = 0.5,
            },
            progress_bar = {
                enabled = true,
                colored = true,
                hide_native = true,
                position = "bottom",
                bar_h = 9,
                bar_radius = 3,
                inset_x = 6,
                inset_y = 12,
                move_on_x = 0,
                move_on_y = 0,
                gap_to_icon = 0,
                track_color = "#F4F0EC",
                fill_color = "#555555",
                abandoned_color = "#C0C0C0",
                fill_color_rgb = { 0x4C, 0xAF, 0x50 },
                abandoned_color_rgb = { 0xF4, 0x43, 0x36 },
                border_w = 0.5,
                border_color = "#000000",
                dynamic_sizing = false,
                max_bar_width = 235,
                min_bar_width = 25,
                pages_per_pixel = 3,
            },
            percent_badge = {
                enabled = true,
                custom_icon_enabled = false,
                custom_icon_name = "",
                position = "top_left",
                text_size = 10,
                move_on_x = 10,
                move_on_y = -1,
                badge_w = 50,
                badge_h = 40,
                bump_up = 7,
            },
            pages_badge = {
                enabled = false,
                position = "bottom_left",
                font_size = 10,
                border_thickness = 2,
                border_corner_radius = 12,
                text_color = "#FFFFFF",
                border_color = "#888888",
                background_color = "#333333",
                x_offset = 8,
                y_offset = 8,
            },
            status_icons = {
                enabled = true,
                size = 24,
                position = "bottom_right",
                custom_icon_enabled = false,
                reading_icon_name = "",
                hold_icon_name = "",
                finished_icon_name = "",
            },
            projecttitle_cleanup = {
                hide_status_icons = true,
                hide_progress_widgets = true,
                hide_series_indicator = true,
                hide_cover_borders = true,
                hide_large_book_icon = true,
            },
            disable_description_hint = true,
            folder_covers = {
                enabled = true,
                style = "single",
                show_folder_name = true,
                folder_name_position = "center",
                file_count_position = "bottom_center",
                file_count_size = 14,
                folder_font_size = 20,
                folder_border = 0.5,
            },
        },
    }
    return self.settings
end

function SettingsManager:save()
    local function serializeTable(tbl, indent)
        indent = indent or ""
        local result = "{\n"
        for k, v in pairs(tbl) do
            local key = type(k) == "string" and string.format("[%q]", k) or tostring(k)
            if type(v) == "table" then
                if #v > 0 then
                    result = result .. indent .. "  " .. key .. " = {\n"
                    for __, item in ipairs(v) do
                        if type(item) == "string" then
                            result = result .. indent .. "    " .. string.format("%q", item) .. ",\n"
                        elseif type(item) == "number" then
                            result = result .. indent .. "    " .. item .. ",\n"
                        elseif type(item) == "boolean" then
                            result = result .. indent .. "    " .. tostring(item) .. ",\n"
                        elseif type(item) == "table" then
                            result = result .. indent .. "    " .. serializeTable(item, indent .. "    ") .. ",\n"
                        end
                    end
                    result = result .. indent .. "  },\n"
                else
                    result = result .. indent .. "  " .. key .. " = " .. serializeTable(v, indent .. "  ") .. ",\n"
                end
            elseif type(v) == "string" then
                result = result .. indent .. "  " .. key .. " = " .. string.format("%q", v) .. ",\n"
            elseif type(v) == "boolean" then
                result = result .. indent .. "  " .. key .. " = " .. tostring(v) .. ",\n"
            elseif type(v) == "number" then
                result = result .. indent .. "  " .. key .. " = " .. v .. ",\n"
            end
        end
        result = result .. indent .. "}"
        return result
    end

    local content = "return " .. serializeTable(self.settings)
    local file = io.open(self.settings_file, "w")
    if file then
        file:write(content)
        file:close()
    end
end

function SettingsManager:isEnabled(module)
    return self.settings.enabled_modules[module] == true
end

function SettingsManager:isMasterEnabled()
    return self.settings.enabled == true
end

function SettingsManager:setEnabled(module, enabled)
    self.settings.enabled_modules[module] = enabled
    self:save()
end

function SettingsManager:getMainMenu(plugin)
    local self_ref = self

    return groupFeatureMenuItemsWithTrailingItem {
        {
            text_func = function()
                if self_ref:isMasterEnabled() then
                    return _("Visual Overhaul Suite (VOS) - On")
                end
                return _("Visual Overhaul Suite (VOS) - Off")
            end,
            checked_func = function()
                return self_ref:isMasterEnabled()
            end,
            separator = true,
            callback = function(touchmenu_instance)
                self_ref.settings.enabled = not self_ref:isMasterEnabled()
                self_ref:save()
                if plugin then
                    plugin:refresh()
                end
                for i = #UIManager._window_stack, 1, -1 do
                    local w = UIManager._window_stack[i]
                    if w.closeMenu then
                        w:closeMenu()
                    end
                end
            end,
        },
        {
            text = _("NavBar"),
            sub_item_table = self:getNavbarMenu(plugin),
        },
        {
            text = _("Covers"),
            sub_item_table = self:getCoverEnhancementsMenu(plugin),
        },
        {
            text = _("Badges"),
            sub_item_table = self:getBadgesMenu(plugin),
        },
        {
            text = _("Extras"),
            sub_item_table_func = function()
                local function findModule(name)
                    for _, mod in ipairs(plugin.extra_modules or {}) do
                        if mod.name == name then return mod end
                    end
                end
                local function getMenuItem(name)
                    local mod = findModule(name)
                    return mod and mod.getMenuItem and mod:getMenuItem()
                end
                local items = {}

                local font_item = getMenuItem("ui_font")
                if font_item then items[#items + 1] = font_item end

                local titlebar_item = getMenuItem("filemanager_titlebar")
                if titlebar_item then items[#items + 1] = titlebar_item end

                local quick_item = getMenuItem("quick_settings")
                if quick_item then items[#items + 1] = quick_item end

                local bf_items = {}
                local page_subs = findModule("page_number_subtitles")
                if page_subs and page_subs.getMenuItem then
                    local pi = page_subs:getMenuItem()
                    pi.text = _("Pagination in subtitles")
                    bf_items[#bf_items + 1] = pi
                end
                local browser_up = findModule("browser_up_folder")
                if browser_up and browser_up.getMenuItem then
                    local bi = browser_up:getMenuItem()
                    for _, item in ipairs(bi.sub_item_table or {}) do
                        bf_items[#bf_items + 1] = item
                    end
                end
                local dt_item = getMenuItem("browser_double_tap")
                if dt_item then bf_items[#bf_items + 1] = dt_item end
                local series_item = getMenuItem("series_folders")
                if series_item then bf_items[#bf_items + 1] = series_item end
                items[#items + 1] = { text = _("Browser folders"), sub_item_table = bf_items }

                local menus_items = {}
                local menu_text = findModule("menu_text_overrides")
                if menu_text and menu_text.getMenuItem then
                    local mt = menu_text:getMenuItem()
                    for _, item in ipairs(mt.sub_item_table or {}) do
                        menus_items[#menus_items + 1] = item
                    end
                end
                local menu_size = findModule("menu_size")
                if menu_size and menu_size.getMenuItem then
                    menus_items[#menus_items + 1] = menu_size:getMenuItem()
                end
                items[#items + 1] = { text = _("Menus"), sub_item_table = menus_items }

                local exclude_item = getMenuItem("exclude_folders")
                if exclude_item then items[#items + 1] = exclude_item end

                local incognito_item = getMenuItem("incognito")
                if incognito_item then items[#items + 1] = incognito_item end

                return items
            end,
        },
        {
            text = _("Clean up"),
            sub_item_table = self:getCleanupMenu(plugin),
        },
        {
            text = _("Refresh UI"),
            help_text = _("Apply changes without restarting KOReader"),
            separator = true,
            callback = function()
                if plugin then
                    plugin:refresh()
                end
                UIManager:show(InfoMessage:new {
                    text = _("UI refreshed"),
                    timeout = 1,
                })
            end,
        },
        {
            text = _("VOS Status"),
            callback = function()
                local c = self_ref.settings.coverbrowser
                local lines = {}
                lines[#lines + 1] = T(_("VOS version: %1"), VERSION)
                lines[#lines + 1] = ""
                lines[#lines + 1] = _("Active features:")
                if c.rounded_corners.enabled then
                    lines[#lines + 1] = T(_("  Rounded corners: %1px"), c.rounded_corners.size)
                    lines[#lines + 1] = T(_("  Border width: %1, color: %2"), c.rounded_corners.border_width, c.rounded_corners.border_color)
                end
                if c.progress_bar.enabled then
                    lines[#lines + 1] = T(_("  Progress bar: %1"), c.progress_bar.position)
                end
                if c.percent_badge.enabled then
                    lines[#lines + 1] = T(_("  Percent badge: %1"), c.percent_badge.position)
                end
                if c.pages_badge.enabled then
                    lines[#lines + 1] = T(_("  Pages badge: %1"), c.pages_badge.position)
                end
                if c.status_icons.enabled then
                    lines[#lines + 1] = T(_("  Status icons: %1"), c.status_icons.position)
                end
                if c.folder_covers.enabled then
                    lines[#lines + 1] = T(_("  Folder covers: %1"), c.folder_covers.style)
                end
                if c.series_indicator.style ~= "off" then
                    lines[#lines + 1] = T(_("  Series badge: %1"), c.series_indicator.style)
                end
                local has_pt = rawget(_G, "ProjectTitle") ~= nil
                if has_pt then
                    lines[#lines + 1] = T(_("  ProjectTitle: %1"), "active")
                end
                UIManager:show(InfoMessage:new { text = table.concat(lines, "\n") })
            end,
        },
        {
            text = _("About"),
            sub_item_table = (function()
                local ok_upd, updater = pcall(require, "vos_updater")
                local items = {}
                local banner = ok_upd and updater and updater.buildBannerItem and updater.buildBannerItem()
                if banner then
                    items[#items + 1] = banner
                end
                items[#items + 1] = {
                    text = _("Reset to Defaults"),
                    callback = function(touchmenu_instance)
                        UIManager:show(ConfirmBox:new {
                            text = _("Reset all Visual Overhaul settings to defaults?"),
                            ok_text = _("Reset"),
                            ok_callback = function()
                                self_ref:loadDefaults()
                                self_ref:save()
                                if touchmenu_instance then
                                    touchmenu_instance:updateItems()
                                end
                                UIManager:show(InfoMessage:new {
                                    text = _("Settings reset to defaults"),
                                    timeout = 2,
                                })
                                if plugin then
                                    plugin:refresh()
                                end
                            end,
                        })
                    end,
                }
                items[#items + 1] = {
                    text = T(_("Version: %1"), VERSION),
                }
                items[#items + 1] = {
                    text = _("Check for updates"),
                    callback = function()
                        if ok_upd and updater and updater.showInstallDialog then
                            updater.showInstallDialog(VERSION)
                        end
                    end,
                }
                items[#items + 1] = {
                    text = _("Check for updates automatically"),
                    checked_func = function()
                        return ok_upd and updater and updater.isAutoCheckEnabled
                            and updater.isAutoCheckEnabled()
                    end,
                    callback = function(touchmenu_instance)
                        if ok_upd and updater and updater.isAutoCheckEnabled and updater.setAutoCheck then
                            updater.setAutoCheck(not updater.isAutoCheckEnabled())
                            if touchmenu_instance then
                                touchmenu_instance:updateItems()
                            end
                        end
                    end,
                }
                items[#items + 1] = {
                    text = _("About VOS"),
                    callback = function()
                        UIManager:show(InfoMessage:new {
                            face = Font:getFace("x_smallinfofont"),
                            text = _(
                                "Visual Overhaul Suite (VOS)\n\n"
                                    .. "A comprehensive visual customization suite for KOReader.\n\n"
                                    .. "Features:\n"
                                    .. "  - Custom navigation bar with flexible tab arrangement\n"
                                    .. "  - Cover enhancements: rounded corners, aspect ratio, faded look and folder covers\n"
                                    .. "  - Badges: progress bar, percentage, pages, series, collection and status icons\n"
                                    .. "  - Extras: commonly used community patches absorbed into VOS\n\n"
									.. "  - Clean up: hide pagination and the description hint bar\n"
                                    .. "Settings are stored in your KOReader settings directory (koreader/settings/visual_overhaul.lua).\n\n"
                                    .. "Use 'Reset to Defaults' to restore to factory configuration."
                            ),
                        })
                    end,
                }
                return items
            end)(),
        },
    }
end

function SettingsManager:getCleanupMenu(plugin)
    local self_ref = self
    local cb = self.settings.coverbrowser
    local items = {
        checkboxItem(self, cb, "disable_description_hint", "Disable description hint bar", plugin),
        {
            text = _("Disable pagination"),
            checked_func = function()
                return self_ref:isEnabled("hide_pagination")
            end,
            callback = function()
                self_ref:setEnabled("hide_pagination", not self_ref:isEnabled("hide_pagination"))
                if plugin then
                    plugin:refresh()
                end
            end,
        },
        checkboxItem(self, cb.progress_bar, "hide_native", "Disable default progress bar", plugin),
        checkboxItem(
            self,
            self.settings.enabled_modules,
            "hide_collection_star",
            "Disable default collection star",
            plugin
        ),
    }
    local ui = plugin and plugin.ui
    if ui and ui.projecttitle and ui.coverbrowser == ui.projecttitle then
        table.insert(items, {
            text = _("Project: Title cover grid"),
            sub_item_table = groupFeatureMenuItems {
                checkboxItem(self, cb.projecttitle_cleanup, "hide_status_icons", "Disable status icons", plugin),
                checkboxItem(
                    self,
                    cb.projecttitle_cleanup,
                    "hide_progress_widgets",
                    "Disable progress widgets",
                    plugin
                ),
                checkboxItem(
                    self,
                    cb.projecttitle_cleanup,
                    "hide_series_indicator",
                    "Disable series indicator",
                    plugin
                ),
                checkboxItem(self, cb.projecttitle_cleanup, "hide_cover_borders", "Disable cover borders", plugin),
                checkboxItem(self, cb.projecttitle_cleanup, "hide_large_book_icon", "Disable large-book icon", plugin),
            },
        })
    end
    return items
end

function SettingsManager:getCoverEnhancementsMenu(plugin)
    local cb = self.settings.coverbrowser
    return {
        {
            text = _("Rounded corners"),
            sub_item_table = {
                checkboxItem(self, cb.rounded_corners, "enabled", "Enable rounded corners", plugin),
                numberItem(self, cb.rounded_corners, "size", "Corner radius", plugin, { min = 0, max = 100 }),
                numberItem(self, cb.rounded_corners, "border_width", "Border width", plugin, { min = 0, max = 10 }),
                colorItem(self, cb.rounded_corners, "border_color", "Border color", plugin),
            },
        },
        {
            text = _("Aspect ratio"),
            sub_item_table = {
                numberItem(self, cb.cover_aspect_ratio, "ratio_w", "Aspect ratio width", plugin, { min = 1, max = 10 }),
                numberItem(
                    self,
                    cb.cover_aspect_ratio,
                    "ratio_h",
                    "Aspect ratio height",
                    plugin,
                    { min = 1, max = 10 }
                ),
                numberItem(
                    self,
                    cb.cover_aspect_ratio,
                    "stretch_limit",
                    "Stretch limit (%)",
                    plugin,
                    { min = 0, max = 100 }
                ),
                checkboxItem(self, cb.cover_aspect_ratio, "fill", "Fill cover", plugin),
            },
        },
        {
            text = _("Stretch covers"),
            sub_item_table = {
                checkboxItem(self, cb.stretch_covers, "enabled", "Enable stretch covers", plugin),
            },
        },
        {
            text = _("Faded finished books"),
            sub_item_table = groupFeatureMenuItems {
                checkboxItem(self, cb.faded_finished, "enabled", "Enable faded finished books", plugin),
                numberItem(self, cb.faded_finished, "fading_amount", "Fading amount", plugin, { min = 0, max = 1 }),
            },
        },
        {
            text = _("Folder covers"),
            sub_item_table = groupFeatureMenuItems {
                checkboxItem(self, cb.folder_covers, "enabled", "Enable folder covers", plugin),
                choiceItem(self, cb.folder_covers, "style", "Style", {
                    { label = "Single", value = "single" },
                    { label = "Collage", value = "collage" },
                    { label = "Stack", value = "stack" },
                }, plugin),
                checkboxItem(self, cb.folder_covers, "show_folder_name", "Show folder name", plugin),
                choiceItem(self, cb.folder_covers, "folder_name_position", "Folder name position", {
                    { label = "Top", value = "top" },
                    { label = "Center", value = "center" },
                    { label = "Bottom", value = "bottom" },
                }, plugin),
                choiceItem(self, cb.folder_covers, "file_count_position", "File count position", {
                    { label = "Top left", value = "top_left" },
                    { label = "Top center", value = "top_center" },
                    { label = "Top right", value = "top_right" },
                    { label = "Center left", value = "center_left" },
                    { label = "Center right", value = "center_right" },
                    { label = "Bottom left", value = "bottom_left" },
                    { label = "Bottom center", value = "bottom_center" },
                    { label = "Bottom right", value = "bottom_right" },
                }, plugin),
                numberItem(
                    self,
                    cb.folder_covers,
                    "file_count_size",
                    "File count font size",
                    plugin,
                    { min = 6, max = 40 }
                ),
                numberItem(
                    self,
                    cb.folder_covers,
                    "folder_font_size",
                    "Folder font size",
                    plugin,
                    { min = 6, max = 40 }
                ),
                numberItem(self, cb.folder_covers, "folder_border", "Folder border", plugin, { min = 0, max = 10 }),
            },
        },
    }
end

function SettingsManager:getBadgesMenu(plugin)
    local self_ref = self
    local cb = self.settings.coverbrowser
    local star = self.settings.collection_star
    local function collectionStarEnabled()
        return self_ref:isEnabled("collection_star")
    end
    return {
        {
            text = _("Progress bar"),
            sub_item_table = groupFeatureMenuItems {
                checkboxItem(self, cb.progress_bar, "enabled", "Enable progress bar", plugin),
                checkboxItem(self, cb.progress_bar, "colored", "Colored", plugin),
                {
                    text = _("Position"),
                    sub_item_table = {
                        {
                            text = _("Top"),
                            radio = true,
                            checked_func = function()
                                return cb.progress_bar.position == "top"
                            end,
                            callback = function()
                                cb.progress_bar.position = "top"
                                self_ref:save()
                                if plugin then
                                    plugin:refresh()
                                end
                            end,
                        },
                        {
                            text = _("Bottom"),
                            radio = true,
                            checked_func = function()
                                return cb.progress_bar.position == "bottom"
                            end,
                            callback = function()
                                cb.progress_bar.position = "bottom"
                                self_ref:save()
                                if plugin then
                                    plugin:refresh()
                                end
                            end,
                        },
                        numberItem(
                            self,
                            cb.progress_bar,
                            "inset_y",
                            "Distance from edge",
                            plugin,
                            { min = 0, max = 300 }
                        ),
                        numberItem(
                            self,
                            cb.progress_bar,
                            "move_on_x",
                            "Move horizontally",
                            plugin,
                            { min = -300, max = 300 }
                        ),
                        numberItem(
                            self,
                            cb.progress_bar,
                            "move_on_y",
                            "Move vertically",
                            plugin,
                            { min = -300, max = 300 }
                        ),
                        numberItem(self, cb.progress_bar, "gap_to_icon", "Gap to icon", plugin, { min = 0, max = 100 }),
                        numberItem(
                            self,
                            cb.progress_bar,
                            "inset_x",
                            "Horizontal inset",
                            plugin,
                            { min = 0, max = 300 }
                        ),
                    },
                },
                {
                    text = _("Colors"),
                    sub_item_table = {
                        colorItem(self, cb.progress_bar, "track_color", "Background color", plugin),
                        colorItem(
                            self,
                            cb.progress_bar,
                            "fill_color",
                            "Fill color",
                            plugin,
                            { rgb_key = "fill_color_rgb" }
                        ),
                        colorItem(
                            self,
                            cb.progress_bar,
                            "abandoned_color",
                            "Abandoned color",
                            plugin,
                            { rgb_key = "abandoned_color_rgb" }
                        ),
                    },
                },
                {
                    text = _("Shape"),
                    sub_item_table = {
                        numberItem(self, cb.progress_bar, "bar_h", "Bar height", plugin, { min = 1, max = 30 }),
                        numberItem(self, cb.progress_bar, "bar_radius", "Bar radius", plugin, { min = 0, max = 15 }),
                    },
                },
                {
                    text = _("Dynamic sizing"),
                    sub_item_table = {
                        checkboxItem(self, cb.progress_bar, "dynamic_sizing", "Scale bar to book length", plugin),
                        numberItem(
                            self,
                            cb.progress_bar,
                            "pages_per_pixel",
                            "Pages per pixel",
                            plugin,
                            { min = 1, max = 20 }
                        ),
                        numberItem(
                            self,
                            cb.progress_bar,
                            "min_bar_width",
                            "Minimum bar width",
                            plugin,
                            { min = 5, max = 200 }
                        ),
                        numberItem(
                            self,
                            cb.progress_bar,
                            "max_bar_width",
                            "Maximum bar width",
                            plugin,
                            { min = 50, max = 500 }
                        ),
                    },
                },
            },
        },
        {
            text = _("Percentage badge"),
            sub_item_table = groupFeatureMenuItems {
                checkboxItem(self, cb.percent_badge, "enabled", "Enable percentage badge", plugin),
                {
                    text = _("Custom percent badge icon"),
                    sub_item_table = groupFeatureMenuItems {
                        checkboxItem(self, cb.percent_badge, "custom_icon_enabled", "Enable custom icon", plugin),
                        iconNameItem(self, cb.percent_badge, "custom_icon_name", "Icon name", plugin),
                    },
                },
                {
                    text = _("Position"),
                    sub_item_table = groupFeatureMenuItems {
                        choiceItem(self, cb.percent_badge, "position", "Position", {
                            { label = "Top left", value = "top_left" },
                            { label = "Top right", value = "top_right" },
                            { label = "Bottom left", value = "bottom_left" },
                            { label = "Bottom right", value = "bottom_right" },
                        }, plugin),
                        numberItem(self, cb.percent_badge, "move_on_x", "Move horizontally", plugin, { min = -300, max = 300 }),
                        numberItem(self, cb.percent_badge, "move_on_y", "Move vertically", plugin, { min = -300, max = 300 }),
                    },
                },
                numberItem(self, cb.percent_badge, "text_size", "Font size", plugin, { min = 6, max = 40 }),
                numberItem(self, cb.percent_badge, "badge_w", "Badge width", plugin, { min = 20, max = 200 }),
                numberItem(self, cb.percent_badge, "badge_h", "Badge height", plugin, { min = 20, max = 200 }),
                numberItem(self, cb.percent_badge, "bump_up", "Move % text up", plugin, { min = 0, max = 20 }),
            },
        },
        {
            text = _("Pages badge"),
            sub_item_table = groupFeatureMenuItems {
                checkboxItem(self, cb.pages_badge, "enabled", "Enable pages badge", plugin),
                {
                    text = _("Position"),
                    sub_item_table = groupFeatureMenuItems {
                        choiceItem(self, cb.pages_badge, "position", "Position", {
                            { label = "Top left", value = "top_left" },
                            { label = "Top right", value = "top_right" },
                            { label = "Bottom left", value = "bottom_left" },
                            { label = "Bottom right", value = "bottom_right" },
                        }, plugin),
                        numberItem(self, cb.pages_badge, "x_offset", "Move horizontally", plugin, { min = -300, max = 300 }),
                        numberItem(self, cb.pages_badge, "y_offset", "Move vertically", plugin, { min = -300, max = 300 }),
                    },
                },
                numberItem(self, cb.pages_badge, "font_size", "Font size", plugin, { min = 6, max = 40 }),
                numberItem(self, cb.pages_badge, "border_thickness", "Border thickness", plugin, { min = 0, max = 10 }),
                numberItem(
                    self,
                    cb.pages_badge,
                    "border_corner_radius",
                    "Border corner radius",
                    plugin,
                    { min = 0, max = 30 }
                ),
                {
                    text = _("Colors"),
                    sub_item_table = {
                        colorItem(self, cb.pages_badge, "text_color", "Text color", plugin),
                        colorItem(self, cb.pages_badge, "background_color", "Background color", plugin),
                        colorItem(self, cb.pages_badge, "border_color", "Border color", plugin),
                    },
                },
            },
        },
        {
            text = _("Series badge"),
            sub_item_table = {
                choiceItem(self, cb.series_indicator, "style", "Style", {
                    { label = "Off", value = "off" },
                    { label = "Badge", value = "badge" },
                    { label = "Flap", value = "bar" },
                }, plugin),
                choiceItem(self, cb.series_indicator, "position", "Position", {
                    { label = "Top left", value = "top_left" },
                    { label = "Top right", value = "top_right" },
                    { label = "Bottom left", value = "bottom_left" },
                    { label = "Bottom right", value = "bottom_right" },
                }, plugin),
                numberItem(self, cb.series_indicator, "font_size", "Font size", plugin, { min = 6, max = 40 }),
                numberItem(
                    self,
                    cb.series_indicator,
                    "border_thickness",
                    "Border thickness",
                    plugin,
                    { min = 0, max = 10 }
                ),
                numberItem(
                    self,
                    cb.series_indicator,
                    "border_corner_radius",
                    "Border corner radius",
                    plugin,
                    { min = 0, max = 30 }
                ),
                {
                    text = _("Colors"),
                    sub_item_table = {
                        colorItem(self, cb.series_indicator, "text_color", "Text color", plugin),
                        colorItem(self, cb.series_indicator, "border_color", "Border color", plugin),
                        colorItem(self, cb.series_indicator, "background_color", "Background color", plugin),
                    },
                },
            },
        },
		{
            text = _("Collection badge"),
            sub_item_table = groupFeatureMenuItems {
                {
                    text = _("Enable collection badge"),
                    checked_func = collectionStarEnabled,
                    callback = function()
                        self_ref:setEnabled("collection_star", not collectionStarEnabled())
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Position"),
                    sub_item_table = groupFeatureMenuItems {
                        choiceItem(self, star, "position", "Position", {
                            { label = "Top left", value = "top_left" },
                            { label = "Top right", value = "top_right" },
                            { label = "Bottom left", value = "bottom_left" },
                            { label = "Bottom right", value = "bottom_right" },
                        }, plugin, collectionStarEnabled),
                        numberItem(self, star, "x_offset", "Move horizontally", plugin, {
                            min = 0,
                            max = 100,
                            enabled_func = collectionStarEnabled,
                        }),
                        numberItem(self, star, "y_offset", "Move vertically", plugin, {
                            min = 0,
                            max = 100,
                            enabled_func = collectionStarEnabled,
                        }),
                    },
                },
                numberItem(self, star, "size", "Badge size", plugin, {
                    min = 8,
                    max = 100,
                    enabled_func = collectionStarEnabled,
                }),
                checkboxItem(
                    self,
                    star,
                    "use_background_circle",
                    "Use background circle",
                    plugin,
                    collectionStarEnabled
                ),
                colorItem(self, star, "background_color", "Background color", plugin, {
                    enabled_func = function()
                        return collectionStarEnabled() and star.use_background_circle
                    end,
                }),
            },
        },
        {
            text = _("Status icons"),
            sub_item_table = groupFeatureMenuItems {
                checkboxItem(self, cb.status_icons, "enabled", "Enable status icons", plugin),
                choiceItem(self, cb.status_icons, "position", "Position", {
                    { label = "Top left", value = "top_left" },
                    { label = "Top center", value = "top_center" },
                    { label = "Top right", value = "top_right" },
                    { label = "Center left", value = "center_left" },
                    { label = "Center right", value = "center_right" },
                    { label = "Bottom left", value = "bottom_left" },
                    { label = "Bottom center", value = "bottom_center" },
                    { label = "Bottom right", value = "bottom_right" },
                }, plugin),
				numberItem(self, cb.status_icons, "size", "Icon size", plugin, { min = 8, max = 100 }),
                {
                    text = _("Custom status icons"),
                    sub_item_table = groupFeatureMenuItems {
                        checkboxItem(self, cb.status_icons, "custom_icon_enabled", "Enable custom icon", plugin),
                        iconNameItem(self, cb.status_icons, "reading_icon_name", "Reading icon name", plugin),
                        iconNameItem(self, cb.status_icons, "hold_icon_name", "Hold/Pause icon name", plugin),
                        iconNameItem(self, cb.status_icons, "finished_icon_name", "Finished icon name", plugin),
                    },
                },
            },
        },
    }
end

function SettingsManager:getNavbarMenu(plugin)
    local self_ref = self
    local navbar = self.settings.navbar
    local function commitCustomTab(new_ct)
        local found = false
        for i, ct in ipairs(navbar.custom_tabs) do
            if ct.id == new_ct.id then
                navbar.custom_tabs[i] = new_ct
                found = true
                break
            end
        end
        if not found then
            table.insert(navbar.custom_tabs, new_ct)
            navbar.show_tabs[new_ct.id] = true
            table.insert(navbar.tab_order, new_ct.id)
        end
        self_ref:save()
        if plugin then
            plugin:refresh()
        end
    end
    local kaleido_colors = {
        { name = "Default Blue", color = { 0x33, 0x99, 0xFF } },
        { name = "Ocean Blue", color = { 0x1E, 0x88, 0xE5 } },
        { name = "Forest Green", color = { 0x43, 0xA0, 0x47 } },
        { name = "Sunset Orange", color = { 0xFF, 0x6F, 0x00 } },
        { name = "Royal Purple", color = { 0x7B, 0x1F, 0xA2 } },
        { name = "Coral Pink", color = { 0xFF, 0x70, 0x43 } },
        { name = "Mint Green", color = { 0x00, 0x89, 0x7B } },
        { name = "Gold", color = { 0xFF, 0xA7, 0x26 } },
        { name = "Ruby Red", color = { 0xE5, 0x39, 0x35 } },
        { name = "Slate Blue", color = { 0x5C, 0x6B, 0xC0 } },
        { name = "Teal", color = { 0x00, 0x97, 0xA7 } },
    }

    return groupFeatureMenuItemsWithTrailingItem {
        {
            text = _("Enable navigation bar"),
            checked_func = function()
                return self_ref:isEnabled("navbar")
            end,
            callback = function()
                self_ref:setEnabled("navbar", not self_ref:isEnabled("navbar"))
                if plugin then
                    plugin:refresh()
                end
            end,
        },
        {
            text = _("Bar size"),
            sub_item_table = {
                {
                    text = "Tiny",
                    checked_func = function()
                        return navbar.size == "tiny"
                    end,
                    callback = function()
                        navbar.size = "tiny"
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = "Small",
                    checked_func = function()
                        return navbar.size == "small"
                    end,
                    callback = function()
                        navbar.size = "small"
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = "Medium",
                    checked_func = function()
                        return navbar.size == "medium"
                    end,
                    callback = function()
                        navbar.size = "medium"
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = "Large",
                    checked_func = function()
                        return navbar.size == "large"
                    end,
                    callback = function()
                        navbar.size = "large"
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = "Huge",
                    checked_func = function()
                        return navbar.size == "huge"
                    end,
                    callback = function()
                        navbar.size = "huge"
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
            },
        },
        {
            text = _("Show labels"),
            checked_func = function()
                return navbar.show_labels
            end,
            callback = function()
                navbar.show_labels = not navbar.show_labels
                self_ref:save()
                if plugin then
                    plugin:refresh()
                end
            end,
        },
        {
            text = _("Label font size"),
            enabled_func = function()
                return navbar.show_labels
            end,
            keep_menu_open = true,
            callback = function(touchmenu)
                local dlg
                dlg = InputDialog:new {
                    title = _("Label font size"),
                    input = tostring(navbar.label_font_size),
                    hint = _("Enter font size (5-30)"),
                    buttons = {
                        {
                            {
                                text = _("Cancel"),
                                callback = function()
                                    UIManager:close(dlg)
                                end,
                            },
                            {
                                text = _("Set"),
                                is_enter_default = true,
                                callback = function()
                                    local size = tonumber(dlg:getInputText())
                                    if size and size >= 5 and size <= 30 then
                                        navbar.label_font_size = size
                                        self_ref:save()
                                        UIManager:close(dlg)
                                        if touchmenu then
                                            touchmenu:updateItems()
                                        end
                                        if plugin then
                                            plugin:refresh()
                                        end
                                    end
                                end,
                            },
                        },
                    },
                }
                UIManager:show(dlg)
                dlg:onShowKeyboard()
            end,
        },
        {
            text = _("Show top divider"),
            checked_func = function()
                return navbar.show_top_border
            end,
            callback = function()
                navbar.show_top_border = not navbar.show_top_border
                self_ref:save()
                if plugin then
                    plugin:refresh()
                end
            end,
        },
        {
            text = _("Show top gap"),
            checked_func = function()
                return navbar.show_top_gap
            end,
            callback = function()
                navbar.show_top_gap = not navbar.show_top_gap
                self_ref:save()
                if plugin then
                    plugin:refresh()
                end
            end,
        },
        {
            text = _("Show in standalone views"),
            checked_func = function()
                return navbar.show_in_standalone
            end,
            callback = function()
                navbar.show_in_standalone = not navbar.show_in_standalone
                self_ref:save()
                if plugin then
                    plugin:refresh()
                end
            end,
        },
        {
            text = _("Active tab"),
            sub_item_table = {
                {
                    text = _("Enable styling"),
                    checked_func = function()
                        return navbar.active_tab_styling
                    end,
                    callback = function()
                        navbar.active_tab_styling = not navbar.active_tab_styling
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Bold"),
                    enabled_func = function()
                        return navbar.active_tab_styling
                    end,
                    checked_func = function()
                        return navbar.active_tab_bold
                    end,
                    callback = function()
                        navbar.active_tab_bold = not navbar.active_tab_bold
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Underline"),
                    enabled_func = function()
                        return navbar.active_tab_styling
                    end,
                    checked_func = function()
                        return navbar.active_tab_underline
                    end,
                    callback = function()
                        navbar.active_tab_underline = not navbar.active_tab_underline
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text_func = function()
                        return _("Underline location: ") .. (navbar.underline_above and _("above") or _("below"))
                    end,
                    enabled_func = function()
                        return navbar.active_tab_styling and navbar.active_tab_underline
                    end,
                    callback = function()
                        navbar.underline_above = not navbar.underline_above
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Colored"),
                    enabled_func = function()
                        return navbar.active_tab_styling
                    end,
                    checked_func = function()
                        return navbar.colored
                    end,
                    callback = function()
                        navbar.colored = not navbar.colored
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text_func = function()
                        local color = kaleido_colors[navbar.active_color_index + 1] or kaleido_colors[1]
                        return _("Color: ") .. color.name
                    end,
                    enabled_func = function()
                        return navbar.active_tab_styling and navbar.colored and Screen:isColorScreen()
                    end,
                    sub_item_table = (function()
                        local items = {}
                        for i, color in ipairs(kaleido_colors) do
                            table.insert(items, {
                                text = _(color.name),
                                checked_func = function()
                                    return navbar.active_color_index == i - 1
                                end,
                                callback = function()
                                    navbar.active_color_index = i - 1
                                    self_ref:save()
                                    if plugin then
                                        plugin:refresh()
                                    end
                                end,
                            })
                        end
                        return items
                    end)(),
                },
            },
        },
        {
            text = _("Tabs"),
            sub_item_table = {
                {
                    text = _("Arrange tabs"),
                    keep_menu_open = true,
                    callback = function(touchmenu)
                        local sort_items = {}
                        local custom_by_id = {}
                        for __, ct in ipairs(navbar.custom_tabs) do
                            custom_by_id[ct.id] = ct.label
                        end
                        for __, id in ipairs(navbar.tab_order) do
                            local label
                            if custom_by_id[id] then
                                label = custom_by_id[id]
                            elseif id == "books" then
                                label = self_ref:getBooksLabel()
                            elseif id == "page_left" then
                                label = _("Prev")
                            elseif id == "page_right" then
                                label = _("Next")
                            else
                                label = _(id:gsub("^%l", string.upper))
                            end
                            table.insert(sort_items, {
                                text = label,
                                orig_item = id,
                                dim = not navbar.show_tabs[id],
                            })
                        end
                        UIManager:show(SortWidget:new {
                            title = _("Arrange navigation bar tabs"),
                            item_table = sort_items,
                            callback = function()
                                for i, item in ipairs(sort_items) do
                                    navbar.tab_order[i] = item.orig_item
                                end
                                self_ref:save()
                                if touchmenu then
                                    touchmenu:updateItems()
                                end
                                if plugin then
                                    plugin:refresh()
                                end
                            end,
                        })
                    end,
                },
                {
                    text = _("Books"),
                    checked_func = function()
                        return navbar.show_tabs.books
                    end,
                    callback = function()
                        navbar.show_tabs.books = not navbar.show_tabs.books
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Manga"),
                    checked_func = function()
                        return navbar.show_tabs.manga
                    end,
                    callback = function()
                        navbar.show_tabs.manga = not navbar.show_tabs.manga
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("News"),
                    checked_func = function()
                        return navbar.show_tabs.news
                    end,
                    callback = function()
                        navbar.show_tabs.news = not navbar.show_tabs.news
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Continue"),
                    checked_func = function()
                        return navbar.show_tabs.continue
                    end,
                    callback = function()
                        navbar.show_tabs.continue = not navbar.show_tabs.continue
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("History"),
                    checked_func = function()
                        return navbar.show_tabs.history
                    end,
                    callback = function()
                        navbar.show_tabs.history = not navbar.show_tabs.history
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Favorites"),
                    checked_func = function()
                        return navbar.show_tabs.favorites
                    end,
                    callback = function()
                        navbar.show_tabs.favorites = not navbar.show_tabs.favorites
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Collections"),
                    checked_func = function()
                        return navbar.show_tabs.collections
                    end,
                    callback = function()
                        navbar.show_tabs.collections = not navbar.show_tabs.collections
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Z-Lib"),
                    checked_func = function()
                        return navbar.show_tabs.zlib
                    end,
                    callback = function()
                        navbar.show_tabs.zlib = not navbar.show_tabs.zlib
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Anna's Archive"),
                    checked_func = function()
                        return navbar.show_tabs.annas
                    end,
                    callback = function()
                        navbar.show_tabs.annas = not navbar.show_tabs.annas
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("AppStore"),
                    checked_func = function()
                        return navbar.show_tabs.appstore
                    end,
                    callback = function()
                        navbar.show_tabs.appstore = not navbar.show_tabs.appstore
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("OPDS"),
                    checked_func = function()
                        return navbar.show_tabs.opds
                    end,
                    callback = function()
                        navbar.show_tabs.opds = not navbar.show_tabs.opds
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Reading stats"),
                    checked_func = function()
                        return navbar.show_tabs.stats
                    end,
                    callback = function()
                        navbar.show_tabs.stats = not navbar.show_tabs.stats
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Exit"),
                    checked_func = function()
                        return navbar.show_tabs.exit
                    end,
                    callback = function()
                        navbar.show_tabs.exit = not navbar.show_tabs.exit
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Sleep"),
                    checked_func = function()
                        return navbar.show_tabs.sleep
                    end,
                    callback = function()
                        navbar.show_tabs.sleep = not navbar.show_tabs.sleep
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Restart"),
                    checked_func = function()
                        return navbar.show_tabs.restart
                    end,
                    callback = function()
                        navbar.show_tabs.restart = not navbar.show_tabs.restart
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Previous page"),
                    checked_func = function()
                        return navbar.show_tabs.page_left
                    end,
                    callback = function()
                        navbar.show_tabs.page_left = not navbar.show_tabs.page_left
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
                {
                    text = _("Next page"),
                    checked_func = function()
                        return navbar.show_tabs.page_right
                    end,
                    callback = function()
                        navbar.show_tabs.page_right = not navbar.show_tabs.page_right
                        self_ref:save()
                        if plugin then
                            plugin:refresh()
                        end
                    end,
                },
            },
        },
        {
            text = _("Custom tabs"),
            sub_item_table_func = function()
                local items = {}

                for i, ct in ipairs(navbar.custom_tabs) do
                    local idx = i
                    table.insert(items, {
                        text_func = function()
                            return ct.label
                        end,
                        checked_func = function()
                            return navbar.show_tabs[ct.id]
                        end,
                        callback = function()
                            navbar.show_tabs[ct.id] = not navbar.show_tabs[ct.id]
                            self_ref:save()
                            if plugin then
                                plugin:refresh()
                            end
                        end,
                        hold_callback = function(touchmenu)
                            UIManager:show(ConfirmBox:new {
                                text = _("Remove tab '") .. ct.label .. _("'?"),
                                ok_callback = function()
                                    navbar.show_tabs[ct.id] = nil
                                    for j = #navbar.tab_order, 1, -1 do
                                        if navbar.tab_order[j] == ct.id then
                                            table.remove(navbar.tab_order, j)
                                        end
                                    end
                                    table.remove(navbar.custom_tabs, idx)
                                    self_ref:save()
                                    if touchmenu then
                                        touchmenu:updateItems()
                                    end
                                    if plugin then
                                        plugin:refresh()
                                    end
                                end,
                            })
                        end,
                    })
                end

                table.insert(items, {
                    text = _("+ Add folder tab"),
                    separator = true,
                    callback = function(touchmenu)
                        local old_show_flat_view = FileChooser.show_flat_view
                        FileChooser.show_flat_view = false
                        local flat_view_restored = false
                        local function restoreFlatView()
                            if flat_view_restored then return end
                            flat_view_restored = true
                            FileChooser.show_flat_view = old_show_flat_view
                        end

                        local path_chooser = PathChooser:new {
                            select_file = false,
                            show_files = false,
                            path = G_reader_settings:readSetting("lastdir") or "/",
                            onConfirm = function(dir_path)
                                restoreFlatView()
                                local icon_dlg
                                icon_dlg = InputDialog:new {
                                    title = _("Icon name"),
                                    hint = T(
                                        _("Place %1.svg or %1.png in %2, then enter %1 with or without the extension."),
                                        "my_icon",
                                        DataStorage:getDataDir() .. "/icons"
                                    ),
                                    input = "appbar.filebrowser",
                                    buttons = {
                                        {
                                            {
                                                text = _("Cancel"),
                                                callback = function()
                                                    UIManager:close(icon_dlg)
                                                end,
                                            },
                                            {
                                                text = _("Next"),
                                                is_enter_default = true,
                                                callback = function()
                                                    local icon = icon_dlg:getInputText()
                                                    if not icon or icon == "" then
                                                        icon = "appbar.filebrowser"
                                                    end
                                                    UIManager:close(icon_dlg)
                                                    local util = require("util")
                                                    local folder_name = select(2, util.splitFilePathName(dir_path))
                                                    local label_dlg
                                                    label_dlg = InputDialog:new {
                                                        title = _("Tab label"),
                                                        input = folder_name or "Folder",
                                                        buttons = {
                                                            {
                                                                {
                                                                    text = _("Cancel"),
                                                                    callback = function()
                                                                        UIManager:close(label_dlg)
                                                                    end,
                                                                },
                                                                {
                                                                    text = _("Add tab"),
                                                                    is_enter_default = true,
                                                                    callback = function()
                                                                        local label = label_dlg:getInputText()
                                                                            or folder_name
                                                                            or "Folder"
                                                                        UIManager:close(label_dlg)
                                                                        local new_id = "folder_"
                                                                            .. dir_path:gsub("[^%w]", "_")
                                                                        local new_ct = {
                                                                            id = new_id,
                                                                            label = label,
                                                                            icon = icon,
                                                                            source = "folder",
                                                                            folder_path = dir_path,
                                                                        }
                                                                        commitCustomTab(new_ct)
                                                                        if touchmenu then
                                                                            touchmenu:updateItems()
                                                                        end
                                                                        if plugin then
                                                                            plugin:refresh()
                                                                        end
                                                                        UIManager:show(
                                                                            InfoMessage:new {
                                                                                text = _("Folder tab added."),
                                                                                timeout = 2,
                                                                            }
                                                                        )
                                                                    end,
                                                                },
                                                            },
                                                        },
                                                    }
                                                    UIManager:show(label_dlg)
                                                    label_dlg:onShowKeyboard()
                                                end,
                                            },
                                        },
                                    },
                                }
                                UIManager:show(icon_dlg)
                                icon_dlg:onShowKeyboard()
                            end,
                        }
                        local original_onCloseWidget = path_chooser.onCloseWidget
                        function path_chooser:onCloseWidget(...)
                            restoreFlatView()
                            if original_onCloseWidget then
                                return original_onCloseWidget(self, ...)
                            end
                        end
                        UIManager:show(path_chooser)
                    end,
                })

                table.insert(items, {
                    text = _("+ Add action tab"),
                    callback = function(touchmenu)
                        local section_list = {
                            { "general", _("General") },
                            { "device", _("Device") },
                            { "screen", _("Screen and lights") },
                            { "filemanager", _("File browser") },
                            { "reader", _("Reader") },
                            { "rolling", _("Reflowable documents") },
                            { "paging", _("Fixed layout documents") },
                        }
                        pcall(function() Dispatcher:init() end)
                        local settingsList
                        pcall(function()
                            local fn_idx = 1
                            while true do
                                local name, val = debug.getupvalue(Dispatcher.registerAction, fn_idx)
                                if not name then break end
                                if name == "settingsList" then settingsList = val end
                                fn_idx = fn_idx + 1
                            end
                        end)
                        if not settingsList then
                            UIManager:show(InfoMessage:new {
                                text = _("No Dispatcher actions available."),
                                timeout = 2,
                            })
                            return
                        end
                        local function makeLabelIconDialog(action_key, default_label)
                            local label_dlg
                            label_dlg = InputDialog:new {
                                title = _("Tab label"),
                                input = default_label,
                                buttons = {
                                    {
                                        {
                                            text = _("Cancel"),
                                            callback = function()
                                                UIManager:close(label_dlg)
                                            end,
                                        },
                                        {
                                            text = _("Next"),
                                            is_enter_default = true,
                                            callback = function()
                                                local label = label_dlg:getInputText()
                                                    or default_label
                                                UIManager:close(label_dlg)
                                                local icon_dlg
                                                icon_dlg = InputDialog:new {
                                                    title = _("Icon name"),
                                                    hint = T(
                                                        _("Place %1.svg or %1.png in %2"),
                                                        "my_icon",
                                                        DataStorage:getDataDir() .. "/icons"
                                                    ),
                                                    input = "lightning",
                                                    buttons = {
                                                        {
                                                            {
                                                                text = _("Cancel"),
                                                                callback = function()
                                                                    UIManager:close(icon_dlg)
                                                                end,
                                                            },
                                                            {
                                                                text = _("Add tab"),
                                                                is_enter_default = true,
                                                                callback = function()
                                                                    local icon = icon_dlg:getInputText()
                                                                        or "lightning"
                                                                    UIManager:close(icon_dlg)
                                                                    local new_id = "action_" .. action_key
                                                                    local new_ct = {
                                                                        id = new_id,
                                                                        label = label,
                                                                        icon = icon,
                                                                        source = "dispatcher",
                                                                        dispatcher_action = action_key,
                                                                    }
                                                                    commitCustomTab(new_ct)
                                                                    if touchmenu then
                                                                        touchmenu:updateItems()
                                                                    end
                                                                end,
                                                            },
                                                        },
                                                    },
                                                }
                                                UIManager:show(icon_dlg)
                                                icon_dlg:onShowKeyboard()
                                            end,
                                        },
                                    },
                                },
                            }
                            UIManager:show(label_dlg)
                            label_dlg:onShowKeyboard()
                        end
                        local function openSectionActions(section_key, section_title)
                            local action_buttons = {}
                            for key, action in pairs(settingsList) do
                                if action[section_key] and action.condition ~= false and action.title then
                                    local ai = { text = action.title, action_key = key }
                                    table.insert(action_buttons, {
                                        {
                                            text = ai.text,
                                            callback = function()
                                                makeLabelIconDialog(ai.action_key, ai.text)
                                            end,
                                        },
                                    })
                                end
                            end
                            if #action_buttons == 0 then return end
                            table.sort(action_buttons, function(a, b) return a[1].text < b[1].text end)
                            table.insert(action_buttons, {
                                {
                                    text = _("Cancel"),
                                    callback = function() end,
                                },
                            })
                            UIManager:show(ButtonDialog:new {
                                title = section_title,
                                title_align = "center",
                                buttons = action_buttons,
                            })
                        end
                         local section_dlg
                        local section_buttons = {}
                        for _, section in ipairs(section_list) do
                            local section_key = section[1]
                            local section_title = section[2]
                            local count = 0
                            for key, action in pairs(settingsList) do
                                if action[section_key] and action.condition ~= false and action.title then
                                    count = count + 1
                                end
                            end
                            if count > 0 then
                                table.insert(section_buttons, {
                                    {
                                        text = section_title .. " (" .. count .. ")",
                                        callback = function()
                                            UIManager:close(section_dlg)
                                            openSectionActions(section_key, section_title)
                                        end,
                                    },
                                })
                            end
                        end
                        if #section_buttons == 0 then
                            UIManager:show(InfoMessage:new {
                                text = _("No Dispatcher actions available."),
                                timeout = 2,
                            })
                            return
                        end
                        table.insert(section_buttons, {
                            {
                                text = _("Cancel"),
                                callback = function() end,
                            },
                        })
                        section_dlg = ButtonDialog:new {
                            title = _("Select action section"),
                            title_align = "center",
                            buttons = section_buttons,
                        }
                        UIManager:show(section_dlg)
                    end,
                })

                table.insert(items, {
                    text = _("+ Add plugin tab"),
                    callback = function(touchmenu)
                        local ReaderUI = require("apps/reader/readerui")
                        local ui = ReaderUI.instance or FileManager.instance
                        if not ui then
                            UIManager:show(InfoMessage:new {
                                text = _("No reader or file manager instance available."),
                                timeout = 2,
                            })
                            return
                        end
                        local plugin_items = {}
                        local seen = {}
                        local native_keys = {
                            screenshot=true, menu=true, history=true, bookinfo=true,
                            collections=true, filesearcher=true, folder_shortcuts=true,
                            languagesupport=true, dictionary=true, wikipedia=true,
                            devicestatus=true, devicelistener=true, networklistener=true,
                            -- ReaderUI core modules
                            activityindicator=true, annotation=true, back=true,
                            bookmark=true, config=true, crelistener=true,
                            cropping=true, font=true, gotopage=true, handmade=true,
                            highlight=true, hinting=true, keyselection=true,
                            koptlistener=true, link=true, pagemap=true,
                            paging=true, panning=true, rolling=true,
                            scrolling=true, search=true, status=true,
                            styletweak=true, thumbnail=true, toc=true,
                            typeset=true, typography=true, userhyph=true,
                            view=true, zooming=true,
                        }
                        local ui_val_to_key = {}
                        for k, v in pairs(ui) do
                            if type(k) == "string" and type(v) == "table" then
                                ui_val_to_key[v] = k
                            end
                        end

                        local function find_menu_action(val)
                            if type(val.addToMainMenu) ~= "function" then return nil, nil end
                            local probe = {}
                            local ok = pcall(function() val:addToMainMenu(probe) end)
                            if not ok then return nil, nil end

                            local function scan(tbl, depth)
                                if depth > 4 or type(tbl) ~= "table" then return nil, nil end
                                for pkey, entry in pairs(tbl) do
                                    if type(entry) == "table" then
                                        local text = entry.text
                                        if type(text) ~= "string" and type(entry.text_func) == "function" then
                                            local ok_t, t = pcall(entry.text_func)
                                            if ok_t and type(t) == "string" then text = t end
                                        end
                                        if type(entry.callback) == "function"
                                            and type(text) == "string" and text ~= "" then
                                            return pkey, text
                                        end
                                        if type(entry.sub_item_table) == "table" then
                                            local mk, mt = scan(entry.sub_item_table, depth + 1)
                                            if mk then return mk, mt end
                                        end
                                        if type(entry.sub_item_table_func) == "function" then
                                            local ok_s, subt = pcall(entry.sub_item_table_func)
                                            if ok_s and type(subt) == "table" then
                                                local mk, mt = scan(subt, depth + 1)
                                                if mk then return mk, mt end
                                            end
                                        end
                                    end
                                end
                                return nil, nil
                            end

                            return scan(probe, 1)
                        end

                        local function collect_plugin(ui_key, val)
                            if type(ui_key) ~= "string" or type(val) ~= "table" then return end
                            if native_keys[ui_key] or seen[ui_key] then return end
                            if type(val.name) ~= "string" and not val.addToMainMenu then return end

                            local menu_key, menu_text = find_menu_action(val)
                            local method
                            local launch_methods = { "onShow", "show", "open", "launch", "onOpen", "showDialog", "onShowDialog" }
                            for _, m in ipairs(launch_methods) do
                                if type(val[m]) == "function" then
                                    method = m
                                    break
                                end
                            end

                            if menu_key or method then
                                seen[ui_key] = true
                                table.insert(plugin_items, {
                                    text = menu_text or val.fullname or val.name or ui_key,
                                    plugin_name = ui_key,
                                    menu_key = menu_key,
                                    plugin_method = method,
                                })
                            end
                        end

                        -- Include known common plugins even if UI key/name resolution is odd
                        local fm2 = FileManager.instance
                        local reader2 = nil
                        pcall(function() reader2 = require("apps/reader/readerui").instance end)
                        local known = {
                            { key = "bookshelf", label = "Bookshelf" },
                            { key = "coverbrowser", label = "Cover Browser" },
                            { key = "calibre", label = "Calibre" },
                            { key = "opds", label = "OPDS" },
                            { key = "statistics", label = "Statistics" },
                            { key = "readtimer", label = "Read timer" },
                            { key = "bookshortcuts", label = "Book shortcuts" },
                            { key = "wallabag", label = "Wallabag" },
                            { key = "newsdownloader", label = "News downloader" },
                            { key = "texteditor", label = "Text editor" },
                            { key = "terminal", label = "Terminal" },
                            { key = "profiles", label = "Profiles" },
                            { key = "archiveviewer", label = "Archive viewer" },
                            { key = "autoturn", label = "Auto turn" },
                            { key = "autowarmth", label = "Auto warmth" },
                            { key = "batterystat", label = "Battery stats" },
                            { key = "docsettingtweak", label = "Doc settings tweak" },
                            { key = "exporter", label = "Exporter" },
                            { key = "gestures", label = "Gestures" },
                            { key = "hotkeys", label = "Hotkeys" },
                            { key = "httpinspector", label = "HTTP inspector" },
                            { key = "japanese", label = "Japanese" },
                            { key = "keepalive", label = "Keep alive" },
                            { key = "kosync", label = "KOReader Sync" },
                            { key = "movetoarchive", label = "Move to archive" },
                            { key = "perceptionexpander", label = "Perception expander" },
                            { key = "qrclipboard", label = "QR clipboard" },
                            { key = "systemstat", label = "System stats" },
                            { key = "vocabbuilder", label = "Vocabulary builder" },
                        }
                        local function try_known(from_ui)
                            if not from_ui then return end
                            for _, k in ipairs(known) do
                                local pv = from_ui[k.key]
                                if pv and type(pv) == "table" and not seen[k.key] then
                                    local menu_key, menu_text = find_menu_action(pv)
                                    local method = k.method
                                    if not method then
                                        for _, m in ipairs({ "onShow", "show", "open", "launch", "onOpen", "showDialog", "onShowDialog" }) do
                                            if type(pv[m]) == "function" then method = m break end
                                        end
                                    end
                                    if menu_key or method then
                                        seen[k.key] = true
                                        table.insert(plugin_items, {
                                            text = menu_text or k.label,
                                            plugin_name = k.key,
                                            menu_key = menu_key,
                                            plugin_method = method,
                                        })
                                    end
                                end
                            end
                        end
                        try_known(fm2)
                        try_known(reader2)

                        -- Scan ui array entries
                        for i = 1, #ui do
                            local val = ui[i]
                            local ui_key = ui_val_to_key[val]
                            if not ui_key then
                                for k, v in pairs(ui) do
                                    if v == val and type(k) == "string" then
                                        ui_key = k
                                        break
                                    end
                                end
                            end
                            collect_plugin(ui_key, val)
                        end

                        -- Also scan named ui fields (some plugins/modules are only exposed as ui[key])
                        for k, v in pairs(ui) do
                            if type(k) == "string" and type(v) == "table" then
                                collect_plugin(k, v)
                            end
                        end
                        if #plugin_items == 0 then
                            UIManager:show(InfoMessage:new {
                                text = _("No launchable plugins found."),
                                timeout = 2,
                            })
                            return
                        end
                        table.sort(plugin_items, function(a, b) return a.text < b.text end)
                        local plugin_dlg
                        local plugin_buttons = {}
                        for _i, pi in ipairs(plugin_items) do
                            table.insert(plugin_buttons, {
                                {
                                    text = pi.text,
                                    callback = function()
                                        UIManager:close(plugin_dlg)
                                                local label_dlg
                                                label_dlg = InputDialog:new {
                                                    title = _("Tab label"),
                                                    input = pi.text,
                                                    buttons = {
                                                        {
                                                            {
                                                                text = _("Cancel"),
                                                                callback = function()
                                                                    UIManager:close(label_dlg)
                                                                end,
                                                            },
                                                            {
                                                                text = _("Next"),
                                                                is_enter_default = true,
                                                                callback = function()
                                                                    local label = label_dlg:getInputText()
                                                                        or pi.text
                                                                    UIManager:close(label_dlg)
                                                                    local icon_dlg
                                                                    icon_dlg = InputDialog:new {
                                                                        title = _("Icon name"),
                                                                        hint = T(
                                                                            _("Place %1.svg or %1.png in %2"),
                                                                            "my_icon",
                                                                            DataStorage:getDataDir() .. "/icons"
                                                                        ),
                                                                        input = "appbar.plugins",
                                                                        buttons = {
                                                                            {
                                                                                {
                                                                                    text = _("Cancel"),
                                                                                    callback = function()
                                                                                        UIManager:close(icon_dlg)
                                                                                    end,
                                                                                },
                                                                                {
                                                                                    text = _("Add tab"),
                                                                                    is_enter_default = true,
                                                                                    callback = function()
                                                                                        local icon = icon_dlg:getInputText()
                                                                                            or "appbar.plugins"
                                                                                        UIManager:close(icon_dlg)
                                                                                        local new_id = "plugin_"
                                                                                            .. pi.plugin_name
                                                                                        local new_ct = {
                                                                                            id = new_id,
                                                                                            label = label,
                                                                                            icon = icon,
                                                                                            source = "plugin",
                                                                                            plugin_key = pi.plugin_name,
                                                                                            menu_key = pi.menu_key,
                                                                                            plugin_method = pi.plugin_method,
                                                                                        }
                                                                                        commitCustomTab(new_ct)
                                                                                        if touchmenu then
                                                                                            touchmenu:updateItems()
                                                                                        end
                                                                                    end,
                                                                                },
                                                                            },
                                                                        },
                                                                    }
                                                                    UIManager:show(icon_dlg)
                                                                    icon_dlg:onShowKeyboard()
                                                                end,
                                                            },
                                                        },
                                                    },
                                                }
                                                UIManager:show(label_dlg)
                                                label_dlg:onShowKeyboard()
                                            end,
                                        },
                                    })
                                end
                                table.insert(plugin_buttons, {
                                    {
                                        text = _("Cancel"),
                                        callback = function() end,
                                    },
                                })
                                plugin_dlg = ButtonDialog:new {
                                    title = _("Select plugin"),
                                    title_align = "center",
                                    buttons = plugin_buttons,
                                }
                                UIManager:show(plugin_dlg)
                    end,
                })

                return groupMenuItems(items)
            end,
        },
        {
            text = _("Refresh navigation bar"),
            separator = true,
            callback = function()
                if plugin then
                    plugin:refresh()
                end
            end,
        },
    }
end

function SettingsManager:getBooksLabel()
    return self.settings.navbar.books_label ~= "" and self.settings.navbar.books_label or "Books"
end

return SettingsManager
