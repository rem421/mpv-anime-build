local Element = require('elements/Element')

---@alias TopBarButtonProps {icon: string; hover_fg?: string; hover_bg?: string; command: (fun():string)}

---@class TopBar : Element
local TopBar = class(Element)

function TopBar:new() return Class.new(self) --[[@as TopBar]] end
function TopBar:init()
	Element.init(self, 'top_bar', {render_order = 4})
	self.size = 0
	self.alt_title_size = 0
	self.chapter_size = 0
	self.titles_spacing = 1
	self.icon_size, self.font_size, self.title_by = 1, 1, 1
	self.show_alt_as_main = false
	self.main_title, self.alt_title = nil, nil
	---@type table<string, string|nil>
	self.render_titles = {}
	---@type {index: number; title: string}|nil
	self.current_chapter = nil

	local function maximized_command()
		if state.platform == 'windows' then
			mp.command(state.border
				and (state.fullscreen and 'set fullscreen no;cycle window-maximized' or 'cycle window-maximized')
				or 'set window-maximized no;cycle fullscreen')
		else
			mp.command(state.fullormaxed and 'set fullscreen no;set window-maximized no' or 'set window-maximized yes')
		end
	end

	local close = {icon = 'close', hover_bg = '2311e8', hover_fg = 'ffffff', command = function() mp.command('quit') end}
	local max = {icon = 'crop_square', command = maximized_command}
	local min = {icon = 'minimize', command = function() mp.command('cycle window-minimized') end}
	self.buttons = options.top_bar_controls == 'left' and {close, max, min} or {min, max, close}

	self:register_observers()
	self:decide_enabled()
	self:update_dimensions()
end

---@return string|nil
local function expand_template(template)
	-- escape ASS, and strip newlines and trailing slashes and trim whitespace
	local tmp = mp.command_native({'expand-text', template}):gsub('\\n', ' '):gsub('[\\%s]+$', ''):gsub('^%s+', '')
	return tmp and tmp ~= '' and ass_escape(tmp) or nil
end

function TopBar:add_template_listener(template, callback)
	local props = get_expansion_props(template)
	for prop, _ in pairs(props) do
		self:observe_mp_property(prop, 'native', callback)
	end
	if not next(props) then callback() end
end

function TopBar:register_observers()
	-- Main title
	if #options.top_bar_title > 0 and options.top_bar_title ~= 'no' then
		if options.top_bar_title == 'yes' then
			local template = nil
			local function update_main_title()
				self.main_title = expand_template(template)
				self:update_render_titles()
			end
			local function remove_template_listener(callback) mp.unobserve_property(callback) end

			self:observe_mp_property('title', 'string', function(_, title)
				remove_template_listener(update_main_title)
				template = title
				if template then
					if template:sub(-6) == ' - mpv' then template = template:sub(1, -7) end
					self:add_template_listener(template, update_main_title)
				end
			end)
		elseif type(options.top_bar_title) == 'string' then
			self:add_template_listener(options.top_bar_title, function()
				self.main_title = expand_template(options.top_bar_title)
				self:update_render_titles()
			end)
		end
	end

	-- Alt title
	if #options.top_bar_alt_title > 0 and options.top_bar_alt_title ~= 'no' then
		self:add_template_listener(options.top_bar_alt_title, function()
			self.alt_title = expand_template(options.top_bar_alt_title)
			self:update_render_titles()
		end)
	end
end

function TopBar:decide_enabled()
	if options.top_bar == 'no-border' then
		self.enabled = not state.border or state.title_bar == false or state.fullscreen
	else
		self.enabled = options.top_bar == 'always'
	end
	self.enabled = self.enabled and (options.top_bar_controls or options.top_bar_title ~= 'no' or state.has_playlist)
end

-- Set titles. Both have to be passed at the same time so that they can be normalized & deduplicated.
function TopBar:update_render_titles()
	local main, alt = self.main_title, self.alt_title

	if main == 'No file' then
		main = t('No file')
	end

	-- Fall back to alt title if main is empty
	if not main or main == '' then
		main, alt = alt, nil
	end

	-- Deduplicate the main and alt titles by checking if one completely
	-- contains the other, and using only the longer one.
	if main and alt and not self.show_alt_as_main then
		local longer_title, shorter_title
		if #main < #alt then
			longer_title, shorter_title = alt, main
		else
			longer_title, shorter_title = main, alt
		end

		local escaped_shorter_title = regexp_escape(shorter_title --[[@as string]])
		if string.match(longer_title --[[@as string]], escaped_shorter_title) then
			main, alt = longer_title, nil
		end
	end

	if self.show_alt_as_main and alt and alt ~= '' then
		main, alt = alt, nil
	end

	self.render_titles.main, self.render_titles.alt = main, alt
	self:update_dimensions()
	request_render()
