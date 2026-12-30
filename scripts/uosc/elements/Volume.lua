local Element = require('elements/Element')

--[[ VolumeSlider ]]

---@class VolumeSlider : Element
local VolumeSlider = class(Element)
---@param props? ElementProps
function VolumeSlider:new(props) return Class.new(self, props) --[[@as VolumeSlider]] end
function VolumeSlider:init(props)
	Element.init(self, 'volume_slider', props)
	self.pressed = false
	self.nudge_y = 0 -- vertical position where volume overflows 100
	self.nudge_size = 0
	self.draw_nudge = false
	self.spacing = 0
	self.border_size = 0
	self:update_dimensions()
end

function VolumeSlider:update_dimensions()
	self.border_size = math.max(0, round(options.volume_border * state.scale))
end

function VolumeSlider:get_visibility() return Elements.volume:get_visibility(self) end

function VolumeSlider:set_volume(volume)
	volume = round(volume / options.volume_step) * options.volume_step
	if state.volume == volume then return end
	mp.commandv('set', 'volume', clamp(0, volume, state.volume_max))
end

function VolumeSlider:set_from_cursor()
	local volume_fraction = (self.by - cursor.y - self.border_size) / (self.by - self.ay - self.border_size)
	self:set_volume(volume_fraction * state.volume_max)
end

function VolumeSlider:on_display() self:update_dimensions() end
function VolumeSlider:on_options() self:update_dimensions() end
function VolumeSlider:on_coordinates()
	if type(state.volume_max) ~= 'number' or state.volume_max <= 0 then return end
	local width = self.bx - self.ax
	self.nudge_y = self.by - round((self.by - self.ay) * (100 / state.volume_max))
	self.nudge_size = round(width * 0.18)
	self.draw_nudge = self.ay < self.nudge_y
	self.spacing = round(width * 0.2)
end
function VolumeSlider:on_global_mouse_move()
	if self.pressed then self:set_from_cursor() end
end
function VolumeSlider:handle_wheel_up() self:set_volume(state.volume + options.volume_step) end
function VolumeSlider:handle_wheel_down() self:set_volume(state.volume - options.volume_step) end

