import SwiftUI

/// The tools in the question box: a button with the list, and, for the tool that is on, its name and its level.
/// The widest form that fits is shown.
struct ToolControls: View {
    @ObservedObject var model: AskModel
    /// False on the full screen, where the tools stand on the right.
    let listInMenu: Bool

    var body: some View {
        if let mode = model.toolMode {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { active(mode, named: true); LevelSwitch(mode: mode, onPick: model.setLevel) }
                HStack(spacing: 8) { active(mode, named: false); LevelSwitch(mode: mode, onPick: model.setLevel) }
                HStack(spacing: 8) { active(mode, named: true); levelMenu(mode) }
            }
            .transition(.opacity)
            if mode.tool == .mark, model.camera == nil {
                Button { model.onTakePhoto?() } label: {
                    Image(systemName: "camera").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkSecondary.color)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.92)).help("Take a photo of your work").accessibilityLabel("Take a photo of your work")
                .transition(.opacity)
            }
        } else if listInMenu {
            toolMenu {
                Image(systemName: "square.grid.2x2").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkSecondary.color)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .help("Tools: research, practice questions, simpler words, or your work marked")
            .accessibilityLabel("Tools")
        }
    }

    /// The tool that is on. In a small chat it opens the list; on the full screen a click turns it off.
    @ViewBuilder
    private func active(_ mode: ToolMode, named: Bool) -> some View {
        let label = HStack(spacing: 6) {
            Image(systemName: mode.tool.symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.beingYou.color)
            if named { Text(mode.tool.title).font(.geist(12, .medium)).foregroundStyle(Theme.ink.color).fixedSize() }
        }
        .padding(.horizontal, 9).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.cardFill.color))
        .contentShape(Rectangle())
        Group {
            if listInMenu {
                toolMenu { label }
            } else {
                Button { model.pick(mode.tool) } label: { label }.buttonStyle(PressStyle())
            }
        }
        .help(listInMenu ? "\(mode.tool.title) is on" : "\(mode.tool.title) is on. Click to turn it off.")
        .accessibilityLabel("\(mode.tool.title) is on")
    }

    private func toolMenu(@ViewBuilder label: () -> some View) -> some View {
        Menu {
            ForEach(StudyTool.allCases) { tool in
                Toggle(isOn: Binding(get: { model.toolMode?.tool == tool }, set: { _ in model.pick(tool) })) {
                    Label(tool.title, systemImage: tool.symbol)
                    Text(tool.detail)
                }
            }
        } label: { label() }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    /// The level as a drop-down, where three words side by side don't fit.
    @ViewBuilder
    private func levelMenu(_ mode: ToolMode) -> some View {
        if !mode.tool.levels.isEmpty {
            Menu {
                Picker("Level", selection: Binding(get: { mode.level }, set: { model.setLevel($0) })) {
                    ForEach(Array(mode.tool.levels.enumerated()), id: \.offset) { i, name in Text(name).tag(i) }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 4) {
                    Text(mode.tool.levels[mode.level]).font(.geist(12, .medium))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(Theme.inkSecondary.color)
                .padding(.horizontal, 4).frame(height: 28).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }
    }
}

/// Three levels side by side; the one that is on has a lighter ground.
struct LevelSwitch: View {
    let mode: ToolMode
    let onPick: (Int) -> Void

    var body: some View {
        if !mode.tool.levels.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(mode.tool.levels.enumerated()), id: \.offset) { i, name in
                    let on = i == mode.level
                    Button { onPick(i) } label: {
                        Text(name).font(.geist(11.5, .medium)).fixedSize()
                            .foregroundStyle(on ? Theme.ink.color : Theme.inkSecondary.color)
                            .padding(.horizontal, 8).frame(height: 24)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? Theme.cardSelected.color : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.cardFill.color))
            .accessibilityElement(children: .contain).accessibilityLabel("Level")
        }
    }
}

/// The tools on the right of the full screen, each with what it does.
struct ToolBox: View {
    let active: StudyTool?
    let onPick: (StudyTool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Tools").mLabelStyle().padding(.leading, 10).padding(.bottom, 6)
            ForEach(StudyTool.allCases) { tool in
                ToolRow(tool: tool, on: tool == active) { onPick(tool) }
            }
        }
        .padding(.horizontal, 6).padding(.top, 16).padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.045)))
    }
}

private struct ToolRow: View {
    let tool: StudyTool
    let on: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: tool.symbol).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(on ? Theme.beingYou.color : Theme.inkSecondary.color)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tool.title).font(.geist(13, .medium)).foregroundStyle(Theme.ink.color)
                    Text(tool.detail).font(.geist(11.5)).foregroundStyle(Theme.inkSecondary.color)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(on ? Theme.cardSelected.color : hovering ? Theme.cardHover.color : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { h in withAnimation(Motion.animation(Motion.small)) { hovering = h } }
        .help(on ? "\(tool.title) is on. Click to turn it off." : tool.detail)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
