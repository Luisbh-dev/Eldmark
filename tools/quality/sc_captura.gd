extends RefCounted
## Quality capture bench (ART-17), capture area: a siege of the Vado Gris fort by bots, seen without reading the HUD.
##
## The client stands outside the gate while the siege bots of both realms (GUE-15) hit it, then goes into the courtyard once
## the gate falls (or after [constant GATE_WAIT_S] s) to see the capture circle and the banners. It never touches the gate: it
## only watches the replicated state ([FortressView]) and saves a capture whenever something worth showing happens, always from the
## same camera for each group:
## [br]- [code]captura/puerta_pct100.png[/code], [code]puerta_pct066.png[/code], [code]puerta_pct033.png[/code] and
## [code]puerta_pct000.png[/code]: the gate when its health first drops to 100, 66, 33 and 0 % (HUD hidden), plus
## [code]puerta_golpe_NN.png[/code] a few moments after a hit.
## [br]- [code]captura/anillo_vacio.png[/code], [code]anillo_llenando_NN.png[/code] and [code]anillo_disputado_NN.png[/code]: the ring on the
## ground empty (vulnerable fort), filling (capture under way) and contested.
## [br]- [code]captura/estandarte_NN.png[/code]: the banners in the instants after the fort changes owner (they go down and come up).
## [br][br]
## Meant for the same scenario twice: before and after the presentation. Option [code]--video[/code] saves no captures (the engine
## records the video, see [code]run.py captura[/code]) and keeps the HUD on.

const GATE_SPOT: Vector2 = Vector2(-31.0, 0.0)
const GATE_CENTER: Vector2 = Vector2(-20.0, 0.0)
## Courtyard spot from which ring, keep and banner are seen at once (the circle is at (-8.5, 0), radius 5).
const YARD_SPOT: Vector2 = Vector2(-18.5, 10.5)
const CIRCLE_CENTER: Vector2 = Vector2(-8.5, 0.0)
## Seconds to wait for the bots to break the gate before moving on, and the overall limit.
const GATE_WAIT_S: float = 240.0
const CAPTURE_WAIT_S: float = 150.0
const AFTER_CAPTURE_S: float = 12.0
const CAPTURE_SPEED: int = 3
## Thresholds (fraction of the gate's health) for the strip, from the first to the last.
const GATE_STEPS: Array = [[1.0, "100"], [0.66, "066"], [0.33, "033"], [0.0, "000"]]

var d: Variant
var _view: FortressView = null
var _id: int = 0
var _video: bool = false
var _gate_done: Dictionary = {}
var _hits: int = 0
var _rings: Dictionary = {"vacio": 0, "llenando": 0, "disputado": 0}
var _last_health: int = -1
var _last_owner: int = -1
var _last_shot_ms: int = 0


func run(drv: Variant) -> void:
	d = drv
	_video = OS.get_cmdline_user_args().has("--video")
	if not await d.enter_world():
		return
	_view = d.client.get_fortress_view()
	d.cmd(NetProtocol.DEBUG_FORT_RESET)
	await d.wait_healing(2.5)
	_id = _view.get_primary_id()
	if _id == 0:
		d.note("captura: no hay fuerte")
		return
	d.cmd(NetProtocol.DEBUG_COOLDOWNS_OFF, PackedByteArray([1]))
	await d.tp(GATE_SPOT.x, GATE_SPOT.y, _yaw_gate(), 7.0, NAN, 1.0)
	d.note("captura: a la puerta (%s)" % ("vídeo" if _video else "capturas"))
	await _watch_gate()
	await _courtyard()
	d.release_all()
	d.set_hud_visible(true)


func _yaw_gate() -> float:
	return d.yaw_to(GATE_SPOT.x, GATE_SPOT.y, GATE_CENTER.x, GATE_CENTER.y)


func _state() -> FortressState:
	return _view.get_displayed_state(_id)


func _health_fraction(state: FortressState) -> float:
	return float(state.gate_health) / float(maxi(state.gate_max, 1))


