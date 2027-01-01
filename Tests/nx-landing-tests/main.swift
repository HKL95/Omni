import Foundation

typealias Logic = StrataNXLandingLogic

func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { print("FAIL line \(line): \(what)"); exit(1) } }

// Which games are NX2Apple's.
let tid = "01007EF00011E000"
check(Logic.isNX(info: ["DMTitleID": tid], hasLauncher: true), "a title ID makes an NX game")
check(Logic.isNX(info: ["CFBundleIdentifier": "org.nxnative.01007ef00011e000"], hasLauncher: true), "the bundle ID makes one too")
check(!Logic.isNX(info: ["DMTitleID": tid], hasLauncher: false), "no launcher, no landing screen to skip")
check(!Logic.isNX(info: ["CFBundleIdentifier": "com.example.game"], hasLauncher: true), "another game is left alone")
check(!Logic.isNX(info: ["DMTitleID": "XYZ"], hasLauncher: true), "a bad title ID is not an NX game")

// The rows of launcher.json, as the game lists them.
let json = """
{"schema": 1, "game": "\(tid)", "settings": [
 {"env": "DM_FPS_TARGET", "kind": "choice", "section": "Game", "label": "Frame rate", "note": "", "default": "30", "options": [["30", "30 fps"], ["60", "60 fps"]]},
 {"env": "DM_RENDER_SCALE", "kind": "range", "section": "Game", "label": "Render scale", "note": "", "default": 1.0, "min": 0.5, "max": 1.0, "step": 0.05},
 {"env": "DM_FPS_HOLD", "kind": "toggle", "section": "Performance", "label": "Hold", "note": "", "default": "on", "on": "on", "off": "off"},
 {"env": "lower_case", "kind": "choice", "label": "Bad name", "note": "", "default": "1", "options": []},
 {"env": "DM_NO_LABEL", "kind": "choice", "note": "", "default": "1", "options": []},
 {"env": "DM_BAD_KIND", "kind": "slider", "label": "Bad", "note": "", "default": "1"}
]}
"""
let rows = Logic.rows(Data(json.utf8))
check(rows.count == 3, "only the three well-formed rows: \(rows.count)")
check(rows[0].options == [["30", "30 fps"], ["60", "60 fps"]], "choice options")
check(rows[1].kind == .range && rows[1].def == "1" && rows[1].step == 0.05, "range row: default written like its values")
check(rows[2].section == "Performance" && rows[2].on == "on", "toggle row")
check(rows[0].section == "Game" && Logic.rows(Data("junk".utf8)).isEmpty, "bad files give no rows")

// Saved values are checked against the rows.
let cleaned = Logic.clean(rows, ["DM_FPS_TARGET": "60", "DM_RENDER_SCALE": "7", "DM_FPS_HOLD": "maybe"])
check(cleaned["DM_FPS_TARGET"] == "60", "a valid choice is kept")
check(cleaned["DM_RENDER_SCALE"] == "1", "a range is held at its top: \(cleaned["DM_RENDER_SCALE"] ?? "nil")")
check(cleaned["DM_FPS_HOLD"] == "on", "an invalid toggle falls back to the default")
check(Logic.clean(rows, ["DM_FPS_TARGET": "999"])["DM_FPS_TARGET"] == "30", "an unknown choice falls back to the default")
check(Logic.clean(rows, ["DM_RENDER_SCALE": "nan"])["DM_RENDER_SCALE"] == "1", "not a number falls back")
check(Logic.clean(rows, ["DM_RENDER_SCALE": "0.2"])["DM_RENDER_SCALE"] == "0.5", "a small range is held at its bottom")

// The file: sorted, one line each, and the landing screen switched off last.
let text = Logic.envText(["DM_RENDER_SCALE": "0.75", "DM_FPS_TARGET": "60", "DM_LAUNCHER": "1", "OTHER": "x", "DM_BAD\nKEY": "y", "DM_TWO": "a\nb"])
check(text == "DM_FPS_TARGET=60\nDM_RENDER_SCALE=0.75\nDM_LAUNCHER=0\n", "file text: \(text.debugDescription)")
check(Logic.envText([:]) == "DM_LAUNCHER=0\n", "an empty preset still switches the screen off")
check(Logic.isKey("DM_FPS_TARGET") && !Logic.isKey("dm_fps") && !Logic.isKey("PATH") && !Logic.isKey("DM_a"), "name rules")

// Icons come from the words in a setting's name.
check(Logic.symbol(env: "DM_FPS_TARGET", kind: .choice) == "speedometer", "frame rate")
check(Logic.symbol(env: "DM_RENDER_SCALE", kind: .range) == "viewfinder", "render scale")
check(Logic.symbol(env: "DM_LANG", kind: .choice) == "globe", "language")
check(Logic.symbol(env: "DM_AUDIO_VOLUME", kind: .range) == "speaker.wave.2", "audio")
check(Logic.symbol(env: "DM_PAD_MAP", kind: .choice) == "gamecontroller", "controller map")
check(Logic.symbol(env: "DM_SOMETHING_NEW", kind: .toggle) == "switch.2", "unknown toggle")
check(Logic.symbol(env: "DM_SOMETHING_NEW", kind: .range) == "slider.horizontal.3", "unknown range")
check(Logic.symbol(env: "DM_SOMETHING_NEW", kind: .choice) == "list.bullet", "unknown choice")

print("PASS: NX landing logic.")
