#!/usr/bin/env python3
"""Company isolation generator for Claude Code.

Reads companies.json and writes every generated file into an output folder that
mirrors $HOME (e.g. OUT/.config/company-isolation/acme/settings.json).
It never reads or writes tokens. install.sh copies the output into place.

Usage:
  generate.py CONFIG OUT [--home HOME] [--user-settings PATH] [--scan]
    --user-settings  existing ~/.claude/settings.json to merge the baseline into
    --scan           list sibling folders of parent companies on this machine
                     (so nested companies can deny their parent's other children)

Optional per company: "kubectl_readonly" (docs/kubectl-read-only.md) generates
<co>/bin/kubectl-ro, a pinned read-only kubectl wrapper put on PATH by the launcher.
"allowed_commands" and "repo_git_write" (docs/git-in-sessions.md) add explicit Bash allow
rules and sandbox write access to the company's own repositories' .git folders. "ci_jobs"
lists the repositories where ci-guard.py lets an agent play a manual CI job without a prompt.
Merges (glab mr merge, gh pr merge) are denied for every session.
"""
import argparse, json, os, re, shutil, subprocess, sys

APP = ".config/company-isolation"          # relative to $HOME
ENV_DIR = "~/.company-env"                  # per-company secrets live here (never generated)
BEGIN = "# >>> company-isolation (managed, do not edit) >>>"
END = "# <<< company-isolation <<<"

KIND = {
    "github":    {"user": "x-access-token", "env": "GH_TOKEN",
                  "hosts": lambda h: [h, "api." + h, "codeload." + h] if h == "github.com" else [h],
                  "cli_dir": ("GH_CONFIG_DIR", "gh")},
    "gitlab":    {"user": "oauth2", "env": "GITLAB_TOKEN", "hosts": lambda h: [h],
                  "cli_dir": ("GLAB_CONFIG_DIR", "glab")},
    "bitbucket": {"user": "x-bitbucket-api-token-auth", "env": "BITBUCKET_TOKEN",
                  "hosts": lambda h: [h, "api." + h], "cli_dir": None},
}
CRED_DENY = ["~/.ssh", "~/.aws", "~/.kube", ENV_DIR, "~/.config/gh", "~/.config/glab-cli",
             "~/Library/Application Support/glab-cli", "~/.docker/config.json", "~/.terraform.d",
             "~/.netrc", "~/.git-credentials", "~/Library/Keychains"]
MEMORY_ENV = "COMPANY_MEMORY_TOKEN"
# Claude Code's own state: MCP configs with literal headers (~/.claude.json and its backups),
# every transcript (~/.claude/projects/*/*.jsonl) and the prompt history. Readable by any session
# unless denied. Auto memory (~/.claude/projects/*/memory) stays usable for file tools; the
# shell gets the whole folder denied and the guard hook blocks other companies' project folders.
CLAUDE_STATE_DENY_READ = ["~/.claude.json", "~/.claude.json.*", "~/.claude/backups",
                          "~/.claude/projects", "~/.claude/history.jsonl"]
CLAUDE_STATE_PERMS = ["~/.claude.json", "~/.claude.json.*", "~/.claude/backups/**",
                      "~/.claude/history.jsonl", "~/.claude/projects/**/*.jsonl"]
# Files whose change runs code later, outside the sandbox (hooks, direnv, git hooks).
# Do not use //**/.claude/settings*.json or //**/.envrc: those also match files a package
# ships under node_modules, .bun-cache, the pnpm store, or tmp, and become sandbox write denies
# (pnpm install then fails with ERR_PNPM_EPERM). Emit a small per-folder set instead, never a
# depth walk of every subdirectory. .idea/ and .vscode/ are Claude Code built-in protected
# paths (no allowWrite overrides them).
GUARD_EDIT_HOME = ["~/.claude/hooks/**", "~/.claude/settings.json", "~/.claude/settings.local.json"]
INSTALL_DIR_NAMES = {"node_modules", ".pnpm", ".pnpm-store", "pnpm-store", ".bun-cache", ".yarn", ".yarn-cache"}
# .husky (git hooks run outside the sandbox) is denied per company at repository roots only:
# a deny on //**/.husky/** also matched node_modules/**/.husky, so package installs failed.
# Secret files every company denies to Read and Edit, at any depth, so repositories need no env rules of
# their own. Only names that are never committed: tracked env files (.env.example, Expo's public
# .env.development / .env.production, .dev.vars.example) must stay readable, or git status, lint-staged
# and expo lint fail with "Operation not permitted". Same list as session-fixes.py --env-reads.
SECRET_FILES = (".env", ".env.local", ".env.*.local", ".dev.vars", ".dev.vars.local", ".env.keys",
                "firebase-adminsdk-*.json", "serviceAccount*.json", "AuthKey_*.p8")
# Tools of shared MCP servers that run arbitrary code or read any host file. MCP servers run
# outside the sandbox, so these would bypass every filesystem rule. Extend per server with
# "deny_tools" in shared_mcp_servers.
DEFAULT_MCP_DENY = {
    "mobile": ["repl_spawn", "repl_send", "repl_key", "system", "flow"],
    "playwright": ["browser_run_code_unsafe", "browser_file_upload"],
    "metro-mcp": ["setup_statusline", "install_certificate"],
}
# Parent-folder files a nested company must never read (the parent's MCP tokens, env, notes).
PARENT_PRIVATE_FILES = [".mcp.json", ".envrc", "CLAUDE.md"]
KUBECTL_RO_ALLOW = ["Bash(kubectl-ro)", "Bash(kubectl-ro *)"]
SAFE_VALUE = re.compile(r'[^"$`\\|&\n]+')   # values pasted into the wrapper's double quotes
HOSTNAME = re.compile(r"[A-Za-z0-9.-]+")
# allowed_commands: "tool sub [sub...]" only; never a shell, interpreter or command runner,
# since "Bash(bash *)" would allow everything and skip the auto-mode classifier.
ALLOWED_CMD = re.compile(r"[a-z0-9][a-z0-9._-]*( [a-z0-9][a-z0-9._-]*)+")
RUNNERS = {"bash", "sh", "zsh", "fish", "env", "sudo", "doas", "xargs", "eval", "exec", "command",
           "nohup", "time", "timeout", "nice", "python", "python3", "node", "ruby", "perl", "npx",
           "bunx", "pnpm", "yarn", "npm", "make", "git", "docker", "kubectl", "ssh", "curl", "wget"}
