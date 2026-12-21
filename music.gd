extends Node
# Stage music built from stems (Logic exports, converted by tools/import-stems.sh).
# Put equal-length .ogg stems in res://music/<stage>/, where <stage> is a key from
# LEVEL_ORDER in main.gd (quake, tsunami, sky, bike, car). They play locked together and loop.
# File-name order is layer order: the first stem always plays, the rest fade in one by one
# as the intensity main.gd passes in goes from 0 to 1. A stage with no stems stays silent.
# A stage in ARRANGE follows its own arrangement instead, with every change on the beat.

const DIR := "res://music/"
const BUS := "Music"
const VOLUME_DB := 0.0       # overall music level (songs are imported at -18 LUFS)
const CEILING_DB := -3.0     # the limiter holds the music's peaks here, whatever layers are playing
const OUT_CEILING_DB := -0.5 # and everything together, music and SFX, stays under this
const STAGE_FADE := 1.5      # seconds to fade the whole track in or out
const LAYER_IN := 1.5        # seconds for a layer to come in...
const LAYER_OUT := 4.0       # ...and to leave, so quick changes in danger don't pump

const CUT := 0.04            # arranged stems drop out this fast (seconds); they come in at once,
const AHEAD := 0.045         # this long before the beat, so the first hit isn't softened

# Steps play in order and never go back until the stage restarts. "play" lists the stems by the
# number their file name starts with. A step waits until you're "at" that far through the stage
# (0..1), then starts on the next two-bar phrase; "bar": 2 starts it on the phrase's second bar
# instead, which makes a one-bar break before the step after it. A "cue" step waits for main.gd to
# call cue() with that name: it skips straight there on the next beat, whatever step the song had
# reached. "every" changes how many beats apart a step can start (8 for "at", 1 for "cue").
# "hard_start" begins the song at full volume instead of fading it in.
const ARRANGE := {
	# one drum part at a time (4, 5 or 6), and the intro pair (6 and 8) only opens the song
	"tsunami": {"bpm": 120.0, "hard_start": true, "steps": [
		{"at": 0.0, "play": [1, 6, 8]},              # the intro pair, as you turn and see the wave
		{"at": 0.06, "play": [1, 6, 8, 2]},
		{"at": 0.14, "play": [1, 2, 5], "every": 16},          # the lighter drums, after the intro's fill
		{"at": 0.22, "play": [1, 2, 4], "every": 16},          # the fuller drums take over
		{"at": 0.30, "play": [1], "every": 16, "bar": 4},      # a break...
		{"at": 0.30, "play": [1, 2, 4, 7], "every": 16},       # ...into the bass
		{"at": 0.47, "play": [1, 2, 4, 7, 3], "every": 16},
		{"cue": "plane", "play": [1, 2], "every": 4},          # A PLANE! one bar's hush...
		{"at": 0.0, "play": [1, 2, 4, 7, 3], "every": 4},      # ...then everything for the rescue
	]},
	"sky": {"bpm": 128.0, "steps": [
		{"at": 0.0, "play": [1]},
		{"at": 0.08, "play": [1, 3]},
		{"at": 0.18, "play": [1, 3, 2]},
		{"at": 0.28, "play": [1], "bar": 2},         # the break
		{"at": 0.28, "play": [1, 3, 2, 4]},
		{"at": 0.38, "play": [1, 3, 2, 4, 5]},       # in before the earliest rip (0.48)
		{"cue": "rip", "play": [1, 3, 2, 4, 5, 6]},
	]},
	"car": {"bpm": 111.0, "steps": [
		{"at": 0.0, "play": [1]},                    # climbing into the car
		{"at": 0.14, "play": [1, 2]},                # DRIVE!
		{"at": 0.25, "play": [1, 2, 3]},
		{"at": 0.33, "play": [1, 2, 3, 4]},
		{"at": 0.45, "play": [1], "bar": 2},         # a break into the bass
		{"at": 0.45, "play": [1, 2, 3, 4, 5]},
		{"cue": "junction", "play": [1], "every": 4},          # left or right? a second break...
		{"cue": "choice", "play": [1, 2, 3, 4, 5], "every": 4},    # ...until you've chosen
	]},
}
const BAR := 4.0             # beats

var volume := 1.0            # the Music volume setting
var ids := PackedInt32Array()      # the number each stem's file name starts with
var arr := {}                # this stage's arrangement, if it has one
var step := 0
var pending := ""            # a cue waiting for its beat
var beat := 0.0              # beats since the song started, counted on through the loops
var loops := 0
var last_pos := 0.0
var player: AudioStreamPlayer
var mix: AudioStreamSynchronized = null
var stage := ""
var fade := 0.0
var gains := PackedFloat32Array()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_setup_bus()
	player = AudioStreamPlayer.new()
	player.bus = BUS
	add_child(player)

