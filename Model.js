.pragma library

// Curve names end up in labels and in a command's arguments, so only plain
// names are accepted: no markup, and nothing that could read as an option.
var NAME = /^[A-Za-z0-9][A-Za-z0-9 _.-]{0,39}$/

// The graph's temperature range, °C.
var LOW = 30
var HIGH = 100

// The full-speed curve behind the boost switch. It is kept out of the list.
var BOOST = "full-speed-boost"
var BOOST_TIME = 10 * 60 * 1000

function number(value, low, high) {
  var n = Number(value)
  return value !== null && value !== "" && isFinite(n) ? Math.max(low, Math.min(high, n)) : null
}

function points(raw) {
  if (!Array.isArray(raw)) return []
  var out = []
  for (var i = 0; i < raw.length && i < 50; i++) {
    var t = number(raw[i] && raw[i].temp, 0, 120)
    var s = number(raw[i] && raw[i].speed, 0, 100)
    if (t !== null && s !== null) out.push({ temp: t, speed: s })
  }
  return out.sort(function(a, b) { return a.temp - b.temp })
}

// Fan % a curve asks for at a temperature, interpolated as fw-fanctrl does.
function speedAt(curve, temp) {
  if (!curve || curve.length === 0) return 0
  if (temp <= curve[0].temp) return curve[0].speed
  for (var i = 1; i < curve.length; i++) {
    var a = curve[i - 1], b = curve[i]
    if (temp <= b.temp) return a.speed + (b.speed - a.speed) * (temp - a.temp) / Math.max(1, b.temp - a.temp)
  }
  return curve[curve.length - 1].speed
}

// Temperature at which a curve first reaches full speed, or null.
function fullSpeedAt(curve) {
  for (var i = 0; i < (curve || []).length; i++) if (curve[i].speed >= 100) return curve[i].temp
  return null
}

function find(curves, name) {
  for (var i = 0; i < (curves || []).length; i++) if (curves[i].name === name) return curves[i]
  return null
}

// Reads `fw-fanctrl --output-format JSON print all`; null when it is unusable.
function parse(text) {
  var raw
  try { raw = JSON.parse(String(text || "").slice(0, 200000)) } catch (e) { return null }
  if (!raw || raw.status !== "success") return null
  var temp = number(raw.temperature, 0, 150)
  if (temp === null) return null
  var data = (raw.configuration && raw.configuration.data) || {}
  var all = data.strategies || {}
  var curves = Object.keys(all).filter(function(n) { return NAME.test(n) && n !== BOOST }).slice(0, 40)
    .map(function(n) { return { name: n, points: points(all[n] && all[n].speedCurve), average: averageOf(all[n]) } })
  function known(name) { return find(curves, String(name)) ? String(name) : "" }
  return {
    temperature: temp,
    speed: number(raw.speed, 0, 100) || 0,
    controlled: raw.active === true,
    isDefault: raw["default"] === true,
    boosting: raw.strategy === BOOST,
    strategy: known(raw.strategy),
    defaultStrategy: known(data.defaultStrategy),
    batteryStrategy: data.strategyOnDischarging ? known(data.strategyOnDischarging) : "",
    curves: curves,
    config: data
  }
}

// Seconds of temperature a curve averages before speeding the fans up. They slow
// down at once: fw-fanctrl uses the average or the current reading, whichever
// is lower.
function averageOf(strategy) {
  return Math.round(number(strategy && strategy.movingAverageInterval, 1, 100) || 20)
}

// ---- Editing. Drafts keep whole numbers, temperatures that rise and speeds
// that never fall. The last point is always full speed by SAFE °C, so no curve
// drawn here can leave a hot CPU with slow fans.
var SAFE = 90
var MAX_POINTS = 12
// fw-fanctrl reads a command in one 4096-byte piece; leave room for the rest.
var MAX_CONFIG = 3900
// Curves fw-fanctrl ships. Editing one saves a copy instead.
var STOCK = ["laziest", "lazy", "medium", "agile", "very-agile", "deaf", "aeolus"]

// Seconds the editor offers, fastest to calmest: the range of the curves
// fw-fanctrl ships, so a hot laptop never waits longer than theirs would.
var FASTEST = 2
var CALMEST = 40