function VolumeSlider:render()
	local raw_vis = self:get_visibility()
	local width, height = self.bx - self.ax, self.by - self.ay
	local curtain_open = Elements.curtain and Elements.curtain.opacity > 0.01
	self._spring = uosc_spring(self._spring, (not curtain_open and raw_vis > 0.12) and 1 or 0, 620, 26)
	local s = self._spring.val
	local visibility = clamp(0, s * 1.45, 1)

	if width <= 0 or height <= 0 or visibility <= 0.005 then return end

	-- Snappy spring slide-in from side edge for Volume
	local slide_x = round((1 - s) * 52 * state.scale) * (options.volume == 'left' and -1 or 1)
	local ax, ay, bx, by = self.ax + slide_x, self.ay, self.bx + slide_x, self.by

	cursor:zone('primary_down', self, function()
		self.pressed = true
		self:set_from_cursor()
		cursor:once('primary_up', function() self.pressed = false end)
	end)
	cursor:zone('wheel_down', self, function() self:handle_wheel_down() end)
	cursor:zone('wheel_up', self, function() self:handle_wheel_up() end)

	local ass = assdraw.ass_new()
	local target_ratio = state.mute and 0 or clamp(0, state.volume / math.max(1, state.volume_max), 1)
	self._vol_spring = uosc_spring(self._vol_spring, target_ratio, 700, 32, 700, 32)
	local vol_ratio = clamp(0, self._vol_spring.val, 1)
	local pad = round(4 * state.scale)
	local pill_r = math.min(state.radius, math.floor(width / 2))
	local inner_r = math.max(4, pill_r - pad)
	local inner_ax, inner_ay = ax + pad, ay + pad
	local inner_bx, inner_by = bx - pad, by - pad
	local inner_h = math.max(1, inner_by - inner_ay)
	local fill_h = inner_h * vol_ratio
	local fill_ay = inner_by - fill_h

	local is_hover = self.proximity_raw <= 0 or self.pressed
	local h = uosc_animate(self._hover_t, is_hover and 1 or 0, 22)
	self._hover_t = h

	-- Steady blur rect once slide-in spring has settled (zero ghost blur box during motion)
	if s >= 0.94 and math.abs(slide_x) <= 3 then
		add_blur_rect(self.ax, self.ay, self.bx, self.by, pill_r, visibility)
	end

	-- Soft accent outer glow on hover/drag
	if h > 0.05 then
		local g = 2.0 * h * state.scale
		ass:rect(ax - g, ay - g, bx + g, by + g, {
			color = fg,
			radius = pill_r + g,
			opacity = visibility * 0.14 * h,
		})
	end

	-- Dark Ryoku frosted-glass pill shell with 1px rim
	ass:rect(ax, ay, bx, by, {
		color = bg,
		radius = pill_r,
		border = 1,
		border_color = uosc_lerp_bgr(config.color.window_border, fg, h * 0.85),
		opacity = {primary = visibility * config.opacity.slider, border = visibility * (0.45 + 0.45 * h)},
	})

	-- Inner muted vertical groove track
	ass:rect(inner_ax, inner_ay, inner_bx, inner_by, {
		color = bgt,
		radius = inner_r,
		opacity = visibility * 0.12,
	})

	-- Smooth spring-gliding warm accent fill
	if fill_h > 2 then
		local fill_r = math.min(inner_r, math.floor(fill_h / 2))
		ass:rect(inner_ax, fill_ay, inner_bx, inner_by, {
			color = fg,
			radius = fill_r,
			opacity = visibility * config.opacity.slider_gauge,
		})
	end

	-- Crisp percentage value at top of pill (auto-inverts against fill; speaker icon lives in circular mute pill below)
	local cx = ax + width / 2
	local volume_string = tostring(round(state.volume))
	local font_size = round(math.max(9, width * 0.34) * options.font_scale)
	local text_y = inner_ay + round(font_size * 0.85)
	local text_on_fill = fill_ay < text_y
	ass:txt(cx, text_y, 5, volume_string, {
		size = font_size,
		color = text_on_fill and fgt or bgt,
		opacity = visibility * 0.92,
	})

	-- Disabled stripes for no audio
	if not state.has_audio then
		local texture_opts = {
			size = 200,
			color = 'ffffff',
			opacity = visibility * 0.1,
			anchor_x = ax,
			clip = string.format('\\clip(%d,%d,%d,%d)', inner_ax, inner_ay, inner_bx, inner_by),
		}
		ass:texture(ax, ay, bx, by, 'a', texture_opts)
		texture_opts.color = '000000'
		texture_opts.anchor_x = ax + texture_opts.size / 28
		ass:texture(ax, ay, bx, by, 'a', texture_opts)
	end

	return ass
end

--[[ Volume ]]

---@class Volume : Element
local Volume = class(Element)

function Volume:new() return Class.new(self) --[[@as Volume]] end
function Volume:init()
	Element.init(self, 'volume', {render_order = 7})
	self.size = 0
	self.mute_ay = 0
	self.slider = VolumeSlider:new({anchor_id = 'volume', render_order = self.render_order})
	self:update_dimensions()
end

function Volume:destroy()
	self.slider:destroy()
	Element.destroy(self)
end

function Volume:get_visibility()
	if not state.is_idle and not state.has_audio then return 0 end
	return self.slider.pressed and 1 or Elements:maybe('timeline', 'get_is_hovered') and -1
		or Element.get_visibility(self)
end

