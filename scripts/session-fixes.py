#!/usr/bin/env python3
"""Git and CI fixes for company sessions, applied to every company in company-map.json.

For hand-built installs that keep the company map, settings and launcher under ~/.claude (the
layout install.sh replaced). Installs made with install.sh get the same through repo_git_write,
ci_jobs and a re-run of install.sh.

  python3 session-fixes.py [--company CO ...] [--ci-policy FILE]     dry run (writes nothing)
  APPLY=1 python3 session-fixes.py ...                                apply, with backups
  python3 session-fixes.py rollback TS                                show the restore; APPLY=1 to do it

What it does (each part is idempotent; a second run reports 0 changes):
  1. user settings: deny `glab mr merge*` and `gh pr merge*`, remove any merge allow, and make sure
     the ci-guard PreToolUse hook (onFailure: block) is installed.
  2. ci-guard.py installed next to the company guard (hooks dir).
  3. company-map.json: companies.<co>.ci_jobs from --ci-policy, only for companies that have no
     ci_jobs yet (existing policies are kept as they are).
  4. each company's settings: allowWrite for every own repository's .git (fetch, commit from
     worktrees), denyWrite for .git/hooks, .git/config, .git/config.worktree, .git/modules,
     .git/worktrees/<n>/config.worktree, plus any absolute core.hooksPath or include.path target
     that lies inside a company folder. Merge allow rules are removed.
  5. launcher: a per-session include of ~/.config/git/company/<co>.gitconfig (GIT_CONFIG_COUNT).

Nothing else is changed: deny rules, tokens, cloud identities and repository files stay as they are.
Paths can be changed with --map, --user-settings, --launcher, --hooks-dir, --gitconfig-dir.
"""
import argparse, datetime, difflib, json, os, shutil, subprocess, sys

HOME = os.path.expanduser("~")
HOME_REAL = os.path.realpath(HOME)
SUF = "bak-sessfix"
MERGE_DENY = ["Bash(glab mr merge*)", "Bash(gh pr merge*)"]
PRUNE = {"node_modules", ".venv", "venv", "vendor", ".terraform", "Pods", ".next"}
ANCHOR = "  extra+=(--strict-mcp-config --no-chrome)\n"
BLOCK = ("  # this company's git rules (HTTPS + token helper for its orgs only) for every git call in\n"
         "  # the session, also outside the company folder (scratchpad, $TMPDIR clones). local -x: only\n"
         "  # the claude process gets it. Other companies' orgs get no helper, so no token crosses.\n"
         "  local gcf=\"$HOME/.config/git/company/$co.gitconfig\"\n"
         "  if [[ -r \"$gcf\" && -z \"${GIT_CONFIG_COUNT:-}\" ]]; then\n"
         "    local -x GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0=\"$gcf\"\n"
         "  fi\n")


def say(*a):
    print(*a, flush=True)


def die(msg):
    sys.stderr.write(f"STOP: {msg}\n")
    sys.exit(1)


def exp(p):
    return os.path.expanduser(p)


def tilde(p):
    for h in (HOME, HOME_REAL):
        if p.startswith(h + "/"):
            return "~/" + p[len(h) + 1:]
    return p


def real_loose(p):
    """realpath of the deepest existing ancestor, plus the rest (the target may not exist)."""
    p, rest = os.path.abspath(p), []
    while not os.path.exists(p) and os.path.dirname(p) != p:
        p, tail = os.path.dirname(p), os.path.basename(p)
        rest.insert(0, tail)
    return os.path.join(os.path.realpath(p), *rest)


def inside(p, root, fold=False):
    a, b = (p.lower(), root.lower()) if fold else (p, root)
    return a == b or a.startswith(b.rstrip("/") + "/")


def git_cfg(f, *keys):
    """values of keys in one config FILE only (no includes, no env)."""
    if not os.path.isfile(f):
        return []
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env["GIT_CONFIG_NOSYSTEM"] = "1"
    out = []
    for k in keys:
        r = subprocess.run(["git", "config", "--file", f, "--get-regexp", k], capture_output=True, text=True, env=env)
        out += [(l.partition(" ")[0], l.partition(" ")[2].strip()) for l in r.stdout.splitlines() if l.strip()]
    return out


