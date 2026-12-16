import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/9b3u6m7yq3vkzmsxp7dp8/nime-editor-v2.patch-1.gz?rlkey=zaq64kirqp0cixtjcbnkr3e2d&dl=1"
gz_path = pathlib.Path("/tmp/nime_editor_v2.patch.gz")
patch_path = pathlib.Path("/tmp/nime_editor_update.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied editor update v2:", len(patch), "bytes")
