// Run with: node tests/model.test.js
const assert = require("assert"), fs = require("fs"), path = require("path"), vm = require("vm")
const source = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(".pragma library", "")
const M = vm.createContext({})
vm.runInContext(source, M)
const plain = v => JSON.parse(JSON.stringify(v))
const same = (a, b) => assert.deepStrictEqual(plain(a), b)

const lazy = [[0, 15], [50, 15], [65, 25], [70, 35], [75, 50], [85, 100]].map(([temp, speed]) => ({ temp, speed }))
const strategy = c => ({ fanSpeedUpdateFrequency: 5, movingAverageInterval: 30, speedCurve: c })
const config = () => ({ $schema: "./config.schema.json", defaultStrategy: "lazy", strategyOnDischarging: "", strategies: { lazy: strategy(lazy), medium: strategy(lazy) } })
const reply = (over, conf) => JSON.stringify({ status: "success", strategy: "lazy", default: true, speed: 20, temperature: 55, active: true, configuration: { data: conf || config() }, ...over })

// Reading
let info = M.parse(reply())
assert.equal(info.strategy, "lazy"); assert.equal(info.curves.length, 2)
for (const bad of ["", "nope", "null", '{"status":"error"}', reply({ temperature: "x" })]) assert.equal(M.parse(bad), null)
const hostile = config()
hostile.strategies["<img src=x>"] = strategy(lazy); hostile.strategies["--help"] = strategy(lazy); hostile.strategies.empty = null
same(M.parse(reply({}, hostile)).curves.map(c => c.name), ["lazy", "medium", "empty"])
assert.equal(M.parse(reply({ strategy: "<b>x</b>" })).strategy, "")
assert.equal(M.succeeded('{"status":"error"}'), false); assert.equal(M.succeeded("[Error]"), false); assert.equal(M.succeeded(reply()), true)

// Curves
assert.equal(M.speedAt(lazy, 80), 75); assert.equal(M.speedAt(lazy, 99), 100); assert.equal(M.speedAt([], 50), 0)
assert.equal(M.fullSpeedAt(lazy), 85); assert.equal(M.fullSpeedAt([{ temp: 0, speed: 20 }]), null)

// Every draft, however it is dragged about, stays safe.
const safe = p => {
  assert.equal(p[0].temp, 0)
  const last = p[p.length - 1]
  assert.equal(last.speed, 100); assert.ok(last.temp <= 90)
  for (let i = 1; i < p.length; i++) { assert.ok(p[i].temp > p[i - 1].temp); assert.ok(p[i].speed >= p[i - 1].speed) }
  for (const q of p) { assert.ok(Number.isInteger(q.temp) && Number.isInteger(q.speed) && q.speed >= 0 && q.speed <= 100) }
  assert.ok(p.length <= 12)
}
safe(M.draft(lazy)); same(M.draft(lazy), lazy)
safe(M.draft([])); safe(M.draft([{ temp: 0, speed: 20 }])); safe(M.draft([{ temp: 95, speed: 40 }, { temp: 99, speed: 50 }]))
safe(M.draft([{ temp: 40, speed: 80 }, { temp: 60, speed: 20 }]))
let seed = 7; const rand = n => (seed = seed * 48271 % 2147483647) % n
let points = M.draft(lazy)
for (let i = 0; i < 5000; i++) {
  const op = rand(4), t = rand(140) - 20, s = rand(160) - 30, at = rand(14) - 1
  points = op === 0 ? M.addPoint(points, t, s) : op === 1 ? M.removePoint(points, at) : M.movePoint(points, at, t, s)
  safe(points)
}
same(M.removePoint(lazy, 0), lazy); same(M.removePoint(lazy, 5), lazy); assert.equal(M.removePoint(lazy, 2).length, 5)

