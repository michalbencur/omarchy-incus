// Pure helpers: parsing, validation and argv building. No QML dependencies.

var MAX_INSTANCES = 200
var MAX_IMAGES = 1500
var NAME = /^[A-Za-z](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/
var ALIAS = /^[A-Za-z0-9][A-Za-z0-9._+-]*(?:\/[A-Za-z0-9][A-Za-z0-9._+-]*)*$/

function validName(name) { return typeof name === "string" && NAME.test(name) }
function validAlias(alias) { return typeof alias === "string" && alias.length <= 128 && ALIAS.test(alias) }

function clean(text, limit) {
  var s = String(text === undefined || text === null ? "" : text)
    .replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "").replace(/[\x00-\x1f\x7f]+/g, " ").trim()
  return s.length > limit ? s.slice(0, limit - 1) + "…" : s
}

// Incus prints usage text before "Error: …"; keep only the error.
function errorText(stderr) {
  var s = String(stderr || "")
  var at = s.lastIndexOf("Error:")
  return clean(at >= 0 ? s.slice(at + 6) : s, 240)
}

function failureKind(exitCode, stderr) {
  if (exitCode === 127) return "missing"
  if (/needed permissions|permission denied/i.test(String(stderr || ""))) return "denied"
  return "unreachable"
}

function parseInstances(raw) {
  var list = JSON.parse(raw)
  if (!Array.isArray(list)) throw new Error("not a list")
  var out = []
  for (var i = 0; i < list.length && out.length < MAX_INSTANCES; i++) {
    var it = list[i]
    if (!it || !validName(it.name)) continue
    var status = String(it.status || "").toLowerCase()
    if (["running", "stopped", "frozen", "error"].indexOf(status) < 0) status = "other"
    var cfg = it.config || {}
    out.push({
      name: it.name,
      vm: it.type === "virtual-machine",
      status: status,
      image: clean(cfg["image.description"] || cfg["image.os"] || "", 80)
    })
  }
  out.sort(function(a, b) { return a.name < b.name ? -1 : a.name > b.name ? 1 : 0 })
  return out
}

// Not yet released, though numbered above the current stable release.
var PRERELEASES = { "debian/forky": true }

// "26.10" -> [26, 10]; [] for codenames and rolling releases.
function versionOf(text) {
  var m = /^[0-9]+(?:\.[0-9]+)*/.exec(text)
  return m ? m[0].split(".").map(Number) : []
}

// Positive when a is the newer release; numbered releases beat codenames/rolling.
function compareRelease(a, b) {
  for (var i = 0; i < Math.max(a.version.length, b.version.length); i++) {
    var d = (i < a.version.length ? a.version[i] : -1) - (i < b.version.length ? b.version[i] : -1)
    if (d !== 0) return d
  }
  return a.release < b.release ? -1 : a.release > b.release ? 1 : 0
}

// Image list for this machine's architecture: the latest release of each
// distribution, plus its desktop variants. Cloud and niche variants are left out.
function parseImages(raw, arch) {
  var list = JSON.parse(raw)
  if (!Array.isArray(list)) throw new Error("not a list")
  var groups = {}, hasDefault = {}
  for (var i = 0; i < list.length && i < MAX_IMAGES * 10; i++) {
    var img = list[i]
    if (!img || img.architecture !== arch || !Array.isArray(img.aliases)) continue
    var best = "", version = []
    for (var j = 0; j < img.aliases.length; j++) {
      var a = img.aliases[j] ? img.aliases[j].name : ""
      if (!validAlias(a)) continue
      if (best === "" || a.length < best.length) best = a
      if (version.length === 0) version = versionOf(a.split("/")[1] || "")
    }
    if (best === "") continue
    var p = img.properties || {}
    var variant = clean(p.variant || "default", 40)
    if (/cloud/.test(variant) || /cloud/.test(best)) continue
    if (/^default/.test(variant)) variant = "default"
    var os = best.split("/")[0]
    var release = clean(p.release, 40)
    if (PRERELEASES[os + "/" + release]) continue
    var vm = img.type === "virtual-machine"
    var distro = (vm ? "v:" : "c:") + os
    if (variant === "default") hasDefault[distro] = true
    var size = Number(img.size)
    var entry = { distro: distro, variant: variant, version: version, release: release, item: {
      value: best, label: best, vm: vm, size: size > 0 ? size : 0,
      noSecureBoot: String(p["requirements.secureboot"]) === "false" } }
    var key = distro + ":" + variant
    var cur = groups[key]
    var newer = cur ? compareRelease(entry, cur) : 1
    // Same release twice (e.g. FreeBSD ufs/zfs): the shorter alias is the default.
    if (newer > 0 || (newer === 0 && best.length < cur.item.value.length)) groups[key] = entry
  }
  var out = []
  for (var k in groups) {
    var g = groups[k]
    // Variants such as musl only matter when there is no default (Gentoo).
    if (g.variant !== "default" && !/^desktop/.test(g.variant) && hasDefault[g.distro]) continue
    if (out.length < MAX_IMAGES) out.push(g.item)
  }
  out.sort(function(a, b) { return a.value < b.value ? -1 : a.value > b.value ? 1 : 0 })
  return out
}

