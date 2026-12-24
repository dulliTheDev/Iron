import SwiftUI
import CoreData
import WorkoutDataKit

struct MuscleLoad {
    var values: [String: Double] = [:]
    var unmapped = 0
    var sets = 0

    // Legacy exercises can carry only "deltoid" or "forearm". Prefer explicit
    // assignments, even when both the old and new names occur in one backup.
    private static let delts = ["front delts", "side delts", "rear delts"]
    private static let forearms = ["forearm flexors", "forearm extensors"]

    private static func regions(for title: String, primary: [String], secondary: [String]) -> [String: Double] {
        let name = title.lowercased().replacingOccurrences(of: "-", with: " ")
        func matches(_ terms: String...) -> Bool { terms.contains { name.contains($0) } }
        let all = Set(primary + secondary)
        let explicit = Set(all.compactMap { Exercise.commonMuscleName(for: $0) })
        var weights = [String: Double]()
        func record(_ muscle: String, _ amount: Double) {
            weights[muscle] = max(weights[muscle] ?? 0, amount)
        }
        func split(_ muscles: [String], _ amount: Double) {
            for muscle in muscles { record(muscle, amount / Double(muscles.count)) }
        }
        for muscle in all {
            let amount = primary.contains(muscle) ? 1.0 : 0.5
            switch muscle {
            case "deltoid", "shoulders":
                guard explicit.isDisjoint(with: delts) else { continue }
                if matches("rear", "reverse fly", "reverse pec", "face pull", "facepull", "bent over", "vorgebeugt", "hintere schulter") {
                    record("rear delts", amount)
                } else if matches("lateral raise", "side raise", "seitheben", "upright row", "shrug", "seitliche schulter") {
                    record("side delts", amount)
                } else if matches("row", "rudern", "chin up", "pull up", "pulldown") {
                    record("rear delts", amount)
                } else if matches("overhead press", "shoulder press", "military press", "arnold press", "schulterdrücken", "ohp") {
                    record("front delts", amount)
                    record("side delts", amount / 2)
                } else if matches("front", "press", "drücken", "fly", "dips", "push up", "curl", "internal", "extension", "vordere schulter") {
                    record("front delts", amount)
                } else {
                    split(delts, amount)
                }
            case "forearm", "forearms", "forerm":
                guard explicit.isDisjoint(with: forearms) else { continue }
                if matches("reverse", "extension", "extensor", "strecker", "strecken") {
                    record("forearm extensors", amount)
                } else if matches("zottman") {
                    split(forearms, amount)
                } else if matches("curl", "flex", "beuger", "beugen", "grip", "raise", "fly", "carry", "hang") {
                    record("forearm flexors", amount)
                } else {
                    split(forearms, amount)
                }
            default:
                if let common = Exercise.commonMuscleName(for: muscle) { record(common, amount) }
            }
        }
        // Earlier versions did not offer forearm muscles in the custom exercise picker.
        if explicit.isDisjoint(with: forearms), all.isDisjoint(with: ["forearm", "forearms", "forerm"]),
           matches("wrist curl", "wrist extension", "wrist flexion", "handgelenkcurl", "handgelenkbeugen", "handgelenkstrecken") {
            let extended = matches("reverse", "extension", "strecken")
            record(extended ? "forearm extensors" : "forearm flexors", 1)
        }
        return weights
    }

    mutating func add(primary: [String], secondary: [String], count: Int, title: String = "") {
        guard count > 0 else { return }
        let contributions = Self.regions(for: title, primary: primary, secondary: secondary)
        sets += count
        if contributions.isEmpty { unmapped += count }
        for (muscle, weight) in contributions {
            values[muscle, default: 0] += Double(count) * weight
        }
    }

    init(sets: [WorkoutSet] = [], exercises: [Exercise] = []) {
        let working = sets.filter { $0.isCompleted && $0.repetitionsValue > 0 && $0.tagValue != .warmUp }
        for (id, entries) in Dictionary(grouping: working, by: { $0.workoutExercise?.exerciseUuid }) {
            let exercise = ExerciseStore.find(in: exercises, with: id)
            add(primary: exercise?.primaryMuscle ?? [], secondary: exercise?.secondaryMuscle ?? [], count: entries.count, title: exercise?.title ?? "")
        }
    }