# Stands outside the gate and shoots it at 100, 66, 33 and 0 % of its health until it falls.
func _watch_gate() -> void:
	var end: int = Time.get_ticks_msec() + int(GATE_WAIT_S * 1000.0)
	var next_heal: int = 0
	while Time.get_ticks_msec() < end:
		var now: int = Time.get_ticks_msec()
		if now >= next_heal:
			d.heal()
			next_heal = now + 300
		if d.client.is_dead() or d.client.is_downed():
			await d.ensure_alive()
			await d.tp(GATE_SPOT.x, GATE_SPOT.y, _yaw_gate(), 7.0, NAN, 0.8)
		var state: FortressState = _state()
		if state == null:
			await d.step()
			continue
		var fraction: float = _health_fraction(state)
		var spot_error: float = Vector2(d.pos().x - GATE_SPOT.x, d.pos().z - GATE_SPOT.y).length()
		if spot_error > 5.0:
			await d.tp(GATE_SPOT.x, GATE_SPOT.y, _yaw_gate(), 7.0, NAN, 0.5)
		d.look(_yaw_gate(), 7.0)
		for step: Array in GATE_STEPS:
			var limit: float = float(step[0])
			var key: String = String(step[1])
			if _gate_done.has(key):
				continue
			# Each shot belongs to its band of health: 100 %, up to 66 %, up to 33 % and fallen.
			var reached: bool = false
			match key:
				"100": reached = fraction >= 0.999
				"066": reached = fraction <= limit and fraction > 0.33
				"033": reached = fraction <= limit and state.gate_health > 0
				_: reached = state.gate_health <= 0
			if reached:
				_gate_done[key] = true
				var what: String = "la puerta caída" if key == "000" else "la puerta del fuerte al %s %% de su salud" % key
				await _shoot_gate("captura/puerta_pct%s.png" % key, what)
				break
		if state.gate_health < _last_health and _hits < 6 and now - _last_shot_ms > 4000 and fraction > 0.0 and _gate_done.has("100"):
			_hits += 1
			_last_shot_ms = now
			await d.wait(0.12)
			await _shoot_gate("captura/puerta_golpe_%02d.png" % _hits, "la puerta justo después de un golpe de los bots")
		_last_health = state.gate_health
		if state.gate_health <= 0 and _gate_done.has("000"):
			await d.wait(1.0 if not _video else 6.0)
			return
		await d.step()
	d.note("captura: la puerta no cayó en %d s" % int(GATE_WAIT_S))


func _shoot_gate(rel: String, desc: String) -> void:
	if _video:
		return
	d.set_hud_visible(false)
	await d.shot(rel, desc, "cámara fija frente a la puerta, sin interfaz")
	d.set_hud_visible(true)


# Inside the fort: the captain is killed so that the circle is active, and the capture is watched until the fort changes owner.
func _courtyard() -> void:
	d.cmd(NetProtocol.DEBUG_FORT_KILL_CAPTAIN)
	await d.tp(YARD_SPOT.x, YARD_SPOT.y, d.yaw_to(YARD_SPOT.x, YARD_SPOT.y, CIRCLE_CENTER.x, CIRCLE_CENTER.y), 12.0, NAN, 1.0)
	d.cmd(NetProtocol.DEBUG_FORT_CAPTURE_SPEED, PackedByteArray([CAPTURE_SPEED]))
	var start_owner: int = _state().owner if _state() != null else 0
	_last_owner = start_owner
	var end: int = Time.get_ticks_msec() + int(CAPTURE_WAIT_S * 1000.0)
	var next_heal: int = 0
	var entered: bool = false
	var changed_at: int = 0
	var banner_steps: Array = [0.3, 0.9, 1.6, 2.4, 3.4, 5.0]
	var banner_done: int = 0
	var next_fill: float = 0.15
	while Time.get_ticks_msec() < end:
		var now: int = Time.get_ticks_msec()
		if now >= next_heal:
			d.heal()
			next_heal = now + 300
		if d.client.is_dead() or d.client.is_downed():
			await d.ensure_alive()
			await d.tp(YARD_SPOT.x, YARD_SPOT.y, d.yaw_to(YARD_SPOT.x, YARD_SPOT.y, CIRCLE_CENTER.x, CIRCLE_CENTER.y), 12.0, NAN, 0.6)
		var state: FortressState = _state()
		if state == null:
			await d.step()
			continue
		d.look(d.yaw_to(d.pos().x, d.pos().z, CIRCLE_CENTER.x, CIRCLE_CENTER.y), 12.0)
		var progress: float = _view.get_progress_fraction_now(_id)
		if state.phase == FortressState.Phase.VULNERABLE and _rings["vacio"] == 0 and not _video:
			_rings["vacio"] = 1
			await d.shot("captura/anillo_vacio.png", "círculo de captura vacío, fuerte vulnerable", "cámara fija en el patio")
		if state.phase == FortressState.Phase.CAPTURING and not entered:
			entered = true
		if state.phase == FortressState.Phase.CAPTURING and progress >= next_fill and not _video:
			_rings["llenando"] += 1
			next_fill += 0.28
			await d.shot("captura/anillo_llenando_%02d.png" % _rings["llenando"],
					"círculo llenándose (%d %%)" % int(progress * 100.0), "cámara fija en el patio")
		if state.contested and _rings["disputado"] < 2 and not _video:
			_rings["disputado"] += 1
			await d.shot("captura/anillo_disputado_%02d.png" % _rings["disputado"], "captura disputada", "cámara fija en el patio")
			await d.wait(0.35)
		if state.owner != _last_owner and changed_at == 0:
			changed_at = now
			d.note("captura: el fuerte cambia de dueño (%d -> %d)" % [_last_owner, state.owner])
		if changed_at > 0:
			var since: float = float(now - changed_at) / 1000.0
			if banner_done < banner_steps.size() and since >= float(banner_steps[banner_done]) and not _video:
				banner_done += 1
				await d.shot("captura/estandarte_%02d.png" % banner_done, "estandarte %.1f s después del cambio de dueño" % since,
						"cámara fija en el patio")
			if since >= AFTER_CAPTURE_S:
				return
		await d.step()
	d.note("captura: la captura no terminó en %d s" % int(CAPTURE_WAIT_S))
