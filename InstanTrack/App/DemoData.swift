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

    static func snapshot(_ slot: DaySlot, title: String, emojis: String, kcal: Double, protein: Double, progress: Double,
                         items: [CheckInSnapshot.Item]) -> CheckInSnapshot {
        CheckInSnapshot(slot: slot, title: title, emojis: emojis, kcal: kcal, protein: protein, carbs: kcal * 0.11, fat: kcal * 0.035,
                        dayProgress: progress, items: items)
    }

    static let friendMeals: [DaySlot: CheckInSnapshot] = [
        .morning: snapshot(.morning, title: "Skyr, Heidelbeeren +1", emojis: "🥄🫐🥣", kcal: 420, protein: 32, progress: 0.22,
                           items: [.init(emoji: "🥣", name: "Skyr", amount: "250 g", kcal: 158), .init(emoji: "🫐", name: "Heidelbeeren", amount: "100 g", kcal: 57),
                                   .init(emoji: "🌾", name: "Haferflocken", amount: "55 g", kcal: 205)]),
        .midday: snapshot(.midday, title: "Bowl mit Hähnchen", emojis: "🥗", kcal: 640, protein: 41, progress: 0.55,
                          items: [.init(emoji: "🥗", name: "Bowl mit Hähnchen", amount: "≈ 420 g", kcal: 640)]),
        .evening: snapshot(.evening, title: "Lachs, Kartoffeln +1", emojis: "🐟🥔🥦", kcal: 690, protein: 45, progress: 0.94,
                           items: [.init(emoji: "🐟", name: "Lachs", amount: "180 g", kcal: 374), .init(emoji: "🥔", name: "Kartoffeln", amount: "300 g", kcal: 231),
                                   .init(emoji: "🥦", name: "Brokkoli", amount: "250 g", kcal: 85)]),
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
        addGroup(to: &data, today: today, now: now, calendar: calendar)
    }

    /// A group with the demo friends: two check-ins and a text wait in it.
    private static func addGroup(to data: inout AppData, today: LocalDay, now: Date, calendar: Calendar) {
        let members = Array(data.friends.filter(\.isDemo).suffix(3))
        guard members.count == 3 else { return }
        let group = ChatGroup(name: "Frühstücks-Crew", members: members, createdAt: at(today, hour: 7, calendar: calendar), isDemo: true)
        data.groups.append(group)
        let start = min(now, at(today, hour: 9, calendar: calendar))
        func add(_ index: Int, _ kind: ChatMessage.Kind, minute: Double) {
            data.messages.append(ChatMessage(friendID: group.id, senderID: members[index].id, fromMe: false,
                                             date: start.addingTimeInterval(minute * 60 - 1200), kind: kind))
        }
        add(0, .checkIn(friendMeals[.morning]!), minute: 0)
        add(2, .text("Sieht gut aus! Ich hatte nur Kaffee ☕️"), minute: 4)
        add(1, .checkIn(snapshot(.morning, title: "Vollkornbrot, Ei +1", emojis: "🍞🥚🥑", kcal: 465, protein: 22, progress: 0.18,
                                 items: [.init(emoji: "🍞", name: "Vollkornbrot", amount: "100 g", kcal: 213), .init(emoji: "🥚", name: "Ei", amount: "120 g", kcal: 164),
                                         .init(emoji: "🥑", name: "Avocado", amount: "≈ 55 g", kcal: 88)])), minute: 9)
        data.groupDays[group.id] = [members[0].id: [today.description: PersonDay(sentSlots: [.morning], goalMet: false)],
                                    members[1].id: [today.description: PersonDay(sentSlots: [.morning], goalMet: false)]]
    }

    #if DEBUG
    /// Screenshots of the chats: everything opened, a photo check-in, my own list, reactions.
    static func openChats(in data: inout AppData, now: Date, calendar: Calendar) {
        guard let group = data.groups.first else { return }
        let photo = PhotoStore.save(previewPhoto("🥗"))
        for index in data.messages.indices where data.messages[index].friendID == group.id || data.messages[index].friendID == data.friends[0].id {
            data.messages[index].openedAt = now
        }
        var lunch = friendMeals[.midday]!
        lunch.photoFile = photo
        lunch.title = "Hähnchen, Reis +2"
        lunch.items = [.init(emoji: "🍗", name: "Hähnchen", amount: "≈ 150 g", kcal: 165), .init(emoji: "🍚", name: "Reis", amount: "≈ 200 g", kcal: 260),
                       .init(emoji: "🥬", name: "Salat", amount: "≈ 80 g", kcal: 12), .init(emoji: "🥜", name: "Erdnusssoße", amount: "≈ 35 g", kcal: nil)]
        let mine = CheckInSnapshot(meal: meal(DemoData.lunch, day: LocalDay(now, calendar: calendar), hour: 13, calendar: calendar, sentTo: []),
                                   dayKcal: 1240, goals: data.goals)
        for chat in [group.id, data.friends[0].id] {
            let isGroup = chat == group.id
            data.messages.append(ChatMessage(friendID: chat, fromMe: true, date: now.addingTimeInterval(-300), kind: .checkIn(mine),
                                             reactions: isGroup ? [.init(personID: group.members[0].id, emoji: "🔥"), .init(personID: group.members[2].id, emoji: "🔥"),
                                                                   .init(personID: group.members[1].id, emoji: "😋")]
                                                                : [.init(personID: chat, emoji: "💪")]))
            data.messages.append(ChatMessage(friendID: chat, senderID: isGroup ? group.members[0].id : nil, fromMe: false,
                                             date: now.addingTimeInterval(-120), kind: .checkIn(lunch), openedAt: now,
                                             reactions: isGroup ? [.init(personID: nil, emoji: "❤️")] : []))
            data.messages.append(ChatMessage(friendID: chat, senderID: isGroup ? group.members[1].id : nil, fromMe: false,
                                             date: now.addingTimeInterval(-60), kind: .reacted(emoji: "👏", slot: .evening)))
        }
    }
    #endif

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
