import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Omarchy Secrets: a safe indicator (your Bitwarden vault, open and shared)
// that behaves like Omarchy's own (Stay Awake):
// shown while secrets are on, hidden while off until the indicators are
// hovered, then dimmed and clickable. It pulses while Bitwarden waits for
// the password. All logic lives in the `secrets` command, so the bar and the
// terminal always agree.
BarWidget {
  id: root
  moduleName: "chickymonkeys.secrets"

  // The `secrets` command ships inside this plugin, so the widget works
  // without anything on PATH.
  readonly property string cli: decodeURIComponent(Qt.resolvedUrl("bin/secrets").toString().replace(/^file:\/\//, ""))
  property bool enabled: false
  property bool unlocked: false
  property bool busy: false
  property string pendingAction: ""
  // The omarchy.indicators widget on this bar, which reveals its hidden
  // toggles on hover. Joining it as their host makes the safe one of them.
  property var indicatorsHost: null
  readonly property bool shown: enabled || busy || (!!indicatorsHost && indicatorsHost.revealInactiveIndicators === true)

  // The bar's plugin API doesn't hand out other widgets, so find it in this
  // bar window's scene.
  function findIndicators(item, depth) {
    if (!item || depth > 40) return null
    if (item !== root && item.moduleName === "omarchy.indicators" && "revealInactiveIndicators" in item) return item
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) {
      var found = findIndicators(kids[i], depth + 1)
      if (found) return found
    }
    return null
  }

  function attachIndicators() {
    if (indicatorsHost && indicatorsHost.moduleName === "omarchy.indicators") return
    indicatorsHost = root.Window.contentItem ? findIndicators(root.Window.contentItem, 0) : null
  }

  Component.onCompleted: Qt.callLater(attachIndicators)

  implicitWidth: shown ? indicator.implicitWidth : 0
  implicitHeight: indicator.implicitHeight
  clip: true

  function refresh() {
    if (!statusProcess.running) statusProcess.running = true
  }

  function runAction(args) {
    if (busy) return
    busy = true
    pendingAction = args[0]
    actionProcess.command = [cli].concat(args)
    actionProcess.running = true
  }

  function toggle() {
    runAction([enabled ? "off" : "on"])
  }

  Process {
    id: statusProcess
    command: [root.cli, "status", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var state = JSON.parse(text)
          root.enabled = state.enabled === true
          root.unlocked = state.unlocked === true
        } catch (error) {
          return
        }
        // Bitwarden locked itself (timeout, or `rbw lock` elsewhere): turn the
        // toggle off too, so no shell asks for the password unprompted.
        if (root.enabled && !root.unlocked) root.runAction(["off", "--expired"])
      }
    }
  }

  Process {
    id: actionProcess
    onExited: {
      root.busy = false
      root.pendingAction = ""
      root.refresh()
    }
  }

  // Catches changes made from a terminal (`secrets on|off`) and lock timeouts.
  Timer {
    interval: 4000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.attachIndicators()
      root.refresh()
    }
  }

  BarIndicator {
    id: indicator
    anchors.verticalCenter: parent.verticalCenter
    bar: root.bar
    indicatorHost: root.indicatorsHost
    maintainIndicatorReveal: true
    active: root.enabled || root.pendingAction === "on"
    activeText: "󱉼"
    // The safe's dial needs a little more than the 10px indicator size to
    // read as a safe; 1.2x matches the height of the bell and coffee glyphs.
    fontSize: Math.round(Style.font.caption * 1.2)
    activeTooltipText: root.pendingAction === "on" ? "Waiting for your Bitwarden password…" : "Lock Secrets"
    inactiveTooltipText: root.pendingAction === "off" ? "Locking secrets…" : "Unlock Secrets"
    onPressed: function() { root.toggle() }

    SequentialAnimation on scale {
      running: root.busy
      loops: Animation.Infinite
      alwaysRunToEnd: true
      NumberAnimation { to: 0.82; duration: 450; easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: 450; easing.type: Easing.InOutSine }
    }
  }
}
