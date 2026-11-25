#!/usr/bin/env python3
"""ops-guard: PreToolUse hook for the ops role (ops-claude). Generated next to ops-claude; do not edit.

Refuses, before the command runs, anything an ops session must not do even if a permission rule
would let it through:
  * kubectl other than read verbs (get, describe, logs, top, version, api-resources, api-versions,
    explain, cluster-info), Secrets in get/describe (any spelling), and identity or target
    overrides (--kubeconfig, --context, --token, --as*, --server/-s, --user, --cluster, --raw, ...)
  * aws other than read calls (describe-*, list-*, get-*, batch-get-*, search-*, lookup-*,
    filter-log-events, logs tail, s3 ls, head-object/head-bucket), the calls that return secrets or
    credentials (secretsmanager get-secret-value, ssm get-parameter*, sts get-session-token, ecr
    get-login-password, eks get-token, kms decrypt, ...), --profile/--endpoint-url overrides, and
    aws configure/sso/login
  * git push, git merge, gh pr merge, glab mr merge
  * paths to credential files (~/.company-env, ~/.aws, ~/.kube)
  * kubectl exec. Round 18: with --exec-config (Cryptospace only), exec into the one configured
    namespace goes through the pinned kubectl-exec wrapper and is an ASK, never an allow: the hook
    answers "ask" so Enrique approves each exact command. The call must be the whole Bash command
    (written as the wrapper's absolute path; no chaining, pipes, redirections, wrappers, variables
    or globs; at most one quoted heredoc as stdin), with -n <namespace>. Anything else that names
    kubectl-exec is refused, and raw `kubectl exec` stays refused (the read-only identity cannot
    exec anyway). Without --exec-config every exec is refused, as before.
It checks every simple command (after ; && || | &, through env/command/exec/time/nohup/timeout/
xargs/watch and sh -c / bash -c / eval) and, as a backstop, every kubectl/aws mention in the raw
text (heredocs, quoted $(...)), so an innocent echo that names a forbidden call is refused too.
It is a guard rail; the boundary is the read-only cluster identity and AWS role.
Usage (hook command): python3 ops-guard.py <company> [--exec-config <ops>/exec.json]
"""
import fnmatch, json, os, re, shlex, sys

KUBE_RO = {"get", "describe", "logs", "top", "version", "api-resources", "api-versions", "explain", "cluster-info"}
KUBE_BAD = ("--kubeconfig", "--context", "--token", "--as", "--as-group", "--as-uid", "--server", "--user", "--cluster",
            "--raw", "--insecure-skip-tls-verify", "--certificate-authority", "--client-key", "--client-certificate",
            "--username", "--password", "--kuberc", "--cache-dir")
KUBE_VALUE = {"-n", "--namespace", "-l", "--selector", "-c", "--container", "-o", "--output", "--tail", "--since",
              "--since-time", "--field-selector", "--sort-by", "--template", "--chunk-size", "--request-timeout",
              "--max-log-requests", "--limit-bytes", "--containers", "-L", "--label-columns"}
AWS_RO = re.compile(r"^(describe|list|get|batch-get|search|lookup)-[a-z0-9-]+$|^(filter-log-events|head-object|head-bucket)$")
AWS_SECRET_OPS = {"get-secret-value", "batch-get-secret-value", "get-parameter", "get-parameters",
                  "get-parameters-by-path", "get-parameter-history", "get-session-token", "get-federation-token",
                  "get-login-password", "get-login", "get-token", "get-authorization-token",
                  "get-credentials-for-identity", "get-open-id-token", "get-open-id-token-for-developer-identity",
                  "get-role-credentials", "get-password-data", "get-access-key-info", "get-cluster-credentials",
                  "get-cluster-credentials-with-iam", "get-temporary-glue-table-credentials", "get-data-key",
                  "get-random-password", "get-db-auth-token", "decrypt", "generate-data-key"}
AWS_VALUE = {"--region", "--output", "--query", "--color", "--cli-read-timeout", "--cli-connect-timeout",
             "--page-size", "--max-items", "--starting-token", "--cli-binary-format"}
AWS_BAD = ("--profile", "--endpoint-url", "--no-verify-ssl", "--ca-bundle", "--no-sign-request")
WRAP = {"env", "command", "exec", "time", "nohup", "nice", "sudo", "doas", "builtin", "noglob", "stdbuf"}
WRAP_VALUE = {"timeout": 1, "watch": 0, "xargs": 0}
CRED = re.compile(r"(^|[\s'\"=:/~])(\.company-env|\.aws|\.kube)(/|\s|$|['\"])|\$HOME/\.(aws|kube|company-env)")
OPS = (";", "&&", "||", "|", "&", "(", ")", "|&", ";;", "\n")
EXEC_NAME = "kubectl-exec"
EXEC = None   # {"company", "namespace", "wrapper"} when exec is configured for this company
EXEC_SAFE = set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_./:=,@%+-")
NAME_RE = re.compile(r"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$")


