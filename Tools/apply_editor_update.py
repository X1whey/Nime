import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/kpa35alztgkpqz7qwocnh/nime-haptic-fix.patch.gz?rlkey=1tfy724o5j21h6lb8u17ivamj&dl=1"
gz_path = pathlib.Path("/tmp/nime_haptic_fix.patch.gz")
patch_path = pathlib.Path("/tmp/nime_haptic_fix.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied haptic fix:", len(patch), "bytes")