def load(p):
    with open(p) as f:
        return json.load(f)


def dump(o):
    return json.dumps(o, indent=2, ensure_ascii=False) + "\n"


def addu(lst, items):
    lst = list(lst or [])
    for i in items:
        if i not in lst:
            lst.append(i)
    return lst


def no_merge(lst):
    return [x for x in (lst or []) if not (x.startswith("Bash(glab mr merge") or x.startswith("Bash(gh pr merge"))]


class Plan:
    def __init__(self, apply, ts):
        self.apply, self.ts, self.changes, self.manifest = apply, ts, [], {}

    def stage(self, target, new_text, mode=0o644, old_obj=None, new_obj=None):
        old_text = open(target).read() if os.path.isfile(target) else None
        same = (old_obj == new_obj) if old_obj is not None and new_obj is not None else (old_text == new_text)
        if same:
            say(f"= {tilde(target)} (unchanged)")
            return
        self.changes.append(target)
        if old_text is None:
            say(f"+ {tilde(target)} ({new_text.count(chr(10))} lines, new)")
        else:
            say(f"~ {tilde(target)}")
            a = dump(old_obj) if old_obj is not None else old_text
            for l in list(difflib.unified_diff(a.splitlines(), new_text.splitlines(), lineterm="", n=1))[2:]:
                say("    " + l)
        if self.apply:
            os.makedirs(os.path.dirname(target), exist_ok=True)
            b = f"{target}.{SUF}-{self.ts}"
            if old_text is not None:
                shutil.copy2(target, b)
                os.chmod(b, 0o600)
                self.manifest[target] = b
            else:
                self.manifest[target] = None
            tmp = target + ".sessfix-tmp"
            with open(tmp, "w") as f:
                f.write(new_text)
            os.chmod(tmp, mode if old_text is None else (os.stat(target).st_mode & 0o777))
            os.replace(tmp, target)


