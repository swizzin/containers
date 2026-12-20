import os
import tempfile
from types import SimpleNamespace

from pyrosimple.error import UserError
from pyrosimple.job.move_path import move
from pyrosimple.scripts.rtcontrol import RtorrentControl
from pyrosimple.torrent.rtorrent import RtorrentItem


def item(default, cwd="/"):
    obj = object.__new__(RtorrentItem)
    obj._engine = SimpleNamespace(
        rpc=SimpleNamespace(
            directory=SimpleNamespace(default=lambda _: default),
            system=SimpleNamespace(cwd=lambda _: cwd),
        )
    )
    obj._fields = {"hash": "testhash"}
    return obj


rt = item("/data/downloads")
for target in (
    "/data/downloads",
    "/data/downloads/",
    "/data/downloads/.",
    "/data/downloads/../downloads",
    "/data",
    "/",
    "//data",
):
    assert rt.is_default_directory_or_parent(target), target
for target in ("/data/downloads/child", "/data/downloads2", "/data/downloads-other"):
    assert not rt.is_default_directory_or_parent(target), target
assert not item("").is_default_directory_or_parent("/data/downloads")
assert rt.is_default_directory_or_parent("~/downloads")
assert item("~/downloads").is_default_directory_or_parent("/data/downloads")

with tempfile.TemporaryDirectory(prefix="move-guard-", dir="/tmp") as tmp:
    default = os.path.join(tmp, "default")
    os.makedirs(default)
    link = os.path.join(tmp, "current")
    os.symlink(default, link)
    linked = item(default)
    assert linked.is_default_directory_or_parent(link)
    assert not linked.is_default_directory_or_parent(os.path.join(link, "child"))

    previous = os.getcwd()
    os.chdir(tmp)
    try:
        relative = item(default, cwd=tmp)
        assert relative.is_default_directory_or_parent("default")
        assert relative.is_default_directory_or_parent(".")
        assert item(".", cwd=default).is_default_directory_or_parent(tmp)
    finally:
        os.chdir(previous)

for rt in (item("/data/downloads"), item("/data/downloads", cwd="/data")):
    try:
        move(rt, "/data/downloads")
    except UserError:
        pass
    else:
        raise AssertionError("PathMover did not refuse the protected destination")


class Fatal(Exception):
    pass


class Script:
    def fatal(self, msg):
        raise Fatal(msg)


try:
    RtorrentControl.move(
        Script(), item("/data/downloads"), "/data/downloads", move_type="move and set"
    )
except Fatal:
    pass
else:
    raise AssertionError("rtcontrol did not refuse the protected destination")

print("move guard ok")