// Saving
assert.equal(M.saveName("medium", config()), "medium-custom"); assert.equal(M.saveName("mine", config()), "mine")
let next = JSON.parse(M.withCurve(config(), "medium", "medium-custom", M.draft(lazy)))
same(next.strategies.medium, strategy(lazy)); same(next.strategies["medium-custom"], strategy(lazy))
assert.equal(M.saveName("medium", next), "medium-custom-2")
assert.equal(M.withCurve(null, "a", "b", []), ""); assert.equal(M.withCurve(config(), "gone", "b", []), "")
assert.equal(M.canDelete(next, "medium-custom"), true); assert.equal(M.canDelete(next, "medium"), false)
const asDefault = JSON.parse(M.withDefault(next, "medium-custom"))
assert.equal(asDefault.defaultStrategy, "medium-custom"); assert.equal(M.canDelete(asDefault, "medium-custom"), false)
same(Object.keys(JSON.parse(M.withoutCurve(next, "medium-custom")).strategies), ["lazy", "medium"])
// Power: a curve each for plugged in and battery
const both = JSON.parse(M.withPower(config(), "medium", "lazy"))
assert.equal(both.defaultStrategy, "medium"); assert.equal(both.strategyOnDischarging, "lazy")
assert.equal(M.parse(reply({}, both)).batteryStrategy, "lazy"); assert.equal(M.parse(reply()).batteryStrategy, "")
same([JSON.parse(M.withSource(both, true, "medium")), JSON.parse(M.withSource(both, false, "lazy"))].map(c => [c.defaultStrategy, c.strategyOnDischarging]), [["medium", "medium"], ["lazy", "lazy"]])
assert.equal(M.withSource(config(), true, "lazy"), ""); assert.equal(M.withPower(config(), "medium", "gone"), "")
assert.equal(JSON.parse(M.withDefault(both, "lazy")).strategyOnDischarging, "")
const used = JSON.parse(M.withCurve(both, "lazy", "mine", M.draft(lazy))); used.strategyOnDischarging = "mine"
assert.equal(M.canDelete(used, "mine"), false)

// Reading a value off the graph
same(M.readAt(lazy, 80.2, 0), { temp: 80, speed: 75 }); same(M.readAt(lazy, 74.1, 1.2), { temp: 75, speed: 50 })
same(M.readAt(lazy, 5, 1), { temp: 30, speed: 15 }); same(M.readAt(lazy, 140, 1), { temp: 100, speed: 100 })
const full = config(); for (let i = 0; i < 20; i++) full.strategies["c" + i] = strategy(lazy)
assert.equal(M.withDefault(full, "medium"), "")

// Reaction time
assert.equal(info.curves[0].average, 30)
same([null, {}, { movingAverageInterval: "" }, { movingAverageInterval: 5 }, { movingAverageInterval: 9e9 }].map(M.averageOf), [20, 20, 20, 5, 100])
const timed = a => { const s = JSON.parse(M.withCurve(config(), "lazy", "mine", lazy, a)).strategies.mine; return [s.movingAverageInterval, s.fanSpeedUpdateFrequency] }
same([null, 5, 15, 40, 90].map(timed), [[30, 5], [5, 2], [15, 3], [40, 5], [40, 5]])

// History
let past = []
for (let s = 0; s <= 900; s += 10) past = M.record(past, 1e12 + s * 1000, 50 + s % 7, 20)
assert.equal(past.length, 61); assert.equal(past[60].time - past[0].time, M.HISTORY)
assert.equal(M.historyRuns(past, "temp").length, 1); assert.equal(M.sampleAt(past, past[7].time + 4000), past[7])
const slept = M.record(past, past[60].time + 60000, 40, null)
assert.equal(M.historyRuns(slept, "temp").length, 2); assert.equal(M.historyRuns(slept, "speed").length, 1)
assert.equal(M.record(past, 5, 40, 1).length, 1); assert.equal(M.sampleAt([], 5), null); assert.equal(M.sampleAt(past, 5), null)

// Boost
const boosted = JSON.parse(M.withBoost(both))
same(Object.keys(boosted.strategies), ["lazy", "medium", M.BOOST]); assert.equal(boosted.defaultStrategy, "medium")
const during = () => M.parse(reply({ strategy: M.BOOST, default: false }, boosted))
assert.equal(during().boosting, true); assert.equal(during().curves.length, 2)
const under = (boost, battery) => { const i = M.underBoost(during(), boost, battery); return [i.strategy, i.isDefault] }
same([under({ back: "" }, false), under({ back: "" }, true), under({ back: "lazy" }, false), under(null, false), under({ back: "gone" }, false)],
  [["medium", true], ["lazy", true], ["lazy", false], ["medium", true], ["medium", true]])
same(M.readBoost('{"until":5,"back":"lazy"}'), { until: 5, back: "lazy" }); same(M.readBoost('{"until":5,"back":"<b>"}'), { until: 5, back: "" })
for (const bad of ["", "null", "{}", '{"until":"5"}']) assert.equal(M.readBoost(bad), null)
same([null, { until: 1000 }, { until: 2000 }, { until: 9e9 }].map(b => M.boostOver(b, 1000)), [true, true, false, true])