def deny(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                             "permissionDecisionReason": f"ops-guard: {reason}"}}))
    sys.exit(0)


def ask(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "ask",
                                             "permissionDecisionReason": f"ops-guard: {reason}"}}))
    sys.exit(0)


def check_kubectl(args):
    for x in args:
        if x == "-s" or x.startswith("-s=") or any(x == f or x.startswith(f + "=") for f in KUBE_BAD):
            return f"kubectl {x.split('=')[0]} is not allowed (the ops identity is pinned)"
    verb, pos, skip, pre = None, [], False, None
    for x in args:
        if skip:
            skip = False
            continue
        if x.startswith("-"):
            skip = x in KUBE_VALUE
            if verb is None and not skip and "=" not in x and pre is None:
                pre = x
            continue
        if verb is None:
            verb = x
        else:
            pos.append(x)
    if verb is None:
        return None
    if pre is not None:
        # a flag kubectl may read as taking a value (-v 9, --log-file get ...) would hide the real verb
        return f"kubectl flag {pre} before the verb is not allowed (put it after the verb, or use {pre}=value)"
    if verb == "exec":
        if EXEC:
            return (f"raw kubectl exec is refused; exec into {EXEC['namespace']} goes through {EXEC['wrapper']} "
                    f"-n {EXEC['namespace']} [-c CONTAINER] [-i] deploy/NAME -- CMD (Enrique approves each exact command)")
        return "kubectl exec is not a read-only verb (no exec in this ops session)"
    if verb == "config":
        return None if pos[:1] in (["current-context"], ["get-contexts"]) \
            else "kubectl config may only show the current context"
    if verb not in KUBE_RO:
        return f"kubectl {verb} is not a read-only verb (allowed: {', '.join(sorted(KUBE_RO))})"
    if verb in ("get", "describe"):
        for p in pos:
            for r in p.lower().split(","):
                if r.split("/")[0].split(".")[0] in ("secret", "secrets"):
                    return "reading Secrets is not allowed"
    return None


def check_aws(args):
    for x in args:
        if any(x == f or x.startswith(f + "=") for f in AWS_BAD):
            return f"aws {x.split('=')[0]} is not allowed (the ops profile is pinned)"
    words, skip = [], False
    for x in args:
        if skip:
            skip = False
            continue
        if x.startswith("--"):
            skip = x in AWS_VALUE
            continue
        words.append(x)
        if len(words) == 2:
            break
    if not words:
        return None
    svc, op = words[0], (words[1] if len(words) > 1 else "")
    if svc in ("configure", "sso", "login", "logout"):
        return f"aws {svc} is not allowed in ops sessions"
    if op in AWS_SECRET_OPS:
        return f"aws {svc} {op} returns secrets or credentials"
    if svc == "s3":
        return None if op == "ls" else f"aws s3 {op} is not read-only (only aws s3 ls)"
    if svc == "logs" and op == "tail":
        return None
    if not op or op == "help" or AWS_RO.match(op):
        return None
    return f"aws {svc} {op} is not a read-only call (describe-*, list-*, get-* only)"


