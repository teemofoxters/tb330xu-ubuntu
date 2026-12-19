#!/usr/bin/env python3
"""
GKI-compatible bubblewrap wrapper for Flatpak / Flathub on Lenovo Tab M11
(Android 15 GKI 6.6 kernel has CONFIG_SYSVIPC=n, CONFIG_PID_NS=n, CONFIG_USER_NS=n).

Install:
    sudo mv /usr/bin/bwrap /usr/bin/bwrap.real
    sudo chmod 4755 /usr/bin/bwrap.real
    sudo cp bwrap-gki-wrapper.py /usr/bin/bwrap
    sudo chmod 755 /usr/bin/bwrap
"""
import os, sys

DROP_0 = {
    "--unshare-ipc",
    "--unshare-pid",
    "--unshare-user",
    "--unshare-user-try",
    "--disable-userns",
    "--as-pid-1",
    "--new-session",
}
DROP_1 = {"--uid", "--gid", "--userns", "--userns2", "--userns-block-fd"}


def filt(args):
    has_share_net = "--share-net" in args
    out = []
    i = 0
    while i < len(args):
        a = args[i]
        if a in DROP_0:
            i += 1
        elif a in DROP_1:
            i += 2
        elif a == "--unshare-all":
            out.extend(["--unshare-uts", "--unshare-cgroup"])
            if not has_share_net:
                out.append("--unshare-net")
            i += 1
        else:
            out.append(a)
            i += 1
    return out


raw = sys.argv[1:]
new_argv = ["/usr/bin/bwrap.real"]
keep_fds = []
i = 0
while i < len(raw):
    if raw[i] == "--args" and i + 1 < len(raw):
        fd = int(raw[i + 1])
        data = b""
        while True:
            chunk = os.read(fd, 65536)
            if not chunk:
                break
            data += chunk
        os.close(fd)
        parts = [
            p.decode("utf-8", "surrogateescape")
            for p in (data[:-1] if data.endswith(b"\x00") else data).split(b"\x00")
        ]
        fparts = filt(parts)
        mfd = os.memfd_create("bwrap-args", 0)
        os.write(
            mfd,
            b"\x00".join(p.encode("utf-8", "surrogateescape") for p in fparts) + b"\x00",
        )
        os.lseek(mfd, 0, os.SEEK_SET)
        os.set_inheritable(mfd, True)
        keep_fds.append(mfd)
        new_argv.extend(["--args", str(mfd)])
        i += 2
    else:
        new_argv.append(raw[i])
        i += 1

new_argv = [new_argv[0]] + filt(new_argv[1:])
os.execv("/usr/bin/bwrap.real", new_argv)
