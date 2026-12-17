import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/uekxg4p8q0lshs46pzyxt/nime-editor-sheet.patch.gz?rlkey=7vx3mmtcm29iotrwoempoht09&dl=1"
gz_path = pathlib.Path("/tmp/nime_editor_sheet.patch.gz")
patch_path = pathlib.Path("/tmp/nime_editor_sheet.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied editor bottom sheet:", len(patch), "bytes")
