#!/usr/bin/env python3
"""company-isolation CI-job hook (PreToolUse, Bash). Fails safe: anything unclear -> "ask".

Commands that start CI work: glab ci|pipeline trigger/run/retry/run-trig, glab job play/retry,
gh workflow run, gh run rerun.

* The repository is taken from `-R/--repo`, $GITLAB_REPO/$GL_REPO/$GH_REPO, or the working
  folder (after leading `cd <dir> &&` steps). A worktree counts as its main repository.
* Its candidates are the path relative to the company root ("repos/backend/core") and each
  remote path ("group/sub/repo"). Patterns are shell globs; * also matches "/".
* Per company in the map, "ci_jobs": {"no_prompt_repos": [...], "prompt_repos": [...]}.
    - any candidate in prompt_repos          -> ask   (always, e.g. infra repos)
    - any candidate in no_prompt_repos       -> `trigger` (play a manual job): allow, no prompt
                                                other verbs: no opinion (normal permission flow)
    - otherwise, or repo/company unknown     -> ask
* Anything else in the command (pipes, ;, $( ), env prefixes, sh -c ...) -> ask.
* Commands that start no CI work: no opinion when every glab/gh call found anywhere in them (loops,
  quoted strings, $( ), literal sh -c scripts) is a known read (gh pr list/view/status/checks/diff,
  gh run list/view/watch, glab mr list/view, glab ci list/view/status, ...), with a literal
  subcommand. Still ask on eval, backticks, sh -c with a variable, a $VAR or $( ) in command
  position, glab/gh passed to another program (xargs, env, find -exec, ...), or any other call.
Deny and ask rules still apply on top (hook "allow" never beats a deny rule).

Usage (settings.json hook): python3 ci-guard.py <company-map.json>
"""
import fnmatch, json, os, re, shlex, subprocess, sys

HOME = os.path.realpath(os.path.expanduser("~"))
RELEVANT = re.compile(r"\b(glab|gh)\b")
VERB_WORDS = re.compile(r"\b(trigger|run|retry|rerun|run-trig|play)\b")


def out(decision, reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
          "permissionDecision": decision, "permissionDecisionReason": reason}}))
    sys.exit(0)


def ask(why):
    out("ask", f"ci-guard: {why}. Starting CI jobs needs your OK here.")


def ci_verb(words):
    """('glab'|'gh', verb) if words (argv) start CI work, else None."""
    if not words:
        return None
    tool = os.path.basename(words[0])
    if tool not in ("glab", "gh"):
        return None
    pos, i = [], 1
    while i < len(words) and len(pos) < 2:
        w = words[i]
        if w in ("-R", "--repo"):
            i += 2
            continue
        if not w.startswith("-"):
            pos.append(w)
        i += 1
    p = tuple(pos)
    if tool == "glab":
        if len(p) == 2 and p[0] in ("ci", "pipeline") and p[1] in ("trigger", "run", "retry", "run-trig"):
            return tool, p[1]
        if p == ("job", "play") or p == ("job", "retry"):
            return tool, p[1]
    else:
        if p in (("workflow", "run"), ("run", "rerun")):
            return tool, p[1]
    return None


READS = {
    "gh": {("pr", "list"), ("pr", "view"), ("pr", "status"), ("pr", "checks"), ("pr", "diff"),
           ("run", "list"), ("run", "view"), ("run", "watch"), ("repo", "view"), ("issue", "list"),
           ("issue", "view"), ("issue", "status"), ("workflow", "list"), ("workflow", "view"),
           ("release", "list"), ("release", "view"), ("auth", "status"), ("status",)},
    "glab": {("mr", "list"), ("mr", "view"), ("mr", "diff"), ("ci", "list"), ("ci", "view"), ("ci", "status"),
             ("ci", "get"), ("ci", "trace"), ("pipeline", "list"), ("pipeline", "status"), ("pipeline", "get"),
             ("issue", "list"), ("issue", "view"), ("repo", "view"), ("auth", "status")},
}
KEYWORDS = {"do", "then", "else", "elif", "if", "while", "until", "!", "{", "}", "done", "fi"}
SHELLS = {"sh", "bash", "zsh", "dash", "ksh"}
INTERPRETERS = re.compile(r"^(python[0-9.]*|node|nodejs|perl|ruby|php|osascript|deno|bun|lua|tclsh|awk|gawk)$")
ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
TOOL_WORD = re.compile(r"(^|[^A-Za-z0-9_.-])(glab|gh)($|[^A-Za-z0-9_.-])")


