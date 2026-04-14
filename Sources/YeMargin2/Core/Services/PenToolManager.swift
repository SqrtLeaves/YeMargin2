import SwiftUI

@MainActor
class PenToolManager: ObservableObject {
    @AppStorage("penToolsData") private var penToolsData: Data = Data()
    @Published var tools: [PenTool] = []
    @Published var selectedToolID: UUID?
    @AppStorage("eraserMode") var eraserMode: EraserMode = .object

    static let shared = PenToolManager()

    init() {
        load()
        if tools.isEmpty {
            tools = [
                PenTool(id: UUID(), name: "黑笔", style: .pen, colorHex: "000000", width: 2),
                PenTool(id: UUID(), name: "红笔", style: .pen, colorHex: "FF3B30", width: 2),
                PenTool(id: UUID(), name: "蓝笔", style: .pen, colorHex: "007AFF", width: 2),
                PenTool(id: UUID(), name: "荧光笔", style: .marker, colorHex: "FFCC00", width: 8),
            ]
            selectedToolID = tools.first?.id
            save()
        }
    }

    var selectedTool: PenTool? {
        tools.first { $0.id == selectedToolID }
    }

    func addTool(_ tool: PenTool) {
        tools.append(tool)
        selectedToolID = tool.id
        save()
    }

    func removeTool(id: UUID) {
        tools.removeAll { $0.id == id }
        if selectedToolID == id {
            selectedToolID = tools.first?.id
        }
        save()
    }

    func updateTool(_ tool: PenTool) {
        if let index = tools.firstIndex(where: { $0.id == tool.id }) {
            tools[index] = tool
            save()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tools) {
            penToolsData = data
        }
    }

    private func load() {
        guard !penToolsData.isEmpty else { return }
        if let decoded = try? JSONDecoder().decode([PenTool].self, from: penToolsData) {
            tools = decoded
        }
    }
}
