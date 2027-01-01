---
description: Throwaway and exploratory work goes under /tmp, never into the repo or home directory.
alwaysApply: true
---

# Throwaway work goes to /tmp

- Any exploratory, experimental, scratch, or throwaway work that is not part of the deliverable MUST be created under /tmp (e.g. a per-task temp dir), never inside the repository or home directory.
- If the work must be kept, move it into the workspace; /tmp is ephemeral.

# Headless displays

- NEVER run `Xvfb -displayfd`, `Xvfb :0`, or anything that lets Xvfb choose its display: it deletes the live desktop's `/tmp/.X11-unix/X0` socket and every Steam game stops launching. Use a fixed high display, `Xvfb :99`, and check that `/tmp/.X99-lock` does not already exist.
- After any Xvfb run, verify that `/tmp/.X11-unix/X0` still exists. If it is missing, restore it with `ln /tmp/.X11-unix/X0_ /tmp/.X11-unix/X0`.
