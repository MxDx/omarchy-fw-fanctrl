import QtQuick
import QtTest
import "../.."
import "../../Model.js" as Model

Item {
  width: 400; height: 200
  HistoryGraph { id: graph; anchors.fill: parent }

  TestCase {
    name: "HistoryGraph"
    when: windowShown
    function test_hoverReadsTheHistory() {
      var samples = []
      for (var s = 0; s <= 600; s += 10) samples = Model.record(samples, 1e12 + s * 1000, 40 + s / 20, s < 300 ? 20 : null)
      graph.samples = samples
      var bubble = findChild(graph, "historyBubble")
      mouseMove(graph, graph.px(samples[30].time), 40)
      tryVerify(function() { return graph.reading !== null })
      compare(graph.reading.temp, 55); compare(graph.reading.speed, null); verify(bubble.visible)
      for (var i = 0; i < samples.length; i += 5) {
        mouseMove(graph, graph.px(samples[i].time), 60)
        compare(graph.reading.time, samples[i].time)
        verify(bubble.x >= 0 && bubble.x + bubble.width <= graph.width)
      }
    }
    function test_empty() { graph.samples = []; mouseMove(graph, 200, 60); compare(graph.reading, null) }
  }
}
