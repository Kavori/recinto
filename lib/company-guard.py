#!/usr/bin/env python3
"""company-isolation PreToolUse guard (fail closed).

Blocks file and shell access to company folders unless the session was started through
the company wrapper for that same company.

* A session whose working folder is inside company X is allowed only if its environment
  says X (COMPANY_ISOLATION_ID or CLAUDE_COMPANY_SETTINGS) AND the Claude process was
  started with `--settings <X's settings file>` (checked on the parent process command
  line, so a plain `claude` in a terminal where direnv ran is still blocked).
* Any tool call whose target is inside company Y is blocked unless the session is a
  wrapped session for Y. This also covers ~/.claude/projects/<encoded company path>.
* Outside company folders, everything else is allowed (plain claude keeps working).

Map file: ~/.claude/company-map.json (or $COMPANY_ISOLATION_MAP):
  {"companies": {"<id>": {"roots": ["/abs/path", ...], "settings": "/abs/settings.json"}}}
Any error -> deny, and the hook is installed with onFailure: "block".
"""
import json, os, re, subprocess, sys

HOME = os.path.realpath(os.path.expanduser("~"))   # targets are compared as real paths
PROJECTS = os.path.join(HOME, ".claude", "projects")


def out(decision, reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
          "permissionDecision": decision, "permissionDecisionReason": reason}}))
    sys.exit(0)


def norm(p, cwd):
    p = os.path.expandvars(os.path.expanduser(p))
    if not os.path.isabs(p):
        p = os.path.join(cwd, p)
    p = os.path.normpath(p)
    try:
        return os.path.realpath(p)
    except OSError:
        return p


def under(p, root):
    return p == root or p.startswith(root.rstrip("/") + "/")


def main():
    raw = sys.stdin.read()
    inp = json.loads(raw)
    mp = os.environ.get("COMPANY_ISOLATION_MAP", os.path.join(HOME, ".claude", "company-map.json"))
    with open(mp) as f:
        comp = json.load(f)["companies"]
    cwd = norm(inp.get("cwd") or os.getcwd(), "/")
    roots = []                                   # (root, company), real paths
    for co, c in comp.items():
        for r in c["roots"]:
            roots.append((norm(r, "/"), co))
            roots.append((os.path.normpath(os.path.expanduser(r)), co))
    roots = sorted(set(roots), key=lambda x: -len(x[0]))
    enc = sorted({(re.sub(r"[^A-Za-z0-9]", "-", r), co) for r, co in roots}, key=lambda x: -len(x[0]))

    def company_of(p):
        if under(p, PROJECTS):                   # transcripts and memory of a project
            rest = p[len(PROJECTS) + 1:].split("/", 1)[0]
            for e, co in enc:
                if rest == e or rest.startswith(e + "-"):
                    return co
            return None
        for r, co in roots:
            if under(p, r):
                return co
        return None

    def companies_below(p):
        # companies whose root sits strictly below p, when p is below $HOME
        # (searching $HOME itself stays allowed so plain use keeps working)
        if p == HOME or not under(p, HOME):
            return set()
        return {co for r, co in roots if under(r, p) and r != p}

    # Which company (if any) was this Claude process launched for?
    env_co = os.environ.get("COMPANY_ISOLATION_ID") or None
    env_settings = os.environ.get("CLAUDE_COMPANY_SETTINGS") or None
    if env_settings and not env_co:
        for co, c in comp.items():
            if norm(c["settings"], "/") == norm(env_settings, "/"):
                env_co = co
    wrapped = None
    if env_co and env_co in comp:
        want = comp[env_co]["settings"]
        forms = {want, os.path.expanduser(want), norm(want, "/")}
        pid, seen = os.getppid(), 0
        while pid and pid > 1 and seen < 8:
            r = subprocess.run(["ps", "-ww", "-o", "ppid=,args=", "-p", str(pid)],
                               capture_output=True, text=True, timeout=3)
            line = r.stdout.strip()
            if not line:
                break
            ppid, _, args = line.partition(" ")
            if "--settings" in args and any(f in args for f in forms):
                wrapped = env_co
                break
            pid, seen = int(ppid.strip() or 0), seen + 1

    tool = inp.get("tool_name", "")
    ti = inp.get("tool_input") or {}
    session_co = company_of(cwd)
    if session_co and wrapped != session_co:
        out("deny", f"company-isolation: this session runs in {session_co}'s folder but was not "
                    f"started through the company wrapper (run `claude` from an interactive zsh in "
                    f"that folder so direnv and the wrapper apply). Tool blocked: {tool}.")

    targets, searches = [], []
    for k in ("file_path", "notebook_path", "path"):
        if isinstance(ti.get(k), str) and ti[k]:
            targets.append(norm(ti[k], cwd))
    if tool in ("Glob", "Grep"):
        base = norm(ti.get("path") or cwd, cwd)
        searches.append(base)
        pat = ti.get("pattern") or ""
        if tool == "Glob" and (pat.startswith("/") or pat.startswith("~")):
            fixed = re.split(r"[*?\[{]", pat, maxsplit=1)[0]
            searches.append(norm(fixed or "/", cwd))
            targets.append(norm(fixed or "/", cwd))
    if tool == "Bash":
        cmd = ti.get("command") or ""
        for m in re.finditer(r"""(?:(?<=[\s='"(:])|^)((?:~|\$HOME|\$\{HOME\}|\.\.?)?/[^\s'"`;|&<>()$]*)""", cmd):
            targets.append(norm(m.group(1).replace("${HOME}", HOME).replace("$HOME", HOME), cwd))

    for t in targets:
        tco = company_of(t)
        if tco and tco != wrapped:
            out("deny", f"company-isolation: {t} belongs to {tco}; this session "
                        f"{'is for ' + wrapped if wrapped else 'is not a company session'}.")
    for s in searches:
        if wrapped and company_of(s) == wrapped:
            continue                                # inside its own company: settings decide
        others = sorted(companies_below(s) - {wrapped})
        if others:
            out("deny", f"company-isolation: searching {s} would include {', '.join(others)}; "
                        "search a narrower path.")
    sys.exit(0)                                    # no opinion: normal permission flow


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as e:                         # fail closed
        out("deny", f"company-isolation guard error ({type(e).__name__}); blocked to be safe.")
