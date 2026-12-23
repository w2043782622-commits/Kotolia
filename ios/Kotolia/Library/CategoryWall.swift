import Foundation

/// One tile of the wall. A wide one crosses every lane.
struct WallTile: Equatable {
  var height: Double
  let wide: Bool
  let lane: Int
  let top: Double
}

/// Hangs the libraries in lanes of uneven tiles, and now and then lets one cross them all.
/// The lanes above a wide tile are trimmed to end together, so it leaves no hole.
enum CategoryWall {
  /// Height against the width of a lane.
  private static let shapes = [1.42, 0.84, 1.14, 0.98]

  /// The same library always draws the same lot, on every device and at every visit.
  private static func lot(_ id: String) -> Int { Int(id.utf8.reduce(UInt32(0x811c9dc5)) { ($0 ^ UInt32($1)) &* 0x01000193 } >> 8) }

  static func arrange(_ ids: [String], lanes: Int, width: Double, gap: Double, drop: Double) -> [WallTile] {
    var tiles = [WallTile]()
    var ends = (0 ..< lanes).map { $0 % 2 == 1 ? drop : 0 }
    var last = [Int?](repeating: nil, count: lanes)
    var since = 0
    var shape = -1
    for id in ids {
      let lot = lot(id)
      // Only where the lanes end close to each other already, so trimming never spoils a tile.
      let close = ends.max()! - ends.min()! <= width * 0.5
      if lanes <= 3, close, since > lanes, lot % 2 == 0 || since > lanes * 2 {
        let level = ends.reduce(0, +) / Double(lanes)
        for lane in 0 ..< lanes { if let index = last[lane] { tiles[index].height += level - ends[lane] } }
        tiles.append(WallTile(height: width * 0.94, wide: true, lane: 0, top: level))
        ends = Array(repeating: level + width * 0.94 + gap, count: lanes)
        last = Array(repeating: nil, count: lanes)
        since = 0
      } else {
        let next = lot / 3 % shapes.count
        shape = next == shape ? (next + 1) % shapes.count : next
        let lane = ends.indices.min { ends[$0] < ends[$1] }!
        let height = width * shapes[shape]
        last[lane] = tiles.count
        tiles.append(WallTile(height: height, wide: false, lane: lane, top: ends[lane]))
        ends[lane] += height + gap
        since += 1
      }
    }
    return tiles
  }
}
