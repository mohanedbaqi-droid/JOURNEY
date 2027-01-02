import CoreLocation
import Foundation

/// 2.4.288: routes without the internet, over a governorate's road graph made
/// by maps/build.py (see there for the file format).
final class OfflineRouter {
    private let data: Data
    private let nodes: Int
    private let edges: Int
    private let firstAt: Int
    private let edgeAt: Int
    private let nameOffsets: [Int]
    private static let edgeSize = 14

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), data.count > 20,
              data.prefix(4) == Data("SIQG".utf8) else { return nil }
        self.data = data
        func u32(_ at: Int) -> Int { Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self) }) }
        guard u32(4) == 1 else { return nil }
        nodes = u32(8)
        edges = u32(12)
        let names = u32(16)
        firstAt = 20 + nodes * 8
        edgeAt = firstAt + (nodes + 1) * 4
        var at = edgeAt + edges * Self.edgeSize
        var offsets: [Int] = []
        offsets.reserveCapacity(names)
        for _ in 0..<names {
            guard at + 2 <= data.count else { return nil }
            offsets.append(at)
            let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt16.self) })
            at += 2 + length
        }
        guard at <= data.count, nodes > 0 else { return nil }
        nameOffsets = offsets
    }

    private struct Edge { let to: Int; let meters: Double; let kmh: Double; let flags: UInt8; let name: Int }

    private func point(_ raw: UnsafeRawBufferPointer, _ node: Int) -> CLLocationCoordinate2D {
        let lat = raw.loadUnaligned(fromByteOffset: 20 + node * 8, as: Int32.self)
        let lon = raw.loadUnaligned(fromByteOffset: 24 + node * 8, as: Int32.self)
        return CLLocationCoordinate2D(latitude: Double(lat) / 1e6, longitude: Double(lon) / 1e6)
    }

    private func range(_ raw: UnsafeRawBufferPointer, _ node: Int) -> Range<Int> {
        let a = Int(raw.loadUnaligned(fromByteOffset: firstAt + node * 4, as: UInt32.self))
        let b = Int(raw.loadUnaligned(fromByteOffset: firstAt + node * 4 + 4, as: UInt32.self))
        return a..<b
    }

    private func edge(_ raw: UnsafeRawBufferPointer, _ i: Int) -> Edge {
        let at = edgeAt + i * Self.edgeSize
        return Edge(to: Int(raw.loadUnaligned(fromByteOffset: at, as: UInt32.self)),
                    meters: Double(raw.loadUnaligned(fromByteOffset: at + 4, as: UInt32.self)) / 10,
                    kmh: Double(raw[at + 8]), flags: raw[at + 9],
                    name: Int(raw.loadUnaligned(fromByteOffset: at + 10, as: UInt32.self)))
    }

    private static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let y = (b.latitude - a.latitude) * .pi / 180
        let x = (b.longitude - a.longitude) * .pi / 180 * cos((a.latitude + b.latitude) / 2 * .pi / 180)
        return 6_371_000 * (x * x + y * y).squareRoot()
    }

    private static func bearing(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let east = (b.longitude - a.longitude) * cos(a.latitude * .pi / 180)
        return atan2(east, b.latitude - a.latitude) * 180 / .pi
    }

    /// The nearest road node, no farther than 2 km.
    private func nearest(_ raw: UnsafeRawBufferPointer, _ to: CLLocationCoordinate2D, walking: Bool) -> Int? {
        var best: Int?
        var bestMeters = 2000.0
        for node in 0..<nodes {
            let p = point(raw, node)
            if abs(p.latitude - to.latitude) > 0.02 || abs(p.longitude - to.longitude) > 0.025 { continue }
            let d = Self.meters(p, to)
            if d < bestMeters, walking || range(raw, node).contains(where: { edge(raw, $0).flags & 1 != 0 }) {
                best = node
                bestMeters = d
            }
        }
        return best
    }

    /// A binary heap of (cost, node).
    private struct Heap {
        private var items: [(Double, Int32)] = []
        mutating func push(_ cost: Double, _ node: Int) {
            items.append((cost, Int32(node)))
            var i = items.count - 1
            while i > 0, items[(i - 1) / 2].0 > items[i].0 {
                items.swapAt(i, (i - 1) / 2)
                i = (i - 1) / 2
            }
        }
        mutating func pop() -> (Double, Int)? {
            guard let top = items.first else { return nil }
            let last = items.removeLast()
            if !items.isEmpty {
                items[0] = last
                var i = 0
                while true {
                    var least = i
                    for child in [2 * i + 1, 2 * i + 2] where child < items.count && items[child].0 < items[least].0 { least = child }
                    if least == i { break }
                    items.swapAt(i, least)
                    i = least
                }
            }
            return (top.0, Int(top.1))
        }
    }

    func route(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walking: Bool) -> NavRoute? {
        data.withUnsafeBytes { raw -> NavRoute? in
            guard let start = nearest(raw, from, walking: walking), let goal = nearest(raw, to, walking: walking) else { return nil }
            let end = point(raw, goal)
            let fastest = walking ? 5 / 3.6 : 130 / 3.6
            var cost = [Double](repeating: .infinity, count: nodes)
            var came = [Int32](repeating: -1, count: nodes)
            var used = [Int32](repeating: -1, count: nodes)
            var done = [Bool](repeating: false, count: nodes)
            var queue = Heap()
            cost[start] = 0
            queue.push(0, start)
            while let (_, at) = queue.pop() {
                if at == goal { break }
                if done[at] { continue }
                done[at] = true
                for i in range(raw, at) {
                    let e = edge(raw, i)
                    if !walking && e.flags & 1 == 0 { continue }
                    let speed = walking ? 5 / 3.6 : e.kmh / 3.6
                    let c = cost[at] + e.meters / speed
                    if c < cost[e.to] {
                        cost[e.to] = c
                        came[e.to] = Int32(at)
                        used[e.to] = Int32(i)
                        queue.push(c + Self.meters(point(raw, e.to), end) / fastest, e.to)
                    }
                }
            }
            guard cost[goal].isFinite, start != goal else { return nil }
            var path = [goal]
            while path[path.count - 1] != start { path.append(Int(came[path[path.count - 1]])) }
            path.reverse()
            let points = path.map { point(raw, $0) }
            var length = 0.0
            for i in 1..<path.count { length += edge(raw, Int(used[path[i]])).meters }
            var steps = walking ? [] : turns(raw, path, points, used)
            steps.append(RouteStep(text: NavigationVoice.words("DestinationReached", exit: nil), from: points.count - 1))
            return NavRoute(points: points, meters: length, seconds: cost[goal], steps: steps)
        }
    }

    /// A turn is said where roads meet and the way bends; a roundabout with its exit.
    private func turns(_ raw: UnsafeRawBufferPointer, _ path: [Int], _ points: [CLLocationCoordinate2D], _ used: [Int32]) -> [RouteStep] {
        var steps: [RouteStep] = []
        func round(_ i: Int) -> Bool { edge(raw, Int(used[path[i + 1]])).flags & 2 != 0 }
        /// A point about 15 m before or after [i], so a tiny kink is not a turn.
        func far(_ i: Int, _ step: Int) -> CLLocationCoordinate2D {
            var j = i + step
            while j + step >= 0 && j + step < points.count && Self.meters(points[i], points[j]) < 15 { j += step }
            return points[j]
        }
        var i = 1
        while i < path.count - 1 {
            if round(i) && !round(i - 1) {
                var exits = 0
                var j = i + 1
                while j < path.count - 1 && round(j) {
                    let leaves = range(raw, path[j]).contains { k in
                        let e = edge(raw, k)
                        return e.flags & 2 == 0 && e.flags & 1 != 0
                    }
                    if leaves { exits += 1 }
                    j += 1
                }
                steps.append(RouteStep(text: NavigationVoice.words("Roundabout", exit: exits + 1), from: i))
                i = j + 1
                continue
            }
            if !round(i) && !round(i - 1) && range(raw, path[i]).count > 2 {
                var angle = Self.bearing(points[i], far(i, 1)) - Self.bearing(far(i, -1), points[i])
                while angle > 180 { angle -= 360 }
                while angle < -180 { angle += 360 }
                let side = angle > 0 ? "Right" : "Left"
                let size = abs(angle)
                let kind: String? = size < 30 ? nil : size < 55 ? "Slight" + side : size < 130 ? side
                    : size < 165 ? "Sharp" + side : "TurnAround" + side
                if let kind { steps.append(RouteStep(text: NavigationVoice.words(kind, exit: nil), from: i)) }
            }
            i += 1
        }
        return steps
    }
}
