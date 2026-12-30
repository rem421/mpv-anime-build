local Element = require('elements/Element')

---@class Timeline : Element
local Timeline = class(Element)

function Timeline:new() return Class.new(self) --[[@as Timeline]] end
function Timeline:init()
	Element.init(self, 'timeline', {render_order = 5})
	---@type false|{pause: boolean, distance: number, last: {x: number, y: number}}
	self.pressed = false
	self.obstructed = false
	self.size = 0
	self.progress_size = 0
	self.min_progress_size = 0 -- used for `flash-progress`
	self.font_size = 0
	self.top_border = 0
	self.line_width = 0
	self.progress_line_width = 0
	self.is_hovered = false
	self.has_thumbnail = false
	self.heatmap = nil

	-- Google Pixel Material 3 Expressive squiggle micro-animation state
	self.wave_phase = 0
	self.wave_amp_t = state.pause and 0 or 1
	self.thumb_hover_t = 0
	self.wave_last_tick = nil
	self._wave_timer = mp.add_periodic_timer(1 / 60, function()
		local vis = self:get_visibility()
		local curtain_open = Elements.curtain and Elements.curtain.opacity > 0.01
		if not self.enabled or vis <= 0.01 or curtain_open then
			self._wave_timer:stop()
			self.wave_last_tick = nil
			return
		end

		local now = mp.get_time()
		local dt = self.wave_last_tick and math.min(0.05, math.max(0.001, now - self.wave_last_tick)) or (1 / 60)
		self.wave_last_tick = now

		local target_amp = self.pressed and 0.18 or (state.pause and 0.0 or 1.0)
		local target_thumb = (self.is_hovered or self.pressed) and 1.0 or 0.0

		local amp_rate = (target_amp > self.wave_amp_t) and 14.0 or 16.0
		self.wave_amp_t = self.wave_amp_t + (target_amp - self.wave_amp_t) * (1 - math.exp(-amp_rate * dt))
		if math.abs(target_amp - self.wave_amp_t) < 0.004 then self.wave_amp_t = target_amp end

		self.thumb_hover_t = self.thumb_hover_t + (target_thumb - self.thumb_hover_t) * (1 - math.exp(-20.0 * dt))
		if math.abs(target_thumb - self.thumb_hover_t) < 0.004 then self.thumb_hover_t = target_thumb end

		if self.wave_amp_t > 0.004 then
			local wl = 30 * state.scale
			local speed_mul = clamp(0.5, state.speed or 1, 2.5)
			self.wave_phase = (self.wave_phase + dt * 18 * state.scale * speed_mul * self.wave_amp_t) % wl
		end

		local settled = (self.wave_amp_t == target_amp) and (self.thumb_hover_t == target_thumb)
		if settled and self.wave_amp_t <= 0.004 then
			self._wave_timer:stop()
			self.wave_last_tick = nil
		end

		request_render()
	end)
	self._wave_timer:stop()

	self:decide_progress_size()
	self:update_dimensions()

	-- Load Youtube heatmap data if available
	self:register_mp_event('file-loaded', function()
		self.heatmap = load_youtube_heatmap()
	end)
	-- Release any dragging and clear heatmap when file gets unloaded
	self:register_mp_event('end-file', function()
		self.pressed = false
		self.heatmap = nil
	end)
end

function Timeline:get_visibility()
	return math.max(Elements:maybe('controls', 'get_visibility') or 0, Element.get_visibility(self))
end

function Timeline:decide_enabled()
	local previous = self.enabled
	self.enabled = not self.obstructed and state.duration ~= nil and state.duration > 0 and state.time ~= nil
	if self.enabled ~= previous then Elements:trigger('timeline_enabled', self.enabled) end
end

function Timeline:get_effective_size()
	if Elements:v('speed', 'dragging') then return self.size end
	local progress_size = math.max(self.min_progress_size, self.progress_size)
	return progress_size + math.ceil((self.size - self.progress_size) * self:get_visibility())
end

function Timeline:get_is_hovered() return self.enabled and self.is_hovered end