# .git parts that would let a session plant code run later outside the sandbox
GIT_WRITE_DENY = ["hooks", "config", "config.worktree", "modules"]
# the sandbox only covers Bash: the Edit/Write tools need permission rules for the same paths.
# Write(...) path rules never match (Claude Code warns "use Edit"); Edit rules cover every
# built-in file-writing tool, including Write. Docs: https://code.claude.com/docs/en/permissions/
# "**/" is relative to the session folder, "//**/" covers absolute paths such as a linked
# worktree's gitdir (<main>/.git/worktrees/<name>/).
GIT_EDIT_DENY = [f"Edit({p}.git/{x})" for p in ("**/", "//**/")
                 for x in ("hooks/**", "config", "config.worktree", "modules/**", "worktrees/*/config.worktree")]
SCAN_PRUNE = {"node_modules", ".venv", "venv", "vendor", ".terraform", "Pods", ".next", "dist", "build",
              ".bun-cache", ".git", ".cache", "out", "coverage", "target", ".turbo", ".nuxt", ".output",
              ".parcel-cache", ".yarn", ".yarn-cache", "__pycache__", ".tox", ".mypy_cache",
              ".pytest_cache", ".gradle", ".npm", ".direnv", ".ruff_cache", ".expo", ".svelte-kit",
              ".vercel", "htmlcov", ".eggs", "bower_components", ".cargo"}
PLANT_RULE_CAP = 2000
GUARD = f"~/{APP}/company-guard.py"
CI_GUARD = f"~/{APP}/ci-guard.py"
# merges are done outside Claude Code sessions (by people, or bots after approval): every session
MERGE_DENY = ["Bash(glab mr merge*)", "Bash(gh pr merge*)"]
# never allowed by allowed_commands: merges, and commands that start CI work (ci-guard decides)
FORBIDDEN_ALLOW = ["glab mr merge", "gh pr merge", "glab ci trigger", "glab ci run", "glab ci retry",
                   "glab ci run-trig", "glab pipeline trigger", "glab pipeline run", "glab pipeline retry",
                   "glab pipeline run-trig", "glab job play", "glab job retry", "gh workflow run", "gh run rerun"]
GUARD_MAP = f"~/{APP}/company-map.json"
HOME = os.path.expanduser("~")


def norm(p):
    p = p.rstrip("/")
    if not (p.startswith("~/") or p.startswith("/")):
        sys.exit(f"path must start with ~/ or /: {p}")
    return p


def expand(p, home):
    return home + p[1:] if p.startswith("~") else p


def is_under(child, parent):
    return child == parent or child.startswith(parent + "/")


def host_of(url):
    m = re.match(r"^[a-z]+://([^/:]+)", url)
    return m.group(1) if m else None


def load(path):
    cfg = json.load(open(path))
    if cfg.get("version") != 1:
        sys.exit("companies.json: version must be 1")
    ids = set()
    for c in cfg["companies"]:
        if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", c["id"]):
            sys.exit(f"bad company id {c['id']!r}: lowercase letters, digits, dashes")
        if c["id"] in ids:
            sys.exit(f"duplicate company id {c['id']}")
        ids.add(c["id"])
        c["roots"] = [norm(p) for p in c["roots"]]
        c["extra_folders"] = [norm(p) for p in c.get("extra_folders", [])]
        c.setdefault("git", [])
        c.setdefault("allowed_hosts", [])
        c.setdefault("denied_tools", [])
        # default shared allowlist (e.g. playwright) unless the company sets its own list
        c.setdefault("shared_mcp_allow", list(cfg.get("baseline", {}).get("default_shared_mcp_allow", [])))
        c.setdefault("shared_mcp_args", {})
        c.setdefault("claudeai_connectors", False)
        c.setdefault("chrome", False)
        c.setdefault("plugins_disable", [])
        for g in c["git"]:
            if g["kind"] not in KIND:
                sys.exit(f"{c['id']}: git kind must be one of {list(KIND)}")
            g.setdefault("env", KIND[g["kind"]]["env"])
            if not g.get("orgs"):
                sys.exit(f"{c['id']}: git entry for {g['host']} needs at least one org/group")
        for s in c["shared_mcp_allow"]:
            if s not in cfg.get("shared_mcp_servers", {}):
                sys.exit(f"{c['id']}: shared_mcp_allow '{s}' not defined in shared_mcp_servers")
        for s in c["shared_mcp_args"]:
            if s not in c["shared_mcp_allow"]:
                sys.exit(f"{c['id']}: shared_mcp_args for '{s}' but it is not in shared_mcp_allow")
        if c.get("kubectl_readonly"):
            check_kubectl_ro(c)
        c.setdefault("allowed_commands", [])
        c.setdefault("repo_git_write", False)
        for a in c["allowed_commands"]:
            if not ALLOWED_CMD.fullmatch(a) or a.split()[0] in RUNNERS:
                sys.exit(f"{c['id']}: allowed_commands entry {a!r} must be a specific subcommand "
                         "like 'glab mr merge' (lowercase words; not a shell, runner, git, docker or kubectl)")
            if a.split()[0] in c["denied_tools"]:
                sys.exit(f"{c['id']}: allowed_commands {a!r} is in denied_tools; the deny would win")
            bad = [f for f in FORBIDDEN_ALLOW if f == a or f.startswith(a + " ") or a.startswith(f + " ")]
            if bad:
                sys.exit(f"{c['id']}: allowed_commands {a!r} covers {bad[0]!r}: merges are never allowed in "
                         "sessions, and CI jobs are decided by ci-guard (use ci_jobs.no_prompt_repos)")
        cj = c.setdefault("ci_jobs", {})
        if set(cj) - {"no_prompt_repos", "prompt_repos"}:
            sys.exit(f"{c['id']}: ci_jobs takes only no_prompt_repos and prompt_repos")
        for k in ("no_prompt_repos", "prompt_repos"):
            cj.setdefault(k, [])
            if not all(isinstance(x, str) and x.strip() for x in cj[k]):
                sys.exit(f"{c['id']}: ci_jobs.{k} must be a list of non-empty glob strings")
        if any(x.strip("*/") == "" for x in cj["no_prompt_repos"]):
            sys.exit(f"{c['id']}: ci_jobs.no_prompt_repos entry '*' would skip the prompt everywhere; list app repos")
    cfg.setdefault("baseline", {})
    return cfg


