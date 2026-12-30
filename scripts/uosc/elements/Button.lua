local Element = require('elements/Element')

---@alias ButtonProps {icon: string; on_click?: function; is_clickable?: boolean; anchor_id?: string; active?: boolean; badge?: string|number; foreground?: string; background?: string; tooltip?: string}

---@class Button : Element
local Button = class(Element)

---@param id string
---@param props ButtonProps
function Button:new(id, props) return Class.new(self, id, props) --[[@as Button]] end
---@param id string
---@param props ButtonProps
function Button:init(id, props)
	self.icon = props.icon
	self.active = props.active
	self.tooltip = props.tooltip
	self.badge = props.badge
	self.foreground = props.foreground or fg
	self.background = props.background or bg
	self.is_clickable = true
	---@type fun()|nil
	self.on_click = props.on_click
	Element.init(self, id, props)
end

function Button:on_coordinates()
	local h = self.by - self.ay
	local mul = (self.pill_style == 'center_hero') and 0.58 or 0.50
	self.font_size = round(h * mul)
end
function Button:handle_cursor_click()
	if not self.on_click or not self.is_clickable then return end
	-- Trigger juicy Material 3 Expressive spring squish impulse
	self._press_spring = {val = 1, vel = 6, settled = false}
	request_render()
	-- We delay the callback to next tick, otherwise we are risking race
	-- conditions as we are in the middle of event dispatching.
	-- For example, handler might add a menu to the end of the element stack, and that
	-- than picks up this click event we are in right now, and instantly closes itself.
	mp.add_timeout(0.01, self.on_click)
end