function Volume:update_dimensions()
	self.size = round(options.volume_size * state.scale)
	local min_y = Elements:v('top_bar', 'by') or Elements:v('window_border', 'size', 0)
	local max_y = Elements:v('timeline', 'ay') or Elements:v('controls', 'ay')
		or display.height - Elements:v('window_border', 'size', 0)
	local available_height = max_y - min_y
	local max_height = available_height * 0.72
	local height = round(math.min(self.size * 7.2, max_height))
	self.enabled = height > self.size * 2.5 -- don't render if too small
	local margin = round(24 * state.scale) + Elements:v('window_border', 'size', 0)
	local gap = round(8 * state.scale)
	self.ax = round(options.volume == 'left' and margin or display.width - margin - self.size)
	self.ay = min_y + round((available_height - height) / 2)
	self.bx = round(self.ax + self.size)
	self.by = round(self.ay + height)
	self.mute_ay = self.by - self.size
	self.slider.enabled = self.enabled
	self.slider:set_coordinates(self.ax, self.ay, self.bx, self.mute_ay - gap)
end

function Volume:on_display() self:update_dimensions() end
function Volume:on_prop_border() self:update_dimensions() end
function Volume:on_prop_title_bar() self:update_dimensions() end
function Volume:on_prop_volume_max() self:update_dimensions() end
function Volume:on_controls_reflow() self:update_dimensions() end
function Volume:on_options() self:update_dimensions() end

function Volume:render()
	local raw_vis = self:get_visibility()
	local curtain_open = Elements.curtain and Elements.curtain.opacity > 0.01
	local s = self.slider._spring and self.slider._spring.val or 0
	if not self.slider._spring then
		self.slider._spring = uosc_spring(self.slider._spring, (not curtain_open and raw_vis > 0.12) and 1 or 0, 620, 26)
		s = self.slider._spring.val
	end
	local visibility = clamp(0, s * 1.45, 1)
	if visibility <= 0.005 then return end

	local slide_x = round((1 - s) * 52 * state.scale) * (options.volume == 'left' and -1 or 1)

	-- Reset volume on secondary click
	cursor:zone('secondary_click', self, function()
		mp.set_property_native('mute', false)
		mp.set_property_native('volume', 100)
	end)

	-- Ryoku rounded-square mute button sliding in lockstep with the volume bar
	local mute_rect = {ax = self.ax + slide_x, ay = self.mute_ay, bx = self.bx + slide_x, by = self.by}
	cursor:zone('primary_down', mute_rect, function() mp.commandv('cycle', 'mute') end)
	local is_hover = get_point_to_rectangle_proximity(cursor, mute_rect) <= 0
	self._mute_hover = uosc_spring(self._mute_hover, is_hover and 1 or 0, 740, 26)
	local mh = self._mute_hover.val
	local mhc = clamp(0, mh, 1)
	local accent_t = state.mute and 1 or mhc

	local ass = assdraw.ass_new()
	local cx = (mute_rect.ax + mute_rect.bx) / 2
	local cy = (mute_rect.ay + mute_rect.by) / 2
	local base_r = math.min(state.radius, math.floor((self.bx - self.ax) / 2))
	local pop = 2.0 * mh * state.scale
	local dax, day = mute_rect.ax - pop, mute_rect.ay - pop
	local dbx, dby = mute_rect.bx + pop, mute_rect.by + pop

	if s >= 0.94 and math.abs(slide_x) <= 3 then
		add_blur_rect(self.ax, self.mute_ay, self.bx, self.by, base_r, visibility)
	end

	local target_col = state.mute and config.color.error or fg
	local fill_col = uosc_lerp_bgr(bg, target_col, accent_t)
	local icon_col = uosc_lerp_bgr(bgt, fgt, accent_t)
	local fill_op = config.opacity.slider + (1 - config.opacity.slider) * accent_t
	local border_op = visibility * 0.45 * (1 - accent_t)
	ass:rect(dax, day, dbx, dby, {
		color = fill_col,
		radius = base_r,
		border = border_op > 0.02 and 1 or 0,
		border_color = config.color.window_border,
		opacity = border_op > 0.02
			and {primary = visibility * fill_op, border = border_op}
			or (visibility * fill_op),
	})

	local icon_name = (state.mute or state.volume <= 0) and 'volume_off'
		or (state.volume <= 60 and 'volume_down' or 'volume_up')
	ass:icon(cx, cy, round((self.bx - self.ax) * (0.52 + 0.06 * mh)), icon_name, {
		color = icon_col,
		opacity = visibility,
		align = 5,
	})
	return ass
end

return Volume
