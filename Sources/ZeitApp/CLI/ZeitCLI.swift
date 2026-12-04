import ArgumentParser
import Foundation

/// Root CLI command for Zeit
struct ZeitCLI: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "zeit",
        abstract: "macOS activity tracker",
        version: "0.2.0",
        subcommands: subcommands
    )

    private static var subcommands: [ParsableCommand.Type] {
        var commands: [ParsableCommand.Type] = [
            TrackCommand.self,
            ViewCommand.self,
            StatsCommand.self,
            DBCommand.self,
            ServiceCommand.self,
            ScheduleCommand.self,
            SetWorkHoursCommand.self,
            ListActivityTypesCommand.self,
            SetActivityTypesCommand.self,
            DoctorCommand.self,
            PermissionCheckCommand.self,
            VersionCommand.self,
        ]
        #if DEBUG
        commands.append(SamplesCommand.self)
        #endif
        return commands
    }
}

// MARK: - Version Command

struct VersionCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "version",
        abstract: "Show version information"
    )

    func run() throws {
        print("zeit version 0.2.0 (Swift)")
    }
}
