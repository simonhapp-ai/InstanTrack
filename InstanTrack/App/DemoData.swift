import UIKit
import InstanTrackKit

/// Demo friends (until accounts exist) and the screenshot data set for `-uiPreview`.
enum DemoData {
    static func item(_ id: String, _ amount: Double, origin: CaptureOrigin = .search, estimate: Bool = false) -> LoggedFood? {
        FoodLibrary.food(id: "lib:\(id)").map { LoggedFood(food: $0, amount: amount, amountIsEstimate: estimate, origin: origin) }
    }

    static let breakfast: [(String, Double)] = [("haferflocken", 80), ("banane", 120), ("milch", 250), ("whey", 30)]
    static let lunch: [(String, Double)] = [("reis", 250), ("haehnchen", 180), ("brokkoli", 150), ("olivenoel", 10)]
    static let dinner: [(String, Double)] = [("vollkornbrot", 100), ("gouda", 50), ("skyr", 150), ("heidelbeeren", 70), ("tomate", 120)]

    static func meal(_ parts: [(String, Double)], day: LocalDay, hour: Int, calendar: Calendar, sentTo: [UUID]) -> Meal {
        var components = DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: 15)
        components.calendar = calendar
        let date = calendar.date(from: components) ?? day.date(calendar: calendar)
        return Meal(date: date, slot: DaySlot(date: date, calendar: calendar), items: parts.compactMap { item($0.0, $0.1) }, sentTo: sentTo)
    }

    static func snapshot(_ slot: DaySlot, title: String, emojis: String, kcal: Double, protein: Double, progress: Double) -> CheckInSnapshot {
        CheckInSnapshot(slot: slot, title: title, emojis: emojis, kcal: kcal, protein: protein, carbs: kcal * 0.11, fat: kcal * 0.035,
                        dayProgress: progress)
    }

    static let friendMeals: [DaySlot: CheckInSnapshot] = [
        .morning: snapshot(.morning, title: "Skyr, Heidelbeeren +1", emojis: "🥄🫐🥣", kcal: 420, protein: 32, progress: 0.22),
        .midday: snapshot(.midday, title: "Bowl mit Hähnchen", emojis: "🥗", kcal: 640, protein: 41, progress: 0.55),
        .evening: snapshot(.evening, title: "Lachs, Kartoffeln +1", emojis: "🐟🥔🥦", kcal: 690, protein: 45, progress: 0.94),
    ]

    static func hour(_ slot: DaySlot) -> Int { slot == .morning ? 8 : slot == .midday ? 13 : 19 }

    /// Adds three demo friends. Their side of past days is simulated; the flame still needs *your* check-ins.
    static func addFriends(to data: inout AppData, today: LocalDay, now: Date, calendar: Calendar, historyDays: Int = 0) {
        let specs: [(String, Int, Set<Int>)] = [("Lea Brandt", 0, []), ("Jonas Weber", 3, [3]), ("Mia Koch", 2, [5, 6])]
        for (name, color, missed) in specs {
            let friend = Friend(name: name, colorIndex: color, since: today.adding(days: -historyDays, calendar: calendar), isDemo: true)
            data.friends.append(friend)
            var days: [String: PersonDay] = [:]
            for offset in stride(from: historyDays, through: 1, by: -1) {
                let day = today.adding(days: -offset, calendar: calendar)
                days[day.description] = missed.contains(offset) ? PersonDay(sentSlots: [.morning], goalMet: false)
                                                                 : PersonDay(sentSlots: Set(DaySlot.allCases), goalMet: true)
                guard !missed.contains(offset) else { continue }
                for slot in DaySlot.allCases {
                    // Seen long ago; only yesterday's were saved – the rest vanished when the chat was closed.
                    let date = at(day, hour: hour(slot) + 1, calendar: calendar)
                    data.messages.append(ChatMessage(friendID: friend.id, fromMe: false, date: date,
                                                     kind: .checkIn(friendMeals[slot]!), openedAt: date, saved: offset == 1))
                }
            }
            // Today: the friend already sent the morning check-in.
            days[today.description] = PersonDay(sentSlots: [.morning], goalMet: false)
            data.friendDays[friend.id] = days
            data.messages.append(ChatMessage(friendID: friend.id, fromMe: false, date: min(now, at(today, hour: 8, calendar: calendar)),
                                             kind: .checkIn(friendMeals[.morning]!)))
            data.messages.append(ChatMessage(friendID: friend.id, fromMe: false, date: min(now, at(today, hour: 8, calendar: calendar)).addingTimeInterval(30),
                                             kind: .text(name.hasPrefix("Lea") ? "Guten Morgen! Heute Beine 🦵 – du?" : "Moin 👋")))
        }
    }

    static func at(_ day: LocalDay, hour: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: 10)) ?? day.date(calendar: calendar)
    }

    #if DEBUG
    /// A "plate" for the photo preview: goes through the real recognition.
    static func previewPhoto(_ emoji: String = "🍌") -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 900, height: 900)).image { context in
            UIColor(white: 0.95, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 900, height: 900))
            (emoji as NSString).draw(at: CGPoint(x: 110, y: 90), withAttributes: [.font: UIFont.systemFont(ofSize: 600)])
        }
    }
    #endif

    /// Steps for the screenshots of the flexible goal.
    static func movement(today: LocalDay) -> [String: DayMovement] {
        [today.description: DayMovement(steps: 7_430, workouts: [])]
    }

    /// Screenshot data: two weeks of my meals with check-ins to the demo friends.
    static func preview(now: Date, calendar: Calendar) -> AppData {
        var data = AppData()
        data.onboardingDone = true
        data.permissionsAsked = true
        data.profile = BodyProfile(sex: .female, age: 29, heightCm: 168, weightKg: 64, everyday: .standing, goal: .maintain)
        data.goals = DailyGoals(kcal: 2000, protein: 120, carbs: 220, fat: 66, waterMl: 2250)
        let today = LocalDay(now, calendar: calendar)
        addFriends(to: &data, today: today, now: now, calendar: calendar, historyDays: 14)
        let lea = data.friends[0].id, jonas = data.friends[1].id, mia = data.friends[2].id
        for offset in stride(from: 14, through: 1, by: -1) {
            let day = today.adding(days: -offset, calendar: calendar)
            let recipients = offset == 9 ? [lea] : [lea, jonas, mia]
            for (parts, hour) in [(breakfast, 8), (lunch, 13), (dinner, 19)] {
                let meal = meal(parts, day: day, hour: hour, calendar: calendar, sentTo: recipients)
                data.meals.append(meal)
                for id in recipients {
                    data.messages.append(ChatMessage(friendID: id, fromMe: true, date: meal.date,
                                                     kind: .checkIn(CheckInSnapshot(meal: meal, dayKcal: Double(hour) * 100, goals: data.goals)),
                                                     openedAt: meal.date, saved: offset == 1 && hour == 19))
                }
            }
            data.water[day.description] = [1750, 2250, 2500, 2000][offset % 4]
        }
        let morning = meal(breakfast, day: today, hour: 8, calendar: calendar, sentTo: [lea, jonas])
        data.meals.append(morning)
        for id in [lea, jonas] {
            data.messages.append(ChatMessage(friendID: id, fromMe: true, date: min(now, morning.date),
                                             kind: .checkIn(CheckInSnapshot(meal: morning, dayKcal: morning.nutrients.kcal ?? 0, goals: data.goals))))
        }
        data.water[today.description] = 1250
        data.activities.append(Activity(date: now, kind: .running, minutes: 32, kcal: 290, kcalIsEstimate: true, source: .manual))
        data.activities.append(Activity(date: now, kind: .strength, minutes: 55, kcal: 260, kcalIsEstimate: false, source: .instanTrain))
        data.instanTrainConnected = true
        data.recentFoodIDs = ["lib:haferflocken", "lib:banane", "lib:skyr", "lib:haehnchen", "lib:reis", "lib:cappuccino"]
        return data
    }

    static var previewDraft: [LoggedFood] {
        [item("haferflocken", 60, origin: .photo, estimate: true), item("skyr", 150, origin: .photo, estimate: true),
         item("heidelbeeren", 70, origin: .photo, estimate: true), item("erdnussbutter", 15, origin: .photo, estimate: true)].compactMap { $0 }
    }
}
