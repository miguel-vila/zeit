import Foundation

/// Activity categories detected by the tracker.
///
/// This is a string-wrapper struct (not an enum) so it can represent
/// user-defined activity types. It encodes/decodes as a plain JSON string,
/// maintaining backward compatibility with existing data in the database.
struct Activity: Codable, Equatable, Sendable, Hashable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    // MARK: - Codable (plain string encoding for backward compat)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        rawValue = try container.decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    // MARK: - Static constants for built-in types

    // Personal activities
    static let personalBrowsing = Activity(rawValue: "personal_browsing")
    static let socialMedia = Activity(rawValue: "social_media")
    static let youtubeEntertainment = Activity(rawValue: "youtube_entertainment")
    static let personalEmail = Activity(rawValue: "personal_email")
    static let personalAiUse = Activity(rawValue: "personal_ai_use")
    static let personalFinances = Activity(rawValue: "personal_finances")
    static let professionalDevelopment = Activity(rawValue: "professional_development")
    static let onlineShopping = Activity(rawValue: "online_shopping")
    static let personalCalendar = Activity(rawValue: "personal_calendar")
    static let entertainment = Activity(rawValue: "entertainment")

    // Work activities
    static let slack = Activity(rawValue: "slack")
    static let workEmail = Activity(rawValue: "work_email")
    static let zoomMeeting = Activity(rawValue: "zoom_meeting")
    static let workCoding = Activity(rawValue: "work_coding")
    static let workBrowsing = Activity(rawValue: "work_browsing")
    static let workCalendar = Activity(rawValue: "work_calendar")

    /// Human-readable display name (fallback: title-case the rawValue)
    var displayName: String {
        rawValue
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }
}

/// What a tracking tick found.
///
/// A tick either captured the screen and classified what was on it, or found
/// the machine idle and never captured at all. Those are different kinds of
/// fact — a judgement about a screenshot, and a reading of the HID idle timer
/// — so an entry carries one or the other. Idle was once an `Activity` like
/// any other, which let a classification claim to be idle with no reading
/// behind it, and left every consumer to filter idle out by name.
enum TickObservation: Equatable, Sendable {
    /// A screenshot was captured and classified.
    case classified(Activity, reasoning: String?, description: String?)

    /// No screenshot was taken: input had been idle this long when the tick ran.
    ///
    /// `seconds` is absent on entries written before a reading was stored as a
    /// number, where it survived only inside a prose description that nothing
    /// ever read.
    case idle(seconds: Int?)

    /// The name an idle observation is stored and listed under.
    ///
    /// The only place `idle` is still a name rather than a case: the stored
    /// form and the displayed form cannot drift apart, and `ActivityType`
    /// keeps reserving it so no user type can answer to it.
    static let idleLabel = "idle"
}

extension TickObservation {
    /// The activity classified here, or `nil` when the tick found the machine
    /// idle.
    ///
    /// Counting and grouping read this, so an idle tick drops out of a
    /// `compactMap` instead of having to be filtered out by name.
    var activity: Activity? {
        switch self {
        case .classified(let activity, _, _): activity
        case .idle: nil
        }
    }

    var isIdle: Bool {
        switch self {
        case .classified: false
        case .idle: true
        }
    }

    /// The short name this observation is listed under.
    var label: String { activity?.rawValue ?? Self.idleLabel }
}

/// A single tracking tick's result, at the moment it was observed.
struct ActivityEntry: Equatable, Sendable {
    let timestamp: String  // ISO format
    let observation: TickObservation

    /// Which machine produced this entry: `device.name` as it was at capture.
    ///
    /// Optional, and `nil` on every entry written before the field existed:
    /// entries live as a JSON array, so an absent key decodes as `nil` and no
    /// migration is needed. It is recorded so a later export and import of two
    /// machines can still be split apart — nothing reads it across machines.
    let device: String?