    var peak: Double { values.values.max() ?? 0 }

    func relativeLoad(_ muscle: String) -> Double {
        let highest = peak
        return highest > 0 ? (values[muscle] ?? 0) / highest : 0
    }

    func color(_ muscle: String) -> Color {
        let fraction = relativeLoad(muscle)
        return fraction > 0 ? Self.gradientColor(fraction) : Color(UIColor.systemGray4)
    }

    // The legend and both sides of the figure share the same two linear segments.
    static func gradientColor(_ fraction: Double) -> Color {
        let t = min(1, max(0, fraction))
        let low = max(0, 1 - 2 * t)
        let high = max(0, 2 * t - 1)
        let mid = 1 - low - high
        return Color(red: 0.99 * low + mid + 0.83 * high,
                     green: 0.77 * low + 0.46 * mid + 0.13 * high,
                     blue: 0.35 * low + 0.19 * mid + 0.32 * high)
    }
}

@available(iOS 15, *)
private struct BodyFigure: View {
    let load: MuscleLoad
    let back: Bool

    // Coordinates describe one half of a 112 x 244 figure, mirrored at the spine.
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 112, size.height / 244)
            context.translateBy(x: size.width / 2, y: 0)
            context.scaleBy(x: scale, y: scale)
            let base = Color(UIColor.systemGray5)
            context.fill(Path(ellipseIn: CGRect(x: -11, y: 1, width: 22, height: 28)), with: .color(base))
            for direction: CGFloat in [-1, 1] {
                var side = context
                side.scaleBy(x: direction, y: 1)
                func region(_ name: String, _ points: [CGPoint]) {
                    var path = Path()
                    func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                        CGPoint(x: (a.x+b.x)/2, y: (a.y+b.y)/2)
                    }
                    path.move(to: middle(points.last!, points[0]))
                    for i in points.indices {
                        path.addQuadCurve(to: middle(points[i], points[(i+1) % points.count]), control: points[i])
                    }
                    path.closeSubpath()
                    side.fill(path, with: .color(name.isEmpty ? base : load.color(name)))
                    if !name.isEmpty {
                        side.stroke(path, with: .color(Color(UIColor.secondarySystemGroupedBackground)), lineWidth: 0.8)
                    }
                }
                region("", [P(0,20),P(7,22),P(7,32),P(30,38),P(32,54),P(25,70),P(17,92),P(23,112),P(24,138),P(18,166),P(21,190),P(14,222),P(15,231),P(22,240),P(5,241),P(6,221),P(3,192),P(6,169),P(2,150),P(0,121),P(0,121),P(0,20)])
                region("", [P(20,40),P(33,38),P(37,60),P(41,81),P(48,94),P(50,114),P(56,122),P(53,139),P(46,125),P(44,115),P(35,97),P(31,83),P(23,63)])
                region(back ? "rear delts" : "front delts",[P(17,38),P(26,36),P(30,41),P(29,55),P(23,49)])
                region("side delts",[P(26,36),P(34,39),P(37,48),P(37,59),P(30,54),P(30,43)])
                region(back ? "triceps" : "biceps",[P(26,53),P(36,57),P(41,83),P(32,79),P(27,69)])
                region(back ? "forearm extensors" : "forearm flexors",[P(32,79),P(40,82),P(47,93),P(50,114),P(44,116),P(34,96)])
                region("calves",[P(7,173),P(17,172),P(20,188),P(12,218),P(10,204),P(4,193)])
                if back {
                    region("trapezius",[P(1,28),P(6,28),P(8,34),P(23,39),P(9,53),P(1,72)])
                    region("latissimus",[P(23,43),P(28,57),P(19,80),P(9,92),P(6,71),P(12,54)])
                    region("lower back",[P(1,70),P(6,73),P(11,99),P(1,108)])
                    region("glutes",[P(1,103),P(17,96),P(24,116),P(19,127),P(1,124)])
                    region("hamstrings",[P(2,125),P(21,128),P(23,140),P(15,168),P(8,162)])
                } else {
                    region("chest",[P(1,41),P(18,38),P(27,55),P(15,65),P(1,62)])
                    region("obliques",[P(12,66),P(23,61),P(16,87),P(20,101),P(9,110)])
                    for row in 0..<4 {
                        let y = CGFloat(65 + row * 10)
                        region("abdominals",[P(1,y),P(11,y),P(9,y+9),P(1,y+9)])
                    }
                    region("quadriceps",[P(2,114),P(19,103),P(25,134),P(16,164),P(8,166),P(4,148)])
                }
            }
        }.aspectRatio(112.0 / 244.0, contentMode: .fit)
    }

    private func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
}

