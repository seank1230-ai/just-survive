# Publishes a new test build of Just Survive:
#   1. bumps the build number (GAME_BUILD in main.gd, Android version code/name)
#   2. exports the web build and the Android APK (debug builds: FPS counter on)
#   3. pushes the web build to GitHub Pages (the play link updates by itself)
#   4. creates a GitHub release "build-N" with the APK; installed apps see it and offer
#      "Update available" on their menu
# Usage (from the project folder):  powershell -File tools\publish-test-build.ps1
# Add -NoBump to republish without changing the build number (for example after a failed upload).
param(
	[switch]$NoBump,
	[string]$Godot = "$env:USERPROFILE\Downloads\Godot_v4.7.2-stable_win64\Godot_v4.7.2-stable_win64_console.exe",
	[string]$PlayRepo = "$env:USERPROFILE\Documents\just-survive-play",
	[string]$Gh = "C:\Program Files\GitHub CLI\gh.exe",
	[string]$Git = $(if (Test-Path "C:\Program Files\Git\cmd\git.exe") { "C:\Program Files\Git\cmd\git.exe" } else { "git" }),
	[string]$Repo = "seank1230-ai/just-survive-play"
)
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot -Parent
$gd = Join-Path $root "main.gd"
$ep = Join-Path $root "export_presets.cfg"

# 1. build number
$text = [IO.File]::ReadAllText($gd)
$m = [regex]::Match($text, 'const GAME_BUILD := (\d+)')
if (-not $m.Success) { throw "GAME_BUILD not found in main.gd" }
$n = [int]$m.Groups[1].Value
if (-not $NoBump) {
	$n += 1
	[IO.File]::WriteAllText($gd, $text.Replace($m.Value, "const GAME_BUILD := $n"))
	$cfg = [IO.File]::ReadAllText($ep)
	$cfg = $cfg -replace 'version/code=\d+', "version/code=$n"
	$cfg = $cfg -replace 'version/name="[^"]*"', "version/name=`"0.$n`""
	[IO.File]::WriteAllText($ep, $cfg)
}
Write-Host "Publishing build $n"

# make sure Godot knows where Java is (opening the editor can blank this setting)
$es = "$env:APPDATA\Godot\editor_settings-4.7.tres"
$jdk = Get-ChildItem "C:\Program Files\Eclipse Adoptium" -Directory -ErrorAction SilentlyContinue | Where-Object Name -like "jdk-17*" | Select-Object -First 1
if ($jdk -and (Test-Path $es)) {
	$t = [IO.File]::ReadAllText($es)
	$t = $t -replace 'export/android/java_sdk_path = "[^"]*"', ('export/android/java_sdk_path = "' + ($jdk.FullName -replace '\\', '/') + '"')
	[IO.File]::WriteAllText($es, $t)
	$env:JAVA_HOME = $jdk.FullName
}

# 2. export
$web = Join-Path $root "build\web"
$apkDir = Join-Path $root "build\android"
foreach ($d in @($web, $apkDir)) {
	if (Test-Path $d) { Remove-Item $d -Recurse -Force }
	New-Item -ItemType Directory -Force $d | Out-Null
}
$apk = Join-Path $apkDir "just-survive.apk"
& $Godot --headless --path $root --export-debug "Web" (Join-Path $web "index.html") | Out-Null
& $Godot --headless --path $root --export-debug "Android" $apk | Out-Null
if (-not (Test-Path (Join-Path $web "index.wasm"))) { throw "web export failed" }
if (-not (Test-Path $apk)) { throw "Android export failed" }

# 3. web build -> GitHub Pages
Get-ChildItem $PlayRepo -File | Where-Object Name -ne ".nojekyll" | Remove-Item -Force
Copy-Item (Join-Path $web "*") $PlayRepo -Recurse
& $Git -C $PlayRepo add -A
& $Git -C $PlayRepo commit -q -m "Test build $n"
& $Git -C $PlayRepo push -q origin main

# 4. APK -> release build-N (marked latest, so the stable download link points at it)
& $Gh release create "build-$n" $apk --repo $Repo --title "Test build $n" --latest --notes "Android test build $n (debug: shows the FPS counter). Installed copies offer this update on their menu."
Write-Host "Done: build $n"
Write-Host "Web:     https://seank1230-ai.github.io/just-survive-play/"
Write-Host "Android: https://github.com/$Repo/releases/latest/download/just-survive.apk"