# buses outlive a scene reload, so this only builds it once. A "Music" bus made in the
# editor's Audio panel is used as it is, effects and all.
func _setup_bus() -> void:
	# music on top of thunder and impacts can go past full scale: a limiter on Master catches that
	if not range(AudioServer.get_bus_effect_count(0)).any(func(i): return AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter):
		var out := AudioEffectHardLimiter.new()
		out.ceiling_db = OUT_CEILING_DB
		AudioServer.add_bus_effect(0, out)
	if AudioServer.get_bus_index(BUS) >= 0:
		return
	var b := AudioServer.bus_count
	AudioServer.add_bus(b)
	AudioServer.set_bus_name(b, BUS)
	AudioServer.set_bus_send(b, "Master")
	AudioServer.set_bus_volume_db(b, VOLUME_DB)
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = CEILING_DB
	AudioServer.add_bus_effect(b, lim)

# called every frame by main.gd; want = "" fades to silence. progress is how far through the stage
# you are; intensity also rises when the danger behind you gets close (both 0..1).
func update(dt: float, want: String, intensity: float, progress: float) -> void:
	if want != stage:
		fade = move_toward(fade, 0.0, dt / STAGE_FADE)
		if fade <= 0.0:
			_load_stage(want)
	elif mix != null:
		fade = move_toward(fade, 1.0, dt / STAGE_FADE)
	if mix == null:
		return
	player.volume_db = linear_to_db(maxf(fade * volume, 0.0001))
	if not arr.is_empty():
		_arrange(progress)
		for i in gains.size():
			gains[i] = 1.0 if ids[i] in arr.steps[step].play else move_toward(gains[i], 0.0, dt / CUT)
			mix.set_sync_stream_volume(i, linear_to_db(maxf(gains[i], 0.0001)))
		return
	for i in gains.size():
		# with 4 stems, layers 2-4 come in at 0.25, 0.5 and 0.75
		var on := i == 0 or intensity >= float(i) / gains.size()
		gains[i] = move_toward(gains[i], 1.0 if on else 0.0, dt / (LAYER_IN if on else LAYER_OUT))
		mix.set_sync_stream_volume(i, linear_to_db(maxf(gains[i], 0.0001)))

# something happened in the game that an arrangement may be waiting for
func cue(name: String) -> void:
	pending = name

# a new run: arrangements build up from the start again
func restart() -> void:
	step = 0
	pending = ""

func _arrange(progress: float) -> void:
	var pos := player.get_playback_position()
	var length: float = mix.get_sync_stream(0).get_length()
	if pos < last_pos - length * 0.5:
		loops += 1
	last_pos = pos
	var was := beat
	beat = (loops * length + pos + AHEAD) * arr.bpm / 60.0
	var steps: Array = arr.steps
	if pending != "":
		for i in range(step + 1, steps.size()):
			if steps[i].get("cue", "") == pending:
				var every := float(steps[i].get("every", 1.0))
				if floorf(beat / every) > floorf(was / every):
					step = i
					pending = ""
				return
		pending = ""
	if step + 1 < steps.size() and progress >= float(steps[step + 1].get("at", INF)):
		var off := BAR * (int(steps[step + 1].get("bar", 1)) - 1)
		var every := float(steps[step + 1].get("every", BAR * 2.0))
		if floorf((beat - off) / every) > floorf((was - off) / every):
			step += 1

func _load_stage(name: String) -> void:
	player.stop()
	if stage != "":
		pending = ""
	stage = name
	mix = null
	arr = {}
	ids = PackedInt32Array()
	step = 0
	beat = 0.0
	loops = 0
	last_pos = 0.0
	gains = PackedFloat32Array()
	if name == "":
		return
	var stems: Array[AudioStreamOggVorbis] = []
	# ResourceLoader (not DirAccess) lists imported files in exported builds too
	var files := Array(ResourceLoader.list_directory(DIR + name))
	files.sort()
	for f: String in files:
		if f.get_extension() == "ogg" and stems.size() < AudioStreamSynchronized.MAX_STREAMS:
			var s := load(DIR + name + "/" + f) as AudioStreamOggVorbis
			if s != null:
				s.loop = true
				stems.append(s)
				ids.append(int(f.get_slice("_", 0)))
	if stems.is_empty():
		return
	mix = AudioStreamSynchronized.new()
	mix.stream_count = stems.size()
	gains.resize(stems.size())
	gains[0] = 1.0
	# only if the stems it was written for are all here; otherwise the layers spread evenly
	if ARRANGE.has(name) and ARRANGE[name].steps.all(func(s): return s.play.all(func(n): return n in ids)):
		arr = ARRANGE[name]
		if arr.get("hard_start", false):
			fade = 1.0
	for i in stems.size():
		mix.set_sync_stream(i, stems[i])
		mix.set_sync_stream_volume(i, linear_to_db(maxf(gains[i], 0.0001)))
	player.stream = mix
	player.volume_db = linear_to_db(maxf(fade * volume, 0.0001))
	player.play()