function Button:render()
	local raw_vis = self:get_visibility()
	local dock = uosc_get_dock_spring(raw_vis)
	local s = dock.val
	local visibility = clamp(0, s * 1.45, 1)
	if visibility <= 0.005 then
		self._hover_spring = {val = 0, vel = 0, settled = true}
		self._press_spring = {val = 0, vel = 0, settled = true}
		return
	end
	cursor:zone('primary_click', self, function() self:handle_cursor_click() end)

	local ass = assdraw.ass_new()
	local is_clickable = self.is_clickable and self.on_click ~= nil
	local is_hover = self.proximity_raw <= 0

	-- Snappy juicy spring morphs for hover, active, and tactile click squish
	self._hover_spring = uosc_spring(self._hover_spring, (is_hover and is_clickable) and 1 or 0, 740, 26)
	self._active_t = uosc_animate(self._active_t, self.active and 1 or 0, 22)
	self._press_spring = uosc_spring(self._press_spring, 0, 680, 26)

	local h = self._hover_spring.val
	local h_clamped = clamp(0, h, 1)
	local a = self._active_t
	local p = math.max(0, self._press_spring.val)
	local accent_t = math.max(a, h_clamped)
	local style = self.pill_style

	-- Juicy in-place radial spring pop-in (zero sliding off-screen)
	local appear_pop = (s - 1) * (style == 'hero_circle' and 7.5 or 6.0) * state.scale
	local icon_appear = clamp(0.65, 0.78 + 0.22 * s, 1.08)

	local base_bg = self.background
	local base_fg = self.foreground
	local fill_col, icon_col, draw_ax, draw_ay, draw_bx, draw_by

	if style == 'grouped' then
		-- Ryoku nested matte squircle button tile inside unified frosted-glass outer pill
		local inset_y = round(4 * state.scale)
		local inset_x = round(2 * state.scale)
		local pop = (s - 1) * 4.5 * state.scale + (1.4 * h - 2.2 * p) * state.scale
		draw_ax, draw_ay = self.ax + inset_x - pop, self.ay + inset_y - pop
		draw_bx, draw_by = self.bx - inset_x + pop, self.by - inset_y + pop
		local outer_h = self.by - self.ay
		local outer_r = round(outer_h * 0.34)
		local max_r = math.max(5, math.floor(math.min(draw_bx - draw_ax, draw_by - draw_ay) / 2))
		local base_r = math.min(math.max(6, outer_r - inset_y), max_r)
		local morph_r = clamp(5, round(base_r + (1.2 * h - 2.6 * p) * state.scale), max_r)

		local rest_tile_col = uosc_lerp_bgr(bg, bgt, 0.08)
		fill_col = uosc_lerp_bgr(rest_tile_col, base_fg, accent_t)
		icon_col = uosc_lerp_bgr(bgt, fgt, accent_t)
		local tile_op = 0.58 + 0.38 * accent_t

		ass:rect(draw_ax, draw_ay, draw_bx, draw_by, {
			color = fill_col,
			radius = morph_r,
			opacity = visibility * tile_op,
		})
	elseif style == 'center_hero' then
		-- Standalone primary accent Ryoku squircle Play/Pause button (no outer pill shell)
		local pop = appear_pop + (2.4 * h - 3.2 * p) * state.scale
		draw_ax, draw_ay = self.ax - pop, self.ay - pop
		draw_bx, draw_by = self.bx + pop, self.by + pop
		local max_r = math.max(6, math.floor(math.min(draw_bx - draw_ax, draw_by - draw_ay) / 2))
		local base_r = math.min(round((self.by - self.ay) * 0.32), max_r)
		local morph_r = clamp(6, round(base_r + (1.6 * h - 3.6 * p) * state.scale), max_r)
		fill_col = uosc_lerp_bgr(base_fg, bgt, 0.08 * h_clamped)
		icon_col = fgt

		local g = (1.8 + 2.8 * h_clamped) * state.scale
		ass:rect(draw_ax - g, draw_ay - g, draw_bx + g, draw_by + g, {
			color = base_fg,
			radius = math.min(morph_r + g, max_r + g),
			opacity = visibility * (0.12 + 0.16 * h_clamped),
		})
		ass:rect(draw_ax, draw_ay, draw_bx, draw_by, {
			color = fill_col,
			radius = morph_r,
			opacity = visibility,
		})
	else
		-- Standalone Ryoku frosted squircle button (center Prev / Next & fallback, no outer pill shell)
		local inset_y = (style == 'center_tile') and round(2 * state.scale) or 0
		local pop = appear_pop + (2.0 * h - 2.6 * p) * state.scale
		draw_ax, draw_ay = self.ax - pop, self.ay + inset_y - pop
		draw_bx, draw_by = self.bx + pop, self.by - inset_y + pop
		local max_r = math.max(5, math.floor(math.min(draw_bx - draw_ax, draw_by - draw_ay) / 2))
		local base_r = math.min(round((self.by - self.ay - inset_y * 2) * 0.32), max_r)
		local morph_r = clamp(5, round(base_r + (1.4 * h - 3.2 * p) * state.scale), max_r)
		local rest_bg = uosc_lerp_bgr(bg, bgt, 0.05)
		fill_col = uosc_lerp_bgr(rest_bg, base_fg, accent_t)
		icon_col = uosc_lerp_bgr(bgt, fgt, accent_t)
		local base_op = math.min(0.78, config.opacity.controls)
		if is_hover and is_clickable and base_op < 0.3 then base_op = 0.3 end
		local fill_op = base_op + (1 - base_op) * accent_t

		if fill_op > 0 then
			if s >= 0.55 then
				add_blur_rect(self.ax, self.ay + inset_y, self.bx, self.by - inset_y, base_r, visibility)
			end
			if accent_t > 0.05 then
				local g = 2.2 * accent_t * state.scale
				ass:rect(draw_ax - g, draw_ay - g, draw_bx + g, draw_by + g, {
					color = base_fg,
					radius = math.min(morph_r + g, max_r + g),
					opacity = visibility * 0.18 * accent_t,
				})
			end
			local border_op = visibility * 0.18 * (1 - accent_t)
			ass:rect(draw_ax, draw_ay, draw_bx, draw_by, {
				color = fill_col,
				radius = morph_r,
				border = border_op > 0.02 and 1 or 0,
				border_color = config.color.window_border,
				opacity = border_op > 0.02
					and {primary = visibility * fill_op, border = border_op}
					or (visibility * fill_op),
			})
		end
	end

	-- Tooltip on hover
	if is_hover and self.tooltip then ass:tooltip(self, self.tooltip) end

	-- Badge
	local icon_clip
	if self.badge then
		local badge_font_size = self.font_size * 0.62
		local badge_opts = {size = badge_font_size, color = (style == 'grouped') and bg or fill_col, opacity = visibility}
		local badge_width = text_width(self.badge, badge_opts)
		local width, height = math.ceil(badge_width + (badge_font_size / 7) * 2), math.ceil(badge_font_size * 0.93)
		local bx, by = self.bx - 3, self.by - 4
		ass:rect(bx - width, by - height, bx, by, {
			color = (style == 'grouped') and fg or icon_col,
			radius = math.max(3, math.floor(height * 0.35)),
			opacity = visibility,
			border = 0,
		})
		ass:txt(bx - width / 2, by - height / 2, 5, self.badge, badge_opts)

		local clip_border = math.max(self.font_size / 20, 1)
		local clip_path = assdraw.ass_new()
		clip_path:round_rect_cw(
			math.floor((bx - width) - clip_border), math.floor((by - height) - clip_border), bx, by, 3
		)
		icon_clip = '\\iclip(' .. clip_path.scale .. ', ' .. clip_path.text .. ')'
	end

	-- Icon with juicy Material 3 Expressive spring pop-in, hover bounce & press squish
	local x, y = round(self.ax + (self.bx - self.ax) / 2), round(self.ay + (self.by - self.ay) / 2)
	local icon_scale = (style == 'center_hero'
		and (1 + 0.13 * h - 0.13 * p)
		or (1 + 0.15 * h - 0.14 * p)) * icon_appear
	local icon_size = round(self.font_size * icon_scale)
	ass:icon(x, y, icon_size, self.icon, {
		color = icon_col,
		border = (style == 'center_hero' or accent_t > 0.5) and 0 or options.text_border * state.scale,
		border_color = bg,
		opacity = visibility * ((style == 'grouped' and accent_t < 0.05) and 0.85 or 1.0),
		clip = icon_clip,
	})

	return ass
end

return Button
