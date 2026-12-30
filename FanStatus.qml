import QtQuick
import Quickshell.Io
import "Model.js" as Model

// Asks fw-fanctrl for its status. It is asked over its socket, which costs far
// less than starting its command every few seconds. That socket is private to
// fw-fanctrl, so whenever it does not give a usable answer the command is run
// instead, and only the command can say that the service is not responding.
Item {
  id: root

  property string path: "/run/fw-fanctrl/.fw-fanctrl.commands.sock"
  property var command: ["fw-fanctrl"]
  readonly property var args: ["--output-format", "JSON", "print", "all"]
  property bool busy: false
  // Times in a row the socket failed and the command then worked. After a few,
  // the socket is taken to have changed and is left alone.
  property int misses: 0
  readonly property bool direct: misses < 3

  // The reading, or null when fw-fanctrl does not answer.
  signal answered(var info)

  function ask() {
    if (busy) return
    busy = true
    if (!direct) { fallback.running = true; return }
    socket.received = ""
    socket.asking = true
    patience.restart()
    socket.connected = true
  }

  function finish(info) {
    busy = false
    answered(info)
  }

  function socketDone() {
    if (!socket.asking) return
    socket.asking = false
    patience.stop()
    socket.connected = false
    var info = Model.parse(socket.received)
    socket.received = ""
    if (info) { misses = 0; finish(info) }
    else fallback.running = true
  }

  Socket {
    id: socket
    property bool asking: false
    property string received: ""
    path: root.path
    // Hangs up once the whole reply is in, and never before: a client that
    // leaves early can stop the service from listening. Waiting for the service
    // to hang up instead would log a warning every time.
    parser: SplitParser {
      splitMarker: ""
      onRead: function(data) {
        if (!socket.asking) return
        socket.received += data
        if (data.endsWith("}") && Model.parse(socket.received)) root.socketDone()
      }
    }
    onConnectionStateChanged: {
      if (!connected) { root.socketDone(); return }
      write(root.args.join(" "))
      flush()
    }
    onError: Qt.callLater(root.socketDone)
  }

  Timer { id: patience; interval: 5000; onTriggered: root.socketDone() }

  Process {
    id: fallback
    command: ["timeout", "5"].concat(root.command, root.args)
    stdout: StdioCollector { id: output }
    onExited: function(code) {
      var info = code === 0 ? Model.parse(output.text) : null
      if (info && root.direct) root.misses++
      root.finish(info)
    }
  }
}