function Timeline:update_dimensions()
	self.size = round(options.timeline_size * state.scale)
	self.top_border = round(options.timeline_border * state.scale)
	self.line_width = round(options.timeline_line_width * state.scale)
	self.progress_line_width = round(options.progress_line_width * state.scale)
	self.font_size = math.floor(math.min((self.size + 60 * state.scale) * 0.2, self.size * 0.96) * options.font_scale)
	local window_border_size = Elements:v('window_border', 'size', 0)
	local pill_margin_x = round(24 * state.scale)
	local controls_ay = Elements:v('controls', 'ay')
	local controls_enabled = Elements:v('controls', 'enabled')
	self.ax = window_border_size + pill_margin_x
	self.by = (controls_enabled and controls_ay)
		and (controls_ay - round(10 * state.scale))
		or (display.height - window_border_size - round(18 * state.scale))
	self.ay = self.by - self.size - self.top_border
	self.bx = display.width - window_border_size - pill_margin_x
	self.width = self.bx - self.ax
	self.track_pad = round(math.max(60 * state.scale, self.font_size * 4.8))
	self.track_ax = self.ax + self.track_pad
	self.track_bx = self.bx - self.track_pad
	self.track_width = math.max(10, self.track_bx - self.track_ax)
	self.chapter_size = math.max((self.by - self.ay) / 10, 3)
	self.chapter_size_hover = self.chapter_size * 2

	-- Disable if not enough space
	local available_space = display.height - window_border_size * 2 - Elements:v('top_bar', 'size', 0)
	self.obstructed = available_space < self.size + 10
	self:decide_enabled()
end

function Timeline:decide_progress_size()
	local show = options.progress == 'always'
		or (options.progress == 'fullscreen' and state.fullormaxed)
		or (options.progress == 'windowed' and not state.fullormaxed)
	self.progress_size = show and options.progress_size or 0
end

function Timeline:toggle_progress()
	local current = self.progress_size
	self:tween_property('progress_size', current, current > 0 and 0 or options.progress_size)
	request_render()
end

function Timeline:flash_progress()
	if self.enabled and options.flash_duration > 0 then
		if not self._flash_progress_timer then
			self._flash_progress_timer = mp.add_timeout(options.flash_duration / 1000, function()
				self:tween_property('min_progress_size', options.progress_size, 0)
			end)
			self._flash_progress_timer:kill()
		end

		self:tween_stop()
		self.min_progress_size = options.progress_size
		request_render()
		self._flash_progress_timer.timeout = options.flash_duration / 1000
		self._flash_progress_timer:kill()
		self._flash_progress_timer:resume()
	end
end

function Timeline:get_time_at_x(x)
	local track_ax = self.track_ax or self.ax
	local track_width = self.track_width or self.width
	local progress = clamp(0, (x - track_ax) / math.max(1, track_width), 1)
	return state.duration * progress
end

---@param fast? boolean
function Timeline:set_from_cursor(fast)
	if state.time and state.duration then
		mp.commandv('seek', self:get_time_at_x(cursor.x), fast and 'absolute+keyframes' or 'absolute+exact')
	end
end

function Timeline:clear_thumbnail()
	if self.has_thumbnail then
		mp.commandv('script-message-to', 'thumbfast', 'clear')
		self.has_thumbnail = false
	end
end

function Timeline:handle_cursor_down()
	self.pressed = {pause = state.pause, distance = 0, last = {x = cursor.x, y = cursor.y}}
	mp.set_property_native('pause', true)
	self:set_from_cursor()
end
function Timeline:ensure_wave_timer(visibility)
	local curtain_open = Elements.curtain and Elements.curtain.opacity > 0.01
	if not self.enabled or visibility <= 0.01 or curtain_open then
		if self._wave_timer:is_enabled() then
			self._wave_timer:stop()
			self.wave_last_tick = nil
		end
		return
	end
	local target_amp = self.pressed and 0.18 or (state.pause and 0.0 or 1.0)
	local target_thumb = (self.is_hovered or self.pressed) and 1.0 or 0.0
	local needs_anim = (not state.pause and not self.pressed)
		or (math.abs(target_amp - self.wave_amp_t) >= 0.004)
		or (math.abs(target_thumb - self.thumb_hover_t) >= 0.004)
		or (self.wave_amp_t > 0.004)
	if needs_anim and not self._wave_timer:is_enabled() then
		self.wave_last_tick = mp.get_time()
		self._wave_timer:resume()
	end
end

function Timeline:on_prop_duration() self:decide_enabled() end
function Timeline:on_prop_time() self:decide_enabled() end
function Timeline:on_prop_pause() self:ensure_wave_timer(self:get_visibility()) end
function Timeline:on_prop_border() self:update_dimensions() end
function Timeline:on_prop_title_bar() self:update_dimensions() end
function Timeline:on_prop_fullormaxed()
	self:decide_progress_size()
	self:update_dimensions()
end
function Timeline:on_display() self:update_dimensions() end
function Timeline:on_controls_reflow() self:update_dimensions() end
function Timeline:on_options()
	self:decide_progress_size()
	self:update_dimensions()
end
function Timeline:handle_cursor_up()
	if self.pressed then
		mp.set_property_native('pause', self.pressed.pause)
		self.pressed = false
	end
end
function Timeline:on_global_mouse_leave()
	self.pressed = false
end

