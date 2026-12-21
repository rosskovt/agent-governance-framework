# Contributing

Bug reports, unclear docs and gate proposals are welcome. This is a personal project with occasional updates. I can’t promise a response time, a merge or a release date. Please use the [private reporting route](SECURITY.md) for security issues.

## Pull requests

- Keep each PR small and focused: one problem, one change.
- Every gate must trace to a real incident. Link the case study under
  [curriculum/case-studies/](curriculum/case-studies/) that the gate would have
  caught in time. A gate without a scar is ceremony.
- Run `bash scripts/verify-framework.sh` before you open the PR. It must print
  `FRAMEWORK VERIFIED`.
- Keep every file under 400 lines. Split long content into linked pages.
- Use absolute dates (`2026-11-16`), never relative ones.
- No project-specific names, paths, email addresses, or model slugs. The
  verifier's ban-list rejects them.
- Relative links must point at files that exist.

## License

The MIT license covers this project and every contribution. See [LICENSE](LICENSE).
