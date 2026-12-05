import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// Glyph only: a restart arrow and a target dot. No tile, no text.
// Coordinates are the 256 viewBox. fillContent scales the tight ink,
// stroke included, so a small slot is not the empty padding around it.
Item {
  id: root

  property color color: Commons.Color.foreground
  property bool fillContent: false

  implicitWidth: Style.font.display * 2
  implicitHeight: Style.font.display * 2
  antialiasing: true

  // Outer edge of the 12px arc stroke and the 8px round stroke on the head.
  readonly property real inkLeft: 66
  readonly property real inkTop: 46
  readonly property real inkRight: 190
  readonly property real inkBottom: 190
  readonly property real inkWidth: inkRight - inkLeft
  readonly property real inkHeight: inkBottom - inkTop

  readonly property real fit: fillContent && inkWidth > 0 && inkHeight > 0
    ? Math.min(width / inkWidth, height / inkHeight) : 0
  readonly property real ux: fillContent ? fit : width / 256
  readonly property real uy: fillContent ? fit : height / 256
  readonly property real ox: fillContent ? (width - inkWidth * fit) / 2 - inkLeft * fit : 0
  readonly property real oy: fillContent ? (height - inkHeight * fit) / 2 - inkTop * fit : 0

  Item {
    x: root.ox
    y: root.oy
    width: 256
    height: 256
    transformOrigin: Item.TopLeft
    transform: Scale {
      origin.x: 0
      origin.y: 0
      xScale: root.ux
      yScale: root.uy
    }

    Shape {
      anchors.fill: parent
      antialiasing: true
      preferredRendererType: Shape.CurveRenderer

      ShapePath {
        strokeColor: root.color
        strokeWidth: 12
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        PathSvg { path: "M167.6 88.4 A56 56 0 1 1 128 72" }
      }

      ShapePath {
        strokeColor: root.color
        strokeWidth: 8
        fillColor: root.color
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        PathSvg { path: "M120 50 L152 72 L120 94 Z" }
      }

      ShapePath {
        fillColor: root.color
        strokeColor: "transparent"
        strokeWidth: 0
        // Two semicircles. A 360 sweep collapses because the ends meet.
        PathSvg { path: "M144 128 A16 16 0 1 1 112 128 A16 16 0 1 1 144 128 Z" }
      }
    }
  }
}
