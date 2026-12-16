import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/a7dhmietsz2mj8p1nixv5/nime-editor-v2.patch.gz?rlkey=hubz2nmkyqxj2zeu1f4ijs6hk&dl=1"
gz_path = pathlib.Path("/tmp/nime_editor_v2.patch.gz")
patch_path = pathlib.Path("/tmp/nime_editor_update.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied editor update v2:", len(patch), "bytes")
