extends Node
## Opens the map screen on its own (open this scene and press F6). The player stands at the festival.
## For automated checks, after "--" on the command line:
##   --select=<event id>   pick an event      --route   set the GPS route to it
##   --zoom=<px per m>     zoom on it          --shot=<path.png>   save a screenshot after a moment and quit
##   --minimap             show the driving minimap instead of the map screen

@export var player_position: Vector2 = Vector2(-350.0, 250.0)
@export var player_heading_deg: float = 60.0


func _ready() -> void:
	MapData.player_position = player_position
	MapData.player_heading = deg_to_rad(player_heading_deg)
	var map: WorldMap = preload("res://scenes/ui/world_map.tscn").instantiate()
	map.pause_game = false
	add_child(map)
	var opts_early := OS.get_cmdline_user_args()
	if "--minimap" in opts_early:
		add_child(preload("res://scenes/ui/minimap.tscn").instantiate())
		MapData.player_speed = 12.0
	else:
		map.open()
	var opts := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		opts[kv[0]] = kv[1] if kv.size() > 1 else ""
	if opts.has("select"):
		var e := MapData.event_by_id(opts["select"])
		MapData.select_event(opts["select"])
		if opts.has("route") and not e.is_empty():
			MapData.set_waypoint(MapData.event_position(e), opts["select"])
		if opts.has("zoom") and not e.is_empty():
			var canvas: MapCanvas = map.find_children("*", "MapCanvas", true, false)[0]
			canvas.focus_on((MapData.event_position(e) + MapData.player_position) * 0.5, float(opts["zoom"]), true)
	if opts.has("shot"):
		for i in 45:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(opts["shot"])
		get_tree().quit()
