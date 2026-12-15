import CoreGraphics
import Foundation
import Testing
@testable import GLIDECore

@Suite("GLIDE Core Tests")
struct GLIDETests {
    @Test("CoordinateMapper clamps and maps normalized coordinates to display bounds")
    func coordinateMapperClampsAndMapsToDisplayBounds() {
        let bounds = CGRect(x: 100, y: 50, width: 1920, height: 1080)

        let center = CoordinateMapper.toCGPoint(normX: 500, normY: 500, displayBounds: bounds)
        #expect(abs(center.x - 1060) < 0.01)
        #expect(abs(center.y - 590) < 0.01)

        let clampedLow = CoordinateMapper.toCGPoint(normX: -50, normY: -10, displayBounds: bounds)
        #expect(abs(clampedLow.x - 100) < 0.01)
        #expect(abs(clampedLow.y - 50) < 0.01)

        let clampedHigh = CoordinateMapper.toCGPoint(normX: 1500, normY: 2000, displayBounds: bounds)
        #expect(abs(clampedHigh.x - 2020) < 0.01)
        #expect(abs(clampedHigh.y - 1130) < 0.01)
    }

    @Test("ToolSchema parses GUI, file, shell, calendar, and mail actions accurately")
    func toolSchemaParsesActions() throws {
        let clickAction = ToolSchema.parseAction(
            name: "click",
            args: ["x": 250, "y": 400, "button": "right", "count": 2]
        )
        #expect(clickAction == .click(x: 250, y: 400, button: .right, count: 2))
        #expect(clickAction?.isMutatingInput == true)

        let writeAction = ToolSchema.parseAction(
            name: "write_file",
            args: ["path": "/tmp/test.py", "content": "print('hi')", "append": false]
        )
        #expect(writeAction == .writeFile(path: "/tmp/test.py", content: "print('hi')", append: false))
        #expect(writeAction?.isMutatingInput == true)

        let shellAction = ToolSchema.parseAction(
            name: "run_shell_command",
            args: ["command": "python3 --version"]
        )
        #expect(shellAction == .runShell(command: "python3 --version", workingDirectory: nil))
        #expect(shellAction?.requiresConfirmation == true)

        let calAction = ToolSchema.parseAction(
            name: "list_calendar_events",
            args: ["daysAhead": 5]
        )
        #expect(calAction == .listCalendarEvents(daysAhead: 5))
        #expect(calAction?.isMutatingInput == false)

        let mailAction = ToolSchema.parseAction(
            name: "check_mail",
            args: ["limit": 5, "unreadOnly": true]
        )
        #expect(mailAction == .checkMail(limit: 5, unreadOnly: true))
        #expect(mailAction?.isMutatingInput == false)
    }

    @Test("Guide mode keeps read-only tools while restricting mutating tools")
    func toolSchemaModeDeclarationsRestrictPilotToolsInGuideMode() {
        let guideNames = Set(ToolSchema.geminiFunctionDeclarations(mode: .guide).compactMap { $0["name"] as? String })
        #expect(guideNames.contains("annotate_screen"))
        #expect(guideNames.contains("read_file"))
        #expect(guideNames.contains("list_calendar_events"))
        #expect(guideNames.contains("check_mail"))
        #expect(!guideNames.contains("write_file"))
        #expect(!guideNames.contains("run_shell_command"))
        #expect(!guideNames.contains("click"))

        let pilotNames = Set(ToolSchema.geminiFunctionDeclarations(mode: .pilot, allowShell: true).compactMap { $0["name"] as? String })
        #expect(pilotNames.contains("write_file"))
        #expect(pilotNames.contains("run_shell_command"))
        #expect(pilotNames.contains("create_calendar_event"))
        #expect(pilotNames.contains("send_mail"))
        #expect(pilotNames.contains("click"))

        let noShellPilotNames = Set(ToolSchema.geminiFunctionDeclarations(mode: .pilot, allowShell: false).compactMap { $0["name"] as? String })
        #expect(!noShellPilotNames.contains("run_shell_command"))
    }

    @Test("SystemTools writes, reads, and lists temporary files cleanly")
    func systemToolsFileOperations() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("GLIDETest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let filePath = tempDir.appendingPathComponent("hello.txt").path
        let writeMsg = SystemTools.writeFile(path: filePath, content: "line1\nline2", append: false)
        #expect(writeMsg.contains("Wrote 11 characters"))

        let readOut = SystemTools.readFile(path: filePath, maxLines: 50)
        #expect(readOut.contains("1: line1"))
        #expect(readOut.contains("2: line2"))

        let listOut = SystemTools.listDirectory(path: tempDir.path)
        #expect(listOut.contains("[FILE] hello.txt"))
    }

    @Test("OpenAI and Claude tool schemas lowercase JSON schema types")
    func openAIAndClaudeSchemasLowercaseTypes() {
        let openAITools = ToolSchema.openAITools(mode: .guide)
        #expect(!openAITools.isEmpty)
        let firstFn = openAITools.first?["function"] as? [String: Any]
        let params = firstFn?["parameters"] as? [String: Any]
        #expect(params?["type"] as? String == "object")

        let claudeTools = ToolSchema.claudeTools(mode: .pilot)
        #expect(!claudeTools.isEmpty)
        let claudeParams = claudeTools.first?["input_schema"] as? [String: Any]
        #expect(claudeParams?["type"] as? String == "object")
    }
}
