import QtQuick
import Quickshell.Io

// Runs the Splitwire helper and drains stdout before reporting. Quickshell
// does not guarantee stream-finished before exited, so the short timer after
// exit is what makes the collected buffer complete. Lines are also emitted as
// they arrive, which is how `apply --progress` animates step by step.
Item {
  id: root

  visible: false
  width: 0
  height: 0

  property bool running: process.running
  property string stdoutText: ""
  property string stderrText: ""
  property string inputText: ""

  signal line(string text)
  signal finished(int exitCode, string stdout, string stderr)

  property string _buffer: ""
  property int _exitCode: -1
  property bool _exited: false

  function start(command, input) {
    if (process.running) return false
    drain.stop()
    _buffer = ""
    stdoutText = ""
    stderrText = ""
    _exitCode = -1
    _exited = false
    inputText = input === undefined || input === null ? "" : String(input)
    process.stdinEnabled = inputText !== ""
    process.command = command
    process.running = true
    return true
  }

  function stop() {
    process.running = false
  }

  Process {
    id: process
    command: []
    stdinEnabled: false

    onStarted: {
      if (root.inputText !== "") process.write(root.inputText)
      root.inputText = ""
    }

    stdout: SplitParser {
      onRead: function(line) {
        root._buffer += line + "\n"
        root.line(line)
      }
    }

    stderr: StdioCollector {
      id: errorCollector
      waitForEnd: true
    }

    onExited: function(exitCode) {
      process.running = false
      root._exitCode = exitCode
      root._exited = true
      drain.restart()
    }
  }

  Timer {
    id: drain
    interval: 60
    repeat: false
    onTriggered: {
      if (!root._exited) return
      root._exited = false
      root.stdoutText = root._buffer
      root.stderrText = errorCollector.text
      root.finished(root._exitCode, root._buffer, errorCollector.text)
    }
  }
}
