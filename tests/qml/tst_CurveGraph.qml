import QtQuick
import QtTest
import "../.."
import "../../Model.js" as Model

Item {
  width: 400; height: 200
  property var points: []

  CurveGraph {
    id: graph
    anchors.fill: parent
    curve: parent.points
    editing: true
    onMoved: function(index, temp, speed) { parent.points = Model.movePoint(parent.points, index, temp, speed) }
    onAdded: function(temp, speed) { parent.points = Model.addPoint(parent.points, temp, speed) }
    onRemoved: function(index) { parent.points = Model.removePoint(parent.points, index) }
    onPicked: function(index) { selected = index }
  }

  TestCase {
    name: "CurveGraph"
    when: windowShown
    function init() {
      graph.editing = true
      graph.parent.points = [{ temp: 0, speed: 15 }, { temp: 50, speed: 15 }, { temp: 70, speed: 35 }, { temp: 85, speed: 100 }]
    }
    function at(i) { var p = graph.curve[i]; return Qt.point(graph.px(p.temp), graph.py(p.speed)) }
    function drag(i, temp, speed) {
      var from = at(i)
      mousePress(graph, from.x, from.y)
      mouseMove(graph, (from.x + graph.px(temp)) / 2, (from.y + graph.py(speed)) / 2)
      mouseMove(graph, graph.px(temp), graph.py(speed))
      mouseRelease(graph, graph.px(temp), graph.py(speed))
    }
    function test_drag() {
      drag(2, 65, 60)
      fuzzyCompare(graph.curve[2].temp, 65, 1); fuzzyCompare(graph.curve[2].speed, 60, 1)
      compare(graph.selected, 2)
    }
    function test_dragStopsAtNeighbours() {
      drag(2, 99, 5)
      compare(graph.curve[2].temp, 84); compare(graph.curve[2].speed, 15)
    }
    function test_lastPointStaysAtFullSpeed() {
      drag(3, 100, 10)
      compare(graph.curve[3].temp, 90); compare(graph.curve[3].speed, 100)
    }
    function test_addAndRemove() {
      mouseDoubleClickSequence(graph, graph.px(60), graph.py(70))
      compare(graph.curve.length, 5); compare(graph.curve[2].speed, 35)
      var p = at(2)
      mouseClick(graph, p.x, p.y, Qt.RightButton)
      compare(graph.curve.length, 4)
    }
    function test_hoverReadsTheCurve() {
      graph.editing = false
      graph.axis = true
      var bubble = findChild(graph, "bubble")
      mouseMove(graph, graph.px(70) + 2, 20)
      tryVerify(function() { return graph.reading !== null })
      compare(graph.reading.temp, 70); compare(graph.reading.speed, 35); verify(bubble.visible)
      mouseMove(graph, graph.px(60), 90)
      compare(graph.reading.temp, 60); compare(graph.reading.speed, 25)
      for (var t = 30; t <= 100; t += 5) {
        mouseMove(graph, graph.px(t), 90)
        verify(bubble.x >= 0 && bubble.x + bubble.width <= graph.width)
        verify(bubble.y >= 0 && bubble.y + bubble.height <= graph.height)
      }
      graph.axis = false
    }
    function test_readOnlyIgnoresTheMouse() {
      graph.editing = false
      drag(2, 65, 60)
      compare(graph.curve[2].temp, 70)
    }
  }
}