// How often to update the fans, in seconds, paired as fw-fanctrl's curves are.
function frequencyFor(average) { return average <= 8 ? 2 : average <= 20 ? 3 : 5 }

function clamp(value, low, high) { return Math.max(low, Math.min(high, Math.round(value))) }

function draft(curve) {
  var out = [{ temp: 0, speed: clamp(speedAt(curve, LOW), 0, 100) }]
  for (var i = 0; i < curve.length && out.length < MAX_POINTS - 1; i++) {
    var p = curve[i], last = out[out.length - 1]
    var temp = clamp(p.temp, 0, 120)
    if (temp <= LOW || temp >= SAFE || temp <= last.temp) continue
    var speed = clamp(p.speed, last.speed, 100)
    out.push({ temp: temp, speed: speed })
    if (speed === 100) return out
  }
  out.push({ temp: SAFE, speed: 100 })
  return out
}

function movePoint(points, index, temp, speed) {
  if (index < 0 || index >= points.length) return points
  var out = points.slice(), prev = points[index - 1], next = points[index + 1]
  out[index] = {
    temp: !prev ? 0 : clamp(temp, Math.max(LOW, prev.temp) + 1, next ? next.temp - 1 : SAFE),
    speed: !next ? 100 : clamp(speed, prev ? prev.speed : 0, next.speed)
  }
  return out
}

// Index a new point would take, or -1 when there is no room for it.
function slotFor(points, temp) {
  temp = Math.round(temp)
  if (points.length >= MAX_POINTS || temp <= LOW) return -1
  for (var i = 1; i < points.length; i++) {
    if (points[i].temp === temp) return -1
    if (points[i].temp > temp) return i
  }
  return -1
}

function addPoint(points, temp, speed) {
  var at = slotFor(points, temp)
  if (at < 0) return points
  var out = points.slice()
  out.splice(at, 0, { temp: Math.round(temp), speed: clamp(speed, points[at - 1].speed, points[at].speed) })
  return out
}

// The ends hold the curve together, so only points between them can go.
function removePoint(points, index) {
  if (index <= 0 || index >= points.length - 1) return points
  return points.filter(function(p, i) { return i !== index })
}

function isStock(name) { return STOCK.indexOf(name) !== -1 }

// What fw-fanctrl accepts as a name, which is stricter than what is displayed.
var SAVE_NAME = /^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$/

function cleanName(text) { return String(text || "").trim().replace(/\s+/g, "-") }

function freeName(base, config) {
  var all = (config && config.strategies) || {}, out = base
  for (var n = 2; all[out] || isStock(out); n++) out = base + "-" + n
  return out
}

// The name the editor starts with: your own curves keep theirs.
function saveName(name, config) { return isStock(name) ? freeName(name + "-custom", config) : name }

// Why a curve that came from `from` ("" for a new one) cannot be saved as
// `name`: a string key, or "" when it can.
function nameProblem(name, from, config) {
  if (!SAVE_NAME.test(name)) return "name.invalid"
  if (isStock(name) || name === BOOST) return "name.taken"
  return name !== from && config && config.strategies && config.strategies[name] ? "name.taken" : ""
}

function copy(config) { return JSON.parse(JSON.stringify(config)) }

// Each returns the config text to send, or "" when the change is not possible.
function encode(config) {
  var text = JSON.stringify(config)
  return text.length <= MAX_CONFIG ? text : ""
}

// `source` is "" for a new curve. Saving one of your own under another name
// renames it. `average` is null to keep the source's own timing.
function withCurve(config, source, name, points, average) {
  if (!config || !config.strategies || (source !== "" && !config.strategies[source])) return ""
  if (nameProblem(name, source, config) !== "") return ""
  var next = copy(config), from = next.strategies[source] || {}
  if (source !== "" && source !== name && !isStock(source)) {
    delete next.strategies[source]
    if (next.defaultStrategy === source) next.defaultStrategy = name
    if (next.strategyOnDischarging === source) next.strategyOnDischarging = name
  }
  next.strategies[name] = {
    fanSpeedUpdateFrequency: average ? frequencyFor(average) : from.fanSpeedUpdateFrequency || 5,
    movingAverageInterval: average ? clamp(average, FASTEST, CALMEST) : from.movingAverageInterval || 20,
    speedCurve: points.map(function(p) { return { temp: p.temp, speed: p.speed } })
  }
  return encode(next)
}

