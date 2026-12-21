# Just Survive — Godot 4 (vertical slice)

Native-engine port: **Valley collapse** (earthquake, on foot) ending in a cliff jump into a kayak, then **Tsunami** (paddling through a flooded town).
Tested on Godot 4.7.2. Run with `-- --autostart` on the command line to skip the menu.

## Open it
1. Install Godot 4.3+ (standard build) from godotengine.org.
2. Project Manager → Import → select `project.godot`.
3. Press F5. On desktop: arrows/WASD to steer, Space/Up jump (twice for double jump), Down duck. Esc pauses. Gamepads work too (left stick/D-pad steer, A jump, B duck, LB/RB/Y look, Start pause).

## What's in
- Four looks, picked in Settings > Display (remembered between runs): **Cel shaded** (flat two-tone lighting, ink outlines), **PS1 / N64** (low-res pixels, dither, wobbling vertices) and **Soft pastel** (soft shading, no outlines, muted pastel colours, thick layered mist, sun haze) and **90s retro** (chunky pixels, gritty high-contrast textures, stepped lighting that darkens in bands with distance, a small hard-banded palette, red dawn skies). Command line: `-- --cel`, `-- --ps1`, `-- --pastel` or `-- --retro` forces one.
- Stormy sky, smoke columns on the horizon, slabs peeling off the canyon walls, burning wrecked cars, rubble at the wall feet, leaning poles with torn wires, pre-cracked road
- Tremors drag you sideways and crack the floor; procedural heartbeat, breathing and rumble (no sound files). No footsteps: the running sound is your breathing, which gets faster and heavier the longer you've been running
- Canyon walls, pine trees (snapped after the quake), utility poles, roadside boulders, road that turns to dirt track and mud
- Earthquake ruptures: jagged full-width chasms, half cracks you steer round, staggered pairs, long cracks down the road
- Mudslides: a scar opens down a canyon wall, boulders and torn trees tumble down it, then a lumpy flow with a dust cloud surges across the road
- Whole fallen redwoods (roots, trunk, crown) across the road to jump; a crownless redwood leaning across at head height to slide under; wrecked cars to dodge
- First-person run, double jump, duck, health + medkits, stamina vignette (the only HUD besides hearts and %)
- Tease / rupture / climax pacing, fissures, falling beams, falling boulders with ground markers
- Collapse wall behind you (look BEHIND to see it); hits pull it closer
- Look left / right / behind buttons (Q / E / X on a keyboard), plus optional gyroscope look on a phone (Settings > Controls > Motion)
- Swipe controls (on by default, Settings > Controls > Swipe) anywhere off the buttons: swipe left/right to steer, up to jump (climb in the skydive, paddle burst in the kayak), down to duck/dive. Keep your finger down after a swipe to hold that direction. The on-screen arrow buttons still work too.
- The menu shows a live preview of the level you pick, playing in the background as you flip through levels.
- Next level setting: *In order* plays earthquake, tsunami, skydive, volcano escape, the road home in story order from the level you pick. *Surprise me* plays the rest in a random order, so you never know which disaster comes next. Saved between sessions.
- The skydive has three endings, chosen by which level comes next: the volcano erupts (leads straight into the dirt-bike escape), an earthquake rips the valley apart as you land (leads into the earthquake level), or a meteor hits the ocean and a tsunami pours down the valley (leads into the kayak). With Surprise me on, a skydive that ends the run picks one of the three at random. Test flags: `--skyend --endquake`, `--skyend --endtsunami`.
- Secret level in the skydive: sometimes a rip in space-time tears open far ahead and an alien ship flies out of it. Steer into it and you and your buddy fall through into deep space: dodge asteroids, wrecked satellites and alien saucers on the way to a black hole feeding on a pulsar. It pulls you both in (spaghettified down a tunnel of light, through the event horizon) and the rip spits you back out over the valley, erupting in the sky as you parachute down, land and find the dirt bike. Test flags: `--rift`, `--space`, `--spaceend`.
- Android test builds check GitHub for a newer build and offer "Update available" on the menu. Publish one with `tools/publish-test-build.ps1`.
- Haptics via `Input.vibrate_handheld` (works on Android; iOS support is limited)
- Completion %

