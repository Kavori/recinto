#!/usr/bin/env python3
"""company-isolation CI-job hook (PreToolUse, Bash). Fails safe: anything unclear -> "ask".

Commands that start or change CI work: glab ci|pipeline trigger/run/retry/run-trig/cancel/delete,
glab job play/retry/cancel, gh workflow run, gh run rerun/cancel/delete. gh api / glab api calls that
are not plain GETs (a method other than GET, fields or --input without -X GET, graphql) always ask.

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
  quoted strings, $( ), sh -c scripts, including a $ used as an argument) is a known read (gh pr
  list/view/status/checks/diff, gh run list/view/watch, glab mr list/view, glab ci list/view/status,
  ...), with a literal subcommand. Still ask on eval, backticks, a sh -c whose script is itself a
  variable or starts CI work, a $VAR or $( ) in command position, glab/gh passed to another program
  (xargs, env, find -exec, ...), or any other call.
  Redirects (> file, 2>&1, < file), pipes and variables or $( ) as arguments are fine.
* Heredoc bodies are data (cat <<'EOF' ... EOF, git commit -F - <<EOF): a gh/glab word inside one
  is not a call. Still ask when the command also runs a shell, interpreter, eval, source or xargs
  (bash <<EOF, sh -s, cat <<EOF | sh, python3 - <<EOF) and a body mentions glab/gh, when an unquoted
  body has $( ) or backticks that mention them, or when a heredoc has no closing line.
Deny and ask rules still apply on top (hook "allow" never beats a deny rule).

Usage (settings.json hook): python3 ci-guard.py <company-map.json>
"""
import fnmatch, json, os, re, shlex, subprocess, sys

HOME = os.path.realpath(os.path.expanduser("~"))
RELEVANT = re.compile(r"\b(glab|gh)\b")
VERB_WORDS = re.compile(r"\b(trigger|run|retry|rerun|run-trig|play|cancel|delete|api)\b")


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
        if len(p) == 2 and p[0] in ("ci", "pipeline") and p[1] in ("trigger", "run", "retry", "run-trig", "cancel", "delete"):
            return tool, p[1]
        if p in (("job", "play"), ("job", "retry"), ("job", "cancel")):
            return tool, p[1]
    else:
        if p in (("workflow", "run"), ("run", "rerun"), ("run", "cancel"), ("run", "delete")):
            return tool, p[1]
    return None


READS = {
    "gh": {("pr", "list"), ("pr", "view"), ("pr", "status"), ("pr", "checks"), ("pr", "diff"),
           ("run", "list"), ("run", "view"), ("run", "watch"), ("repo", "view"), ("issue", "list"),
           ("issue", "view"), ("issue", "status"), ("workflow", "list"), ("workflow", "view"),
           ("release", "list"), ("release", "view"), ("auth", "status"), ("status",)},
    "glab": {("mr", "list"), ("mr", "view"), ("mr", "diff"), ("ci", "list"), ("ci", "view"), ("ci", "status"),
             ("ci", "get"), ("ci", "trace"), ("pipeline", "list"), ("pipeline", "status"), ("pipeline", "get"),
             ("issue", "list"), ("issue", "view"), ("repo", "view"), ("auth", "status"), ("job", "trace"),
             ("job", "view")},
}
API_VALUE_FLAGS = {"-X", "--method", "-f", "-F", "--field", "--raw-field", "--input", "-H", "--header", "-q", "--jq",
                   "-t", "--template", "--hostname", "--cache", "-p", "--preview"}


def api_get(words):
    """True for `gh|glab api <endpoint> ...` that is a plain GET of a REST path."""
    i = words.index("api") + 1
    method, fields, endpoint = None, False, None
    while i < len(words):
        w = words[i]
        k, eq, v = w.partition("=") if w.startswith("--") else (w, "", "")
        if w.startswith("-X") and len(w) > 2:
            method = w[2:]
        elif k in ("-X", "--method"):
            method = v if eq else (words[i + 1] if i + 1 < len(words) else "")
            i += 0 if eq else 1
        elif k in ("-f", "-F", "--field", "--raw-field", "--input") or re.match(r"^-[fF].", w):
            fields = True
            i += 0 if (eq or len(w) > 2 and not w.startswith("--")) else 1
        elif k in API_VALUE_FLAGS:
            i += 0 if eq else 1
        elif not w.startswith("-") and endpoint is None:
            endpoint = w
        i += 1
    if method is not None and method.upper() != "GET":
        return False
    if fields and method is None:
        return False                                  # fields switch gh/glab api to POST
    return bool(endpoint) and endpoint.strip("/").lower() != "graphql"
