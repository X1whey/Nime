import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/b18rs2oa8f5og92aog707/nime-tools-history2.patch.gz?rlkey=d47cl3w983e7ccjcd33qhhknn&dl=1"
gz_path = pathlib.Path("/tmp/nime_tools_history2.patch.gz")
patch_path = pathlib.Path("/tmp/nime_tools_history2.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied tools history2:", len(patch), "bytes")
