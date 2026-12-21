import pathlib
p = pathlib.Path('WallpaperSetter/PasscodeThemeEditorView.swift')
s = p.read_text()
if 'showControlPad' in s:
    print('already patched'); raise SystemExit(0)
# restore from original commit via git is done by workflow; here we patch
old1 = "    @State private var showFilters = false\n    @StateObject private var dragState = PasscodeLayerDragState()"
new1 = "    @State private var showFilters = false\n    @State private var showControlPad = false\n    @StateObject private var dragState = PasscodeLayerDragState()"
assert old1 in s, "state decl not found"
s = s.replace(old1, new1)
old2 = "    var body: some View {\n        VStack(alignment: .leading, spacing: 16) {\n            resourcesCard\n            layersCard\n            previewCard\n            actionsCard\n        }\n"
new2 = "    var body: some View {\n        Group {\n            if showControlPad {\n                controlPadScreen\n            } else {\n                VStack(alignment: .leading, spacing: 16) {\n                    resourcesCard\n                    layersCard\n                    previewCard\n                    actionsCard\n                }\n            }\n        }\n"
assert old2 in s, "body not found"
s = s.replace(old2, new2)
old3 = "                    PasscodeControlPadView(editor: editor, live: editor.previewLive, accentColor: accentColor)\n"
new3 = "                    GlassButton(prominent: false) {\n                        editorHaptic()\n                        showControlPad = true\n                    } label: {\n                        Label(L(\"Открыть панель управления\", \"Open control pad\"), systemImage: \"hand.draw.fill\")\n                            .nimeFont(size: 12, weight: .semibold, design: .rounded)\n                            .frame(maxWidth: .infinity, minHeight: 40)\n                    }\n                    .accessibilityIdentifier(\"passcode-editor-open-control-pad\")\n\n"
assert old3 in s, "control pad view not found"
s = s.replace(old3, new3, 1)
old4 = "    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>, identifier: String) -> some View {"
new4 = "    private var controlPadScreen: some View {\n        ScrollView(showsIndicators: false) {\n            VStack(alignment: .leading, spacing: 16) {\n                HStack {\n                    Button {\n                        showControlPad = false\n                    } label: {\n                        Image(systemName: \"chevron.left\")\n                            .font(.system(size: 14, weight: .bold))\n                            .foregroundStyle(.primary)\n                            .frame(width: 34, height: 34)\n                            .contentShape(Circle())\n                    }\n                    .accessibilityLabel(L(\"Назад\", \"Back\"))\n                    .accessibilityIdentifier(\"control-pad-back-button\")\n                    Spacer()\n                }\n                PasscodeControlPadView(editor: editor, live: editor.previewLive, accentColor: accentColor)\n                Spacer(minLength: 8)\n            }\n            .padding(20)\n            .frame(maxWidth: 640, alignment: .leading)\n            .frame(maxWidth: .infinity, alignment: .center)\n        }\n        .nimeTransparentScrollSurface()\n        .background(ThemeBackground(accent: accentColor).ignoresSafeArea())\n    }\n\n    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>, identifier: String) -> some View {"
assert old4 in s, "toggleRow not found"
s = s.replace(old4, new4, 1)
p.write_text(s)
print("patched")
