import Foundation

struct EffectEnvelope: Hashable {
    var onset: Double
    var comeup: Double
    var peak: Double
    var offset: Double
    var course: [[Double]]?
    var approximate: Bool

    var peakStart: Double { onset + comeup }
    var wearOffStart: Double { onset + comeup + peak }
    var total: Double { onset + comeup + peak + offset }

    static func from(phases: [String: [Double]]?, fallbackTotal: Double) -> EffectEnvelope {
        func mid(_ k: String) -> Double? {
            guard let v = phases?[k], let lo = v.first else { return nil }
            return (lo + (v.count > 1 ? v[1] : lo)) / 2
        }
        let onset = mid("onset") ?? 30
        let totalMid = mid("total")
        var comeup = mid("comeup")
        var peak = mid("peak")
        var offset = mid("offset")
        let known = [comeup, peak, offset].compactMap { $0 }.count
        let approximate = known < 3
        if known < 3 {
            let rest = max((totalMid ?? fallbackTotal) - onset - (comeup ?? 0) - (peak ?? 0) - (offset ?? 0), 30)
            let missing = [comeup == nil ? 0.2 : 0, peak == nil ? 0.4 : 0, offset == nil ? 0.4 : 0]
            let share = missing.reduce(0, +)
            if comeup == nil { comeup = rest * missing[0] / share }
            if peak == nil { peak = rest * missing[1] / share }
            if offset == nil { offset = rest * missing[2] / share }
        }
        var env = EffectEnvelope(onset: onset, comeup: comeup!, peak: peak!, offset: offset!, course: nil, approximate: approximate)
        if let totalMid, !approximate {
            let body = env.comeup + env.peak + env.offset
            let target = totalMid - onset
            if body > 0, target > 0 {
                let scale = target / body
                env.comeup *= scale
                env.peak *= scale
                env.offset *= scale
            }
        }
        return env
    }

    func intensity(minutes t: Double) -> Double {
        guard t > 0 else { return 0 }
        if let course, course.count >= 2 {
            return courseIntensity(t, course: course)
        }
        if t < onset { return 0.04 * smooth(t / max(onset, 1)) }
        if t < peakStart { return 0.04 + 0.96 * smooth((t - onset) / max(comeup, 1)) }
        if t < wearOffStart { return 1 }
        if t < total { return 1 - smooth((t - wearOffStart) / max(offset, 1)) }
        return 0
    }

    private func smooth(_ x: Double) -> Double {
        let c = min(max(x, 0), 1)
        return c * c * (3 - 2 * c)
    }

    private func courseIntensity(_ t: Double, course: [[Double]]) -> Double {
        let xs = course.map { $0[0] * 60 }
        let ys = course.map { $0[1] }
        guard let lastX = xs.last, let lastY = ys.last else { return 0 }
        if t >= lastX {
            let tail = max(total - lastX, offset, 60)
            let x = (t - lastX) / tail
            return x >= 1 ? 0 : lastY * (1 - smooth(x))
        }
        return MonotoneCubic(xs: xs, ys: ys).value(at: t)
    }
}

struct MonotoneCubic {
    let xs: [Double]
    let ys: [Double]
    let ms: [Double]

    init(xs: [Double], ys: [Double]) {
        self.xs = xs
        self.ys = ys
        let n = xs.count
        var d = [Double](repeating: 0, count: max(n - 1, 0))
        for i in 0..<max(n - 1, 0) { d[i] = (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]) }
        var m = [Double](repeating: 0, count: n)
        if n >= 2 {
            m[0] = d[0]
            m[n - 1] = d[n - 2]
            for i in 1..<(n - 1) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 }
            for i in 0..<(n - 1) where d[i] == 0 {
                m[i] = 0
                m[i + 1] = 0
            }
            for i in 0..<(n - 1) where d[i] != 0 {
                let a = m[i] / d[i]
                let b = m[i + 1] / d[i]
                let s = a * a + b * b
                if s > 9 {
                    let t = 3 / s.squareRoot()
                    m[i] = t * a * d[i]
                    m[i + 1] = t * b * d[i]
                }
            }
        }
        ms = m
    }

    func value(at x: Double) -> Double {
        guard let i = xs.indices.dropLast().last(where: { xs[$0] <= x }) else { return ys.first ?? 0 }
        let h = xs[i + 1] - xs[i]
        let t = (x - xs[i]) / h
        let t2 = t * t
        let t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * ys[i] + (t3 - 2 * t2 + t) * h * ms[i] + (-2 * t3 + 3 * t2) * ys[i + 1] + (t3 - t2) * h * ms[i + 1]
    }
}