def check_kubectl_ro(c):
    """Validate the opt-in read-only kubectl block (see docs/kubectl-read-only.md)."""
    k, co = c["kubectl_readonly"], c["id"]
    k.setdefault("kubeconfig", "kubeconfig-readonly")
    k.setdefault("extra_hosts", [])
    k.setdefault("aws_files", False)
    if not re.fullmatch(r"[A-Za-z0-9._-]+", k["kubeconfig"]):
        sys.exit(f"{co}: kubectl_readonly.kubeconfig must be a file name in {ENV_DIR}/{co}/")
    if not k.get("context") or not SAFE_VALUE.fullmatch(k["context"]):
        sys.exit(f"{co}: kubectl_readonly.context is required (no quotes, $, `, \\, |, &)")
    if not k.get("api_hosts"):
        sys.exit(f"{co}: kubectl_readonly.api_hosts is required (scripts/kube-readonly-info.sh {co} prints it)")
    for h in k["api_hosts"] + k["extra_hosts"]:
        if not HOSTNAME.fullmatch(h):
            sys.exit(f"{co}: kubectl_readonly host {h!r} must be a bare host name (no scheme or port)")
    if k["kubeconfig"] == "kubeconfig" and not k.get("accept_full_kubeconfig"):
        sys.exit(f"{co}: kubectl_readonly uses the full kubeconfig; create a read-only identity "
                 "(docs/kubectl-read-only.md) or set accept_full_kubeconfig: true")
    if k.get("kubectl") and not (k["kubectl"].startswith("/") and SAFE_VALUE.fullmatch(k["kubectl"])):
        sys.exit(f"{co}: kubectl_readonly.kubectl must be an absolute path")
    if "kubectl" not in c["denied_tools"]:
        c["denied_tools"].append("kubectl")   # plain kubectl stays denied; only the wrapper is allowed


def kubectl_ro_wrapper(c, home, warnings):
    k, co = c["kubectl_readonly"], c["id"]
    kbin = k.get("kubectl") or shutil.which("kubectl") or "/opt/homebrew/bin/kubectl"
    if not os.path.exists(kbin):
        warnings.append(f"{co}: kubectl not found at {kbin}; kubectl-ro will fail until it exists")
    env = f"{home}/{ENV_DIR[2:]}/{co}"
    vals = {"__CO__": co, "__KUBECONFIG__": f"{env}/{k['kubeconfig']}", "__CONTEXT__": k["context"],
            "__KUBECTL__": kbin, "__AWSDIR__": env if k["aws_files"] else ""}
    for v in vals.values():
        if v and not SAFE_VALUE.fullmatch(v):
            sys.exit(f"{co}: unsafe character in kubectl_readonly value {v!r}")
    body = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "kubectl-ro.in")).read()
    for ph, v in vals.items():
        body = body.replace(ph, v)
    return body


def all_paths(c):
    return c["roots"] + c["extra_folders"]


def company_git_dirs(c, cfg, home):
    """Main repositories (a .git FOLDER; linked worktrees have a .git file) in c's folders,
    skipping nested companies, as ~-paths, plus their linked worktree names."""
    skip = [expand(p, home) for p in children_paths(c, cfg)]
    found = {}
    for top in all_paths(c):
        base = expand(top, home)
        for dirpath, dirs, _ in os.walk(base):
            if any(is_under(dirpath, s) for s in skip) or dirpath[len(base):].count("/") > 6:
                dirs[:] = []
                continue
            if ".git" in dirs:
                g = os.path.join(dirpath, ".git")
                wt = os.path.join(g, "worktrees")
                found[g] = sorted(os.listdir(wt)) if os.path.isdir(wt) else []
            dirs[:] = [d for d in dirs if d != ".git" and d not in SCAN_PRUNE
                       and not os.path.islink(os.path.join(dirpath, d))]
    tilde = lambda p: "~" + p[len(home):] if is_under(p, home) else p
    return {tilde(g): w for g, w in sorted(found.items())}



def in_pkg_tree(p, home=None):
    """True for node_modules, the pnpm store, or system tmp (package extracts).
    A HOME that itself lives under /tmp (tests) is not treated as tmp."""
    parts = p.replace("\\", "/").split("/")
    if any(x in INSTALL_DIR_NAMES for x in parts):
        return True
    n = p.replace("\\", "/")
    if "/Library/pnpm/" in n or "/Caches/pnpm/" in n or "/share/pnpm/" in n:
        return True
    if home is None:
        home = os.path.expanduser("~")
    roots = {home.rstrip("/")}
    try:
        roots.add(os.path.realpath(home).rstrip("/"))
    except OSError:
        pass

    def under(path, root):
        path, root = path.rstrip("/"), root.rstrip("/")
        return path == root or path.startswith(root + "/")

    if any(under(n, tmp) for tmp in ("/tmp", "/private/tmp", "/var/tmp", "/private/var/tmp")):
        if not any(under(n, h) for h in roots):
            return True
    return False


def pruned_component(name):
    return name in INSTALL_DIR_NAMES or name in SCAN_PRUNE


def has_plant_file(d):
    if os.path.isfile(os.path.join(d, ".envrc")):
        return True
    cl = os.path.join(d, ".claude")
    if os.path.isdir(cl) and not os.path.islink(cl):
        try:
            return any(n.startswith("settings") and n.endswith(".json") for n in os.listdir(cl))
        except OSError:
            return False
    return False


def collect_plant_folders(root_list):
    """Company, checkout and worktree roots, plus descendants that actually contain
    .envrc or .claude/settings*.json. Vendored and cache trees are never walked."""
    seen, folders = set(), []

    def skip_path(d):
        if not d or in_pkg_tree(d):
            return True
        return any(pruned_component(x) for x in d.replace("\\", "/").split("/") if x)

    def add(d):
        if skip_path(d):
            return
        rd = os.path.realpath(d) if os.path.exists(d) else os.path.abspath(d)
        if rd in seen:
            return
        seen.add(rd)
        folders.append(d)

    for r in root_list:
        add(r)
        if not os.path.isdir(r) or skip_path(r):
            continue
        base = r.rstrip("/").count("/")
        for d, subs, _files in os.walk(r):
            subs[:] = [x for x in subs
                       if not pruned_component(x) and not os.path.islink(os.path.join(d, x))
                       and not in_pkg_tree(os.path.join(d, x))]
            if d != r and has_plant_file(d):
                add(d)
            if d.count("/") - base >= 8:
                subs[:] = []
    folders.sort(key=lambda d: os.path.realpath(d) if os.path.exists(d) else os.path.abspath(d))
    return folders


def plant_paths(root, depth=3):
    """Back-compat wrapper: the root only. Depth walks of every subdirectory bloated
    user settings (tens of thousands of Edit rules, including .bun-cache)."""
    return [root]


