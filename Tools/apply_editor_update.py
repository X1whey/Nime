import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/r084cedkvokrsdaauopio/nime-editor-fixes.patch.gz?rlkey=sujd27jmc0whpe967r9me88h8&dl=1"
gz_path = pathlib.Path("/tmp/nime_editor_fixes.patch.gz")
patch_path = pathlib.Path("/tmp/nime_editor_fixes.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied editor fixes:", len(patch), "bytes")
