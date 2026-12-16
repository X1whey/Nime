import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/o7j5l3f28zfp58zmvq6qr/nime-swipe-fix.patch.gz?rlkey=9dnfmxln6yy41wz9sb8hkq0bo&dl=1"
gz_path = pathlib.Path("/tmp/nime_swipe_fix.patch.gz")
patch_path = pathlib.Path("/tmp/nime_swipe_fix.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied swipe fix:", len(patch), "bytes")