def scoped_plant_denies(cfg, home, scan):
    """Edit denies for .claude/settings*.json and .envrc at company folders, checkouts
    and worktrees (plus folders that actually contain those files), never under
    node_modules, .bun-cache, the pnpm store, or tmp. Capped."""
    rh = os.path.realpath(home) if os.path.isdir(home) else home

    def tilde(p):
        p0 = os.path.realpath(p) if os.path.exists(p) else os.path.abspath(p)
        if is_under(p0, rh):
            return "~" + p0[len(rh):]
        if is_under(p0, home):
            return "~" + p0[len(home):]
        return p0

    dirs = []
    for c in cfg["companies"]:
        roots = [expand(p, home) for p in all_paths(c)]
        dirs += roots
        if scan:
            skip = [os.path.realpath(expand(p, home)) for p in children_paths(c, cfg)]
            mine = [os.path.realpath(r) for r in roots]
            for g in company_git_dirs(c, cfg, home):
                g = expand(g, home)
                top = os.path.realpath(os.path.dirname(g))
                if any(is_under(top, m) for m in mine) and not any(is_under(top, x) for x in skip):
                    dirs.append(top)
                # linked worktree working trees only (not .git/worktrees metadata)
                wt = os.path.join(g, "worktrees")
                if os.path.isdir(wt) and not in_pkg_tree(wt):
                    for w in sorted(os.listdir(wt)):
                        gitdir = os.path.join(wt, w, "gitdir")
                        try:
                            target = open(gitdir).read().strip()
                        except OSError:
                            continue
                        d = os.path.realpath(os.path.dirname(target if os.path.isabs(target) else os.path.join(wt, w, target)))
                        if os.path.isdir(d) and not in_pkg_tree(d):
                            dirs.append(d)
    folders = collect_plant_folders(dirs)
    seen, rules = set(), []
    for d in folders:
        if in_pkg_tree(d):
            continue
        td = tilde(d)
        for suf in (".claude/settings*.json", ".envrc"):
            rule = f"Edit({td}/{suf})"
            if rule not in seen:
                if PLANT_RULE_CAP and len(rules) >= PLANT_RULE_CAP:
                    break
                seen.add(rule)
                rules.append(rule)
        else:
            continue
        break
    return rules


def husky_denies(c, cfg, home, scan):
    """Edit denies for .husky at repository roots only: each main checkout, and <folder>/* for each
    folder that holds linked worktrees (new worktrees there are covered without a re-run).
    Without --scan: <company folder>/**/.husky/** (also matches node_modules, as before)."""
    if not scan:
        return [f"Edit({p}/**/.husky/**)" for p in all_paths(c)]
    rh = os.path.realpath(home)
    tilde = lambda p: "~" + p[len(rh):] if is_under(p, rh) else ("~" + p[len(home):] if is_under(p, home) else p)
    mine = [os.path.realpath(expand(p, home)) for p in all_paths(c)]
    skip = [os.path.realpath(expand(p, home)) for p in children_paths(c, cfg)]
    tops, parents = [], []
    for g in company_git_dirs(c, cfg, home):
        g = expand(g, home)
        tops.append(os.path.realpath(os.path.dirname(g)))
        wt = os.path.join(g, "worktrees")
        for w in sorted(os.listdir(wt)) if os.path.isdir(wt) else []:
            try:
                t = open(os.path.join(wt, w, "gitdir")).read().strip()
            except OSError:
                continue
            par = os.path.realpath(os.path.dirname(os.path.dirname(t if os.path.isabs(t) else os.path.join(wt, w, t))))
            if os.path.isdir(par) and any(is_under(par, m) for m in mine) \
                    and not any(is_under(par, x) for x in skip) and par not in parents:
                parents.append(par)
    return [f"Edit({tilde(p)}/*/.husky/**)" for p in parents] + \
        [f"Edit({tilde(t)}/.husky/**)" for t in tops if os.path.dirname(t) not in parents]


def parents_of(c, cfg):
    """Companies whose folders contain one of c's roots (nested layout)."""
    out = []
    for o in cfg["companies"]:
        if o is c:
            continue
        if any(is_under(r, p) for r in c["roots"] for p in all_paths(o)):
            out.append(o)
    return out


def children_paths(c, cfg):
    """Folders of other companies that sit inside c's folders."""
    out = []
    for o in cfg["companies"]:
        if o is c:
            continue
        for p in all_paths(o):
            if any(is_under(p, mine) and p != mine for mine in all_paths(c)):
                out.append(p)
    return out


def sibling_denies(c, cfg, home, scan):
    """For a nested company: paths inside a parent's folders that are not ours.
    Permission deny rules can't carve exceptions, so we list the parent's other entries."""
    out, warn = [], []
    for par in parents_of(c, cfg):
        for proot in all_paths(par):
            for mine in c["roots"]:
                if not is_under(mine, proot) or mine == proot:
                    continue
                cur = proot
                for part in mine[len(proot) + 1:].split("/"):
                    if not scan:
                        warn.append(f"{c['id']}: run with --scan on the real machine to deny siblings in {cur}")
                        break
                    d = expand(cur, home)
                    try:
                        names = sorted(os.listdir(d))
                    except OSError:
                        warn.append(f"{c['id']}: cannot list {cur}; siblings not denied")
                        break
                    for n in names:
                        if n != part:
                            full = os.path.join(d, n)
                            out.append(f"{cur}/{n}" + ("" if os.path.isfile(full) else "/"))
                    cur = f"{cur}/{part}"
    return out, warn


def company_env_block(c):
    co = c["id"]
    lines = [BEGIN,
             f'export COMPANY_ISOLATION_ID="{co}"',
             f'E="$HOME/{ENV_DIR[2:]}/{co}"',
             '[ -f "$E/aws-config" ] && export AWS_CONFIG_FILE="$E/aws-config"',
             '[ -f "$E/aws-credentials" ] && export AWS_SHARED_CREDENTIALS_FILE="$E/aws-credentials"',
             '[ -f "$E/kubeconfig" ] && export KUBECONFIG="$E/kubeconfig"']
    seen = set()
    for g in c["git"]:
        if g["env"] in seen:
            continue
        seen.add(g["env"])
        lines.append(f'[ -f "$E/{g["token_file"]}" ] && export {g["env"]}="$(cat "$E/{g["token_file"]}")"')
        cd = KIND[g["kind"]]["cli_dir"]
        if cd:
            lines.append(f'export {cd[0]}="$HOME/.cache/company-isolation/{co}/{cd[1]}"')
    if c.get("memory", {}).get("token_file"):
        lines.append(f'[ -f "$E/{c["memory"]["token_file"]}" ] && export {MEMORY_ENV}="$(cat "$E/{c["memory"]["token_file"]}")"')
    lines.append("unset E")
    lines.append(END)
    return "\n".join(lines) + "\n"


