import simd

/// Depth control of surface flow. The depth settings are the Music Notes ones:
/// change points in percent of the authored path's arc length. A continuous body
/// is split per pixel, and the two sides merge each for themselves.
enum WSSSlimeDepth {
    /// Path progress 0…1 of both ends of every capsule. A drop, with what stays
    /// behind, belongs to the exit anchor alone, marked by Z.
    static func progress(
        of frame: WSSSlimeFlow.Frame, course: WSSSlimeFlow.Course
    ) -> [SIMD4<Float>] {
        if frame.dropped {
            let exit = course.authoredProgress(atMaterial: course.length)
            return frame.capsules.map { _ in SIMD4(exit, exit, 1, 0) }
        }
        return frame.capsules.map { capsule in
            SIMD4(
                course.authoredProgress(atMaterial: frame.travel - capsule.a.w),
                course.authoredProgress(atMaterial: frame.travel - capsule.b.w), 0, 0)
        }
    }

    static func isFront(_ depth: WSSMusicNotesDepth, at progress: Float) -> Bool {
        var side = depth.start
        for change in depth.changes where progress * 100 >= change.position {
            side = change.side
        }
        return side == .inFront
    }

    /// The pieces one side draws and merges: its own, and those within a margin
    /// of it, so that a body is not rounded off where it changes side.
    static func pieces(
        front: Bool, frames: [WSSSlimeFlow.Frame], progress: [[SIMD4<Float>]],
        depth: WSSMusicNotesDepth, pathLength: Float
    ) -> (frames: [WSSSlimeFlow.Frame], progress: [[SIMD4<Float>]]) {
        let largest = frames.flatMap(\.capsules).map { max($0.a.z, $0.b.z) }.max() ?? 0
        let margin = (3 * largest + 8) / pathLength
        var result = frames
        var values = progress
        for index in frames.indices {
            let keep = frames[index].capsules.indices.filter { piece in
                let value = progress[index][piece]
                // A drop belongs to one side only.
                let reach: Float = value.z > 0 ? 0 : margin
                let low = max(0, min(value.x, value.y) - reach)
                let high = min(1, max(value.x, value.y) + reach)
                // The side is constant between change points: test the low end
                // and every change within the stretch.
                if isFront(depth, at: low) == front { return true }
                return depth.changes.contains {
                    let at = $0.position / 100
                    return at > low && at <= high && ($0.side == .inFront) == front
                }
            }
            result[index].capsules = keep.map { frames[index].capsules[$0] }
            values[index] = keep.map { progress[index][$0] }
        }
        return (result, values)
    }
}
