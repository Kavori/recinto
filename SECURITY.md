# Security policy

## Report a vulnerability

Report a vulnerability in private. On the page of this repository on GitHub, open the **Security**
tab and select **Report a vulnerability**. GitHub describes the steps in
[Privately reporting a security vulnerability](https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability).

Do not open a public issue for a vulnerability. Do not put a real token, a host name or the data of
a company in a report.

This is a personal project with no support promise, so no response time is promised.

## Supported versions

Only the newest version gets a security fix. The [changelog](CHANGELOG.md) lists the versions.

## What to report

- A way for Recinto itself to print a secret, or to write it to a file that other users can read.
- A way for one environment to get the code or the credentials of another one, when Recinto causes it.
- A step that does something that its page does not say.

[Limits of the isolation](docs/limits.md) lists what Recinto does not protect against. An item of
that list is known. A report that shows a worse effect than the page describes is welcome.

Report a fault in Lima, Orca, Claude Code, GitHub or GitLab to the owner of that product.