def company_mcp(c, cfg):
    servers = {}
    m = c.get("memory")
    if m:
        s = {"type": m.get("type", "http"), "url": m["url"]}
        if m.get("headers"):
            s["headers"] = m["headers"]
        elif m.get("token_file"):
            s["headers"] = {"Authorization": "Bearer ${%s}" % MEMORY_ENV}
        servers[m["name"]] = s
    for name in c["shared_mcp_allow"]:
        servers[name] = shared_for(c, name, cfg)
    return {"mcpServers": servers}


def shared_for(c, name, cfg):
    """Shared server definition for one company: {company} and {home} are filled in (MCP args
    are not shell-expanded, so never use ~ there) and
    the company's extra args (shared_mcp_args) are appended, e.g. playwright --allowed-origins."""
    def fill(v):
        if isinstance(v, str):
            return v.replace("{company}", c["id"]).replace("{home}", HOME)
        if isinstance(v, list):
            return [fill(x) for x in v]
        if isinstance(v, dict):
            return {k: fill(x) for k, x in v.items()}
        return v
    srv = fill(json.loads(json.dumps(cfg["shared_mcp_servers"][name])))
    srv.pop("deny_tools", None)
    extra = c["shared_mcp_args"].get(name, [])
    if extra:
        if "args" not in srv:
            sys.exit(f"{c['id']}: shared_mcp_args for {name} needs a stdio server with args")
        srv["args"] = srv["args"] + fill(extra)
    return srv


def company_settings(c, cfg, home, scan):
    co = c["id"]
    warn_git = []
    hosts = set(c["allowed_hosts"])
    for g in c["git"]:
        hosts.update(KIND[g["kind"]]["hosts"](g["host"]))
    mcp = company_mcp(c, cfg)
    if c.get("memory") and host_of(c["memory"]["url"]):
        hosts.add(host_of(c["memory"]["url"]))   # MCP itself runs outside the sandbox; this is for curl/debugging
    others = []
    parent_ids = {p["id"] for p in parents_of(c, cfg)}
    for o in cfg["companies"]:
        if o is c or o["id"] in parent_ids:
            continue
        others += all_paths(o)
    sib, warn = sibling_denies(c, cfg, home, scan)
    # nested company: the parent's own top-level files, even without --scan
    for par in parents_of(c, cfg):
        for proot in all_paths(par):
            if any(is_under(mine, proot) and mine != proot for mine in c["roots"]):
                sib += [f"{proot}/{f}" for f in PARENT_PRIVATE_FILES if f"{proot}/{f}" not in sib]
    child = children_paths(c, cfg)
    # don't deny a path that contains (or is) one of ours
    deny_paths = sorted({p for p in others + sib + child
                         if not any(is_under(mine, p.rstrip("/")) for mine in all_paths(c))})
    perms_deny = []
    for p in deny_paths:
        # sibling entries come tagged: "dir/" or "file"; config paths are folders
        if p in sib and not p.endswith("/"):
            pat = p
        else:
            pat = p.rstrip("/") + "/**"
        perms_deny += [f"Read({pat})", f"Edit({pat})"]
    perms_deny += [f"Bash({t} *)" for t in c["denied_tools"]]
    perms_deny += mcp_denies(c, cfg)
    perms_deny += GIT_EDIT_DENY
    perms_deny += [f"{t}(**/{n})" for n in SECRET_FILES for t in ("Read", "Edit")]
    perms_deny += husky_denies(c, cfg, home, scan)
    fs = {"allowRead": [f"{ENV_DIR}/{co}"] + all_paths(c),
          "allowWrite": [f"~/.cache/company-isolation/{co}/golangci-lint"]}
    if child:
        # a parent company's shell can neither read nor write the nested companies
        fs["denyRead"] = sorted(child)
        fs["denyWrite"] = sorted(child)
    k = c.get("kubectl_readonly")
    if k:
        # kubectl-ro runs inside the sandbox: it needs the API host and its kubeconfig
        hosts.update(k["api_hosts"] + k["extra_hosts"])
        fs["allowRead"] += [f"{ENV_DIR}/{co}/{k['kubeconfig']}"]
        if k["aws_files"]:
            fs["allowRead"] += [f"{ENV_DIR}/{co}/aws-config", f"{ENV_DIR}/{co}/aws-credentials"]
        if k["kubeconfig"] != "kubeconfig":
            # separate read-only identity: hide the full kubeconfig from the shell and file tools
            full = f"{ENV_DIR}/{co}/kubeconfig"
            fs["denyRead"] = fs.get("denyRead", []) + [full]
            perms_deny += [f"Read({full})", f"Edit({full})"]
    if c["repo_git_write"]:
        # fetch/commit from linked worktrees and sibling repos writes the main repo's .git,
        # outside the session folder. Everything in .git that runs code later stays denied.
        if not scan:
            warn_git.append(f"{co}: repo_git_write needs --scan (install.sh passes it); no .git write access generated")
        else:
            gd = company_git_dirs(c, cfg, home)
            if not gd:
                warn_git.append(f"{co}: repo_git_write found no repositories in its folders")
            fs["allowWrite"] = list(dict.fromkeys(list(gd) + [f"~/.cache/company-isolation/{co}/golangci-lint"]))
            fs["denyWrite"] = fs.get("denyWrite", []) + [f"{g}/{x}" for g in gd for x in GIT_WRITE_DENY] \
                + [f"{g}/worktrees/{w}/config.worktree" for g, ws in gd.items() for w in ws]
            own = {(g2["host"], o) for g2 in c["git"] for o in g2["orgs"]}
            ssh = {}
            for g in gd:
                try:
                    urls = subprocess.run(["git", "config", "--file", expand(g, home) + "/config", "--get-regexp",
                                           r"^remote\..*\.url$"], capture_output=True, text=True, timeout=5).stdout
                except (OSError, subprocess.SubprocessError):
                    urls = ""
                for line in urls.splitlines():
                    m = re.match(r"^\S+ (?:ssh://)?git@([^:/]+)(?::\d+)?[:/]([^/]+)/", line)
                    if m and (m.group(1), m.group(2)) not in own:
                        ssh.setdefault(f"{m.group(1)}:{m.group(2)}", []).append(g[:-5])
            for org_key, v in sorted(ssh.items()):
                warn_git.append(f"{co}: {len(v)} repo(s) use SSH remotes for {org_key}, which is not in this company's git orgs; "
                                f"~/.ssh is not readable in sessions, so fetch fails there. Add the org with its token, or leave it")
            for g in gd:
                try:
                    hp = subprocess.run(["git", "-C", expand(g, home)[:-5], "config", "--get", "core.hooksPath"],
                                        capture_output=True, text=True, timeout=5).stdout.strip()
                except (OSError, subprocess.SubprocessError):
                    hp = ""
                if hp.startswith("/") or hp.startswith("~"):
                    t = os.path.normpath(expand(hp, home))
                    # a target inside any company folder could be written by a session: deny it as
                    # written and in the folder's own case (macOS file systems ignore case)
                    hits = [(p, expand(p, home)) for o in cfg["companies"] for p in all_paths(o)
                            if is_under(t.lower(), expand(p, home).lower())]
                    if hits:
                        tl = lambda x: "~" + x[len(home):] if is_under(x, home) else x
                        extra = sorted({tl(t)} | {p + t[len(e):] for p, e in hits})
                        fs["denyWrite"] += [x for x in extra if x not in fs["denyWrite"]]
                        perms_deny += [f"Edit({x}/**)" for x in extra if f"Edit({x}/**)" not in perms_deny]
                        warn_git.append(f"{co}: {g[:-5]} has core.hooksPath={hp} inside a company folder; "
                                        f"write denied for {', '.join(extra)}")
                    else:
                        warn_git.append(f"{co}: {g[:-5]} has core.hooksPath={hp}; make sure the sandbox can't write it")
    s = {
        "$schema": "https://json.schemastore.org/claude-code-settings.json",
        "sandbox": {
            "enabled": True,
            "filesystem": fs,
            "network": {"allowedDomains": sorted(hosts)},
        },
        "permissions": {"deny": perms_deny},
        # MCP policy backstop (the wrapper's --strict-mcp-config is the primary control)
        "allowedMcpServers": [{"serverName": n} for n in mcp["mcpServers"]],
    }
    allow = (KUBECTL_RO_ALLOW if k else []) + [r for a in c["allowed_commands"] for r in (f"Bash({a})", f"Bash({a} *)")]
    if allow:
        # an explicit allow resolves before the auto-mode classifier; a deny anywhere still wins
        s["permissions"] = {"allow": allow, "deny": perms_deny}
    if not c["claudeai_connectors"]:
        s["disableClaudeAiConnectors"] = True
    if not c["chrome"]:
        s["deniedMcpServers"] = [{"serverName": "claude-in-chrome"}]
    leaks = [p["memory"]["name"] for p in parents_of(c, cfg) if p.get("memory")]
    if leaks:
        s["disabledMcpjsonServers"] = leaks
    if c["plugins_disable"]:
        s["enabledPlugins"] = {p: False for p in c["plugins_disable"]}
    return s, warn + warn_git


