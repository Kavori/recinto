# Changelog

## 0.1.0

The first public version.

- `recinto-bootstrap` builds and maintains one Lima VM for each company, from a YAML definition that
  holds no secrets.
- `recinto-orca-sync` brings the Orca server of each running VM to the version of the desktop app.
- The coder role works with GitLab. The scripts also have a GitHub path for it, with no record of
  a test. The ops role supports GitLab only.
- [Test status](docs/test-status.md) says what ran, and [Limits of the isolation](docs/limits.md)
  says what Recinto does not protect against.
