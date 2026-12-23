# dev-python/mcp bump hints

- Upstream pins httpx2/httpcore2 == 2.12.0 in uv.lock, but Gentoo only has
  httpx2 >= 2.16. Those create the SSL context eagerly in
  AsyncHTTPTransport.__init__, and ssl.get_default_verify_paths() calls
  os.path.isfile, which BlockBuster flags as a blocking os.stat call. The
  oauth browser tests and every SDK client factory (create_mcp_http_client,
  oauth _http.py send) hit it. tests-blockbuster-ssl-stat.patch allows
  os.stat for those frames; re-check its line numbers and the list of
  client-creating frames against the new source on every bump.
- The logfire patch (tests-optional-logfire.patch) must be re-checked
  against the new tests/ tree: new test files may import logfire at module
  level and need either a new hunk or an EPYTEST_IGNORE entry.
- This host has no `test` in FEATURES, so a plain `emerge -1` does not run
  the test suite. Validate with `FEATURES=test ebuild <ebuild> compile test`
  after installing the test BDEPEND packages (they are not pulled in by a
  no-test emerge of an already-installed version).
- The mcp CLI has no `--version` flag (only a `version` subcommand), but the
  overlay smoke test runs `<command> --version` on every installed binary.
  cli-add-version-flag.patch adds the flag as a typer callback; re-check it
  applies against the new src/mcp/cli/cli.py app definition on every bump.
