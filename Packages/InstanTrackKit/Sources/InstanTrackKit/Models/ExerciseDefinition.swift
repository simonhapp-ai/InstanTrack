import Foundation

/// A single exercise, either from the seeded system library or created by the user.
public struct ExerciseDefinition: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    /// Stable English name (identity for seeds, rules and tests).
    public var name: String
    /// German name shown in the app.
    public var displayName: String?
    public var muscleGroup: MuscleGroup
    public var secondaryMuscles: [MuscleGroup]
    public var movementPattern: MovementPattern
    public var equipment: Equipment
    /// Equipment needed at the location (used to filter plans for home or gym).
    public var needs: [AvailableEquipment]?
    public var loadType: LoadType
    public var unitType: ExerciseUnitType
    public var instructions: String
    public var aliases: [String]
    /// Exercises in the same conversion group can be converted into each other.
    public var conversionGroup: String?
    /// Typical total load relative to the reference exercise of its conversion group (1.0).
    public var relativeLoad: Double?
    /// Default weight step in kg for quick actions and progression (per hand for dumbbells).
    public var incrementKg: Double
    /// Upper end of the default rep range; progression adds weight once it is reached.
    public var targetReps: Int
    public var isCompound: Bool
    public var symbol: String
    public var isSystem: Bool

    public init(
        id: UUID,
        name: String,
        muscleGroup: MuscleGroup,
        secondaryMuscles: [MuscleGroup] = [],
        movementPattern: MovementPattern,
        equipment: Equipment,
        loadType: LoadType = .total,
        unitType: ExerciseUnitType = .weightReps,
        instructions: String = "",
        aliases: [String] = [],
        conversionGroup: String? = nil,
        relativeLoad: Double? = nil,
        incrementKg: Double = 2.5,
        targetReps: Int = 10,
        isCompound: Bool = false,
        symbol: String = "dumbbell.fill",
        isSystem: Bool = true
    ) {
        self.id = id
        self.name = name
        self.muscleGroup = muscleGroup
        self.secondaryMuscles = secondaryMuscles
        self.movementPattern = movementPattern
        self.equipment = equipment
        self.loadType = loadType
        self.unitType = unitType
        self.instructions = instructions
        self.aliases = aliases
        self.conversionGroup = conversionGroup
        self.relativeLoad = relativeLoad
        self.incrementKg = incrementKg
        self.targetReps = targetReps
        self.isCompound = isCompound
        self.symbol = symbol
        self.isSystem = isSystem
    }

    /// Name shown to the user.
    public var title: String { displayName ?? name }

    public func isAvailable(with equipment: Set<AvailableEquipment>) -> Bool {
        (needs ?? []).allSatisfy(equipment.contains)
    }

    /// Repetition range used for suggestions, e.g. 8–10 for a target of 10.
    public var repRange: ClosedRange<Int> {
        if unitType == .duration { return max(1, targetReps - 15)...targetReps }
        return max(1, targetReps - 2)...max(1, targetReps)
    }

    public var usesWeight: Bool { unitType == .weightReps || loadType == .bodyweight || loadType == .assistance }

    /// Case-insensitive match against name and aliases.
    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        if name.lowercased().contains(q) || (displayName?.lowercased().contains(q) ?? false) { return true }
        return aliases.contains { $0.lowercased().contains(q) }
    }

    /// Builds a definition for a user-created exercise with sensible defaults.
    public static func custom(
        id: UUID,
        name: String,
        muscleGroup: MuscleGroup,
        equipment: Equipment,
        movementPattern: MovementPattern? = nil,
        conversionGroup: String? = nil
    ) -> ExerciseDefinition {
        let loadType: LoadType = switch equipment {
        case .dumbbell: .perHand
        case .bodyweight: .bodyweight
        default: .total
        }
        let increment: Double = switch equipment {
        case .dumbbell: 2
        case .barbell, .machine, .cable: 2.5
        case .bodyweight, .other: 2.5
        }
        var definition = ExerciseDefinition(
            id: id,
            name: name,
            muscleGroup: muscleGroup,
            movementPattern: movementPattern ?? .other,
            equipment: equipment,
            loadType: loadType,
            unitType: equipment == .bodyweight ? .bodyweightReps : .weightReps,
            conversionGroup: conversionGroup,
            incrementKg: increment,
            targetReps: 10,
            isCompound: false,
            symbol: muscleGroup.symbolName,
            isSystem: false
        )
        definition.needs = switch equipment {
        case .barbell: [.barbell]
        case .dumbbell: [.dumbbells]
        case .machine: [.machines]
        case .cable: [.cables]
        case .bodyweight, .other: []
        }
        return definition
    }
}