HIDE_HINT = re.compile(r"\b(glab|gh)\s+[\"']?[$`]")          # gh $SUB ...: subcommand not literal
VAR_CMD = re.compile(r"(^|[;&|(\n]|\b(do|then|else)\b)\s*[\"']?\$")   # $VAR / $( ) as a command word
SHELL_C_VAR = re.compile(r"\b(sh|bash|zsh|dash|ksh)\s+-c\s+[\"']?\$")  # sh -c "$CMD"

KEYWORDS = {"do", "then", "else", "elif", "if", "while", "until", "!", "{", "}", "done", "fi"}
SHELLS = {"sh", "bash", "zsh", "dash", "ksh"}
INTERPRETERS = re.compile(r"^(python[0-9.]*|node|nodejs|perl|ruby|php|osascript|deno|bun|lua|tclsh|awk|gawk)$")
ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
TOOL_WORD = re.compile(r"(^|[^A-Za-z0-9_.-])(glab|gh)($|[^A-Za-z0-9_.-])")


RUNNER_WORD = re.compile(r"(^|[^A-Za-z0-9_.-])(?:[A-Za-z0-9_./-]*/)?(sh|bash|zsh|dash|ksh|fish|eval|xargs|exec|env|sudo|doas"
                         r"|ssh|su|python[0-9.]*|node|nodejs|perl|ruby|php|osascript|deno|bun|lua|tclsh|awk|gawk)($|[^A-Za-z0-9_.-])")
# code that can start a process from an interpreter heredoc body (python3 - <<EOF, node <<EOF ...)
EXEC_MARK = re.compile(r"subprocess|\bos\.(system|popen|exec|spawn)|\bpty\.spawn|Popen|child_process|\bexec(Sync|File|FileSync)?\s*\("
                       r"|\bspawn(Sync)?\s*\(|\bsystem\s*\(|\bqx\b|`|\beval\s*\(|IO\.popen|Open3|%x|shell_exec|passthru"
                       r"|proc_open|do shell script|\bsh\s*\(|Deno\.(run|Command)|Bun\.spawn|\$\(")
SOURCE_CMD = re.compile(r"(^|[;&|(\n`]|\$\(|\b(do|then|else)\b)\s*(\.|source)\s")


def strip_heredocs(cmd):
    """(command with heredoc bodies removed, reason to ask or None). Each `<<[-]WORD` outside quotes
    and comments (also inside "$( )") becomes `< /dev/null`; its body lines up to the closing WORD
    line are dropped. A heredoc without its closing line leaves the command unchanged."""
    if "<<" not in cmd:
        return cmd, None
    out, bodies, i, n = [], [], 0, len(cmd)
    st, pend = [], []                        # context stack: "'", '"', "(" ; pending (word, tabs, quoted)
    while i < n:
        c, top = cmd[i], (st[-1] if st else None)
        if top == "'":
            out.append(c)
            if c == "'":
                st.pop()
            i += 1
            continue
        if c == "\\" and i + 1 < n:
            out.append(cmd[i:i + 2]); i += 2; continue
        if cmd.startswith("$(", i) and not cmd.startswith("$((", i):
            st.append("("); out.append("$("); i += 2; continue
        if top == '"':
            if c == '"':
                st.pop()
            if c == "\n" and pend:
                return cmd, None
            out.append(c); i += 1
            continue
        if c in "'\"":
            st.append(c); out.append(c); i += 1; continue
        if c == ")" and top == "(":
            st.pop(); out.append(c); i += 1; continue
        if c == "#" and (i == 0 or cmd[i - 1] in " \t\n;&|("):
            j = cmd.find("\n", i)
            j = n if j < 0 else j
            out.append(cmd[i:j]); i = j; continue
        if cmd.startswith("<<", i) and not cmd.startswith("<<<", i) and not (i > 0 and cmd[i - 1] == "<"):
            m = re.match(r"<<(-?)[ \t]*(?:'([^'\n]*)'|\"([^\"\n]*)\"|(\\?)([A-Za-z0-9_.:+-]+))", cmd[i:])
            if not m:
                return cmd, None
            word = m.group(2) if m.group(2) is not None else m.group(3) if m.group(3) is not None else m.group(5)
            pend.append((word, m.group(1) == "-", m.group(5) is None or m.group(4) == "\\"))
            out.append(" < /dev/null ")
            i += m.end()
            continue
        if c == "\n" and pend:
            out.append("\n")
            i += 1
            for word, tabs, quoted in pend:
                body = []
                while True:
                    if i >= n:
                        return cmd, None
                    j = cmd.find("\n", i)
                    line = cmd[i:(n if j < 0 else j)]
                    i = n if j < 0 else j + 1
                    if (line.lstrip("\t") if tabs else line) == word:
                        break
                    body.append(line)
                bodies.append(("\n".join(body), quoted))
            pend = []
            continue
        out.append(c)
        i += 1
    if pend or not bodies:
        return cmd, None
    rest = "".join(out)
    for body, quoted in bodies:
        if not quoted and ("`" in body or "$(" in body) and TOOL_WORD.search(body):
            return rest, "unquoted heredoc with $( ) or backticks that mention glab/gh"
    tb = [b for b, _ in bodies if TOOL_WORD.search(b)]
    if tb:
        m = SOURCE_CMD.search(rest)
        if m:
            return rest, f"a heredoc that mentions glab/gh, with {m.group(3)} in the command"
        runners = [x.group(2) for x in RUNNER_WORD.finditer(rest)]
        shells = [r for r in runners if not INTERPRETERS.match(r)]
        if shells:
            return rest, f"a heredoc that mentions glab/gh, with {shells[0]} in the command"
        # an interpreter reading a heredoc: text that only names gh/glab (HTML, docs, strings) is data;
        # code that can start a process asks
        if runners and any(EXEC_MARK.search(b) for b in tb):
            return rest, f"a heredoc that mentions glab/gh and can start processes, with {runners[0]} in the command"
    return rest, None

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
    if not words:
        return False
    tool = os.path.basename(words[0])
    pos = positionals(words)
    if pos[:1] == ["api"]:
        return api_get(words)
    if any("$" in w or "`" in w for w in pos) or any(w.startswith("$") for w in words[1:3]):
        return False
    return tuple(pos[:1]) in READS[tool] or tuple(pos) in READS[tool]


