import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/8k3r5mmyn1py6dtjfel20/nime-engine-auto.patch.gz?rlkey=sbcea70pc0vq3dc0izhsog2gq&dl=1"
gz_path = pathlib.Path("/tmp/nime_engine_auto.patch.gz")
patch_path = pathlib.Path("/tmp/nime_engine_auto.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied engine auto-connect:", len(patch), "bytes")
