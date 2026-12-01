import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

Item {
  id: root

  property var settings: ({})
  property bool watching: false
  property var strings: null

  // "checking", "ok", "missing", "denied" or "unreachable"
  property string state_: "checking"
  property string stateDetail: ""
  property var instances: []
  property var pending: ({})    // name -> action in flight
  property var forceable: ({})  // name -> graceful stop already failed
  property string lastError: ""

  // Every listed instance; `instances` leaves out the ones still being created.
  property var allInstances: []
  property var creating: ({})       // name -> { form, startedAt, phase, percent, speed, done }
  property var creatingNames: []    // changes only on add/remove, so cards are not rebuilt
  property double now: Date.now()
  property bool _relist: false

  property var images: []
  property bool imagesLoading: false
  property string imagesError: ""
  property double imagesAt: 0

  readonly property int running: instances.filter(function(i) { return i.status === "running" }).length
  readonly property int refreshSec: {
    var n = Number(settings ? settings.refreshIntervalSec : 0)
    return n >= 5 && n <= 3600 ? Math.round(n) : 30
  }
  property string _sig: ""

  signal created(string name)

  function refresh() { if (!listProcess.running) listProcess.running = true }

  function relist() { _relist = false; refresh() }

  function loadImages() {
    if (imagesLoading || (images.length > 0 && Date.now() - imagesAt < 3600000)) return
    imagesLoading = true
    imagesError = ""
    imageProcess.running = true
  }

  // Rebuilding rows on every poll would drop hover and cursor state.
  function publish() {
    var next = allInstances.filter(function(i) { return !creating[i.name] })
    var sig = JSON.stringify(next)
    if (sig !== _sig) { _sig = sig; instances = next }
  }

  function setCreating(name, value) {
    setKey("creating", name, value)
    creatingNames = Object.keys(creating)
    publish()
  }

  function applyProgress(progress) {
    var next = Object.assign({}, creating)
    for (var name in progress)
      if (next[name] && !next[name].done) next[name] = Object.assign({}, next[name], progress[name])
    creating = next
  }

  function dropFinished() {
    for (var i = creatingNames.length - 1; i >= 0; i--)
      if (creating[creatingNames[i]].done) setCreating(creatingNames[i], undefined)
  }

  function setKey(prop, name, value) {
    var next = Object.assign({}, root[prop])
    if (value === undefined) delete next[name]
    else next[name] = value
    root[prop] = next
  }

  function run(action, name) {
    if (pending[name]) return
    var argv = Model.actionArgv(action, name)
    if (argv) launch(action, name, argv)
  }

  function create(form) {
    if (pending[form.name]) return
    now = Date.now()
    setCreating(form.name, { form: form, startedAt: now, phase: "resolving", percent: -1, speed: "", done: false })
    launch("create", form.name, Model.createArgv(form))
  }

  function launch(action, name, argv) {
    lastError = ""
    setKey("pending", name, action)
    // Process leaves stdin as an open pipe, and "incus launch" reads config from
    // a non-terminal stdin until EOF, so it would hang without /dev/null.
    var command = ["bash", "-c", 'exec "$@" </dev/null', "incus-job"].concat(argv)
    var job = jobComponent.createObject(root, { action: action, name: name, command: command })
    job.running = true
  }

  function openShell(instance) {
    var argv = Model.shellArgv(instance)
    if (argv) Quickshell.execDetached(argv)
  }

  function finish(job, exitCode, stderr) {
    setKey("pending", job.name, undefined)
    if (exitCode !== 0) {
      lastError = strings.t("failed").arg(job.name).arg(Model.errorText(stderr))
      if (job.action === "stop") setKey("forceable", job.name, true)
    } else if (job.action !== "create") {
      setKey("forceable", job.name, undefined)
    }
    if (job.action === "create") {
      // The name passed validName(), so it carries no markup.
      Quickshell.execDetached(["notify-send", "-a", "Incus", strings.t("title"),
        strings.t(exitCode === 0 ? "created" : "createFailed").arg(job.name)])
      // Keep the card until a fresh list has the instance, so it does not blink out.
      if (creating[job.name])
        setKey("creating", job.name, Object.assign({}, creating[job.name], { phase: "starting", percent: -1, speed: "", done: true }))
    }
    if (listProcess.running) _relist = true  // that list may predate this change
    else refresh()
  }

  Component {
    id: jobComponent
    Process {
      id: job
      property string action: ""
      property string name: ""
      stdinEnabled: false
      stdout: StdioCollector {}
      stderr: StdioCollector { id: jobErr; waitForEnd: true }
      onExited: function(exitCode) {
        root.finish(job, exitCode, jobErr.text)
        job.destroy()
      }
    }
  }

  Timer {
    interval: root.watching ? 3000 : root.refreshSec * 1000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.creatingNames.length > 0
    onTriggered: {
      root.now = Date.now()
      if (!operationProcess.running) operationProcess.running = true
    }
  }

  Process {
    id: operationProcess
    command: ["bash", "-c", "exec timeout 10 incus query 'local:/1.0/operations?recursion=1' </dev/null"]
    stdout: StdioCollector { id: operationOut; waitForEnd: true }
    onExited: function(exitCode) {
      // Progress is best effort: the launch job itself reports failures.
      if (exitCode !== 0) return
      try { root.applyProgress(Model.parseOperations(operationOut.text)) } catch (e) {}
    }
  }

  Process {
    id: listProcess
    command: ["bash", "-c", "command -v incus >/dev/null || exit 127; exec timeout 20 incus list local: --format json </dev/null"]
    stdout: StdioCollector { id: listOut; waitForEnd: true }
    stderr: StdioCollector { id: listErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        try {
          root.allInstances = Model.parseInstances(listOut.text)
          if (root._relist) Qt.callLater(root.relist)
          else root.dropFinished()
          root.publish()
          root.state_ = "ok"
          root.stateDetail = ""
          return
        } catch (e) {
          root.stateDetail = "invalid response"
          root.state_ = "unreachable"
        }
      } else {
        root.stateDetail = Model.errorText(listErr.text)
        root.state_ = Model.failureKind(exitCode, listErr.text)
      }
      if (root._relist) Qt.callLater(root.relist)
      else root.dropFinished()
      root.allInstances = []
      root._sig = ""
      root.instances = []
    }
  }

  Process {
    id: imageProcess
    command: ["bash", "-c", "uname -m; timeout 60 incus image list images: --format json </dev/null | head -c 16000000; exit ${PIPESTATUS[0]}"]
    stdout: StdioCollector { id: imageOut; waitForEnd: true }
    stderr: StdioCollector { id: imageErr; waitForEnd: true }
    onExited: function(exitCode) {
      root.imagesLoading = false
      if (exitCode !== 0) { root.imagesError = Model.errorText(imageErr.text) || "timeout"; return }
      try {
        var text = imageOut.text
        var nl = text.indexOf("\n")
        root.images = Model.parseImages(text.slice(nl + 1), text.slice(0, nl).trim())
        root.imagesAt = Date.now()
      } catch (e) {
        root.imagesError = "invalid response"
      }
    }
  }
}
