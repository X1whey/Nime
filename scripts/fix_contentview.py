import pathlib
p = pathlib.Path('WallpaperSetter/ContentView.swift')
s = p.read_text()
# 1. remove onChange from body
old1 = '''.onAppear {
model.refreshBackupAvailability()
model.autoConnectHotd0g()
}
.onChange(of: helpNavigator.info) { info in
    guard let info else { return }
    helpInfo = info
    openTool(.help)
    helpNavigator.info = nil
}
.onChange(of: settingsSection) { _ in'''
new1 = '''.onAppear {
model.refreshBackupAvailability()
model.autoConnectHotd0g()
}
.onChange(of: settingsSection) { _ in'''
assert old1 in s, "body onChange not found"
s = s.replace(old1, new1, 1)
# 2. add onChange to header
old2 = '''var header: some View {
GlassNavigation(
isBusy: model.busy,
isReady: model.engineConnected,
tint: accentColor,
onBack: (selectedTab == .tools && activeTool != nil) ? { closeTool() } : nil
)
}'''
new2 = '''var header: some View {
GlassNavigation(
isBusy: model.busy,
isReady: model.engineConnected,
tint: accentColor,
onBack: (selectedTab == .tools && activeTool != nil) ? { closeTool() } : nil
)
.onChange(of: helpNavigator.info) { info in
    guard let info else { return }
    helpInfo = info
    openTool(.help)
    helpNavigator.info = nil
}
}'''
assert old2 in s, "header not found"
s = s.replace(old2, new2, 1)
p.write_text(s)
print("patched")