def mcp_denies(c, cfg):
    out = []
    for name in c["shared_mcp_allow"]:
        tools = list(DEFAULT_MCP_DENY.get(name, []))
        for t in cfg["shared_mcp_servers"][name].get("deny_tools", []):
            if t not in tools:
                tools.append(t)
        out += [f"mcp__{name}__{t}" for t in tools]
    return out


def python_path():
    for p in ("/usr/bin/python3", shutil.which("python3")):
        if p and os.path.exists(p):
            return p
    return "python3"


def guard_hook():
    cmd = ('COMPANY_ISOLATION_MAP="$HOME/%s" "%s" "$HOME/%s"'
           % (GUARD_MAP[2:], python_path(), GUARD[2:]))
    return {"matcher": "Read|Edit|Write|MultiEdit|NotebookEdit|Glob|Grep|Bash",
            "hooks": [{"type": "command", "command": cmd, "timeout": 15, "onFailure": "block"}]}


def ci_guard_hook():
    cmd = ('"%s" "$HOME/%s" "$HOME/%s"' % (python_path(), CI_GUARD[2:], GUARD_MAP[2:]))
    return {"matcher": "Bash",
            "hooks": [{"type": "command", "command": cmd, "timeout": 15, "onFailure": "block"}]}


def company_map(cfg, home):
    # read by company-guard.py (roots, settings) and ci-guard.py (ci_jobs)
    return {"companies": {c["id"]: {"roots": [expand(p, home) for p in all_paths(c)],
                                    "settings": f"{home}/{APP}/{c['id']}/settings.json",
                                    "ci_jobs": c["ci_jobs"]}
                          for c in cfg["companies"]}}


def baseline(cfg, home, scan):
    b = cfg["baseline"]
    company_paths = sorted({p for c in cfg["companies"] for p in all_paths(c)})
    ask_tools = b.get("unsandboxed_ask_tools", ["docker"])
    deny_read = CRED_DENY + CLAUDE_STATE_DENY_READ + b.get("extra_deny_read", []) + company_paths
    perms_deny = []
    for p in CRED_DENY:
        suffix = "" if p.endswith((".json", ".netrc", ".git-credentials")) else "/**"
        perms_deny.append(f"Read({p}{suffix})")
        perms_deny.append(f"Edit({p}{suffix})")
    for p in b.get("deny_paths", []):          # hidden from every session, file tools included
        deny_read.append(p)
        perms_deny += [f"Read({p}/**)", f"Edit({p}/**)"]
    for p in CLAUDE_STATE_PERMS:
        perms_deny += [f"Read({p})", f"Edit({p})"]
    # the agent must not rewrite its own guard rails or plant code that runs later
    perms_deny += ["Edit(~/.gitconfig)", "Edit(~/.config/git/**)", "Edit(~/.zshrc)",
                   f"Edit(~/{APP}/**)"]
    perms_deny += [f"Edit({p})" for p in GUARD_EDIT_HOME]
    perms_deny += scoped_plant_denies(cfg, home, scan)
    perms_deny += MERGE_DENY
    return {
        "sandbox": {
            "enabled": True,
            "failIfUnavailable": True,
            "allowUnsandboxedCommands": False,
            "autoAllowBashIfSandboxed": True,
            "excludedCommands": [f"{t} *" for t in ask_tools],
            "filesystem": {
                "denyRead": deny_read,
                "allowWrite": b.get("cache_write_paths", []),
                "denyWrite": [ENV_DIR, f"~/{APP}"],
            },
            "credentials": {"envVars": [{"name": v, "mode": "deny"} for v in
                                        [MEMORY_ENV] + b.get("deny_env_vars", [])]},
            "network": {
                "strictAllowlist": True,
                "allowLocalBinding": True,
                "allowedDomains": b.get("registries", []),
                # Go CLIs (gh, glab, terraform) verify TLS through trustd on macOS
                "allowMachLookup": ["com.apple.trustd.agent"],
            },
        },
        "permissions": {
            "deny": perms_deny,
            "ask": ["Bash(git push --force*)", "Bash(git push -f*)", "Bash(git push * --force*)",
                    "Bash(git push * -f*)", "Bash(git push * main)", "Bash(git push * master)"]
                   + [f"Bash({t} *)" for t in ask_tools],
        },
        # fail-closed guard: blocks company folders for any session that was not started
        # through that company's wrapper (plain `claude`, `zsh -c`, IDE agents, ...)
        # ci-guard: manual CI jobs run without a prompt only in a company's no_prompt_repos
        "hooks": {"PreToolUse": [guard_hook(), ci_guard_hook()]},
    }