def positionals(words, n=2):
    pos, i = [], 1
    while i < len(words) and len(pos) < n:
        w = words[i]
        if w in ("-R", "--repo"):
            i += 2
            continue
        if not w.startswith("-"):
            pos.append(w)
        i += 1
    return pos


def is_read(words):
    tool = os.path.basename(words[0])
    pos = positionals(words)
    if any("$" in w or "`" in w for w in pos) or any(w.startswith("$") for w in words[1:3]):
        return False
    return tuple(pos[:1]) in READS[tool] or tuple(pos) in READS[tool]


def hidden(cmd, depth=0, strict=True):
    """None when nothing in cmd can hide a glab/gh call and no call starts CI work, else why not.
    strict: every glab/gh call must also be a known read (used for loops, quotes and $( ))."""
    if depth > 3:
        return "nested too deep"
    if "`" in cmd:
        return "backticks"
    try:
        lex = shlex.shlex(cmd.replace("\n", ";"), posix=True, punctuation_chars=True)
        lex.whitespace_split = True
        toks = list(lex)
    except ValueError:
        return "could not parse"
    segs, cur = [], []
    for t in toks:
        if t and set(t) <= set("&|;<>()"):
            segs.append(cur)
            cur = []
        else:
            cur.append(t)
    segs.append(cur)

    def inner(t):                                     # a quoted string or $( ) that may hold calls
        if not TOOL_WORD.search(t):
            return None
        if re.search(r"\s|\$\(|;|&|\|", t):
            return hidden(t.replace("$(", ";").replace(")", ";"), depth + 1, strict)
        return f"{t} passed as an argument"

    for s in segs:
        i = 0
        while i < len(s) and (s[i] in KEYWORDS or ASSIGN.match(s[i])):
            if ASSIGN.match(s[i]):
                r = inner(s[i].split("=", 1)[1])
                if r:
                    return r
            i += 1
        if i >= len(s):
            continue
        w, args = s[i], s[i + 1:]
        base = os.path.basename(w)
        if "$" in w:
            return "a variable or $( ) in command position"
        if base == "eval":
            return "eval"
        if base in ("glab", "gh"):
            if ci_verb(s[i:]):
                return f"{base} CI command inside a compound command"
            if strict and not is_read(s[i:]):
                return f"{' '.join([base] + positionals(s[i:]))} is not a known read"
            continue
        if INTERPRETERS.match(base) and any(TOOL_WORD.search(t) for t in args):
            return f"{base} code that mentions glab/gh"
        if base in SHELLS and "-c" in args:
            j = args.index("-c")
            script = args[j + 1] if j + 1 < len(args) else ""
            if "$" in script:
                return f"{base} -c with a variable"
            r = hidden(script, depth + 1, strict)
            if r:
                return r
            args = args[:j] + args[j + 2:]
        for t in args:
            r = inner(t)
            if r:
                return r
    return None


def repo_flag(words):
    for i, w in enumerate(words):
        if w in ("-R", "--repo"):
            return words[i + 1] if i + 1 < len(words) else ""
        if w.startswith("--repo="):
            return w.split("=", 1)[1]
        if w.startswith("-R") and len(w) > 2:
            return w[2:]
    return None


def remote_path(url):
    u = url.strip()
    m = re.match(r"^[a-z][a-z0-9+.-]*://(?:[^@/]+@)?[^/]+/(.+)$", u) or re.match(r"^[^@/:]+@[^:]+:(.+)$", u)
    p = m.group(1) if m else u
    return re.sub(r"\.git/?$", "", p).strip("/")


def git(d, *args):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}   # no GIT_DIR tricks
    env["GIT_TERMINAL_PROMPT"] = "0"
    r = subprocess.run(["git", "-C", d] + list(args), capture_output=True, text=True, timeout=5, env=env)
    return r.stdout.strip() if r.returncode == 0 else None