function intOrEmpty(text, max) {
  var s = String(text === undefined || text === null ? "" : text).trim()
  if (s === "") return true
  return /^[0-9]{1,6}$/.test(s) && Number(s) >= 1 && Number(s) <= max
}

// Returns an error key, or "" when the form is good to submit.
function formError(form, existing) {
  if (!validName(form.name)) return "error.name"
  if (existing.indexOf(form.name) >= 0) return "error.exists"
  if (!form.image || !validAlias(form.image.value)) return "error.image"
  if (!intOrEmpty(form.cpu, 256)) return "error.cpu"
  if (!intOrEmpty(form.memory, 1024)) return "error.memory"
  if (!intOrEmpty(form.disk, 10000)) return "error.disk"
  return ""
}

// Progress of running "create" operations: { name: { phase, percent, speed } }.
// percent is -1 and speed "" when Incus does not report them.
function parseOperations(raw) {
  var ops = JSON.parse(raw)
  var list = ops && Array.isArray(ops.running) ? ops.running : []
  var out = {}
  for (var i = 0; i < list.length; i++) {
    var op = list[i]
    var urls = op && op.resources && Array.isArray(op.resources.instances) ? op.resources.instances : []
    var name = urls.length ? String(urls[0]).split("?")[0].split("/").pop() : ""
    if (!validName(name)) continue
    var md = op.metadata || {}
    var entry = { phase: "preparing", percent: -1, speed: "" }
    if (md.create_instance_from_image_unpack_progress !== undefined) {
      entry.percent = percentOf(md.create_instance_from_image_unpack_progress)
      // Incus boots the instance inside the same operation, with no marker of its own.
      entry.phase = entry.percent >= 100 ? "starting" : "unpacking"
    } else if (md.download_progress !== undefined) {
      var text = String(md.download_progress)
      entry.percent = percentOf(text)
      if (/^rootfs/.test(text)) {
        entry.phase = entry.percent >= 100 ? "preparing" : "downloading"
        var speed = /\(([0-9.]{1,10} ?[kMGT]?i?B\/s)\)/.exec(text)
        if (entry.phase === "downloading" && speed) entry.speed = speed[1]
      }
    }
    if (entry.phase !== "downloading" && entry.phase !== "unpacking") entry.percent = -1
    out[name] = entry
  }
  return out
}

function percentOf(text) {
  var m = /([0-9]{1,3})(?:\.[0-9]+)?%/.exec(String(text))
  return m ? Math.min(100, Number(m[1])) : -1
}

// Elapsed seconds as m:ss.
function elapsed(seconds) {
  var s = Math.max(0, Math.floor(seconds))
  return Math.floor(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + (s % 60)
}

function createArgv(form) {
  var argv = ["incus", "launch", "images:" + form.image.value, "local:" + form.name, "--quiet"]
  if (form.image.vm) argv.push("--vm")
  function n(v) { return String(v === undefined || v === null ? "" : v).trim() }
  if (n(form.cpu) !== "") argv.push("-c", "limits.cpu=" + n(form.cpu))
  if (n(form.memory) !== "") argv.push("-c", "limits.memory=" + n(form.memory) + "GiB")
  if (n(form.disk) !== "") argv.push("-d", "root,size=" + n(form.disk) + "GiB")
  if (form.image.vm && form.image.noSecureBoot) argv.push("-c", "security.secureboot=false")
  return argv
}

function actionArgv(action, name) {
  if (!validName(name)) return null
  var target = "local:" + name
  if (action === "start") return ["incus", "start", target]
  if (action === "stop") return ["incus", "stop", target, "--timeout", "30"]
  if (action === "forceStop") return ["incus", "stop", target, "--force"]
  if (action === "pause") return ["incus", "pause", target]
  if (action === "resume") return ["incus", "resume", target]
  if (action === "remove") return ["incus", "delete", target, "--force"]
  return null
}

// A VM without a working agent cannot exec, so fall back to its console.
function shellArgv(instance) {
  if (!validName(instance.name)) return null
  var script = instance.vm
    ? 'incus exec "$1" -- su -l || { echo "Opening the console instead (Ctrl+a q to detach)…"; incus console "$1"; }'
    : 'incus exec "$1" -- su -l || { echo "Press Enter to close."; read -r; }'
  return ["omarchy-launch-tui", "--app-id=org.omarchy.incus", "bash", "-c", script, "incus-shell", "local:" + instance.name]
}

function actionsFor(status, forceable) {
  if (status === "running") return ["shell", "pause", forceable ? "forceStop" : "stop", "remove"]
  if (status === "frozen") return ["resume", "forceStop", "remove"]
  if (status === "stopped") return ["start", "remove"]
  if (status === "error") return ["forceStop", "remove"]
  return []
}

function primaryAction(status) {
  return { running: "shell", frozen: "resume", stopped: "start" }[status] || ""
}

if (typeof module !== "undefined") module.exports = { parseOperations: parseOperations, elapsed: elapsed,
  validName: validName, validAlias: validAlias, clean: clean, errorText: errorText, failureKind: failureKind,
  parseInstances: parseInstances, parseImages: parseImages, formError: formError, createArgv: createArgv,
  actionArgv: actionArgv, shellArgv: shellArgv, actionsFor: actionsFor, primaryAction: primaryAction
}
