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
It checks every simple command (after ; && || | &, through env/command/exec/time/nohup/timeout/
xargs/watch and sh -c / bash -c / eval) and, as a backstop, every kubectl/aws mention in the raw
text (heredocs, quoted $(...)), so an innocent echo that names a forbidden call is refused too.
It is a guard rail; the boundary is the read-only cluster identity and AWS role.
Usage (hook command): python3 ops-guard.py <company>
"""
import json, os, re, shlex, sys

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


def deny(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                             "permissionDecisionReason": f"ops-guard: {reason}"}}))
    sys.exit(0)


def check_kubectl(args):
    for x in args:
        if x == "-s" or x.startswith("-s=") or any(x == f or x.startswith(f + "=") for f in KUBE_BAD):
            return f"kubectl {x.split('=')[0]} is not allowed (the ops identity is pinned)"
    verb, pos, skip = None, [], False
    for x in args:
        if skip:
            skip = False
            continue
        if x.startswith("-"):
            skip = x in KUBE_VALUE
            continue
        if verb is None:
            verb = x
        else:
            pos.append(x)
    if verb is None:
        return None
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


def main():
    try:
        data = json.load(sys.stdin)
    except Exception:
        deny("unreadable hook input")
    if data.get("tool_name") != "Bash":
        return
    cmd = (data.get("tool_input") or {}).get("command") or ""
    why = check_text(cmd)
    if why:
        deny(why)


if __name__ == "__main__":
    main()