def api_unquoted_var(cmd):
    """True when a `gh|glab api` call has a $ outside double quotes (word splitting could add flags)."""
    for m in re.finditer(r"\b(glab|gh)\s+api\b", cmd):
        q = None
        for ch in cmd[m.end():]:
            if q:
                if ch == q:
                    q = None
            elif ch in "\"'":
                q = ch
            elif ch in ";&|\n":
                break
            elif ch == "$":
                return True
    return False


def var_word(w, assigned):
    """the literal a command word stands for, or None: $X/path, ${X}/path -> path's last part decides;
    $X set earlier in the same command to a literal -> that literal."""
    m = re.fullmatch(r"\$(?:\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))(/[^$`]*)?", w)
    if not m:
        return None
    name, tail = m.group(1) or m.group(2), m.group(3) or ""
    v = assigned.get(name)
    if v is not None and not re.search(r"[$`]", v):
        return v + tail
    if tail and not tail.endswith("/"):
        return "VAR" + tail
    return None


VAR_PREFIXES = {"gh": ([], ["workflow"], ["run"]), "glab": ([], ["ci"], ["pipeline"], ["job"])}


def var_could_start_ci(w, args):
    """why an unknown command word ($X, ${X:-gh}, $(...)) with these arguments asks, or None.
    Asks when it has no arguments (it may hold a whole command), when gh/glab in its place would start
    CI work, or (unless the arguments are a known gh/glab read) when an unquoted value with a
    subcommand ("gh workflow", "glab ci" ...) would. Anything else is clearly not a CI call."""
    if not args:
        return f"a variable or $( ) in command position ({w} with no arguments could hold any command)"
    for t, prefixes in VAR_PREFIXES.items():
        if ci_verb([t] + args) or (positionals([t] + args, 1) == ["api"] and not api_get([t] + args)):
            return f"a variable or $( ) in command position ({w} {' '.join(args[:3])} would start CI work as {t})"
    if any(is_read([t] + args) for t in VAR_PREFIXES):
        return None
    for t, prefixes in VAR_PREFIXES.items():
        for pre in prefixes[1:]:
            if ci_verb([t] + pre + args):
                return (f"a variable or $( ) in command position ({w} {' '.join(args[:3])} would start CI work"
                        f" as {' '.join([t] + pre)})")
    return None