## Export to phone
- Android: Project → Install Android Build Template, set up the SDK, Export → Android. Needs a Google Play account ($25) to publish.
- iOS: needs a Mac with Xcode and an Apple developer account ($99/yr). Install Godot's export templates (Editor → Manage Export Templates), then generate the Xcode project with the "iOS" preset:

      godot --headless --path . --export-debug "iOS" build/ios/JustSurvive.ipa

  Open `build/ios/JustSurvive.xcodeproj`, pick your iPhone and Run. The preset only writes the Xcode project (`build/` isn't committed); set your own team ID in the preset (`application/app_store_team_id`) if you're not on the same Apple team. The iOS Simulator can't run Godot 4.8's renderers, so test on a device.

## Watch the animations
Extras > Watch plays a tour of every set piece without playing: the opening cinematic, the fallen redwoods, a mudslide, the run off the cliff into the kayak with the tsunami look-back, then lightning around the kayak, then the seaplane rescue. SKIP moves to the next scene. Command line: `-- --tour`.

## Opening
First start of Valley collapse plays a 12 s cinematic: driving through the redwoods, the quake hits, a redwood falls on the car, you get out, the road opens and swallows the car, RUN! A SKIP button is top right. It plays once ever (remembered in `user://style.cfg`); Extras > Replay plays it again. `-- --nocine` skips it from the command line.

## Tsunami level
- Intro: you turn and see the wave towering behind you, then PADDLE!
- Steer with the arrows; UP is a paddle burst (outrun the wave), DOWN is brace (a side wave passes over you without damage, but you slow down)
- The tsunami behind you: as the wave front passes each shoreline building on the left and right, it topples into the channel, sheds debris, splashes and sinks; the surge rides in front
- Hazards: lightning (a glowing patch on the water, then a bolt into a column of spray with a spreading ring), drifting boats (some on fire), whirlpools that pull you in, waves sweeping in from the sides, drifting logs
- Ending: a cargo floatplane roars in low from behind, lands ahead and drops its rear gate into the water; you paddle up the ramp into the hold, then turn to watch out of the open gate as it takes off, with the wave almost on the ramp before the plane climbs clear. The gate swings shut, SKYDIVE. The Skydive level itself is not built yet.
- Test flags: `-- --autostart --tsunami` starts in the kayak, `-- --autostart --jump` starts 40 m before the cliff, `-- --rescue` starts just before the seaplane

## Wingsuit skydive
- Starts after the seaplane climbs away (or pick Level: Wingsuit skydive). You glide down from 1400 m over farmland, lakes and mountains in a wingsuit.
- Left/right steer, up pulls up (slower), down dives (faster). Fly through clouds; dodge flocks of birds, airliners crossing your path and meteors (later on); grab medkits.
- At 240 m the chute opens, you look up at the canopy, then drift down onto a field. Test flags: `-- --sky --autostart`, `-- --skyend` (starts just before the chute).

## Next to port
Snow avalanche, Volcano, Skydive, Endless mode with checkpoints.

## Volcano escape (dirt bike)
- Comes straight after the skydive's volcano ending: you land, the mountain erupts, you spot a dirt bike and the camera swings in over your shoulder. Can also be picked as Level: Volcano escape (bike).
- Ride 1.5 km up a winding trail away from the volcano. Left/right steer, up hops the bike, down brakes.
- Hazards: rocks, burning fallen trees and lava cracks across the trail (hop them), lava bombs arcing over from behind (their shadows show where they'll land, and they leave burning craters), dirt ramps for big air. First-aid kits float over the trail every couple of hundred metres (more often on easier settings), plus extra ones while you're hurt; ride through one for a heart. Lava pours down the mountainsides, and most of those streams spill out across the trail like the valley's mudslides (pass before it covers your side, steer round it or hop it) and about one in five trees on the slopes is on fire.
- A lava flow chases you the whole way, a little slower than your top speed; crash or brake too much and it catches you.
- The skydive starts with the burning seaplane flying just ahead of you, exploding and throwing fireballs and flaming wreckage back at you before it breaks apart.
- Seen from your own eyes like the skydive: your handlebars and arms at the bottom of the screen, your buddy on a blue bike riding ahead, weaving round rocks and hopping logs.
- Starts on a bright, beautiful day; the ash closes in the farther you ride until the sky is blood red and black, the sun a dim red glow and the lava the brightest thing left.
- Ending: a last lava bomb throws you off the bike. You land on your back, get up, spot the red car from the valley and your buddy riding for it, see a burning rock from the volcano land right on him, run to the car, jump in and drive away up the trail: SAFE AT LAST.
- Test flags: `-- --bike --autostart`, add `--bikeend` to start just before the ending.
- After you climb into the car: SAFE AT LAST... then a giant asteroid comes down in front of you. You take the wheel for a 1 km drive in the dark with headlights: asteroids come screaming down onto one side of the road (a red ring warns you where) and leave burning craters to drive round, lava cracks cover part of the road, active fissures glow and then blast lava fountains, and more asteroids slam down ahead.
- The trail ends at the main road: LEFT OR RIGHT? Turn left and you drive home, the ash clears to a warm evening and your family waves from the yard. You climb out and the camera pulls back... then the sky tears open and turns purple, its vast head rises out of the ground behind the house, filling the sky (red slit eyes, a crest of horns, a curtain of face tentacles curling on the ground), while you stand small in front of it holding up a red flare; one tentacle snatches your family, tentacles burst from the ground and drag the house under, and you run and jump into the swirling pit after them: TO BE CONTINUED. Turn right (or don't choose) and it's SAFE AND SOUND... until the earthquake hits and you're back at the start of the valley, one difficulty step harder each time round (back to your setting when you return to the menu).
- Test flags: `--bikeend` (just before the bike ending), `--carend` (in the car just before the junction), add `--goleft` to take the home turn.

## Final level: the road home (car)
- Starts the moment you climb into the red car at the end of the volcano escape (FINAL LEVEL: THE ROAD HOME), or pick Level: The road home (car). It always comes straight after the bike.
- Dying here restarts the car level, not the bike. Test flag: `-- --car --autostart`.

- Junction, no choice: if you don't steer left or right, the car rolls to a stop, you climb out with your flare, and a world-ending asteroid comes down beyond the hills. Everything goes white, the camera pulls out into space, the blast spreads across the Earth, it cracks open and blows apart. GAME OVER. Test with `-- --bike --autostart --carend --stay`.
- Home is a Cape Cod cottage (grey shingles, dark roof with a long dormer, brick chimney, white six-over-six windows, sunroom, hydrangeas, white picket fence). Your family and you are proper figures with faces, hair and hands; the family turns to watch you pull in. The sky opening is a black hole with a glowing accretion disc that takes on the colour of the sky.
- The car level now has many more asteroids (single strikes plus left/right slaloms, and more falling out of the sky ahead) and is lit by fire: an orange haze and burning horizon instead of near-black.
- Right turn at the junction: tyres screech, the camera breaks free and rises until the car is two red taillights in the dark valley, and the sky is full of burning asteroids. A time-lapse down the coast road (guardrail, cliffs, the ocean) with impacts and ash plumes behind, while the night turns indigo, grey, then a golden dawn over the sea. Back in the seat: SAFE... AT LAST. The coffee cup on the dash rattles, the road splits, a wall of debris swallows the sun, cut to black, and it loops back to the earthquake, harder. Test with `-- --bike --autostart --carend --goright`.
- After you jump into the pit: a white flash and you fall in slow motion through a white void toward R'lyeh: cyclopean greenish-black monoliths leaning at wrong angles, titan-sized arches and ledges, glowing glyphs and slime, fragments drifting loose, a second city hanging upside down, and the stepped citadel with its carved portal. The camera pulls back from you (a speck) until Cthulhu, whole, fills the view, clinging to his city with both hands, wings spread. His eyes open on you. TO BE CONTINUED.
- The junction now reads GO HOME (left), CONTINUE (right) or YIELD (a yield sign straight ahead: do nothing and the car stops). The doom ending's Earth is a painted map of the real continents with clouds, and several impacts break out across it.
- The void after the jump is the same shifting purple sky as above the house, with the black hole behind him; Cthulhu is olive-green with a wrinkled brain-like head, burning eyes and a swaying beard of tentacles, and at the end he leans in and reaches for you.

## Stage music (stems)
- `music.gd` plays a stage's stems locked together and looping. Layers fade in as you get further through the stage or as the danger closes in; a stage with no stems just has the procedural sound.
- Export equal-length WAVs from Logic into a folder outside this project, numbered in the order they should come in (`1 Base`, `2 Drums`, `3 Lead`...), then: `tools/import-stems.sh <quake|tsunami|sky|bike|car> <folder>` (needs ffmpeg; `--replace` swaps a stage's music). It writes `music/<stage>/*.ogg`, and smooths the last 10 ms of any stem that's cut off mid-note so it doesn't click when it loops.
- The first stem always plays; the others are spread evenly (with 4 stems, layers 2-4 come in at 25%, 50% and 75%). Overall level is `VOLUME_DB` in `music.gd`.
- The skydive follows its own arrangement (`ARRANGE` in `music.gd`): 1 Base, then 3 Drums, 2 Drums, a one-bar break, 4 Bass, 5 Rhythm, and 6 Lead when you fly into the rip in space-time. Changes land on two-bar phrases (the rip on the next beat) and nothing drops back out until you restart.
- The road home has one too: 1 Base while you climb in, 2 Lead as you drive off, 3 Drums, 4 Drums, a one-bar break, and 5 Bass about halfway through the drive. It drops to 1 Base again while the junction asks left or right, and everything comes back on the next bar once the car commits (whichever ending you get).
- Tsunami (Cold Days) opens with 1 Base plus the intro pair, 6 Intro Drums and 8 Intro Bass, as you turn and see the wave; 2 Strings joins them. The pair then gives way to 5 Drums, 4 Drums takes over from those, and after a one-bar break on 1 Base come 7 Bass and then 3 Lead. "A PLANE!" brings a one-bar hush, then everything for the rescue. Only one drum part (4, 5 or 6) ever plays at a time, and the intro pair is only for the opening. The import measures all eight stems at once, so import it with `TARGET_LUFS=-16.5` to land the real mix at -18.
- An arrangement needs the song's tempo (`bpm`) and finds stems by the number at the start of their names, so keep both right when you re-export.
- Mastering: stems leave Logic without the Stereo Out chain, so the import brings every song to -18 LUFS (measured with all stems playing, same gain on each; `TARGET_LUFS=-16` before the command overrides it for one song), and the game plays them through a "Music" bus with a limiter (`CEILING_DB`). A second limiter on Master (`OUT_CEILING_DB`) keeps music plus SFX from clipping. Add a bus named `Music` in the Audio panel to use your own effects instead.

## Menu, settings and controls
- Main menu: the title up top, then RUN, a level picker (with your best % or "Cleared" under it) and a difficulty picker (`<` / `>` or tap the name), and Extras. Settings is the gear top right. Works with touch, mouse, keyboard or gamepad (arrows/D-pad move the focus, left/right change a picker, Enter/A picks).
- First launch on a phone (or the first RUN on any touch screen): "How will you play?" picks Buttons, Swipe or Tilt, plus text size and reduced shake/flashes. Extras and Settings > Controls can open it again.
- One-time tips the first time you need to steer, jump and duck in Valley collapse, worded for what you play with (buttons, swipe, tilt or keyboard).
- In a run: a progress bar along the top (altitude on the skydive) with a tick at your best; it reddens and pulses as the collapse or wave closes in. The movement buttons only show while you're in control (not in cutscenes), are outlined rather than filled, and fade back after 4 s untouched (Settings > Controls). The look buttons are one BEHIND button just above jump; "All" adds look left/right beside it.
- Pause: the II button top right, Esc/P or Start. A card over the paused run with your hearts, progress and best: Resume (3-2-1 countdown back in, can be turned off), Restart level and Quit to menu (both need a second tap), Settings. The game also pauses itself when the app goes to the background (Settings > Game).
- End of a run: a card with how it ended, how far you got (bar, %, best, NEW BEST), the time, TRY AGAIN (straight back in) and Menu. Wins and the special endings show levels cleared. Records live in `[progress]` in `user://style.cfg`; dev warps and god mode don't count.
- Extras: your record on every level, the animation tour, replay the opening, the controls picker.
- Settings (saved in `user://style.cfg`, `[settings]` section):
  - Switches for on/off, sliders for amounts, segmented buttons for small choices; the look and difficulty keep their `<` `>` steppers. All of it works with a gamepad.
  - Game: difficulty, next-level order, auto-pause, resume countdown, volume (overall, music, SFX), vibration on/off and strength, Reset (two taps).
  - Controls: on-screen buttons Auto (shown on touch screens until a keyboard/gamepad is used) / Show / Hide, jump and duck on the right or left, button opacity, fade when idle, look buttons Off / Behind / All, swipe controls on/off and sensitivity, motion controls Off / Tilt / Look (gyro). Tilt has sensitivity, dead zone, invert, recentre at the start of each run, and a Set centre button; a live readout shows the tilt angle and the steering it gives.
  - Display: look and detail (both reload the game, main menu only), text size Default / Large / Larger (captions, tips, menus and settings), screen rotation (phones), screen shake and flash strength (comfort), frame-rate readout.
- Tilt steering is analog (a little tilt steers a little); on-screen buttons, keys and swipes are full lock and win over it. A gamepad's left stick is analog too.
- The motion sensors are switched on in `project.godot` (`input_devices/sensors/*`): Godot leaves them off by default, so the old gyro look never got any data.

## Developer menu
Open it with the DEV button on the menu, Developer in the pause menu, or F1 / backtick / the gamepad's Back button. It's always there in debug builds; in a release build tap the build number (bottom of the menu) 7 times to unlock it (Lock hides it again).
- God mode, frame rate and draw calls, an on-screen input readout (buttons, swipes, steering, tilt, gyro, gamepads, state), game speed 0.25x-4x.
- In a run: refill hearts, take a hit, die now.
- Warp to any level or set piece: the same test flags as the command line (`--rescue`, `--skyend --endquake`, `--carend --goleft`, ...), applied by reloading the game. They stay on until you quit to the menu.
- Reset settings, clear progress (records, tips, the opening, the first-launch picker), erase all saved data (tap twice), build/engine/device info.
- Test flags for the overlays: `--settings=game|controls|display`, `--devmenu`, `--pausemenu`, `--onboard`, `--extras`, `--endcard`, `--endwin`.

## Screens, rotation and foldables
- The game runs in portrait or landscape (`window/handheld/orientation=6`, sensor). Menus turn with the phone; during a run the screen stays as it is, so tilting to steer can't flip it. Settings > Display > Screen rotation: Auto / Portrait / Landscape (phones only).
- On a foldable (iPhone Duo): portrait on the outer screen, landscape filling the inner screen. Folding or unfolding mid-run pauses the game, re-fits the UI to the new safe area, and the tilt recentres when you resume. Landscape keeps the vertical field of view, so you see more to the sides.
- Settings, pause and dev panels stay 1200 units wide on wide screens.
