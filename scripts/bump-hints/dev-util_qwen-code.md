# dev-util/qwen-code

## 0.31.0 (2026-12-22)

- Upstream switched the build to the native TypeScript 7 compiler: the root
  package.json gained a `typescript-7: npm:typescript@7.0.2` devDependency, and
  the hoisted `node_modules/.bin/tsc` resolves to its static Go binary. The
  0.31.0 source does not type-check with typescript 5.8.3 (ReadableStream
  async-iteration and related errors in packages/core), so do not relink
  .bin/tsc back to typescript 5.8.3.
- That static binary trips the sandbox's ptrace tracer (libsandbox trace.c):
  when a dynamic process execve's a static binary, the hook forks a tracer and
  the child PTRACE_TRACEMEs; on failure the child aborts with SIGABRT and no
  output. Under usersandbox this killed the node wrapper intermittently (2 of
  2 builds at 0.31.0, never in isolated runs). The ebuild now retries the
  recursive build up to 5 times; incremental builds make retries cheap.
- `node-pty` dropped out of the 0.31.0 lockfile but the bundle still
  externalises it and the ebuild installs it separately; keep node-pty@1.1.0
  and its runtime dep node-addon-api@7.1.1 in NPM_PKGS even though
  scripts/npm-deps.py no longer emits them.

## 0.31.1 (2026-12-26)

- The retry loop from 0.31.0 was dead: `edo` ends with `die -n`, which only
  returns when `PORTAGE_NONFATAL` is set, i.e. inside `nonfatal`. In an `if`
  condition `die -n` is fatal, so the first SIGABRT killed the phase and the
  log showed no "Retrying" line. Wrap it as `nonfatal edo ...`.
- With that fixed, `--workspace-concurrency=2` still failed all 5 attempts
  (3-10 packages per attempt, then a different SIGABRT). Serialising to
  `--workspace-concurrency=1` and raising the limit to 10 attempts passed
  on the second attempt from the preserved work directory; resuming with
  `ebuild ... compile` keeps the built packages. Expect to need this again.
