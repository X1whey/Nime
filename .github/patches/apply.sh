git apply .github/patches/hotd0g-changes.patch
git -c user.name=a -c user.email=a@b commit -am x || :
git push origin HEAD:arena/6ddd5f1a-nime