def hidden(cmd, depth=0, strict=True):
    """None when nothing in cmd can hide a glab/gh call and no call starts CI work, else why not.
    strict: every glab/gh call must also be a known read (used for loops, quotes and $( ))."""
    if depth > 3:
        return "nested too deep"
    if "`" in cmd:
        return "backticks"
    if api_unquoted_var(cmd):
        return "gh/glab api with an unquoted variable"
    try:
        lex = shlex.shlex(cmd.replace("\n", ";"), posix=True, punctuation_chars=True)
        lex.whitespace_split = True
        toks = list(lex)
    except ValueError:
        return "could not parse"
    segs, cur = [], []
    for t in toks:
        if t and set(t) <= set("<>&") and set(t) & set("<>"):
            continue                                  # > file, 2>&1, < file: the next word is a file, not a command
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

    assigned = {}
    for s in segs:
        i = 0
        while i < len(s) and (s[i] in KEYWORDS or ASSIGN.match(s[i])):
            if ASSIGN.match(s[i]):
                k, v = s[i].split("=", 1)
                r = inner(v)
                if r:
                    return r
                assigned[k] = v
            i += 1
        if i >= len(s):
            continue
        w, args = s[i], s[i + 1:]
        if "$" in w:
            lit = var_word(w, assigned)
            if lit is None:
                # unknown value: ask when it could hold a whole command (no arguments), or when gh/glab
                # (or an unquoted "gh workflow", "glab ci" ...) in its place would start CI work
                r = var_could_start_ci(w, args)
                if r:
                    return r
                for t in args:
                    r = inner(t)
                    if r:
                        return r
                continue
            w = lit
            s = [w] + args
            i = 0
        base = os.path.basename(w)
        if base == "eval":
            return "eval"
        if base in ("glab", "gh"):
            if ci_verb(s[i:]):
                return f"{base} CI command inside a compound command"
            sub = positionals(s[i:])
            if any("$" in w or "`" in w for w in (sub[:1] if sub[:1] == ["api"] else sub)):
                return f"{base} subcommand is not literal"
            if positionals(s[i:], 1) == ["api"] and not api_get(s[i:]):
                return f"{base} api call that is not a plain GET"
            if strict and not is_read(s[i:]):
                return f"{' '.join([base] + positionals(s[i:]))} is not a known read"
            continue
        if INTERPRETERS.match(base) and any(TOOL_WORD.search(t) for t in args):
            return f"{base} code that mentions glab/gh"
        if base in SHELLS and "-c" in args:
            j = args.index("-c")
            script = args[j + 1] if j + 1 < len(args) else ""
            raw = script.strip().strip("'\"")
            if not script or re.fullmatch(r"\$\{?\w+\}?", raw):
                return "sh -c script is a variable"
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


def map_paths():
    """argv[1], COMPANY_ISOLATION_MAP, then the two install locations."""
    paths = []
    if len(sys.argv) > 1 and not sys.argv[1].startswith("-"):
        paths.append(sys.argv[1])
    env = os.environ.get("COMPANY_ISOLATION_MAP")
    if env:
        paths.append(os.path.expanduser(env))
    paths += [os.path.expanduser("~/.claude/company-map.json"),
              os.path.expanduser("~/.config/company-isolation/company-map.json")]
    out, seen = [], set()
    for p in paths:
        if p and p not in seen:
            seen.add(p)
            out.append(p)
    return out


def load_companies():
    """companies object from the map, or ask with a clear reason (never crash on a missing argv)."""
    last = None
    for p in map_paths():
        try:
            with open(p) as f:
                data = json.load(f)
        except FileNotFoundError:
            last = f"{p} not found"
            continue
        except Exception as e:
            ask(f"company map unreadable ({p}: {type(e).__name__})")
        if isinstance(data, dict) and isinstance(data.get("companies"), dict):
            return data["companies"]
        last = f"{p} has no companies object"
    ask("company map path missing" if last is None else f"company map path missing ({last})")


def main():
    inp = json.loads(sys.stdin.read())
    if inp.get("tool_name") != "Bash":
        sys.exit(0)
    cmd = (inp.get("tool_input") or {}).get("command") or ""
    cmd, why = strip_heredocs(cmd)
    if why:
        ask(why)
    if not ((RELEVANT.search(cmd) and VERB_WORDS.search(cmd)) or HIDE_HINT.search(cmd)
            or (VERB_WORDS.search(cmd) and VAR_CMD.search(cmd)) or SHELL_C_VAR.search(cmd)):
        sys.exit(0)                                   # cheap pre-filter: nothing CI-like
    comp = load_companies()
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
    if not cands:
        ask("could not resolve a repository for this CI command")
    ask(f"{cands[0]} is not in {co}'s no_prompt_repos")


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as e:                            # fail safe
        ask(f"hook error ({type(e).__name__})")