def main():
    inp = json.loads(sys.stdin.read())
    if inp.get("tool_name") != "Bash":
        sys.exit(0)
    cmd = (inp.get("tool_input") or {}).get("command") or ""
    if not (RELEVANT.search(cmd) and VERB_WORDS.search(cmd)):
        sys.exit(0)                                   # cheap pre-filter: nothing CI-like
    with open(sys.argv[1]) as f:
        comp = json.load(f)["companies"]
    cwd = inp.get("cwd") or os.getcwd()

    simple = re.sub(r"\s+2>&1\s*$", "", cmd.strip())
    try:
        lex = shlex.shlex(simple, posix=True, punctuation_chars=True)
        lex.whitespace_split = True
        toks = list(lex)
    except ValueError:
        ask("could not parse a command that mentions glab/gh")
    segs, cur = [], []
    for t in toks:
        if t and set(t) <= set("&|;<>()"):
            segs.append((cur, t)); cur = []
        else:
            cur.append(t)
    segs.append((cur, None))
    hits = [(i, ci_verb(s)) for i, (s, _) in enumerate(segs) if ci_verb(s)]
    nested = any(VERB_WORDS.search(t) and RELEVANT.search(t) and " " in t for s, _ in segs for t in s)
    # glab/gh run through something else: `env glab`, `X=1 glab`, `time glab`, `xargs glab` ...
    nested = nested or any(os.path.basename(t) in ("glab", "gh") for s, _ in segs for t in s[1:])
    if not hits:
        why = hidden(cmd, strict=bool(nested or "$(" in cmd or "`" in cmd))
        if why:
            ask(f"a glab/gh CI command inside a subshell, quotes or variables ({why})")
        sys.exit(0)                                   # mentions glab/gh but starts no CI work (reads only)
    if len(hits) > 1 or nested or "$" in cmd or "`" in cmd:
        ask("CI command combined with other commands or variables")
    idx, (tool, verb) = hits[0]
    if idx != len(segs) - 1:
        ask("CI command is not the last step of the command")
    for s, op in segs[:idx]:                          # only `cd <dir> &&` may come first
        if op != "&&" or len(s) != 2 or s[0] != "cd" or s[1] == "-":
            ask("CI command preceded by something other than `cd <dir> &&`")
        cwd = os.path.join(cwd, os.path.expanduser(s[1]))
    words = segs[idx][0]
    cwd = os.path.realpath(cwd)

    def company_for(p):
        best = None
        for co, c in comp.items():
            for r in c.get("roots", []):
                r = os.path.realpath(os.path.expanduser(r))
                if (p == r or p.startswith(r + "/")) and (best is None or len(r) > len(best[1])):
                    best = (co, r)
        return best

    env_co = os.environ.get("COMPANY_ISOLATION_ID") or None
    es = os.environ.get("CLAUDE_COMPANY_SETTINGS")
    if es and not env_co:
        for co, c in comp.items():
            if os.path.realpath(os.path.expanduser(c.get("settings", ""))) == os.path.realpath(os.path.expanduser(es)):
                env_co = co

    target = repo_flag(words)
    if target is None:
        target = ((os.environ.get("GITLAB_REPO") or os.environ.get("GL_REPO")) if tool == "glab"
                  else os.environ.get("GH_REPO"))
    if target is not None:
        if not target:
            ask("empty --repo")
        co = env_co
        cands = [remote_path(target)]
        if not co:
            ask(f"--repo {target} in a session without a company")
    else:
        common = git(cwd, "rev-parse", "--path-format=absolute", "--git-common-dir")
        if not common or os.path.basename(common.rstrip("/")) != ".git":
            ask(f"no git repository at {cwd}")
        top = os.path.realpath(os.path.dirname(common.rstrip("/")))
        hit = company_for(top)
        if not hit:
            ask(f"{top} is not in a company folder")
        co, root = hit
        if env_co and env_co != co:
            ask(f"repository belongs to {co}, session is {env_co}")
        cands = [os.path.relpath(top, root)]
        urls = git(top, "config", "--get-regexp", r"^remote\..*\.url$") or ""
        cands += [remote_path(l.split(None, 1)[1]) for l in urls.splitlines() if " " in l]
    pol = comp.get(co, {}).get("ci_jobs") or {}
    m = lambda pats: [c for c in cands for p in pats if fnmatch.fnmatchcase(c, p)]
    if m(pol.get("prompt_repos", [])):
        ask(f"{m(pol['prompt_repos'])[0]} is an always-prompt repository ({co})")
    if m(pol.get("no_prompt_repos", [])):
        if verb == "trigger":
            out("allow", f"ci-guard: manual job in no-prompt repository {m(pol['no_prompt_repos'])[0]} ({co})")
        sys.exit(0)                                   # run/retry/...: normal permission flow
    ask(f"{cands[0]} is not in {co}'s no_prompt_repos")


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as e:                            # fail safe
        ask(f"hook error ({type(e).__name__})")