    init(timestamp: String, observation: TickObservation, device: String? = nil) {
        self.timestamp = timestamp
        self.observation = observation
        self.device = device
    }

    /// A classified entry, which is every entry a capture produces.
    init(
        timestamp: String,
        activity: Activity,
        reasoning: String? = nil,
        description: String? = nil,
        device: String? = nil
    ) {
        self.init(
            timestamp: timestamp,
            observation: .classified(activity, reasoning: reasoning, description: description),
            device: device
        )
    }

    /// Parse the timestamp as a Date
    var date: Date? {
        ISO8601DateFormatter().date(from: timestamp)
    }
}

// MARK: - Reading an entry

/// What the entry says, without unwrapping `observation` at every call site.
/// The observation stays the single source of truth; these only read it.
extension ActivityEntry {
    var activity: Activity? { observation.activity }
    var isIdle: Bool { observation.isIdle }

    var reasoning: String? {
        switch observation {
        case .classified(_, let reasoning, _): reasoning
        case .idle: nil
        }
    }

    var description: String? {
        switch observation {
        case .classified(_, _, let description): description
        case .idle: nil
        }
    }
}

// MARK: - Codable

extension TickObservation: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, activity, reasoning, description, seconds
    }

    private enum Kind: String, Codable {
        case classified, idle
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        switch try container.decode(Kind.self, forKey: .kind) {
        case .classified:
            self = .classified(
                try container.decode(Activity.self, forKey: .activity),
                reasoning: try container.decodeIfPresent(String.self, forKey: .reasoning),
                description: try container.decodeIfPresent(String.self, forKey: .description)
            )
        case .idle:
            self = .idle(seconds: try container.decodeIfPresent(Int.self, forKey: .seconds))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case .classified(let activity, let reasoning, let description):
            try container.encode(Kind.classified, forKey: .kind)
            try container.encode(activity, forKey: .activity)
            try container.encodeIfPresent(reasoning, forKey: .reasoning)
            try container.encodeIfPresent(description, forKey: .description)
        case .idle(let seconds):
            try container.encode(Kind.idle, forKey: .kind)
            try container.encodeIfPresent(seconds, forKey: .seconds)
        }
    }
}

extension ActivityEntry: Codable {
    private enum CodingKeys: String, CodingKey {
        case timestamp, device, observation
        /// Written by versions that stored the classification inline. Read
        /// only: `encode(to:)` never produces them, so a day rewritten by an
        /// append leaves the old shape behind.
        case activity, reasoning, description
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        timestamp = try container.decode(String.self, forKey: .timestamp)
        device = try container.decodeIfPresent(String.self, forKey: .device)

        if let observation = try container.decodeIfPresent(
            TickObservation.self, forKey: .observation
        ) {
            self.observation = observation
            return
        }

        let activity = try container.decode(Activity.self, forKey: .activity)
        if activity.rawValue == TickObservation.idleLabel {
            // The reading itself is not recovered: it was only ever a phrase in
            // the description, and nothing read it.
            observation = .idle(seconds: nil)
        } else {
            observation = .classified(
                activity,
                reasoning: try container.decodeIfPresent(String.self, forKey: .reasoning),
                description: try container.decodeIfPresent(String.self, forKey: .description)
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encodeIfPresent(device, forKey: .device)
        try container.encode(observation, forKey: .observation)
    }
}

/// All activities for a single day
struct DayRecord: Equatable, Sendable {
    let date: String  // YYYY-MM-DD
    let activities: [ActivityEntry]

    /// Total number of entries, idle ticks included.
    var count: Int { activities.count }

    /// The entries that carry a classification.
    var classified: [ActivityEntry] { activities.filter { !$0.isIdle } }
}

/// User objectives for a specific day
struct DayObjectives: Equatable, Sendable {
    let date: String
    let mainObjective: String
    let secondaryObjectives: [String]
    let createdAt: String
    let updatedAt: String
}
