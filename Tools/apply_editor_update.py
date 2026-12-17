import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
url = "https://www.dropbox.com/scl/fi/8r2lw08id57zerwwl9cqh/nime-editor-preview-swiss.patch.gz?rlkey=e9l6c51goafp5xwl0ei2kxiwm&dl=1"
gz_path = pathlib.Path("/tmp/nime_editor_preview_swiss.patch.gz")
patch_path = pathlib.Path("/tmp/nime_editor_preview_swiss.patch")
subprocess.run(["curl", "-L", "--fail", "-sS", "-A", "Mozilla/5.0", "-o", str(gz_path), url], check=True)
patch = gzip.decompress(gz_path.read_bytes())
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied swiss preview update:", len(patch), "bytes")
