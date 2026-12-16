import base64, gzip, subprocess, sys
PAYLOAD = "H4sIAJmBImsC/51T227TQBB9z1eMIrXKxXYSCEVqCApQFSpVlaiF+ojW9thZdb1r7Y6dWoh/Z9bOBWh5wQ/r9c7M2TNnjjOZ5xCGhSQQsy+Gsnmxf8VbWUYlJC+dDqTO8AkuFpin+esoWlxgukwFLObzi+VyEIbhy2iD6XT6D8TNBsLF8tWb4C1Mu/diCXzmSJBMoTEyg3tUKBxey+yzFZpGd/GVTEkaLWwLE4uuVjSGH4NDUa2dLDRmoIwu+uUenVEN3miT4cf2QahHRonJSo5NKkHbAE7fE1NTTKLAvw+vkIRU3VX+kTmMDqljOFbBGrRUqz9yDpUnlENW6LNmM7jDBi2QrR0BbRHcDrGCUlSXkBhDjqyoukAmSISNUXWJYDkCSQuJrQkhNzZFEDqDHTc4mO6RH75eS4WOsSWvyosEubSOLqFkKh4PpAOLvE1UBwNeEge7rXEIqdGEmtwRUFhmgVpiFoAzHSkStkAC6fX1YKLhFju0naQtN820WqisaWTGbfImwagH5M7qlLrZQSYtpl5FWvVBL1/HeOQZRTk3EreOsLzHigfPtIQ3QgDnp9IxrNcwh/Pz3+AiR9+ZnB9dh+uf29FmeGtSoWIyluc2y2WvnOdS4LpXqmtpfaZU3YmyPtsMAxg9t9j42WVBVzBenW60SLXVz2ntU34eFb4WSiUiffzv2cMeyJuq5QmWldEsFtTOmznzl0Z90l38wVrRvjs5/T1MfIFjh3ai++XTAcGteuDhbBgMKysbQci7RlheS5PwgIZBFB3BD6BCp1v2VW/6l/7QPoF/UM6Zr7jy2w3brmCz7CPZUxcZ/AKNTDX6ugQAAA=="
data = gzip.decompress(base64.b64decode(PAYLOAD))
open('/tmp/c5.patch','wb').write(data)
if subprocess.run(['git','apply','--reverse','--check','/tmp/c5.patch']).returncode == 0:
    print('already'); sys.exit(0)
sys.exit(subprocess.run(['git','apply','/tmp/c5.patch']).returncode)
