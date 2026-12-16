import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/ymxz3dwoi24xdqqabv3dw/nime-tools-history.patch.gz?rlkey=8ibykmqhw7nqpmjyd8b5uku9i&dl=1"
gz_path = pathlib.Path("/tmp/nime_tools_history.patch.gz")
patch_path = pathlib.Path("/tmp/nime_tools_history.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied tools history:", len(patch), "bytes")
