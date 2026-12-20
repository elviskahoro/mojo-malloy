"""malloy-mojo-service: one long-lived host, JSON lines on stdin -> replies on stdout.

Usage: malloy-mojo-service [path-to-malloy-host]  (default: ./malloy-host next to cwd/build)
Each request line is the host protocol (see host/src/host.ts). The host is
started once and restarted if it exits.
"""

from std.sys import argv

from malloy import Runtime, VERSION


def main() raises:
    var args = argv()
    var path = String("build/malloy-host")
    if len(args) > 1:
        path = String(args[1])
    var rt = Runtime(path)
    while True:
        var line: String
        try:
            line = input()
        except:
            break  # EOF
        if line.byte_length() == 0:
            continue
        print(rt.forward(line))
    rt.close()
