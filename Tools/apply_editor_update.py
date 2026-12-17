import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/btkfvureim6cn0e64dooq/nime-editor-all-fixes.patch.gz?rlkey=4vpkcwjpi3ecb41flkes9t1l2&dl=1"
gz_path = pathlib.Path("/tmp/nime_editor_all_fixes.patch.gz")
patch_path = pathlib.Path("/tmp/nime_editor_all_fixes.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied all fixes update:", len(patch), "bytes")