def merge(base, add):
    """Deep merge: objects recurse, lists union (order kept), scalars from `add`."""
    if isinstance(base, dict) and isinstance(add, dict):
        out = dict(base)
        for k, v in add.items():
            out[k] = merge(base[k], v) if k in base else v
        return out
    if isinstance(base, list) and isinstance(add, list):
        out = list(base)
        for v in add:
            if v not in out:
                out.append(v)
        return out
    return add


def investigate(cfg):
    b = cfg["baseline"]
    paths = sorted({p for c in cfg["companies"] for p in all_paths(c)} | set(b.get("extra_deny_read", [])))
    deny = []
    for p in paths:
        deny += [f"Read({p}/**)", f"Edit({p}/**)"]
    s = {"$schema": "https://json.schemastore.org/claude-code-settings.json",
         "sandbox": {"enabled": True},
         "permissions": {"allow": ["WebFetch(domain:*)"], "deny": deny}}
    if not b.get("investigate_claudeai_connectors", True):
        s["disableClaudeAiConnectors"] = True
    return s


def gitconfigs(cfg):
    files, includes = {}, []
    for c in cfg["companies"]:
        if not c["git"]:
            continue
        body = [f"# {c['id']}: only the orgs/groups below use HTTPS + the company token.",
                "# Every other repo keeps its SSH remote and your normal key."]
        hosts_done = set()
        for g in c["git"]:
            h, user, env = g["host"], KIND[g["kind"]]["user"], g["env"]
            if h not in hosts_done:
                hosts_done.add(h)
                body += [f'[credential "https://{h}"]',
                         "\t# empty value resets earlier helpers (e.g. osxkeychain): tokens are never cached",
                         "\thelper ="]
            for org in g["orgs"]:
                body += [f'[url "https://{h}/{org}/"]',
                         f"\tinsteadOf = git@{h}:{org}/",
                         f"\tinsteadOf = ssh://git@{h}/{org}/",
                         f'[credential "https://{h}/{org}/"]',
                         f"\thelper = !~/.config/git/company/token-helper.sh {env} {user}"]
        files[c["id"]] = "\n".join(body) + "\n"
        for p in all_paths(c):
            includes.append((p, c["id"]))
    includes.sort(key=lambda x: (x[0].count("/"), x[0]))   # parents first, nested later (later wins)
    inc = [BEGIN]
    for p, co in includes:
        inc += [f'[includeIf "gitdir:{p}/"]', f"\tpath = ~/.config/git/company/{co}.gitconfig"]
    inc.append(END)
    return files, "\n".join(inc) + "\n"


TOKEN_HELPER = r'''#!/bin/sh
# git credential helper: prints the token direnv loaded for this company folder.
# Usage (gitconfig): helper = !~/.config/git/company/token-helper.sh <ENV_VAR> <username>
# Answers "get" only; ignores store/erase so nothing is written to disk or Keychain.
var="$1"; user="$2"; action="$3"
[ "$action" = "get" ] || exit 0
case "$var" in *[!A-Za-z0-9_]*|"") exit 0 ;; esac
eval "tok=\${$var:-}"
[ -n "$tok" ] || exit 0
printf 'username=%s\npassword=%s\n' "$user" "$tok"
'''

LAUNCH = r'''# company-isolation launcher (generated; sourced from ~/.zshrc)
# direnv exports COMPANY_ISOLATION_ID inside a company folder. The wrapper then starts
# Claude Code with that company's settings (--settings, a trusted scope) and ONLY that
# company's MCP servers (--strict-mcp-config): user-level MCPs in ~/.claude.json, plugin
# MCPs and every .mcp.json (including parent folders) are skipped.
_ci_dir="$HOME/.config/company-isolation"

claude() {
  local co="${COMPANY_ISOLATION_ID:-}"
  if [[ -z "$co" ]]; then
    command claude "$@"; return
  fi
  local d="$_ci_dir/$co"
  if [[ ! -r "$d/settings.json" || ! -r "$d/mcp.json" ]]; then
    print -u2 "company-isolation: missing $d/settings.json or mcp.json; refusing to start (run install.sh)"
    return 1
  fi
  # --mcp-config takes several files, so it must be followed by another flag (never by "$@",
  # or a prompt like `claude "fix it"` would be read as a config file name).
  local -a extra=(--settings "$d/settings.json" --mcp-config "$d/mcp.json" --strict-mcp-config)
  [[ -e "$d/no-chrome" ]] && extra+=(--no-chrome)
  # this company's git rules (HTTPS + token helper for its own orgs only) for every git call in
  # the session, also outside its folders (scratchpad and $TMPDIR clones), where the
  # ~/.gitconfig includeIf does not apply. local -x: only this claude process gets it.
  local gcf="$HOME/.config/git/company/$co.gitconfig"
  if [[ -r "$gcf" && -z "${GIT_CONFIG_COUNT:-}" ]]; then
    local -x GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0="$gcf"
  fi
  # sandbox cannot write ~/Library/Caches/golangci-lint; set here (not in .envrc), like GIT_CONFIG_*
  local -x GOLANGCI_LINT_CACHE="$HOME/.cache/company-isolation/$co/golangci-lint"
  if [[ -d "$d/bin" ]]; then
    # this company's read-only tool wrappers (kubectl-ro) go first on PATH, for its sessions only
    env PATH="$d/bin:$PATH" claude "${extra[@]}" "$@"
  else
    command claude "${extra[@]}" "$@"
  fi
}

# Unrestricted-network research session: no company code, tokens or company MCPs.
claude-investigate() {
  local dir="__INVESTIGATE_DIR__"
  mkdir -p "$dir"
  # `env` runs the real claude binary (not this wrapper) without any company secrets
  ( cd "$dir" || exit 1
    env -u GH_TOKEN -u GITLAB_TOKEN -u BITBUCKET_TOKEN -u COMPANY_MEMORY_TOKEN \
        -u AWS_PROFILE -u AWS_REGION -u AWS_CONFIG_FILE -u AWS_SHARED_CREDENTIALS_FILE -u KUBECONFIG \
        -u COMPANY_ISOLATION_ID -u GH_CONFIG_DIR -u GLAB_CONFIG_DIR -u GOLANGCI_LINT_CACHE \
        -u GIT_CONFIG_COUNT -u GIT_CONFIG_KEY_0 -u GIT_CONFIG_VALUE_0 \
        -u DIRENV_DIFF -u DIRENV_DIR -u DIRENV_FILE -u DIRENV_WATCHES \
      claude --settings "$_ci_dir/investigate-settings.json" \
        --mcp-config "$_ci_dir/investigate-mcp.json" --strict-mcp-config "$@" )
}
'''


