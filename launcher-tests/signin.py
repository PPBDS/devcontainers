"""Run a sign-in command in a terminal, the way a student does, and print
what it showed. Presses Enter at a (Y/n) question; stops at GitHub's
one-time code, at any other question, or after 45 seconds.

    python3 signin.py 'gh auth login ...'
"""
import os, pty, re, select, signal, sys, time

pid, fd = pty.fork()
if pid == 0:
    os.execvp("bash", ["bash", "-c", sys.argv[1]])

def plain(raw):
    raw = re.sub(rb"\x1b\][^\x07\x1b]*(\x07|\x1b\\)", b"", raw)
    raw = re.sub(rb"\x1b\[[0-9;?]*[A-Za-z]|\x1b[78]", b"", raw)
    return raw.replace(b"\r", b"").decode(errors="replace")

seen, answered, deadline = b"", False, time.time() + 45
try:
    while time.time() < deadline:
        ready, _, _ = select.select([fd], [], [], 1)
        if ready:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                break
            if not chunk:
                break
            seen += chunk
            # gh asks the terminal where the cursor is and waits for the
            # answer.
            if b"\x1b[6n" in chunk:
                os.write(fd, b"\x1b[1;1R")
        text = plain(seen)
        if "one-time code" in text or "[Use arrows" in text:
            break
        if not answered and "(Y/n)" in text:
            time.sleep(1)
            os.write(fd, b"\r")
            answered = True
finally:
    try:
        os.killpg(pid, signal.SIGKILL)
    except ProcessLookupError:
        pass

print(re.sub(r"[A-Z0-9]{4}-[A-Z0-9]{4}", "XXXX-XXXX", plain(seen)))