function Timeline:on_global_mouse_move()
	if self.pressed then
		self.pressed.distance = self.pressed.distance + get_point_to_point_proximity(self.pressed.last, cursor)
		self.pressed.last.x, self.pressed.last.y = cursor.x, cursor.y
		if state.is_video and math.abs(cursor:get_velocity().x) / self.width * state.duration > 30 then
			self:set_from_cursor(true)
		else
			self:set_from_cursor()
		end
	end
end

function Timeline:cursor_command(command)
	if type(command) == 'string' and #command > 0 and state.time and state.duration then
		local expanded_command = command:gsub("{time}", self:get_time_at_x(cursor.x))
		mp.command(expanded_command)
	end
end

function Timeline:render()
	if self.size == 0 then
		self:clear_thumbnail()
		return
	end

	local size = self:get_effective_size()
	local raw_vis = self:get_visibility()
	local dock = uosc_get_dock_spring(raw_vis)
	local s = dock.val
	local visibility = clamp(0, s * 1.45, 1)
	self.is_hovered = false

	if visibility <= 0.005 then
		self._thumb_spring = {val = 0, vel = 0, settled = true}
		self._last_preview = nil
		self:clear_thumbnail()
		self:ensure_wave_timer(0)
		return
	end

	if self.proximity_raw <= 0 then
		self.is_hovered = true
	end
	self:ensure_wave_timer(visibility)
	if visibility > 0 then
		cursor:zone('primary_down', self, function()
			self:handle_cursor_down()
			cursor:once('primary_up', function() self:handle_cursor_up() end)
		end)
		if #options.timeline_mbtn_right > 0 then
			cursor:zone('secondary_down', self, function()
				self:cursor_command(options.timeline_mbtn_right)
			end)
		end
		if config.timeline_step ~= 0 then
			cursor:zone('wheel_down', self, function()
				mp.commandv('seek', -config.timeline_step, config.timeline_step_flag)
			end)
			cursor:zone('wheel_up', self, function()
				mp.commandv('seek', config.timeline_step, config.timeline_step_flag)
			end)
		end
	end

	local ass = assdraw.ass_new()
	local progress_size = math.max(self.min_progress_size, self.progress_size)

	-- Text opacity rapidly drops to 0 just before it starts overflowing, or before it reaches progress_size
	local hide_text_below = math.max(self.font_size * 0.8, progress_size * 2)
	local hide_text_ramp = hide_text_below / 2
	local text_opacity = clamp(0, size - hide_text_below, hide_text_ramp) / hide_text_ramp

	local tooltip_gap = round(2 * state.scale)
	local timestamp_gap = tooltip_gap

	local spacing = math.max(math.floor((self.size - self.font_size) / 2.5), round(14 * state.scale))
	local progress = state.time / state.duration
	local is_line = options.timeline_style == 'line'
	-- Snappy spring slide-up for Timeline (controls & buttons pop-in in place below it)
	local slide_y = round((1 - s) * 48 * state.scale)
	local draw_size = self.size
	local pill_r = math.min(state.radius, math.floor(draw_size / 2))

	-- Foreground & Background bar coordinates
	local bax, bay, bbx, bby = self.ax, self.ay + slide_y, self.bx, self.by + slide_y
	local fax, fay, fbx, fby = 0, bay + self.top_border, 0, bby
	local fcy = fay + (draw_size / 2)
	text_opacity = visibility

	local track_ax = self.track_ax or (bax + spacing)
	local track_bx = self.track_bx or (bbx - spacing)
	local track_width = math.max(1, track_bx - track_ax)
	local thumb_w = round(4 * state.scale)
	local thumb_x = track_ax + track_width * progress
	fax, fbx = thumb_x - thumb_w / 2, thumb_x + thumb_w / 2

	local foreground_size = fby - fay
	local foreground_coordinates = round(fax) .. ',' .. fay .. ',' .. round(fbx) .. ',' .. fby -- for clipping

	-- time to x: maps timestamp directly onto the centered Material 3 track
	local function t2x(time)
		return track_ax + track_width * clamp(0, time / state.duration, 1)
	end

	-- Silky zero-banding pure black Gaussian bottom scrim on static cached OSD layer (0 ms CPU while waving!)
	local scrim_pad = round(140 * state.scale)
	uosc_draw_scrim(ass, -scrim_pad, self.ay - round(18 * state.scale), display.width + scrim_pad, display.height + scrim_pad, 46 * state.scale, '000000', visibility * 0.86)

	-- Cached clip path for heatmap overlay
	local pill_clip_key = bax .. ',' .. bay .. ',' .. bbx .. ',' .. bby .. ',' .. pill_r
	if self._pill_clip_key ~= pill_clip_key then
		local pill_clip_path = assdraw.ass_new()
		pill_clip_path:round_rect_cw(bax, bay, bbx, bby, pill_r)
		self._pill_clip = '\\clip(' .. pill_clip_path.scale .. ', ' .. pill_clip_path.text .. ')'
		self._pill_clip_key = pill_clip_key
	end
	local pill_clip = self._pill_clip

	local function make_pill_range_clip(x1, y1, x2, y2)
		return string.format('\\clip(%d, %d, %d, %d)', x1, y1, x2, y2)
	end

	-- Google Pixel Material 3 squiggle: full-amplitude flowing wave from 00:00 straight into the vertical thumb bar
	local wave_half_h = math.max(1.5, 1.65 * state.scale)
	local wave_end = thumb_x
	local wave_vis_ease = visibility * visibility * (3 - 2 * visibility)
	local wave_amp_max = 3.6 * state.scale * self.wave_amp_t * wave_vis_ease
	local wave_half_wl = 15 * state.scale
	local wave_wl = wave_half_wl * 2
	-- Positive phase advances wave LEFT -> RIGHT continuously from 00:00 right into the vertical thumb
	local wave_origin = track_ax + (self.wave_phase % wave_wl) - wave_wl

	local function wave_y_at(x)
		if x < track_ax or x > wave_end or wave_amp_max <= 0.1 then return fcy end
		local theta = ((x - wave_origin) / wave_half_wl) * math.pi
		return fcy - math.sin(theta) * wave_amp_max
	end

	local function lerp_bgr(c1, c2, t)
		local b1 = tonumber(c1:sub(1, 2), 16) or 0
		local g1 = tonumber(c1:sub(3, 4), 16) or 0
		local r1 = tonumber(c1:sub(5, 6), 16) or 0
		local b2 = tonumber(c2:sub(1, 2), 16) or 0
		local g2 = tonumber(c2:sub(3, 4), 16) or 0
		local r2 = tonumber(c2:sub(5, 6), 16) or 0
		return string.format('%02x%02x%02x',
			round(b1 + (b2 - b1) * t),
			round(g1 + (g2 - g1) * t),
			round(r1 + (r2 - r1) * t)
		)
	end

	local function build_color_segments(seg_start, seg_end, base_col, base_op, ch_op)
		if seg_end <= seg_start then return {} end
		local pts = {seg_start, seg_end}
		local ranges = {}
		for _, cr in ipairs(state.chapter_ranges) do
			local rax = cr.start < 0.1 and track_ax or t2x(cr.start)
			local rbx = cr['end'] > state.duration - 0.1 and track_bx or t2x(math.min(cr['end'], state.duration))
			local a, b = math.max(seg_start, rax), math.min(seg_end, rbx)
			if b > a + 0.5 then
				ranges[#ranges + 1] = {a = a, b = b, color = cr.color}
				pts[#pts + 1] = a
				pts[#pts + 1] = b
			end
		end
		table.sort(pts)
		local segs = {}
		for i = 1, #pts - 1 do
			local a, b = pts[i], pts[i + 1]
			if b - a > 0.5 then
				local mid = (a + b) * 0.5
				local col, op = base_col, base_op
				for _, r in ipairs(ranges) do
					if mid >= r.a and mid <= r.b then
						col, op = r.color, ch_op
						break
					end
				end
				local prev = segs[#segs]
				if prev and prev.color == col and math.abs(prev.op - op) < 0.01 then
					prev.b = b
				else
					segs[#segs + 1] = {a = a, b = b, color = col, op = op}
				end
			end
		end
		return segs
	end

	local function draw_progress()
		local half_h = wave_half_h
		local rest_hh = half_h * 0.80
		local rest_start = thumb_x
		local grad_half = 9 * state.scale
		local grad_steps = 7

		-- 1. Inactive remaining track with smooth gradient transitions & round dot ends
		if rest_start < track_bx then
			local segs = build_color_segments(rest_start, track_bx, bgt, 0.34, 0.78)
			for i, s in ipairs(segs) do
				local a, b = s.a, s.b
				if i > 1 then a = a + math.min(grad_half, (s.b - s.a) * 0.45) end
				if i < #segs then b = b - math.min(grad_half, (s.b - s.a) * 0.45) end
				if b > a then
					ass:rect(a, fcy - rest_hh, b, fcy + rest_hh, {
						color = s.color,
						opacity = visibility * s.op,
					})
				end
				-- Smooth fast gradient bridge to next segment
				if i < #segs then
					local nxt = segs[i + 1]
					local gl = math.min(grad_half, (s.b - s.a) * 0.45)
					local gr = math.min(grad_half, (nxt.b - nxt.a) * 0.45)
					local g1, g2 = s.b - gl, s.b + gr
					local sw = (g2 - g1) / grad_steps
					for k = 0, grad_steps - 1 do
						local t = (k + 0.5) / grad_steps
						local xa = g1 + k * sw
						local xb = (k == grad_steps - 1) and g2 or (xa + sw + 0.4)
						ass:rect(xa, fcy - rest_hh, xb, fcy + rest_hh, {
							color = lerp_bgr(s.color, nxt.color, t),
							opacity = visibility * (s.op + (nxt.op - s.op) * t),
						})
					end
				end
			end
			-- Round start cap + Material 3 Expressive end-of-track stop dot
			if #segs > 0 then
				ass:circle(rest_start, fcy, rest_hh, {color = segs[1].color, opacity = visibility * segs[1].op})
				ass:circle(track_bx, fcy, rest_hh * 1.45, {color = fg, opacity = visibility * 0.85})
			end
		end

		-- 2. Active played track: full-width Google Pixel Material 3 flowing squiggle + smooth color gradients + round dot ends
		if wave_end > track_ax then
			local function draw_played_ribbon(col, hh, alpha_mul, blur_px, cx1, cx2)
				if cx2 <= cx1 then return end
				if wave_amp_max <= 0.1 then
					ass:rect(cx1, fcy - hh, cx2, fcy + hh, {
						color = col,
						opacity = visibility * config.opacity.position * alpha_mul,
					})
					return
				end

				-- High-density smooth curve sampling with fast analytical normal (full wave from 00:00 right into thumb)
				local step = math.max(1.5, 1.8 * state.scale)
				local n = math.max(1, math.ceil((cx2 - cx1) / step))
				local dx = (cx2 - cx1) / n
				local top_x, top_y, bot_x, bot_y = {}, {}, {}, {}
				local k_freq = math.pi / wave_half_wl
				local sin, cos, sqrt = math.sin, math.cos, math.sqrt

				for i = 0, n do
					local x = cx1 + i * dx
					local theta = (x - wave_origin) * k_freq
					local y = fcy - sin(theta) * wave_amp_max
					local dy = -cos(theta) * k_freq * wave_amp_max
					local inv_len = 1 / sqrt(1 + dy * dy)
					local nx = dy * inv_len * hh
					local ny = -inv_len * hh
					top_x[i + 1] = x + nx
					top_y[i + 1] = y + ny
					bot_x[i + 1] = x - nx
					bot_y[i + 1] = y - ny
				end

				ass:new_event()
				ass:append(string.format(
					'{\\pos(0,0)\\rDefault\\an7\\blur0.4\\bord0\\1c&H%s\\1a&H%X&}',
					col, opacity_to_alpha(visibility * config.opacity.position * alpha_mul)
				))
				ass:draw_start()
				ass:move_to(top_x[1], top_y[1])
				for i = 2, n + 1 do
					ass:line_to(top_x[i], top_y[i])
				end
				for i = n + 1, 1, -1 do
					ass:line_to(bot_x[i], bot_y[i])
				end
				ass:line_to(top_x[1], top_y[1])
				ass:draw_stop()
			end

			local segs = build_color_segments(track_ax, wave_end, fg, 1.0, 0.96)

			-- Draw each segment + smooth fast RGB gradient at every color boundary
			for i, s in ipairs(segs) do
				local a, b = s.a, s.b
				if i > 1 then a = a + math.min(grad_half, (s.b - s.a) * 0.45) end
				if i < #segs then b = b - math.min(grad_half, (s.b - s.a) * 0.45) end
				if b > a then
					draw_played_ribbon(s.color, half_h, s.op, 0.0, a, b)
				end
				if i < #segs then
					local nxt = segs[i + 1]
					local gl = math.min(grad_half, (s.b - s.a) * 0.45)
					local gr = math.min(grad_half, (nxt.b - nxt.a) * 0.45)
					local g1, g2 = s.b - gl, s.b + gr
					local sw = (g2 - g1) / grad_steps
					for k = 0, grad_steps - 1 do
						local t = (k + 0.5) / grad_steps
						local xa = g1 + k * sw
						local xb = (k == grad_steps - 1) and g2 or (xa + sw + 0.4)
						draw_played_ribbon(lerp_bgr(s.color, nxt.color, t), half_h, s.op + (nxt.op - s.op) * t, 0.0, xa, xb)
					end
				end
			end

			-- True circular dot cap at 00:00 riding the live wave (right end meets vertical thumb seamlessly)
			if #segs > 0 then
				ass:circle(track_ax, wave_y_at(track_ax), half_h, {
					color = segs[1].color,
					opacity = visibility * config.opacity.position * segs[1].op,
				})
			end
		end

		-- 3. Material 3 Expressive animated vertical capsule thumb (stretches & glows softly on hover/drag)
		local hover_t = self.thumb_hover_t or 0
		local play_h = (13.5 + 2.0 * self.wave_amp_t + 4.5 * hover_t) * state.scale
		local thumb_h = math.min(size - round(8 * state.scale), round(play_h))
		local tw = (4.2 - 0.5 * hover_t) * state.scale
		if thumb_h > 4 then
			if hover_t > 0.05 then
				ass:rect(thumb_x - tw * 0.9, fcy - thumb_h / 2 - 1, thumb_x + tw * 0.9, fcy + thumb_h / 2 + 1, {
					color = fg,
					radius = tw,
					opacity = visibility * 0.22 * hover_t,
				})
			end
			ass:rect(thumb_x - tw / 2, fcy - thumb_h / 2, thumb_x + tw / 2, fcy + thumb_h / 2, {
				color = fg,
				radius = tw / 2,
				opacity = visibility * config.opacity.position,
			})
		end
	end

	-- Youtube heatmap
	local function draw_heatmap()
		if options.timeline_heatmap ~= 'no' and self.heatmap and config.opacity.heatmap > 0 and visibility > 0 then
			local is_above = options.timeline_heatmap == 'above'
			local height = math.min(40, size / self.size * 40)
			local ax, ay = bax, is_above and (bay - height) or (bay + self.top_border)
			local bx, by = bbx, is_above and bay or bby
			local opts = {color = config.color.heatmap, opacity = config.opacity.heatmap * visibility}
			local clip_ay = is_above and (ay - 10) or ay
			opts.clip = is_above and string.format('\\clip(%d,%d,%d,%d)', ax, clip_ay, bx, by) or pill_clip
			ass:smooth_curve(ax, ay, bx, by, self.heatmap, opts)
		end
	end

	-- Uncached ranges (subtle thin strip along track)
	if state.uncached_ranges then
		local bar_h = math.max(2, round(3 * state.scale))
		for _, range in ipairs(state.uncached_ranges) do
			if options.timeline_cache then
				local ax = range[1] < 0.5 and track_ax or math.floor(t2x(range[1]))
				local bx = range[2] > state.duration - 0.5 and track_bx or math.ceil(t2x(range[2]))
				if bx > ax then
					ass:rect(ax, fcy - bar_h / 2, bx, fcy + bar_h / 2, {
						color = bgt,
						radius = bar_h / 2,
						opacity = visibility * 0.14,
					})
				end
			end
		end
	end

	-- Draw heatmap (if any) and unified Material 3 floating squiggly timeline (no boxy pill border)
	draw_heatmap()
	draw_progress()

	-- Chapters
	local hovered_chapter = nil
	if (config.opacity.chapters > 0 and (#state.chapters > 0 or state.ab_loop_a or state.ab_loop_b)) then
		local diamond_radius = math.min(math.max(1, foreground_size * 0.8), self.chapter_size)
		local diamond_radius_hovered = diamond_radius * 2
		local diamond_border = options.timeline_border and math.max(options.timeline_border, 1) or 1

		if diamond_radius > 0 then
			local dot_r = math.max(2.2, round(2.4 * state.scale))
			local dot_r_hover = round(4.5 * state.scale)
			local function draw_chapter(time, radius)
				local chapter_x = t2x(time)
				local chapter_y = wave_y_at(chapter_x)
				ass:circle(chapter_x, chapter_y, radius, {
					color = fg,
					border = 1.5,
					border_color = bg,
					opacity = visibility * config.opacity.chapters,
				})
			end

			if #state.chapters > 0 then
				-- Find hovered chapter indicator
				local closest_delta = math.huge
				local hit_r = round(8 * state.scale)

				if self.proximity_raw < hit_r then
					for i, chapter in ipairs(state.chapters) do
						local chapter_x = t2x(chapter.time)
						local chapter_y = wave_y_at(chapter_x)
						local cursor_chapter_delta = math.sqrt((cursor.x - chapter_x) ^ 2 + (cursor.y - chapter_y) ^ 2)
						if cursor_chapter_delta <= hit_r and cursor_chapter_delta < closest_delta then
							hovered_chapter, closest_delta = chapter, cursor_chapter_delta
							self.is_hovered = true
						end
					end
				end

				for i, chapter in ipairs(state.chapters) do
					local cx = t2x(chapter.time)
					local circle = {point = {x = cx, y = wave_y_at(cx)}, r = hit_r}
					if visibility > 0 and chapter == hovered_chapter then
						cursor:zone('primary_down', circle, function()
							mp.commandv('seek', chapter.time, 'absolute+exact')
						end)
					end
				end

				-- Chapter dots stay invisible unless cursor hovers directly over a chapter boundary
				if hovered_chapter then
					draw_chapter(hovered_chapter.time, dot_r_hover)
					timestamp_gap = tooltip_gap + round(dot_r_hover)
				else
					timestamp_gap = tooltip_gap
				end
			end

			-- A-B loop indicators
			local has_a, has_b = state.ab_loop_a and state.ab_loop_a >= 0, state.ab_loop_b and state.ab_loop_b > 0
			local ab_radius = round(math.min(math.max(8, foreground_size * 0.25), foreground_size))

			---@param time number
			---@param kind 'a'|'b'
			local function draw_ab_indicator(time, kind)
				local x = t2x(time)
				ass:new_event()
				ass:append(string.format(
					'{\\pos(0,0)\\rDefault\\an7\\blur0\\yshad0.01\\bord%f\\1c&H%s\\3c&H%s\\4c&H%s\\1a&H%X&\\3a&H00&\\4a&H00&}',
					diamond_border, fg, bg, bg, opacity_to_alpha(config.opacity.chapters)
				))
				ass:draw_start()
				ass:move_to(x, fby - ab_radius)
				if kind == 'b' then ass:line_to(x + 3, fby - ab_radius) end
				ass:line_to(x + (kind == 'a' and 0 or ab_radius), fby)
				ass:line_to(x - (kind == 'b' and 0 or ab_radius), fby)
				if kind == 'a' then ass:line_to(x - 3, fby - ab_radius) end
				ass:draw_stop()
			end

			if has_a then draw_ab_indicator(state.ab_loop_a, 'a') end
			if has_b then draw_ab_indicator(state.ab_loop_b, 'b') end
		end
	end

	local function draw_timeline_timestamp(x, y, align, timestamp, opts)
		opts.color, opts.border_color = fgt, fg
		opts.clip = '\\clip(' .. foreground_coordinates .. ')'
		local func = options.time_precision > 0 and ass.timestamp or ass.txt
		func(ass, x, y, align, timestamp, opts)
		opts.color, opts.border_color = bgt, bg
		opts.clip = '\\iclip(' .. foreground_coordinates .. ')'
		func(ass, x, y, align, timestamp, opts)
	end

	-- Time values (crisp floating bold timestamps on left & right of squiggly timeline)
	if text_opacity > 0 then
		local time_opts = {
			size = self.font_size,
			opacity = text_opacity,
			border = math.max(1.1, options.text_border * 2.2) * state.scale,
			border_color = '000000',
			color = bgt,
		}
		-- Upcoming cache time
		local cache_duration = state.cache_duration and state.cache_duration / state.speed or nil
		if cache_duration and options.buffered_time_threshold > 0
			and cache_duration < options.buffered_time_threshold then
			local margin = 5 * state.scale
			local x, align = fbx + margin, 4
			local cache_opts = {
				size = self.font_size * 0.8,
				opacity = text_opacity * 0.65,
				border = math.max(1.0, options.text_border * 2.0) * state.scale,
				border_color = '000000',
				color = bgt,
			}
			local human = round(cache_duration) .. 's'
			local width = text_width(human, cache_opts)
			local time_width = timestamp_width(state.time_human, time_opts)
			local time_width_end = timestamp_width(state.destination_time_human, time_opts)
			local min_x, max_x = bax + margin + time_width, bbx - margin - time_width_end
			if x < min_x then x = min_x elseif x + width > max_x then x, align = max_x, 6 end
			draw_timeline_timestamp(x, fcy, align, human, cache_opts)
		end

		-- Elapsed time
		if state.time_human then
			draw_timeline_timestamp(bax + round(4 * state.scale), fcy, 4, state.time_human, time_opts)
		end

		-- End time
		if state.destination_time_human then
			draw_timeline_timestamp(bbx - round(4 * state.scale), fcy, 6, state.destination_time_human, time_opts)
		end
	end

	-- Hovered time, thumbnail frame preview, and chapter
	-- Thumbnail pops cleanly above the timeline; timer ONLY shows once settled & hides immediately on leave
	local rendered_thumbnail = false
	local want_preview = (self.proximity_raw <= 0 or self.pressed or hovered_chapter)
		and not Elements:v('speed', 'dragging') and visibility > 0.25

	if want_preview then
		local cx = hovered_chapter and t2x(hovered_chapter.time) or clamp(track_ax, cursor.x, track_bx)
		local hs = hovered_chapter and hovered_chapter.time or self:get_time_at_x(cx)
		local ch = nil
		if config.opacity.chapters > 0 and #state.chapters > 0 then
			local _, found = itable_find(state.chapters, function(c) return hs >= c.time end, #state.chapters, 1)
			if found and not found.is_end_only then ch = found end
		end
		self._last_preview = {cursor_x = cx, hovered_seconds = hs, chapter = ch}
	end

	-- Blazing snappy spring (~100ms) with juicy overshoot for frame preview pop-out & tuck-in
	self._thumb_spring = uosc_spring(self._thumb_spring, want_preview and 1 or 0, 920, 32)
	local ps = self._thumb_spring.val
	local p_op = clamp(0, ps * 1.55, 1) * visibility

	if p_op > 0.02 and self._last_preview then
		local cursor_x = self._last_preview.cursor_x
		local hovered_seconds = self._last_preview.hovered_seconds
		local p_slide_y = round((1 - ps) * 18 * state.scale)
		-- Hard floor strictly above the timeline so preview & timer NEVER collide with the timeline
		local preview_floor_y = bay - round(6 * state.scale)
		local ts_h = self.font_size + 2 * round(self.font_size / 4)

		-- Subtle vertical cursor hairline on track (only while actively hovering)
		if want_preview then
			local color = ((fax - 0.5) < cursor_x and cursor_x < (fbx + 0.5)) and bg or fg
			local pad_c = round(5 * state.scale)
			ass:rect(cursor_x - 0.5, fay + pad_c, cursor_x + 0.5, fby - pad_c, {
				color = color, opacity = 0.55 * visibility,
			})
		end

		local fixed_anchor = {ax = cursor_x - 0.5, ay = preview_floor_y, bx = cursor_x + 0.5, by = preview_floor_y}
		-- Timer ONLY appears after thumbnail settles (ps >= 0.88) and disappears IMMEDIATELY on leave!
		local show_timer = want_preview and ps >= 0.88
		local timer_op = show_timer and (clamp(0, (ps - 0.88) / 0.12, 1) * visibility) or 0
		local tooltip_anchor = {ax = fixed_anchor.ax, ay = preview_floor_y - timestamp_gap - ts_h, bx = fixed_anchor.bx, by = preview_floor_y - timestamp_gap}

		if show_timer and timer_op > 0.01 then
			local opts = {
				size = self.font_size,
				offset = timestamp_gap,
				margin = tooltip_gap,
				timestamp = options.time_precision > 0,
				opacity = timer_op,
			}
			local hovered_time_human = format_time(hovered_seconds, state.duration)
			opts.width_overwrite = timestamp_width(hovered_time_human, opts)
			tooltip_anchor = ass:tooltip(fixed_anchor, hovered_time_human, opts)
		end

		-- Thumbnail card + live thumbfast preview sliding strictly above preview_floor_y
		if not thumbnail.disabled
			and (not self.pressed or self.pressed.distance < 5)
			and thumbnail.width ~= 0
			and thumbnail.height ~= 0
		then
			local border = math.ceil(math.max(2, state.radius / 2) * state.scale)
			local thumb_x_margin, thumb_y_margin = border + tooltip_gap + bax, border + tooltip_gap
			local thumb_width, thumb_height = thumbnail.width, thumbnail.height
			local thumb_x = round(clamp(
				thumb_x_margin,
				cursor_x - thumb_width / 2,
				display.width - thumb_width - thumb_x_margin
			))
			local settled_thumb_y = round(tooltip_anchor.ay - thumb_y_margin - thumb_height)
			local thumb_y = settled_thumb_y + p_slide_y
			local tax, tay = (thumb_x - border), (thumb_y - border)
			local tbx, tby = (thumb_x + thumb_width + border), (thumb_y + thumb_height + border)
			local thumb_clip = string.format('\\clip(0,0,%d,%d)', display.width, preview_floor_y)
			ass:rect(tax, tay, tbx, tby, {
				color = bg,
				border = 1,
				opacity = {primary = p_op * config.opacity.thumbnail, border = p_op * 0.55},
				border_color = config.color.window_border,
				radius = state.radius,
				clip = thumb_clip,
			})
			if ps > 0.22 and (thumb_y + thumb_height) <= preview_floor_y then
				local thumb_seconds = (state.rebase_start_time == false and state.start_time) and
					(hovered_seconds - state.start_time) or hovered_seconds
				mp.commandv('script-message-to', 'thumbfast', 'thumb', thumb_seconds, thumb_x, thumb_y)
				self.has_thumbnail, rendered_thumbnail = true, true
			end
			tooltip_anchor.ay = settled_thumb_y - border
		end

		-- Chapter title pill (appears cleanly with the settled timer above the thumbnail)
		local chapter = self._last_preview.chapter
		if chapter and show_timer and timer_op > 0.01 then
			ass:tooltip(tooltip_anchor, chapter.title_wrapped, {
				size = self.font_size,
				offset = tooltip_gap,
				responsive = false,
				bold = true,
				opacity = timer_op,
				width_overwrite = chapter.title_wrapped_width * self.font_size,
				lines = chapter.title_lines,
				margin = tooltip_gap,
			})
		end
	elseif not want_preview then
		self._last_preview = nil
	end

	-- Clear thumbnail once tucked away
	if not rendered_thumbnail then self:clear_thumbnail() end

	return ass
end

return Timeline