end

function TopBar:select_current_chapter()
	local current_chapter_index = self.current_chapter and self.current_chapter.index
	local current_chapter
	if state.time and state.chapters then
		_, current_chapter = itable_find(state.chapters, function(c) return state.time >= c.time end, #state.chapters, 1)
	end
	local new_chapter_index = current_chapter and current_chapter.index
	if current_chapter_index ~= new_chapter_index then
		self.current_chapter = current_chapter
		if itable_has(config.top_bar_flash_on, 'chapter') then
			self:flash()
		end
		self:update_dimensions()
	end
end

function TopBar:update_dimensions()
	self.size = round(options.top_bar_size * state.scale)
	self.title_spacing = round(1 * state.scale)
	self.icon_size = round(self.size * 0.5)
	self.font_size = math.floor((self.size - (math.ceil(self.size * 0.25) * 2)) * options.font_scale)
	self.alt_title_size = round(self.font_size * 1.2)
	self.chapter_size = round(self.font_size * 1.1)
	local window_border_size = Elements:v('window_border', 'size', 0)
	local min_hitbox_height = self.size
	if self.render_titles.alt and options.top_bar_alt_title_place == 'below' then
		min_hitbox_height = min_hitbox_height + self.title_spacing + self.alt_title_size
	end
	if self.current_chapter then
		min_hitbox_height = min_hitbox_height + self.title_spacing + self.chapter_size
	end
	self.ax = window_border_size
	self.ay = window_border_size
	self.bx = display.width - window_border_size
	-- We extend the hitbox so that people with low proximity options can still click on chapter button
	self.by = math.max(self.size + round(20 * state.scale) + window_border_size, min_hitbox_height - options.proximity_in)
end

function TopBar:toggle_title()
	if options.top_bar_alt_title_place ~= 'toggle' then return end
	self.show_alt_as_main = not self.show_alt_as_main
	self:update_render_titles()
end

function TopBar:on_prop_time()
	self:select_current_chapter()
end

function TopBar:on_prop_chapters()
	self:select_current_chapter()
end

function TopBar:on_prop_border()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_title_bar()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_fullscreen()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_maximized()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_has_playlist()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_display() self:update_dimensions() end

function TopBar:on_options()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:render()
	local raw_vis = self:get_visibility()
	local curtain_open = Elements.curtain and Elements.curtain.opacity > 0.01
	self._spring = uosc_spring(self._spring, (not curtain_open and raw_vis > 0.12) and 1 or 0, 620, 26)
	local s = self._spring.val
	local visibility = clamp(0, s * 1.45, 1)
	if visibility <= 0.005 then return end
	local ass = assdraw.ass_new()

	-- Silky zero-banding Gaussian top scrim + in-place juicy radial spring pop (no sliding off-screen)
	local top_pad = round(16 * state.scale)
	local side_pad = round(24 * state.scale)
	local appear = (s - 1) * 5.5 * state.scale
	local icon_appear = clamp(0.65, 0.80 + 0.20 * s, 1.08)
	local pill_h = self.size
	-- Ryoku rounded-rectangle geometry (matches system topbar 12px outer / 8px concentric inner radius)
	local pill_r = math.min(state.radius, math.floor(pill_h / 2))
	local inner_inset = round(4 * state.scale)
	local inner_r = math.max(4, pill_r - inner_inset)
	local ax = self.ax + side_pad
	local ay = self.ay + top_pad
	local bx = self.bx - side_pad
	local by = ay + pill_h
	local rest_ay = ay
	local rest_by = by
	local pill_gap = round(8 * state.scale)
	local btn_pad_x = round(4 * state.scale)

	local scrim_pad = round(140 * state.scale)
	uosc_draw_scrim(ass, -scrim_pad, -scrim_pad, display.width + scrim_pad, rest_by + round(16 * state.scale), 42 * state.scale, '000000', visibility * 0.76)

	-- 1. Window controls grouped inside a Ryoku frosted rounded-rectangle pill
	if options.top_bar_controls then
		local is_left = options.top_bar_controls == 'left'
		local btn_slot = round(pill_h * 0.94)
		local win_pill_w = btn_slot * #self.buttons + btn_pad_x * 2
		local win_ax, win_bx
		if is_left then
			win_ax = ax
			win_bx = win_ax + win_pill_w
			ax = win_bx + pill_gap
		else
			win_bx = bx
			win_ax = win_bx - win_pill_w
			bx = win_ax - pill_gap
		end

		if s >= 0.55 then
			add_blur_rect(win_ax, rest_ay, win_bx, rest_by, pill_r, visibility)
		end
		ass:rect(win_ax - appear, ay - appear, win_bx + appear, by + appear, {
			color = bg,
			radius = clamp(4, round(pill_r + appear * 0.4), pill_r + 4),
			border = 1,
			border_color = config.color.window_border,
			opacity = {primary = visibility * config.opacity.controls, border = visibility * 0.45},
		})

		self._btn_hover = self._btn_hover or {}
		local button_ax = win_ax + btn_pad_x
		for idx, button in ipairs(self.buttons) do
			local rect = {ax = button_ax, ay = ay, bx = button_ax + btn_slot, by = by}
			local is_hover = get_point_to_rectangle_proximity(cursor, rect) <= 0
			self._btn_hover[idx] = uosc_spring(self._btn_hover[idx], is_hover and 1 or 0, 740, 26)
			local h = self._btn_hover[idx].val
			local hc = clamp(0, h, 1)

			local hover_bg = button.hover_bg or fg
			local hover_fg = button.hover_fg or fgt
			local button_fg = uosc_lerp_bgr(bgt, hover_fg, hc)
			cursor:zone('primary_click', rect, button.command)

			if hc > 0.02 then
				local pop = appear * 0.7 + 1.4 * h * state.scale
				local dax, day = rect.ax + inner_inset - pop, rect.ay + inner_inset - pop
				local dbx, dby = rect.bx - inner_inset + pop, rect.by - inner_inset + pop
				ass:rect(dax, day, dbx, dby, {
					color = hover_bg,
					radius = inner_r,
					opacity = visibility * 0.95 * hc,
				})
			end

			ass:icon((rect.ax + rect.bx) / 2, (rect.ay + rect.by) / 2, pill_h * (0.46 + 0.08 * h) * icon_appear, button.icon, {
				color = button_fg,
				opacity = visibility,
			})

			button_ax = button_ax + btn_slot
		end
	end

	-- 2. Ryoku Quick Utility Pill ([ 1x Speed | Chapters ]) right next to window controls
	if not state.is_idle and (bx - ax) > round(160 * state.scale) then
		local speed_val = state.speed or 1
		local speed_label = string.format('%.2gx', speed_val)
		local speed_font = round(self.font_size * 0.95)
		local speed_opts = {size = speed_font, bold = true}
		local speed_w = math.max(round(pill_h * 1.15), round(text_width(speed_label, speed_opts) + round(16 * state.scale)))
		local chap_w = round(pill_h * 0.94)
		local util_w = speed_w + chap_w + btn_pad_x * 2
		local util_bx = bx
		local util_ax = util_bx - util_w
		bx = util_ax - pill_gap

		if s >= 0.55 then
			add_blur_rect(util_ax, rest_ay, util_bx, rest_by, pill_r, visibility)
		end
		ass:rect(util_ax - appear, ay - appear, util_bx + appear, by + appear, {
			color = bg,
			radius = clamp(4, round(pill_r + appear * 0.4), pill_r + 4),
			border = 1,
			border_color = config.color.window_border,
			opacity = {primary = visibility * config.opacity.controls, border = visibility * 0.45},
		})

		-- Speed chip (click cycles 1x/1.25x/1.5x/2x, right-click resets to 1x, wheel adjusts ±0.1x)
		local speed_rect = {ax = util_ax + btn_pad_x, ay = ay, bx = util_ax + btn_pad_x + speed_w, by = by}
		local speed_hover = get_point_to_rectangle_proximity(cursor, speed_rect) <= 0
		self._speed_hover = uosc_spring(self._speed_hover, speed_hover and 1 or 0, 740, 26)
		local sh = self._speed_hover.val
		local shc = clamp(0, sh, 1)
		local speed_active = math.abs(speed_val - 1) > 0.01

		cursor:zone('primary_click', speed_rect, function()
			local cur = state.speed or 1
			local next_sp = cur < 1.2 and 1.25 or (cur < 1.45 and 1.5 or (cur < 1.9 and 2.0 or 1.0))
			mp.set_property_native('speed', next_sp)
		end)
		cursor:zone('secondary_click', speed_rect, function() mp.set_property_native('speed', 1) end)
		cursor:zone('wheel_up', speed_rect, function() mp.set_property_native('speed', clamp(0.25, (state.speed or 1) + 0.1, 4)) end)
		cursor:zone('wheel_down', speed_rect, function() mp.set_property_native('speed', clamp(0.25, (state.speed or 1) - 0.1, 4)) end)

		local sp_hl = math.max(shc, speed_active and 0.88 or 0)
		if sp_hl > 0.02 then
			local pop = appear * 0.7 + 1.4 * sh * state.scale
			local dax, day = speed_rect.ax + inner_inset - pop, speed_rect.ay + inner_inset - pop
			local dbx, dby = speed_rect.bx - inner_inset + pop, speed_rect.by - inner_inset + pop
			ass:rect(dax, day, dbx, dby, {
				color = fg,
				radius = inner_r,
				opacity = visibility * 0.94 * sp_hl,
			})
		end
		ass:txt((speed_rect.ax + speed_rect.bx) / 2, (speed_rect.ay + speed_rect.by) / 2, 5, speed_label, {
			size = round(speed_font * (1 + 0.06 * sh) * icon_appear),
			bold = true,
			color = uosc_lerp_bgr(bgt, fgt, sp_hl),
			opacity = visibility,
		})

		-- Chapters bookmark icon button (concentric rounded-square hover highlight)
		local chap_rect = {ax = speed_rect.bx, ay = ay, bx = speed_rect.bx + chap_w, by = by}
		local chap_hover = get_point_to_rectangle_proximity(cursor, chap_rect) <= 0
		self._chap_hover = uosc_spring(self._chap_hover, chap_hover and 1 or 0, 740, 26)
		local ch = self._chap_hover.val
		local chc = clamp(0, ch, 1)
		cursor:zone('primary_click', chap_rect, function() mp.command('script-binding uosc/chapters') end)

		if chc > 0.02 then
			local pop = appear * 0.7 + 1.4 * ch * state.scale
			local dax, day = chap_rect.ax + inner_inset - pop, chap_rect.ay + inner_inset - pop
			local dbx, dby = chap_rect.bx - inner_inset + pop, chap_rect.by - inner_inset + pop
			ass:rect(dax, day, dbx, dby, {
				color = fg,
				radius = inner_r,
				opacity = visibility * 0.95 * chc,
			})
		end
		ass:icon((chap_rect.ax + chap_rect.bx) / 2, (chap_rect.ay + chap_rect.by) / 2, pill_h * (0.48 + 0.08 * ch) * icon_appear, 'bookmark', {
			color = uosc_lerp_bgr(bgt, fgt, chc),
			opacity = visibility,
		})
	end

	-- 3. Top-Left Ryoku Rounded-Square Media Button + Clean Floating Bold Title
	local main_title, alt_title = self.render_titles.main, self.render_titles.alt
	if main_title or state.has_playlist then
		local title_ax, title_bx = ax, bx
		local cy = (ay + by) / 2

		-- Leading Ryoku dark frosted rounded-square button (click opens main uosc menu)
		local lead_rect = {ax = title_ax, ay = ay, bx = title_ax + pill_h, by = by}
		local lead_hover = get_point_to_rectangle_proximity(cursor, lead_rect) <= 0
		self._lead_hover = uosc_spring(self._lead_hover, lead_hover and 1 or 0, 740, 26)
		local lh = self._lead_hover.val
		local lhc = clamp(0, lh, 1)
		cursor:zone('primary_click', lead_rect, function() mp.command('script-binding uosc/menu') end)

		if s >= 0.55 then
			add_blur_rect(lead_rect.ax, rest_ay, lead_rect.bx, rest_by, pill_r, visibility)
		end
		local lpop = appear + 2.0 * lh * state.scale
		local dax, day = lead_rect.ax - lpop, lead_rect.ay - lpop
		local dbx, dby = lead_rect.bx + lpop, lead_rect.by + lpop
		local lead_bg = uosc_lerp_bgr(bg, fg, lhc)
		local lead_fg = uosc_lerp_bgr(bgt, fgt, lhc)
		local lead_op = config.opacity.controls + (1 - config.opacity.controls) * lhc
		local lead_bord = visibility * 0.45 * (1 - lhc)
		ass:rect(dax, day, dbx, dby, {
			color = lead_bg,
			radius = clamp(4, round(pill_r + appear * 0.4), pill_r + 4),
			border = lead_bord > 0.02 and 1 or 0,
			border_color = config.color.window_border,
			opacity = lead_bord > 0.02
				and {primary = visibility * lead_op, border = lead_bord}
				or (visibility * lead_op),
		})
		local media_icon = state.is_audio and 'music_note' or 'movie'
		ass:icon((lead_rect.ax + lead_rect.bx) / 2, cy, pill_h * (0.48 + 0.08 * lh) * icon_appear, media_icon, {
			color = lead_fg,
			opacity = visibility,
		})
		title_ax = lead_rect.bx + round(12 * state.scale)

		-- Compact Ryoku rounded-rectangle playlist position badge
		if state.has_playlist then
			local text = state.playlist_pos .. '/' .. state.playlist_count
			local formatted_text = '{\\b1}' .. state.playlist_pos .. '{\\fs' .. round(self.font_size * 0.9) .. '}/'
				.. state.playlist_count
			local opts = {size = self.font_size, wrap = 2, color = fgt, opacity = visibility}
			local badge_h = round(pill_h * 0.74)
			local badge_ay = round(cy - badge_h / 2)
			local badge_by = badge_ay + badge_h
			local rect_width = round(text_width(text, opts) + round(16 * state.scale))
			local rect = {ax = title_ax, ay = badge_ay, bx = title_ax + rect_width, by = badge_by}
			local opacity = get_point_to_rectangle_proximity(cursor, rect) <= 0
				and 1 or config.opacity.playlist_position
			ass:rect(rect.ax, rect.ay, rect.bx, rect.by, {
				color = fg, opacity = visibility * opacity, radius = inner_r,
			})
			ass:txt((rect.ax + rect.bx) / 2, cy, 5, formatted_text, opts)
			cursor:zone('primary_click', rect, function() mp.command('script-binding uosc/playlist') end)
			title_ax = rect.bx + round(10 * state.scale)
		end

		-- Clean floating bold title text (no dark container box, soft dark shadow over scrim)
		local title_bottom_y = by
		if title_bx - title_ax > self.font_size * 3 and options.top_bar_title ~= 'no' then
			if main_title then
				local title_font = round(self.font_size * 1.15)
				local opts = {
					size = title_font,
					bold = true,
					wrap = 2,
					color = bgt,
					opacity = visibility,
					border = math.max(1.2, options.text_border * 2.4) * state.scale,
					border_color = '000000',
					clip = string.format('\\clip(%d, %d, %d, %d)', title_ax, ay - 4, title_bx, by + 4),
				}
				local rect_width = math.min(round(text_width(main_title, opts) + 8), title_bx - title_ax)
				local title_rect = {ax = title_ax, ay = ay, bx = title_ax + rect_width, by = by}
				if options.top_bar_alt_title_place == 'toggle' then
					cursor:zone('primary_click', title_rect, function() self:toggle_title() end)
				end
				ass:txt(title_ax, cy, 4, main_title, opts)
				title_bottom_y = by
			end

			-- Subtle floating chapter subtitle right under the title
			if self.current_chapter then
				local chap_y = title_bottom_y + round(2 * state.scale)
				local next_chapter = state.chapters[self.current_chapter.index + 1]
				local chapter_end = next_chapter and next_chapter.time or state.duration or 0
				local remaining_time = ((state.time or 0) - chapter_end) /
					(options.destination_time == 'time-remaining' and 1 or state.speed)
				local remaining_human = format_time(remaining_time, math.abs(remaining_time))
				local text = self.current_chapter.index .. ': ' .. self.current_chapter.title .. '  (' .. remaining_human .. ')'
				local opts = {
					size = round(self.chapter_size * 0.78),
					bold = true,
					wrap = 2,
					color = bgt,
					border = math.max(1.0, options.text_border * 2.0) * state.scale,
					border_color = '000000',
					opacity = visibility * 0.72,
					clip = string.format('\\clip(%d, %d, %d, %d)', title_ax, chap_y, title_bx, chap_y + self.chapter_size + 4),
				}
				local rect_width = math.min(round(text_width(text, opts) + 8), title_bx - title_ax)
				local rect = {ax = title_ax, ay = chap_y, bx = title_ax + rect_width, by = chap_y + self.chapter_size}
				ass:txt(title_ax, chap_y + self.chapter_size / 2, 4, text, opts)
				cursor:zone('primary_click', rect, function() mp.command('script-binding uosc/chapters') end)
				title_bottom_y = rect.by
			end
		end
		self.title_by = title_bottom_y
	else
		self.title_by = ay
	end

	return ass
end

return TopBar