function canDelete(config, name) {
  return !!config && !!config.strategies && !!config.strategies[name] && !isStock(name)
    && config.defaultStrategy !== name && config.strategyOnDischarging !== name
}

function withoutCurve(config, name) {
  if (!canDelete(config, name)) return ""
  var next = copy(config)
  delete next.strategies[name]
  return encode(next)
}

// One curve whatever the power source: fw-fanctrl's battery rule is cleared,
// or it would replace the default on battery.
function withDefault(config, name) {
  if (!config || !config.strategies || !config.strategies[name]) return ""
  var next = copy(config)
  next.defaultStrategy = name
  next.strategyOnDischarging = ""
  return encode(next)
}

// A curve per power source: fw-fanctrl's default runs when plugged in, and its
// discharging strategy on battery.
function withPower(config, plugged, battery) {
  var all = (config && config.strategies) || {}
  if (!all[plugged] || !all[battery]) return ""
  var next = copy(config)
  next.defaultStrategy = plugged
  next.strategyOnDischarging = battery
  return encode(next)
}

// Changes the default of one power source and leaves the other alone.
function withSource(config, onBattery, name) {
  var battery = config ? config.strategyOnDischarging : ""
  if (onBattery) return battery ? withPower(config, config.defaultStrategy, name) : ""
  return battery ? withPower(config, name, battery) : withDefault(config, name)
}

// The config in a "print all" reply, or null.
function configOf(text) {
  var info = parse(text)
  return info && info.config.strategies ? info.config : null
}

// fw-fanctrl can exit 0 and still report an error in its JSON.
function succeeded(text) {
  try { return JSON.parse(text).status === "success" } catch (e) { return false }
}

// Where the pointer reads the curve: whole degrees, held to a point when close.
function readAt(curve, temp, reach) {
  var t = clamp(temp, LOW, HIGH)
  for (var i = 0; i < curve.length; i++)
    if (curve[i].temp > LOW && curve[i].temp <= HIGH && Math.abs(curve[i].temp - temp) <= reach) t = curve[i].temp
  return { temp: t, speed: Math.floor(speedAt(curve, t)) }
}

// The CPU sensor file found at start, or "" for anything unexpected.
function sensorPath(text) {
  var path = String(text || "").trim()
  return /^\/sys\/class\/hwmon\/hwmon\d+\/temp1_input$/.test(path) ? path : ""
}

function millidegrees(text) {
  var n = parseInt(text, 10)
  return n > 0 && n < 150000 ? n / 1000 : NaN
}

// ---- History: the last ten minutes of readings, kept in memory only.
var HISTORY = 10 * 60 * 1000
// A longer silence than this, such as sleep, is left blank rather than joined.
var GAP = 45 * 1000

// `speed` is null while the built-in control runs the fans: it is not known.
function record(samples, time, temp, speed) {
  var last = samples[samples.length - 1]
  // The clock went back, so the old times mean nothing.
  if (last && time < last.time) samples = []
  return samples.filter(function(s) { return time - s.time <= HISTORY }).slice(-600)
    .concat([{ time: time, temp: temp, speed: speed }])
}

function historyRuns(samples, field) {
  var runs = [], run = null, last = 0
  for (var i = 0; i < samples.length; i++) {
    var s = samples[i]
    if (s[field] === null) { run = null; continue }
    if (!run || s.time - last > GAP) { run = []; runs.push(run) }
    run.push(s)
    last = s.time
  }
  return runs
}

function sampleAt(samples, time) {
  var best = null
  for (var i = 0; i < samples.length; i++)
    if (!best || Math.abs(samples[i].time - time) < Math.abs(best.time - time)) best = samples[i]
  return best && Math.abs(best.time - time) <= GAP ? best : null
}

// ---- Boost: full speed for a while. `back` is the curve that had been picked
// by hand, or "" when fw-fanctrl was following its defaults.
function withBoost(config) {
  if (!config || !config.strategies) return ""
  var next = copy(config)
  next.strategies[BOOST] = { fanSpeedUpdateFrequency: 1, movingAverageInterval: 1, speedCurve: [{ temp: 0, speed: 100 }] }
  return encode(next)
}