def write(out, rel, content, mode=0o644):
    p = os.path.join(out, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w") as f:
        f.write(content if isinstance(content, str) else json.dumps(content, indent=2) + "\n")
    os.chmod(p, mode)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("config"); ap.add_argument("out")
    ap.add_argument("--home", default=os.path.expanduser("~"))
    ap.add_argument("--user-settings")
    ap.add_argument("--scan", action="store_true")
    a = ap.parse_args()
    cfg = load(a.config)
    out, home = a.out, a.home
    global HOME
    HOME = home
    warnings = []
    manifest = {"companies": {}, "zshrc_block": True}

    base = baseline(cfg, home, a.scan)
    write(out, f"{APP}/baseline-fragment.json", base)
    cur = {}
    if a.user_settings and os.path.exists(a.user_settings):
        cur = json.load(open(a.user_settings))
    pre = cur.get("hooks", {}).get("PreToolUse")
    if isinstance(pre, list):   # replace an older guard entry instead of stacking two
        cur["hooks"]["PreToolUse"] = [h for h in pre if "company-guard.py" not in json.dumps(h)
                                      and "ci-guard.py" not in json.dumps(h)]
    merged = merge(cur, base)
    al = merged.get("permissions", {}).get("allow")
    if al:
        keep = [r for r in al if not re.match(r"Bash\((glab mr merge|gh pr merge)", r)]
        if len(keep) != len(al):
            warnings.append("removed glab/gh merge allow rules from ~/.claude/settings.json (merges are denied)")
            merged["permissions"]["allow"] = keep
    # approving project .mcp.json servers account-wide would load a parent's memory server in
    # a nested company folder; the wrapper's --strict-mcp-config makes it unnecessary
    if merged.pop("enabledMcpjsonServers", None) is not None:
        warnings.append("removed enabledMcpjsonServers from ~/.claude/settings.json")
    if merged.get("enableAllProjectMcpServers"):
        warnings.append("~/.claude/settings.json has enableAllProjectMcpServers=true; set it to false")
    write(out, ".claude/settings.json", merged)
    write(out, f"{APP}/company-map.json", company_map(cfg, home))
    for f in ("company-guard.py", "ci-guard.py"):
        write(out, f"{APP}/{f}", open(os.path.join(os.path.dirname(os.path.abspath(__file__)), f)).read())

    for c in cfg["companies"]:
        co = c["id"]
        s, w = company_settings(c, cfg, home, a.scan)
        warnings += w
        write(out, f"{APP}/{co}/settings.json", s)
        write(out, f"{APP}/{co}/mcp.json", company_mcp(c, cfg), 0o600)
        if not c["chrome"]:
            write(out, f"{APP}/{co}/no-chrome", "")
        write(out, f"{APP}/{co}/envrc-block", company_env_block(c))
        if c.get("kubectl_readonly"):
            write(out, f"{APP}/{co}/bin/kubectl-ro", kubectl_ro_wrapper(c, home, warnings), 0o755)
        manifest["companies"][co] = {"envrc_dirs": all_paths(c),
                                     "token_files": sorted({g["token_file"] for g in c["git"]}
                                                           | ({c["memory"]["token_file"]} if c.get("memory", {}).get("token_file") else set())),
                                     "cli_dirs": [f"~/.cache/company-isolation/{co}/{KIND[g['kind']]['cli_dir'][1]}"
                                                  for g in c["git"] if KIND[g["kind"]]["cli_dir"]]
                                                  + [f"~/.cache/company-isolation/{co}/golangci-lint"],
                                     "kubectl_readonly": ({kk: c["kubectl_readonly"][kk] for kk in ("context", "kubeconfig", "api_hosts")}
                                                          if c.get("kubectl_readonly") else None),
                                     "allowed_commands": c["allowed_commands"],
                                     "ci_jobs": c["ci_jobs"],
                                     "repo_git_write": c["repo_git_write"],
                                     "needs": sorted({ {"github": "gh", "gitlab": "glab"}.get(g["kind"], "git") for g in c["git"]})}

    write(out, f"{APP}/investigate-settings.json", investigate(cfg))
    write(out, f"{APP}/investigate-mcp.json", {"mcpServers": cfg.get("investigate_mcp_servers", {})})
    write(out, f"{APP}/launch.zsh",
          LAUNCH.replace("__INVESTIGATE_DIR__", cfg["baseline"].get("investigate_dir", "~/investigations").replace("~", "$HOME", 1)))
    gfiles, inc = gitconfigs(cfg)
    for co, body in gfiles.items():
        write(out, f".config/git/company/{co}.gitconfig", body)
    write(out, ".config/git/company/token-helper.sh", TOKEN_HELPER, 0o755)
    write(out, f"{APP}/gitconfig-block", inc)
    write(out, f"{APP}/zshrc-block",
          f"{BEGIN}\n[ -f \"$HOME/{APP}/launch.zsh\" ] && source \"$HOME/{APP}/launch.zsh\"\n{END}\n")
    write(out, f"{APP}/manifest.json", manifest)
    for w in sorted(set(warnings)):
        print("WARN:", w, file=sys.stderr)
    print(f"generated into {out}")


if __name__ == "__main__":
    main()