@available(iOS 15, *)
struct MuscleMap: View {
    let load: MuscleLoad
    @State private var details = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 30) {
                ForEach([false, true], id: \.self) { back in
                    VStack(spacing: 4) {
                        BodyFigure(load: load, back: back).frame(height: 208)
                        Text(back ? "Back" : "Front").font(.caption).foregroundColor(.secondary)
                    }
                }
            }.accessibilityHidden(true)
            if load.peak > 0 {
                HStack(spacing: 8) {
                    Circle().fill(Color(UIColor.systemGray4)).frame(width: 9, height: 9)
                    Text("0")
                    Capsule()
                        .fill(LinearGradient(colors: [0.0, 0.5, 1.0].map(MuscleLoad.gradientColor),
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(height: 8)
                    Text("\(load.peak.formatted()) \(load.peak == 1 ? "set" : "sets")")
                        .monospacedDigit()
                }
                .font(.caption)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Peak muscle load: \(load.peak.formatted()) sets")
            }
            if load.sets == 0 {
                Text("Complete a working set to see muscle load.").font(.footnote).foregroundColor(.secondary)
            } else {
                DisclosureGroup("Set breakdown", isExpanded: $details) {
                    ForEach(load.values.keys.sorted {
                        let lhs = load.values[$0] ?? 0
                        let rhs = load.values[$1] ?? 0
                        return lhs == rhs ? $0 < $1 : lhs > rhs
                    }, id: \.self) { name in
                        HStack {
                            Circle().fill(load.color(name)).frame(width: 9, height: 9)
                            Text(name.capitalized)
                            Spacer()
                            Text(load.values[name] ?? 0, format: .number).monospacedDigit()
                        }.font(.subheadline).padding(.vertical, 3)
                    }
                    Text("Red marks the highest load on this map. Each working set counts once for primary muscles and half for supporting muscles. Warm-ups are excluded. Generic shoulder and forearm loads are estimated from the exercise name or split evenly when unclear.")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            if load.unmapped > 0 {
                Text("Sets without muscle data: \(load.unmapped)").font(.footnote).foregroundColor(.secondary)
            }
        }.padding(.vertical, 8)
    }


}

@available(iOS 15, *)
struct WorkoutMuscles: View {
    @ObservedObject var workout: Workout
    @EnvironmentObject var store: ExerciseStore
    @State private var expanded = false
    let compact: Bool
    @FetchRequest private var completed: FetchedResults<WorkoutSet>

    init(workout: Workout, compact: Bool = false) {
        self.workout = workout
        self.compact = compact
        let request: NSFetchRequest<WorkoutSet> = WorkoutSet.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(key: "uuid", ascending: true)]
        request.predicate = NSPredicate(format: "workoutExercise.workout == %@ AND isCompleted == YES", workout)
        _completed = FetchRequest(fetchRequest: request)
    }

    var body: some View {
        let load = MuscleLoad(sets: Array(completed), exercises: store.exercises)
        if compact {
            DisclosureGroup(isExpanded: $expanded) {
                MuscleMap(load: load)
            } label: {
                HStack {
                    Label("Muscle load", systemImage: "figure.stand")
                    Spacer()
                    Text("\(load.sets) sets").font(.subheadline).foregroundColor(.secondary)
                }
            }
        } else {
            MuscleMap(load: load)
        }
    }
}