function readBoost(text) {
  var raw
  try { raw = JSON.parse(String(text || "").slice(0, 1000)) } catch (e) { return null }
  if (!raw || typeof raw.until !== "number") return null
  return { until: raw.until, back: NAME.test(raw.back) ? raw.back : "" }
}

// Over once its time is up, and also when that time makes no sense.
function boostOver(boost, now) { return !boost || !(boost.until > now && boost.until - now <= BOOST_TIME) }

// What the panel shows during a boost: the curve that will come back.
function underBoost(info, boost, onBattery) {
  if (!info || !info.boosting) return info
  var back = boost && find(info.curves, boost.back) ? boost.back : ""
  info.isDefault = back === ""
  info.strategy = back || (onBattery && info.batteryStrategy) || info.defaultStrategy
  return info
}

// ---- Sharing. The text is a piece of fw-fanctrl's own config, so it is also
// of use to someone without this plugin.
function shareText(name, points, average) {
  var out = {}
  out[name] = {
    fanSpeedUpdateFrequency: frequencyFor(average),
    movingAverageInterval: average,
    speedCurve: points.map(function(p) { return { temp: p.temp, speed: p.speed } })
  }
  return JSON.stringify(out)
}

// A pasted curve as an editor draft, or null. It gets the same limits as a
// curve drawn by hand, and is not used until it is saved.
function parseShared(text) {
  var raw
  try { raw = JSON.parse(String(text || "").slice(0, 8000)) } catch (e) { return null }
  if (!raw || typeof raw !== "object") return null
  var name = Object.keys(raw).filter(function(n) { return raw[n] && Array.isArray(raw[n].speedCurve) })[0]
  var curve = name === undefined ? [] : points(raw[name].speedCurve)
  if (curve.length === 0) return null
  return {
    name: SAVE_NAME.test(name) && name !== BOOST ? name : "shared",
    points: draft(curve),
    average: clamp(averageOf(raw[name]), FASTEST, CALMEST)
  }
}

// ---- Alerts: a condition has to hold for a minute, and is reported once until
// it has cleared.
var ALERT_AFTER = 60 * 1000
var ALERT_GAP = 15 * 60 * 1000
var HOT = 95
var COOL = 85

function watch(before, now, bad, clear) {
  var next = { since: before ? before.since : 0, last: now, sent: before ? before.sent : false, fire: false }
  // Time asleep does not count as time spent hot.
  if (before && (now < before.last || now - before.last > GAP)) next.since = 0
  if (!bad) next.since = 0
  else if (next.since === 0) next.since = now
  if (clear) next.sent = false
  if (bad && !next.sent && now - next.since >= ALERT_AFTER) next.fire = next.sent = true
  return next
}

// There is a panel per screen, all sharing this file: only the first to ask
// gets to send, and not again until the gap has passed.
var claims = {}
function claim(key, now) {
  if (claims[key] !== undefined && now >= claims[key] && now - claims[key] < ALERT_GAP) return false
  claims[key] = now
  return true
}

// ---- Modes: what the fans can follow now. Automatic is fw-fanctrl choosing
// among its defaults, and a picked curve holds until another mode is chosen.
function modes(info) {
  if (!info) return []
  return [{ kind: "auto", name: "" }]
    .concat(info.curves.map(function(c) { return { kind: "curve", name: c.name } }))
    .concat([{ kind: "builtin", name: "" }])
}

function isCurrent(mode, info) {
  if (!info || !info.controlled) return !!info && mode.kind === "builtin"
  return info.isDefault ? mode.kind === "auto" : mode.kind === "curve" && mode.name === info.strategy
}

// Whether a curve starts running once it is saved. A new one does, and so does
// one picked by hand, which a rename would otherwise drop. One that Automatic
// uses, or that is not in use, is only saved.
function usedOnceSaved(info, from) {
  return from === "" || isStock(from) || (!info.isDefault && info.strategy === from)
}

function peak(samples) {
  return samples.reduce(function(top, s) { return Math.max(top, s.temp) }, 0)
}