// Names
same(["  my quiet  curve ", "", null].map(M.cleanName), ["my-quiet-curve", "", ""])
same([["mine", ""], ["", ""], ["-x", ""], ["a.b", ""], ["<b>", ""], ["medium", "medium"], [M.BOOST, ""], ["medium-custom", "medium"], ["medium-custom", "medium-custom"]]
  .map(([n, from]) => M.nameProblem(n, from, next)), ["", "name.invalid", "name.invalid", "name.invalid", "name.invalid", "name.taken", "name.taken", "name.taken", ""])
assert.equal(M.withCurve(config(), "lazy", "medium", lazy), "")
const own = JSON.parse(M.withPower(next, "medium-custom", "medium-custom"))
const renamed = JSON.parse(M.withCurve(own, "medium-custom", "quiet", lazy, null))
same([Object.keys(renamed.strategies), renamed.defaultStrategy, renamed.strategyOnDischarging], [["lazy", "medium", "quiet"], "quiet", "quiet"])

const many = config(); for (let i = 0; i < 15; i++) many.strategies["c" + i] = strategy(lazy)
assert.equal(M.parse(reply({}, many)).curves.length, 17)

// Sharing
const text = M.shareText("quiet", lazy, 30)
same(JSON.parse(text), { quiet: strategy(lazy) }); same(M.parseShared(text), { name: "quiet", points: lazy, average: 30 })
same(Object.keys(JSON.parse(M.withCurve(config(), "", "quiet", M.parseShared(text).points, 30)).strategies), ["lazy", "medium", "quiet"])
for (const bad of ["", "hello", "null", "[]", "{}", '{"a":{"speedCurve":[]}}', '{"a":{"speedCurve":[{"temp":"x"}]}}', "[[1,2]]"]) assert.equal(M.parseShared(bad), null)
const wild = M.parseShared('{"<img src=x>":{"movingAverageInterval":999,"speedCurve":[{"temp":20,"speed":0},{"temp":95,"speed":10}]}}')
assert.equal(wild.name, "shared"); assert.equal(wild.average, 40); safe(wild.points)

// Alerts
const fires = steps => { let w = null, out = []; for (const [s, temp] of steps) { w = M.watch(w, 1e12 + s * 1000, temp >= M.HOT, temp < M.COOL); if (w.fire) out.push(s) } return out }
const every = (from, to, temp) => { const out = []; for (let s = from; s <= to; s += 10) out.push([s, temp]); return out }
same(fires(every(0, 50, 99)), []); same(fires(every(0, 600, 99)), [60])
same(fires([...every(0, 50, 99), [55, 90], ...every(60, 110, 99)]), [])
same(fires([...every(0, 100, 99), ...every(110, 200, 90), ...every(210, 400, 99)]), [60])
same(fires([...every(0, 100, 99), [110, 60], ...every(120, 400, 99)]), [60, 180])
same(fires([[0, 99], [3600, 99], [3610, 99]]), [])
same([M.claim("a", 1000), M.claim("a", 2000), M.claim("b", 2000), M.claim("a", 1000 + M.ALERT_GAP)], [true, false, true, true])

// Modes
assert.equal(JSON.parse(M.withSource(config(), false, "medium")).defaultStrategy, "medium")
const now = (over) => M.modes(M.parse(reply(over))).filter(m => M.isCurrent(m, M.parse(reply(over)))).map(m => m.kind + m.name)
same(M.modes(null), []); same(M.modes(M.parse(reply())).map(m => m.kind), ["auto", "curve", "curve", "builtin"])
same([{}, { default: false }, { default: false, strategy: "medium" }, { active: false }, { active: false, default: false }].map(now), [["auto"], ["curvelazy"], ["curvemedium"], ["builtin"], ["builtin"]])
same([["", true], ["lazy", true], ["mine", true], ["mine", false], ["other", false]].map(([from, isDefault]) => M.usedOnceSaved({ isDefault, strategy: "mine" }, from)), [true, true, false, true, false])
assert.equal(M.peak(past), Math.max(...past.map(s => s.temp)))

// Sensors
assert.equal(M.sensorPath("/sys/class/hwmon/hwmon6/temp1_input\n"), "/sys/class/hwmon/hwmon6/temp1_input")
for (const bad of ["", "/etc/passwd", "/sys/class/hwmon/hwmon6/../x/temp1_input"]) assert.equal(M.sensorPath(bad), "")
assert.equal(M.millidegrees("51750\n"), 51.75); for (const bad of ["", "x", "0", "-5", "999999"]) assert.ok(Number.isNaN(M.millidegrees(bad)))

console.log("model tests passed")
