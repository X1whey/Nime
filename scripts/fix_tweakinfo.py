import pathlib
p = pathlib.Path('WallpaperSetter/Tweaks/TweakSupport.swift')
s = p.read_text()
old = 'struct TweakInfo: Identifiable {'
new = 'struct TweakInfo: Identifiable, Equatable {'
assert old in s, "TweakInfo decl not found"
s = s.replace(old, new, 1)
p.write_text(s)
print("patched")