def find_git_dirs(roots, skip):
    """main repositories (.git folders) under roots, depth <= 6, skipping nested companies."""
    found = []
    for r in roots:
        if not os.path.isdir(r):
            continue
        base = r.rstrip("/").count("/")
        for d, subs, _ in os.walk(r):
            if any(inside(d, s) for s in skip):
                subs[:] = []
                continue
            keep = []
            for s in sorted(subs):
                p = os.path.join(d, s)
                if s == ".git":
                    if p.count("/") - base <= 6 and not any(inside(p, x) for x in skip):
                        found.append(p)
                elif s not in PRUNE and not os.path.islink(p) and p.count("/") - base < 6:
                    keep.append(s)
            subs[:] = keep
    out = []
    for g in found:
        if g not in out:
            out.append(g)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cmd", nargs="?", default="plan", choices=["plan", "rollback"])
    ap.add_argument("ts", nargs="?")
    ap.add_argument("--company", action="append", help="limit to these companies (default: all in the map)")
    ap.add_argument("--ci-policy", help="JSON {company: {no_prompt_repos: [...], prompt_repos: [...]}}")
    ap.add_argument("--map", default=os.path.join(HOME, ".claude/company-map.json"))
    ap.add_argument("--user-settings", default=os.path.join(HOME, ".claude/settings.json"))
    ap.add_argument("--launcher", default=os.path.join(HOME, ".claude/company-launch.zsh"))
    ap.add_argument("--hooks-dir", default=os.path.join(HOME, ".claude/hooks"))
    ap.add_argument("--gitconfig-dir", default=os.path.join(HOME, ".config/git/company"))
    ap.add_argument("--manifest-dir", default=os.path.join(HOME, ".claude/session-fixes"))
    for part in ("merge-deny", "ci-hook", "git-write", "git-include"):
        ap.add_argument(f"--no-{part}", action="store_true")
    a = ap.parse_args()
    apply = os.environ.get("APPLY") == "1"

    if a.cmd == "rollback":
        if not a.ts:
            die("usage: session-fixes.py rollback <ts>")
        mf = os.path.join(a.manifest_dir, f"{a.ts}.json")
        if not os.path.isfile(mf):
            die(f"no manifest {tilde(mf)}")
        for t, b in load(mf).items():
            if b:
                say(f"< restore {tilde(t)}")
                if apply:
                    shutil.copy2(b, t)
                    os.remove(b)
            else:
                say(f"- remove {tilde(t)} (new file)")
                if apply and os.path.exists(t):
                    os.remove(t)
        if apply:
            os.remove(mf)
            say("rolled back; restart the companies' Claude sessions")
        else:
            say("dry run; add APPLY=1")
        return

    for t in ("git",):
        if not shutil.which(t):
            die(f"missing {t}")
    for f in (a.map, a.user_settings):
        if not os.path.isfile(f):
            die(f"missing {f}")
    here = os.path.dirname(os.path.abspath(__file__))
    hook = next((p for p in (os.path.join(here, "ci-guard.py"), os.path.join(here, "..", "lib", "ci-guard.py"))
                 if os.path.isfile(p)), None)
    if not a.no_ci_hook and not hook:
        die("ci-guard.py not found next to this script or in ../lib")
    cmap = load(a.map)
    comps = cmap.get("companies") or die("company map has no companies")
    sel = a.company or list(comps)
    for co in sel:
        if co not in comps:
            die(f"{co} is not in {tilde(a.map)}")
    policy = load(a.ci_policy) if a.ci_policy else {}
    for co, p in policy.items():
        if co not in comps:
            die(f"--ci-policy names {co}, which is not in the map")
        if set(p) - {"no_prompt_repos", "prompt_repos"} or not all(
                isinstance(v, list) and all(isinstance(x, str) and x for x in v) for v in p.values()):
            die(f"--ci-policy {co}: only no_prompt_repos/prompt_repos lists of globs")
        if "*" in p.get("no_prompt_repos", []):
            die(f"--ci-policy {co}: '*' in no_prompt_repos would skip the prompt everywhere")
    roots = {co: [os.path.realpath(exp(r)) for r in c.get("roots", [])] for co, c in comps.items()}
    ts = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    plan = Plan(apply, ts)
    warn = []
    say(f"== session fixes for {', '.join(sel)} ({'APPLY' if apply else 'dry run'})")

    # ---- per company inspection ------------------------------------------------------------
    say("[checks]")
    r = subprocess.run(["git", "--version"], capture_output=True, text=True).stdout.split()
    say(f"  git {r[2] if len(r) > 2 else '?'} (GIT_CONFIG_COUNT needs 2.31+)")
    us = load(a.user_settings)
    for co in sel:
        c = comps[co]
        sp = exp(c.get("settings", ""))
        if not os.path.isfile(sp):
            warn.append(f"{co}: settings file {tilde(sp)} missing; company skipped")
            continue
        s = load(sp)
        hosts = (s.get("sandbox", {}).get("network", {}) or {}).get("allowedDomains", []) or []
        gc = os.path.join(a.gitconfig_dir, f"{co}.gitconfig")
        sections = git_cfg(gc, r"^url\..*\.insteadof$", r"^credential\..*\.helper$")
        orgs = sorted({k.split(".", 1)[1].rsplit(".", 1)[0] for k, v in sections if k.startswith("credential.") and v})
        if not os.path.isfile(gc):
            warn.append(f"{co}: no company gitconfig {tilde(gc)}; sessions get no per-session git config")
        elif not orgs:
            warn.append(f"{co}: {tilde(gc)} has no credential helper for any org (no token configured); include is a no-op")
        allp = (us.get("permissions", {}).get("deny", []) or []) + (s.get("permissions", {}).get("deny", []) or [])
        aws = any(x.startswith("Bash(aws") for x in allp)
        say(f"  {co}: git hosts {[h for h in hosts if h in ('gitlab.com', 'github.com', 'bitbucket.org')]}; "
            f"gitconfig helpers for {orgs or 'none'}; Bash(aws*) deny {'yes' if aws else 'NO'}; "
            f"ci_jobs {'set' if c.get('ci_jobs') else 'none (ci-guard asks)'}")

    # ---- user baseline ---------------------------------------------------------------------
    say("")
    say("== changes")
    if not (a.no_merge_deny and a.no_ci_hook):
        nu = json.loads(json.dumps(us))
        perms = nu.setdefault("permissions", {})
        if not a.no_merge_deny:
            perms["deny"] = addu(perms.get("deny"), MERGE_DENY)
            if "allow" in perms:
                perms["allow"] = no_merge(perms["allow"])
        if not a.no_ci_hook:
            pre = nu.setdefault("hooks", {}).setdefault("PreToolUse", [])
            if not any("ci-guard.py" in json.dumps(h) for h in pre):
                py = shutil.which("python3") or sys.executable
                cmd = f'"{py}" "{tilde(a.hooks_dir).replace("~", "$HOME", 1)}/ci-guard.py" "{tilde(a.map).replace("~", "$HOME", 1)}"'
                pre.append({"matcher": "Bash", "hooks": [{"type": "command", "command": cmd, "timeout": 15, "onFailure": "block"}]})
        plan.stage(a.user_settings, dump(nu), old_obj=us, new_obj=nu)
    if not a.no_ci_hook:
        plan.stage(os.path.join(a.hooks_dir, "ci-guard.py"), open(hook).read(), 0o755)
        nm = json.loads(json.dumps(cmap))
        for co in sel:
            if co in policy and not comps[co].get("ci_jobs"):
                nm["companies"][co]["ci_jobs"] = {"no_prompt_repos": policy[co].get("no_prompt_repos", []),
                                                  "prompt_repos": policy[co].get("prompt_repos", [])}
            elif co in policy:
                say(f"  {co}: ci_jobs already set, kept as is")
        plan.stage(a.map, dump(nm), old_obj=cmap, new_obj=nm)

    # ---- company settings ------------------------------------------------------------------
    repo_report = []
    for co in sel:
        sp = exp(comps[co].get("settings", ""))
        if not os.path.isfile(sp):
            continue
        s = load(sp)
        ns = json.loads(json.dumps(s))
        if not a.no_merge_deny and "allow" in ns.get("permissions", {}):
            ns["permissions"]["allow"] = no_merge(ns["permissions"]["allow"])
        if not a.no_git_write:
            skip = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
            gds = find_git_dirs(roots[co], skip)
            aw, dw = [], []
            for g in gds:
                tg = tilde(g)
                aw.append(tg)
                dw += [f"{tg}/hooks", f"{tg}/config", f"{tg}/config.worktree", f"{tg}/modules"]
                cfgs = [os.path.join(g, "config"), os.path.join(g, "config.worktree")]
                wt = os.path.join(g, "worktrees")
                for w in sorted(os.listdir(wt)) if os.path.isdir(wt) else []:
                    if os.path.isdir(os.path.join(wt, w)):
                        dw.append(f"{tg}/worktrees/{w}/config.worktree")
                        cfgs.append(os.path.join(wt, w, "config.worktree"))
                for f in cfgs:
                    for k, v in git_cfg(f, r"^core\.hookspath$", r"^include\.path$", r"^includeif\..*\.path$"):
                        top = os.path.dirname(g)
                        what = f"{tilde(top)}: {k}={v} (in {os.path.relpath(f, g)})"
                        if not (v.startswith("/") or v.startswith("~")):
                            if k == "core.hookspath" and not v.rstrip("/").startswith(".husky"):
                                warn.append(f"{co}: {what}: relative path outside .husky; it is inside the repository")
                            continue
                        t = real_loose(os.path.normpath(exp(v)))
                        owners = [o for o, rs in roots.items() for r2 in rs if inside(t, r2, fold=True)]
                        if owners:
                            # deny the target (as written and in the company folder's own case)
                            canon = [t]
                            for o in owners:
                                for r2 in roots[o]:
                                    if inside(t, r2, fold=True):
                                        canon.append(r2 + t[len(r2):])
                            for o in set(owners) | {co}:
                                if o in sel:
                                    plan_extra.setdefault(o, [])
                                    plan_extra[o] += [tilde(x) for x in canon]
                            warn.append(f"{co}: {what}: points inside {'/'.join(sorted(set(owners)))}'s folder; "
                                        f"write denied for {', '.join(sorted({tilde(x) for x in canon}))}"
                                        f"{'' if os.path.exists(t) else ' (target does not exist)'}")
                        else:
                            warn.append(f"{co}: {what}: outside every company folder (not writable by sessions)")
            repo_report.append((co, len(gds)))
            fs = ns.setdefault("sandbox", {}).setdefault("filesystem", {})
            if aw:
                fs["allowWrite"] = addu(fs.get("allowWrite"), aw)
                fs["denyWrite"] = addu(fs.get("denyWrite"), dw)
            pending[co] = (sp, s, ns)
        else:
            pending[co] = (sp, s, ns)
    for co, (sp, s, ns) in pending.items():
        extra = plan_extra.get(co)
        if extra:
            fs = ns.setdefault("sandbox", {}).setdefault("filesystem", {})
            fs["denyWrite"] = addu(fs.get("denyWrite"), extra)
        plan.stage(sp, dump(ns), old_obj=s, new_obj=ns)

    # ---- launcher --------------------------------------------------------------------------
    if not a.no_git_include:
        if not os.path.isfile(a.launcher):
            warn.append(f"launcher {tilde(a.launcher)} missing; per-session git config not added")
        else:
            t = open(a.launcher).read()
            if "GIT_CONFIG_VALUE_0" not in t:
                if t.count(ANCHOR) != 1:
                    die("launcher layout unexpected (anchor not found once)")
                t = t.replace(ANCHOR, ANCHOR + BLOCK, 1)
            plan.stage(a.launcher, t)

    # ---- repo-level rules (report only) ----------------------------------------------------
    say("")
    say("[repositories per company]")
    for co, n in repo_report:
        say(f"  {co}: {n} repositories get .git write access")
    say("[repo-level deny rules (left as they are)]")
    hits = 0
    for co in sel:
        if a.no_git_write:
            break
        skip = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
        for g in find_git_dirs(roots[co], skip):
            rs = os.path.join(os.path.dirname(g), ".claude/settings.json")
            if os.path.isfile(rs):
                try:
                    d = load(rs).get("permissions", {}).get("deny", []) or []
                except (ValueError, OSError):
                    continue
                h = [x for x in d if any(k in x for k in ("glab mr merge", "glab ci", "gh pr merge", "state.json"))]
                if h:
                    hits += 1
                    say(f"  {co}: {tilde(rs)}: {'  '.join(h)}")
    if not hits:
        say("  none")
    say("")
    say("[warnings]")
    for w in warn or ["none"]:
        say(f"  ! {w}" if warn else "  none")
    say("")
    if apply:
        if plan.manifest:
            os.makedirs(a.manifest_dir, exist_ok=True)
            with open(os.path.join(a.manifest_dir, f"{ts}.json"), "w") as f:
                f.write(dump(plan.manifest))
            say(f"applied ({len(plan.changes)} change(s)). rollback: APPLY=1 python3 {sys.argv[0]} rollback {ts}")
            say("next: restart each company's Claude sessions (new terminal, cd to the company folder, claude)")
        else:
            say("applied (0 change(s)); nothing to roll back")
    else:
        say(f"{len(plan.changes)} change(s). Dry run only, nothing written. Apply with: APPLY=1 python3 {sys.argv[0]}")


plan_extra, pending = {}, {}

if __name__ == "__main__":
    main()
