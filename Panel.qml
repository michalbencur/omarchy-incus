import QtQuick
import QtQuick.Controls as QQC
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "io.github.michalbencur.incus"
  ipcTarget: "io.github.michalbencur.incus"

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  property bool creating: false
  property int cursor: 0
  property bool cursorActive: false
  property var removing: null

  // Create form
  property string formName: ""
  property string formType: "container"
  property string formImage: ""
  property string formCpu: ""
  property string formMemory: ""
  property string formDisk: ""
  property string formError: ""
  readonly property var formImages: incus.images.filter(function(i) { return i.vm === (root.formType === "vm") })

  readonly property var icons: ({ start: "󰐊", stop: "󰓛", forceStop: "󰚌", pause: "󰏤", resume: "󰐊", shell: "󰆍", remove: "󰩹" })

  function phaseText(job) {
    if (!job) return ""
    var text = tr.t("phase." + job.phase)
    if (job.percent >= 0) text = tr.t("phase.percent").arg(text).arg(Commons.I18n.formatNumber(job.percent, 0))
    return job.speed !== "" ? tr.t("row").arg(text).arg(job.speed) : text
  }

  function specText(form) {
    var parts = [tr.t(form.image.vm ? "vm" : "container"), form.image.value]
    if (form.image.size > 0) parts.push(tr.t("specDownload").arg(Commons.I18n.formatNumber(form.image.size / 1048576, 0)))
    var cpu = String(form.cpu).trim(), memory = String(form.memory).trim(), disk = String(form.disk).trim()
    if (cpu !== "") parts.push(tr.tn("specCpu", Number(cpu)).arg(Commons.I18n.formatNumber(Number(cpu), 0)))
    if (memory !== "") parts.push(tr.t("specMemory").arg(Commons.I18n.formatNumber(Number(memory), 0)))
    if (disk !== "") parts.push(tr.t("specDisk").arg(Commons.I18n.formatNumber(Number(disk), 0)))
    return parts.reduce(function(a, b) { return tr.t("row").arg(a).arg(b) })
  }

  function current() { return incus.instances[cursor] || null }

  function act(action, instance) {
    if (!instance || action === "" || incus.pending[instance.name]) return
    if (Model.actionsFor(instance.status, !!incus.forceable[instance.name]).indexOf(action) < 0) return
    if (action === "shell") { incus.openShell(instance); close() }
    else if (action === "remove") {
      if (panel.loadedContent) panel.loadedContent.confirm.selectedIndex = 0
      removing = instance
    } else incus.run(action, instance.name)
  }

  function confirmRemove() {
    var target = removing
    removing = null
    if (target) incus.run("remove", target.name)
  }

  function key(t) {
    var it = current()
    t = t.toLowerCase()
    if (t === "n") openForm()
    else if (t === "r") incus.refresh()
    else if (!cursorActive || !it) return
    else if (t === "t") act("shell", it)
    else if (t === "p") act(it.status === "frozen" ? "resume" : "pause", it)
    else if (t === "s") act(it.status === "running" ? (incus.forceable[it.name] ? "forceStop" : "stop")
      : (it.status === "stopped" ? "start" : "forceStop"), it)
  }

  function openForm() {
    if (incus.state_ !== "ok") return
    formName = ""
    formImage = ""
    formError = ""
    formCpu = String(setting("defaultCpu", 2))
    formMemory = String(setting("defaultMemoryGiB", 2))
    formDisk = String(setting("defaultDiskGiB", 20))
    creating = true
    incus.loadImages()
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.nameField.forceActiveFocus() })
  }

  function closeForm() {
    creating = false
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  function submit() {
    var image = null
    for (var i = 0; i < formImages.length; i++) if (formImages[i].value === formImage) image = formImages[i]
    var form = { name: formName.trim(), image: image, cpu: formCpu, memory: formMemory, disk: formDisk }
    var taken = incus.instances.map(function(x) { return x.name }).concat(Object.keys(incus.pending))
    formError = Model.formError(form, taken)
    if (formError !== "") return
    incus.create(form)
    closeForm()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: {
    if (opened) {
      cursorActive = false
      incus.refresh()
    } else {
      removing = null
      creating = false
    }
  }

  Commons.Translations { id: tr; directory: Qt.resolvedUrl("i18n") }

  Service {
    id: incus
    settings: root.settings
    strings: tr
    watching: root.opened
    onInstancesChanged: root.cursor = Math.max(0, Math.min(root.cursor, instances.length - 1))
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰆧"
    foreground: incus.running > 0 ? root.barForeground : Qt.darker(root.barForeground, 1.55)
    tooltipText: incus.creatingNames.length > 0
      ? tr.t("row").arg(incus.creatingNames[0]).arg(root.phaseText(incus.creating[incus.creatingNames[0]]))
      : incus.state_ === "ok"
      ? tr.t("summary").arg(Commons.I18n.formatNumber(incus.running, 0)).arg(Commons.I18n.formatNumber(incus.instances.length, 0))
      : tr.t("title")
    onPressed: function(code) {
      if (code === Qt.MiddleButton) incus.refresh()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(Math.max(panel.loadedContentHeight, Style.space(root.removing ? 200 : 120)), Style.space(600))

    content: PanelKeyCatcher {
      id: keys
      property alias nameField: nameField
      property alias confirm: confirm
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      blocked: root.creating

      onMoveRequested: function(dx, dy) {
        if (root.removing) { if (dx !== 0) confirm.selectedIndex = confirm.selectedIndex === 0 ? 1 : 0; return }
        if (!root.cursorActive) { root.cursorActive = true; return }
        root.cursor = Math.max(0, Math.min(incus.instances.length - 1, root.cursor + dy))
      }
      onActivateRequested: {
        if (root.removing) { if (confirm.selectedIndex === 1) root.confirmRemove(); else root.removing = null; return }
        var it = root.current()
        if (root.cursorActive && it) root.act(Model.primaryAction(it.status), it)
      }
      onDeleteRequested: if (!root.removing && root.cursorActive) root.act("remove", root.current())
      onCloseRequested: { if (root.removing) root.removing = null; else root.close() }
      onTabRequested: function(direction) {
        if (root.removing) confirm.selectedIndex = confirm.selectedIndex === 0 ? 1 : 0
        else root.switchPanel(direction)
      }
      onTextKey: function(t) { if (!root.removing) root.key(t) }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

        function reveal(item) {
          var top = item.mapToItem(column, 0, 0).y
          if (top < contentY) contentY = top
          else if (top + item.height > contentY + height) contentY = top + item.height - height
        }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(12)

          PanelHero {
            id: hero
            width: parent.width
            title: root.creating ? tr.t("new") : tr.t("title")
            meta: incus.state_ === "ok"
              ? tr.t("summary").arg(Commons.I18n.formatNumber(incus.running, 0)).arg(Commons.I18n.formatNumber(incus.instances.length, 0))
              : (incus.state_ === "checking" ? tr.t("checking") : "")
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: incus.running > 0 ? 1.0 : 0.5
            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: "󰆧"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.displayLarge
              }
            }
            trailingControl: Component {
              PanelActionButton {
                visible: incus.state_ === "ok"
                iconText: root.creating ? "󰅖" : "󰐕"
                tooltipText: root.creating ? tr.t("back") : tr.t("new")
                fontFamily: root.fontFamily
                foreground: root.foreground
                bordered: true
                onClicked: root.creating ? root.closeForm() : root.openForm()
              }
            }
          }

          Note {
            visible: text !== ""
            color: root.urgent
            text: incus.state_ === "missing" ? tr.t("missing")
              : incus.state_ === "denied" ? tr.t("denied")
              : incus.state_ === "unreachable" ? tr.t("unreachable").arg(incus.stateDetail)
              : incus.lastError
          }

          PanelSeparator { foreground: root.foreground; visible: incus.state_ === "ok" }

          // --- instance list ---
          Column {
            visible: !root.creating && incus.state_ === "ok"
            width: parent.width
            spacing: Style.space(4)

            Note {
              visible: incus.instances.length === 0 && incus.creatingNames.length === 0
              text: tr.t("empty")
            }

            // Instances still being created.
            Repeater {
              model: incus.creatingNames
              CreateCard {
                required property string modelData
                name: modelData
                job: incus.creating[modelData] || null
              }
            }

            Repeater {
              model: incus.instances
              CursorSurface {
                id: row
                required property var modelData
                required property int index
                readonly property string pending: incus.pending[modelData.name] || ""
                width: parent.width
                implicitHeight: Math.max(labels.implicitHeight, buttons.implicitHeight) + Style.space(12)
                foreground: root.foreground
                hasCursor: root.cursorActive && root.cursor === index
                onHasCursorChanged: if (hasCursor) flick.reveal(row)

                HoverHandler {
                  onHoveredChanged: if (hovered) { root.cursorActive = true; root.cursor = row.index }
                }

                Rectangle {
                  id: dot
                  width: Style.space(8)
                  height: width
                  radius: width / 2
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  color: row.modelData.status === "running" ? Commons.Color.accent
                    : row.modelData.status === "error" ? root.urgent : "transparent"
                  border.width: 1
                  border.color: row.modelData.status === "running" ? Commons.Color.accent
                    : row.modelData.status === "error" ? root.urgent : root.dim
                }

                Column {
                  id: labels
                  anchors.left: dot.right
                  anchors.leftMargin: Style.space(10)
                  anchors.right: buttons.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)
                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    elide: Text.ElideRight
                    text: row.modelData.name
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                  }
                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    elide: Text.ElideRight
                    text: {
                      var state = tr.t(row.pending !== "" ? "doing." + row.pending : "status." + row.modelData.status)
                      var kind = tr.t(row.modelData.vm ? "vm" : "container")
                      var base = tr.t("row").arg(state).arg(kind)
                      return row.modelData.image !== "" ? tr.t("row").arg(base).arg(row.modelData.image) : base
                    }
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Row {
                  id: buttons
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(6)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)
                  opacity: row.pending === "" ? 1 : 0.4
                  Repeater {
                    model: Model.actionsFor(row.modelData.status, !!incus.forceable[row.modelData.name])
                    PanelActionButton {
                      required property string modelData
                      enabled: row.pending === ""
                      iconText: root.icons[modelData]
                      tooltipText: tr.t(modelData)
                      fontFamily: root.fontFamily
                      foreground: root.foreground
                      hoverColor: modelData === "remove" || modelData === "forceStop" ? root.urgent : root.foreground
                      onClicked: root.act(modelData, row.modelData)
                    }
                  }
                }
              }
            }
          }

          // --- create form ---
          Column {
            visible: root.creating
            width: parent.width
            spacing: Style.space(10)
            Keys.onEscapePressed: root.closeForm()

            FieldLabel { text: tr.t("name") }
            TextField {
              id: nameField
              width: parent.width
              foreground: root.foreground
              maximumLength: 63
              text: root.formName
              onTextEdited: { root.formName = text; root.formError = "" }
              onAccepted: root.submit()
            }

            FieldLabel { text: tr.t("type") }
            ButtonGroup {
              width: parent.width
              options: [{ value: "container", label: tr.t("container") }, { value: "vm", label: tr.t("vm") }]
              value: root.formType
              foreground: root.foreground
              fontFamily: root.fontFamily
              activeFocusOnTab: true
              onChanged: function(v) {
                root.formType = v
                if (!root.formImages.some(function(i) { return i.value === root.formImage })) root.formImage = ""
              }
            }

            ImageDropdown {
              width: parent.width
              label: tr.t("image")
              triggerLabel: incus.imagesLoading ? tr.t("imagesLoading") : tr.t("imagePick")
              options: root.formImages
              value: root.formImage
              foreground: root.foreground
              fontFamily: root.fontFamily
              onChanged: function(v) { root.formImage = v; root.formError = "" }
            }
            Note {
              visible: incus.imagesError !== ""
              color: root.urgent
              text: tr.t("imagesFailed").arg(incus.imagesError)
            }

            Row {
              id: sizes
              width: parent.width
              spacing: Style.space(8)
              readonly property real cell: (width - spacing * 2) / 3
              Column {
                width: sizes.cell
                spacing: Style.space(4)
                FieldLabel { text: tr.t("cpu") }
                TextField {
                  width: parent.width
                  foreground: root.foreground
                  inputMethodHints: Qt.ImhDigitsOnly
                  maximumLength: 3
                  text: root.formCpu
                  onTextEdited: { root.formCpu = text; root.formError = "" }
                  onAccepted: root.submit()
                }
              }
              Column {
                width: sizes.cell
                spacing: Style.space(4)
                FieldLabel { text: tr.t("memory") }
                TextField {
                  width: parent.width
                  foreground: root.foreground
                  inputMethodHints: Qt.ImhDigitsOnly
                  maximumLength: 4
                  text: root.formMemory
                  onTextEdited: { root.formMemory = text; root.formError = "" }
                  onAccepted: root.submit()
                }
              }
              Column {
                width: sizes.cell
                spacing: Style.space(4)
                FieldLabel { text: tr.t("disk") }
                TextField {
                  width: parent.width
                  foreground: root.foreground
                  inputMethodHints: Qt.ImhDigitsOnly
                  maximumLength: 5
                  text: root.formDisk
                  onTextEdited: { root.formDisk = text; root.formError = "" }
                  onAccepted: root.submit()
                }
              }
            }

            Note {
              visible: root.formError !== ""
              color: root.urgent
              text: root.formError !== "" ? tr.t(root.formError) : ""
            }

            Row {
              spacing: Style.space(8)
              Button {
                text: tr.t("create")
                bordered: true
                focusable: true
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.submit()
              }
              Button {
                text: tr.t("cancel")
                focusable: true
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.closeForm()
              }
            }
          }
        }
      }

      ConfirmDialog {
        id: confirm
        anchors.fill: parent
        opened: root.removing !== null
        message: root.removing
          ? tr.t(root.removing.status === "stopped" ? "confirmRemove" : "confirmRemoveRunning").arg(root.removing.name)
          : ""
        cancelText: tr.t("cancel")
        confirmText: tr.t("remove")
        foreground: root.foreground
        fontFamily: root.fontFamily
        onCanceled: root.removing = null
        onConfirmed: root.confirmRemove()
      }
    }
  }

  component Note: Text {
    textFormat: Text.PlainText
    width: parent ? parent.width : implicitWidth
    wrapMode: Text.Wrap
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  component CreateCard: Column {
    id: card
    property string name: ""
    property var job: null
    readonly property bool measured: !!job && job.percent >= 0
    width: parent ? parent.width : 0
    spacing: Style.space(6)
    topPadding: Style.space(6)
    bottomPadding: Style.space(8)
    leftPadding: Style.space(10)
    rightPadding: Style.space(10)
    readonly property real inner: width - leftPadding - rightPadding

    Item {
      width: card.inner
      height: title.implicitHeight
      Text {
        id: title
        textFormat: Text.PlainText
        anchors.left: parent.left
        anchors.right: clock.left
        anchors.rightMargin: Style.space(8)
        elide: Text.ElideRight
        text: card.name
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
      Text {
        id: clock
        textFormat: Text.PlainText
        anchors.right: parent.right
        anchors.baseline: title.baseline
        text: card.job ? Model.elapsed((incus.now - card.job.startedAt) / 1000) : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    Text {
      textFormat: Text.PlainText
      width: card.inner
      wrapMode: Text.Wrap
      text: card.job ? root.specText(card.job.form) : ""
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Rectangle {
      width: card.inner
      height: Style.space(4)
      radius: height / 2
      color: Qt.alpha(root.foreground, 0.15)
      // With no percentage to show, the whole bar pulses instead.
      Rectangle {
        id: fill
        height: parent.height
        radius: parent.radius
        color: Commons.Color.accent
        width: card.measured ? parent.width * card.job.percent / 100 : parent.width
        opacity: card.measured ? 1 : pulse.level
      }
      SequentialAnimation {
        id: pulse
        property real level: 0.4
        running: card.visible && root.opened && !card.measured && Style.duration(1) > 0
        loops: Animation.Infinite
        NumberAnimation { target: pulse; property: "level"; from: 0.2; to: 0.6; duration: Style.duration(700); easing.type: Easing.InOutSine }
        NumberAnimation { target: pulse; property: "level"; from: 0.6; to: 0.2; duration: Style.duration(700); easing.type: Easing.InOutSine }
      }
    }

    Text {
      textFormat: Text.PlainText
      width: card.inner
      elide: Text.ElideRight
      text: root.phaseText(card.job)
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component FieldLabel: PanelSectionHeader {
    foreground: root.foreground
    fontFamily: root.fontFamily
  }
}