def check_simple(toks, depth):
    i = 0
    while i < len(toks) and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", toks[i]):
        i += 1
    while i < len(toks):
        w = os.path.basename(toks[i])
        if w in WRAP:
            i += 1
            while i < len(toks) and (toks[i].startswith("-") or re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", toks[i])):
                i += 1
            continue
        if w in WRAP_VALUE:
            i += 1
            while i < len(toks) and toks[i].startswith("-"):
                i += 1
            i += WRAP_VALUE[w]
            continue
        break
    if i >= len(toks):
        return None
    w, args = os.path.basename(toks[i]), toks[i + 1:]
    for t in toks[i:]:
        b = os.path.basename(t)
        if EXEC_NAME in b or (any(c in b for c in "*?[") and fnmatch.fnmatchcase(EXEC_NAME, b)):
            return f"{EXEC_NAME} must be the whole command, written exactly as its absolute path"
    if w in ("sh", "bash", "zsh", "dash", "ksh") and "-c" in args:
        j = args.index("-c")
        if j + 1 < len(args):
            return check_text(args[j + 1], depth + 1)
    if w == "eval":
        return check_text(" ".join(args), depth + 1)
    if w == "kubectl":
        return check_kubectl(args)
    if w == "aws":
        return check_aws(args)
    if w == "git":
        sub, skip = [], False
        for x in args:
            if skip:
                skip = False
            elif x in ("-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"):
                skip = True
            elif not x.startswith("-"):
                sub.append(x)
                break
        if sub and sub[0] in ("push", "merge"):
            return f"git {sub[0]} is not allowed in ops sessions"
    if w in ("gh", "glab"):
        sub = [x for x in args if not x.startswith("-")][:2]
        if sub in (["pr", "merge"], ["mr", "merge"]):
            return f"{w} {' '.join(sub)} is not allowed"
    return None


def backstop(text):
    """kubectl/aws mentioned anywhere (heredocs, quoted command substitutions)."""
    for line in text.splitlines():
        for m in re.finditer(r"(?<![\w./-])(kubectl|aws)\s+(.*)", line):
            rest = re.split(r"[;&|)`\"']", m.group(2))[0]
            try:
                args = shlex.split(rest)
            except ValueError:
                args = rest.split()
            why = check_kubectl(args) if m.group(1) == "kubectl" else check_aws(args)
            if why:
                return why
        for m in re.finditer(r"(?<![\w./-])(git\s+(push|merge)(\s|$)|(gh\s+pr|glab\s+mr)\s+merge)", line):
            return f"{m.group(1).strip()} is not allowed in ops sessions"
    return None


def check_text(text, depth=0):
    if depth > 4:
        return "command nesting too deep to check"
    if CRED.search(text):
        return "credential folders (~/.company-env, ~/.aws, ~/.kube) are off limits in ops sessions"
    try:
        lex = shlex.shlex(text, posix=True, punctuation_chars=";&|()")
        lex.whitespace = " \t\r"
        lex.whitespace_split = True
        toks = list(lex)
    except ValueError:
        toks = None
    if toks is not None:
        seg = []
        for t in toks + [";"]:
            if t in OPS or set(t) <= set(";&|()\n"):
                why = check_simple(seg, depth) if seg else None
                if why:
                    return why
                seg = []
            else:
                seg.append(t)
    return backstop(text)


def exec_args(args):
    """Validate kubectl-exec arguments like the wrapper does; returns (error, summary)."""
    if args == ["--status"]:
        return None, "kubectl-exec --status (shows whether the exec token is present and valid)"
    ns = ctr = target = None
    stdin, i = False, 0
    while i < len(args):
        a = args[i]
        i += 1
        if a == "--":
            break
        if a in ("-n", "--namespace", "-c", "--container"):
            if i >= len(args):
                return f"{a} needs a value", None
            v = args[i]
            i += 1
            if a in ("-n", "--namespace"):
                if ns is not None:
                    return "namespace given twice", None
                ns = v
            else:
                if ctr is not None:
                    return "container given twice", None
                ctr = v
        elif a.startswith("--namespace="):
            if ns is not None:
                return "namespace given twice", None
            ns = a.split("=", 1)[1]
        elif a.startswith("--container="):
            if ctr is not None:
                return "container given twice", None
            ctr = a.split("=", 1)[1]
        elif a in ("-i", "--stdin"):
            stdin = True
        elif a.startswith("-"):
            return f"flag {a} is not allowed (only -n {EXEC['namespace']}, -c CONTAINER, -i)", None
        else:
            if target is not None:
                return f"one target only (got {target} and {a})", None
            target = a
    else:
        return "missing '--' before the command", None
    cmd = args[i:]
    if ns is None:
        return f"the namespace is required: -n {EXEC['namespace']} (the default namespace is never used)", None
    if ns != EXEC["namespace"]:
        return f"namespace {ns} is not allowed (only {EXEC['namespace']})", None
    if target is None:
        return "no target (deploy/NAME or pod/NAME)", None
    kind, _, name = target.rpartition("/")
    if kind not in ("", "deploy", "deployment", "deployments", "pod", "pods", "po") or not NAME_RE.match(name):
        return f"target {target} is not allowed (deploy/NAME or pod/NAME)", None
    if ctr is not None and not NAME_RE.match(ctr):
        return f"container name {ctr} is not a valid name", None
    if not cmd:
        return "missing the command after '--'", None
    return None, (f"kubectl exec into {ns} with the exec identity: target {target}, container {ctr or '(default)'}, "
                  f"stdin {'on' if stdin else 'off'}, command: {' '.join(cmd)}")


def check_exec(text):
    """The only accepted shape: <wrapper> ARGS [<<'TAG' newline body newline TAG]. Returns (decision, reason)."""
    if not EXEC:
        return "deny", f"{EXEC_NAME} is not enabled for this ops session (exec stays refused)"
    if "\r" in text or "\0" in text:
        return "deny", f"{EXEC_NAME}: carriage returns and NUL bytes are not allowed"
    lines = text.split("\n")
    first, rest = lines[0], lines[1:]
    while rest and rest[-1].strip() == "":
        rest.pop()
    m = re.search(r"[ \t]<<(['\"])([A-Za-z_][A-Za-z0-9_]*)\1[ \t]*$", first)
    body = 0
    if rest:
        if not m:
            return "deny", (f"{EXEC_NAME}: a multi-line command must be one call with a quoted heredoc "
                            "(<<'PY' ... PY); nothing else may follow")
        tag = m.group(2)
        ends = [n for n, l in enumerate(rest) if l == tag]
        if not ends or ends[0] != len(rest) - 1:
            return "deny", f"{EXEC_NAME}: the heredoc must end with its own {tag} line, and nothing may follow it"
        first, body = first[:m.start()], len(rest) - 1
    elif m or "<<" in first:
        return "deny", f"{EXEC_NAME}: a heredoc needs its body and terminator line"
    q, j = None, 0
    while j < len(first):
        ch = first[j]
        if q == "'":
            if ch == "'":
                q = None
        elif q == '"':
            if ch == "\\":
                j += 1
            elif ch in "$`":
                return "deny", f"{EXEC_NAME}: $ and backticks are expanded by the local shell; use single quotes"
            elif ch == '"':
                q = None
        elif ch in "'\"":
            q = ch
        elif ch not in " \t" and ch not in EXEC_SAFE:
            return "deny", (f"{EXEC_NAME}: {ch!r} outside quotes is not allowed (no chaining, pipes, redirections, "
                            "variables, globs or ~; quote the command's arguments)")
        j += 1
    if q:
        return "deny", f"{EXEC_NAME}: unterminated quote"
    try:
        toks = shlex.split(first)
    except ValueError:
        return "deny", f"{EXEC_NAME}: cannot parse the command"
    if not toks or toks[0] != EXEC["wrapper"]:
        return "deny", (f"{EXEC_NAME} must be the whole command, written as {EXEC['wrapper']} "
                        f"-n {EXEC['namespace']} [-c CONTAINER] [-i] deploy/NAME -- CMD")
    err, summary = exec_args(toks[1:])
    if err:
        return "deny", f"{EXEC_NAME}: {err}"
    flags = toks[1:toks.index("--")] if "--" in toks else toks[1:]
    if body and "-i" not in flags and "--stdin" not in flags:
        return "deny", f"{EXEC_NAME}: a heredoc needs -i, or the command gets no stdin"
    if body:
        summary += f"; stdin is the heredoc below ({body} line(s))"
    return "ask", f"{summary}. Enrique approves this exact command; approve only if it is the agreed one."


def load_exec(co, argv):
    """--exec-config FILE (written by session-fixes for Cryptospace only). Fails closed: unreadable or for
    another company means no exec."""
    global EXEC
    if "--exec-config" not in argv:
        return
    k = argv.index("--exec-config")
    try:
        cfg = json.load(open(argv[k + 1]))
    except Exception:
        return
    if not isinstance(cfg, dict) or cfg.get("company") != co:
        return
    ns, w = cfg.get("namespace", ""), cfg.get("wrapper", "")
    if NAME_RE.match(ns or "") and ns not in ("default", "kube-system", "kube-public", "kube-node-lease") \
            and isinstance(w, str) and os.path.isabs(w) and os.path.basename(w) == EXEC_NAME:
        EXEC = {"company": co, "namespace": ns, "wrapper": w}


def main():
    co = sys.argv[1] if len(sys.argv) > 1 else ""
    load_exec(co, sys.argv[2:])
    try:
        data = json.load(sys.stdin)
    except Exception:
        deny("unreadable hook input")
    if data.get("tool_name") != "Bash":
        return
    cmd = (data.get("tool_input") or {}).get("command") or ""
    if EXEC_NAME in cmd or (EXEC and EXEC["wrapper"] in cmd):
        decision, why = check_exec(cmd)
        if decision == "ask":
            ask(why)
        deny(why)
    why = check_text(cmd)
    if why:
        deny(why)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as e:   # fail closed on any bug
        deny(f"internal error ({type(e).__name__}); refused")
