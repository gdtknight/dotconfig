local wezterm = require("wezterm")
local config = wezterm.config_builder()

local is_mac = wezterm.target_triple:find("apple%-darwin") ~= nil
local is_linux = wezterm.target_triple:find("linux") ~= nil

-- TERM & Shell UX
config.term = "xterm-256color"
config.enable_tab_bar = false
config.audible_bell = "Disabled"
config.scrollback_lines = 10000

-- Rendering & Input
config.max_fps = 120
config.animation_fps = 60
config.use_ime = true
config.send_composed_key_when_left_alt_is_pressed = false
config.send_composed_key_when_right_alt_is_pressed = false

-- 테마 (Coolnight)
config.colors = {
	foreground = "#CBE0F0",
	background = "#011423",

	cursor_bg = "#47FF9C",
	cursor_border = "#47FF9C",
	cursor_fg = "#011423",

	selection_bg = "#033259",
	selection_fg = "#CBE0F0",

	ansi = {
		"#214969", -- black
		"#E52E2E", -- red
		"#44FFB1", -- green
		"#FFE073", -- yellow
		"#0FC5ED", -- blue
		"#A277FF", -- magenta
		"#24EAF7", -- cyan
		"#CBE0F0", -- white
	},

	brights = {
		"#214969", -- bright black
		"#E52E2E", -- bright red
		"#44FFB1", -- bright green
		"#FFE073", -- bright yellow
		"#A277FF", -- bright blue
		"#A277FF", -- bright magenta
		"#24EAF7", -- bright cyan
		"#FFFFFF", -- bright white
	},
}

-- 창 (Rectangle 등 창 관리자 호환을 위해 폰트 크기 변경 시 창 크기 고정)
config.window_decorations = "RESIZE"
config.adjust_window_size_when_changing_font_size = false
config.window_padding = {
	left = 4,
	right = 4,
	top = 4,
	bottom = 4,
}
config.window_background_opacity = 0.88

if is_mac then
	config.macos_window_background_blur = 0
	config.font_size = 12.0
elseif is_linux then
	config.font_size = 11.5
else
	config.font_size = 12.0
end

-- 폰트 (영문/아이콘: ComicShannsMono, 한글 고정폭 폴백: D2KodingLigature)
config.font = wezterm.font_with_fallback({
	"ComicShannsMono Nerd Font",
	"D2KodingLigature Nerd Font",
})

-- 키바인딩 (터미널 앱·AI CLI 입력 충돌 방지 및 멀티라인 지원)
config.keys = {
	{
		key = "Enter",
		mods = "ALT",
		action = wezterm.action.DisableDefaultAssignment,
	},
	{
		key = "Enter",
		mods = "SHIFT",
		action = wezterm.action.SendString("\x1b\r"),
	},
}

return config
