# BeeCount Project Skills

BeeCount's release, HTML design, PR, isolated QA, and cleanup workflows are maintained alongside the project.

## One Source, Two Client Entries

| Content | Location |
|---|---|
| Release Workflow Source | `.agents/skills/beecount-release/` |
| Isolated QA Source | `.agents/skills/isolated-app-cloud-qa/` |
| PR QA Evidence Source | `.agents/skills/beecount-pr-qa-evidence/` |
| Development Workflow Source | `.agents/skills/beecount-delivery/`, connecting design, PR, evidence, and cleanup |
| Codex Project Discovery | `.agents/skills/<name>/SKILL.md`, reads source directly |
| Claude Code Project Discovery | `.claude/skills/<name>`, relative link to the same source |

After cloning BeeCount, enter the repository and start a new session. Codex can use `$beecount-release`, `$isolated-app-cloud-qa`, and `$beecount-pr-qa-evidence`, while Claude Code can use slash commands with the same names. You can also select them automatically per task.

BeeCount project rules are centralized in `AGENTS.md`, and `CLAUDE.md` references it via `@AGENTS.md`. Both entries are distributed with the repository and can be read directly by new clones and worktrees. Run `python3 scripts/agents/project_skills.py bootstrap` to check project skill entries and install managed instruction blocks for workspaces using local instruction files.

Skills use standard `name` / `description` frontmatter, relative references, and optional Codex UI metadata. The workflow body does not rely on client-specific interactive tools and does not install MCPs, hooks, or plugins; authorization is decided based on current user requests. Reading a skill does not mean release or QA has been executed.

Both Codex and Claude Code support project skill directories and directory symlinks, based on: [Codex Official Docs](https://developers.openai.com/codex/skills/) and [Claude Code Official Docs](https://code.claude.com/docs/en/skills). Environments that do not support symlinks must enable Git/system symlink support; do not just copy SKILL.md and omit references.

## Use in Cloud / Website

These skills can be used across BeeCount family repositories. The source is centrally maintained in BeeCount, and the installer references the source directory into the specified project's skill directory.

```sh
python3 scripts/agents/project_skills.py install --project ../BeeCount-Cloud
python3 scripts/agents/project_skills.py install --project ../BeeCount-Website
```

When running outside the BeeCount repository, use the actual script path; for a custom source checkout, pass `--source-repo <BeeCount-directory>`. Worktree installation requires specifying the real target project path, without assuming adjacent worktree directories.

Cloud / Website references are local installations and do not commit cross-repository symlinks. The installer adds its created paths to the repository's `.git/info/exclude`, without modifying existing `.claude` settings, authentication, or other skills. Cloning a standalone Cloud/Website repository will not automatically clone BeeCount or install globally; run the above commands when these workflows are needed.

## Update, Verification, and Uninstallation

```sh
python3 scripts/agents/project_skills.py install --project <project-directory> --dry-run
python3 scripts/agents/project_skills.py status --project <project-directory>
python3 scripts/agents/project_skills.py uninstall --project <project-directory>
```

After updating the same source checkout, each client continues to read the latest source code. To switch source checkouts, run `install --source-repo ...` again; only links owned by the installer and unmodified by the user will be replaced. Native directories, user-existing different links, or contents are refused from being overwritten.

Installation receipts are saved in the target project's Git metadata and are not committed. `uninstall` only removes links that still match the receipt, keeping the source directory, repository-tracked Claude bridges, and user data; local exclude rules are retained. After cleaning up cross-repo installations, the source BeeCount native skills still belong to the project source.

## Migrating from Old Global Installations

First complete the project installation, verify the project entries for both clients, and then explicitly migrate away the old global copies:

```sh
python3 scripts/agents/project_skills.py migrate-global --project <installed-project-directory> --dry-run
python3 scripts/agents/project_skills.py migrate-global --project <installed-project-directory>
```

Only BeeCount's old `beecount-release` / `release` / `isolated-app-cloud-qa` are recognized, leaving other global skills untouched. Old directories are moved outside the discovery path to `~/.local/share/beecount/project-skill-backups/<timestamp>/` and receipts are saved; `--backup-dir` can specify a private location. Backups contain full references, so migration is not a permanent deletion. If honeycomb's old plugin was installed, the corresponding plugin should also be uninstalled to avoid continuing to load old versions.

Restart the client to refresh the list. In Claude Code, check `/skills` and confirm the path is the current project; in Codex, check the skill list in a new session. `status` proves the path matches the source and does not claim model invocation or successful release has run.

## Sources for Release and QA

When releasing, check App/Cloud independent versions and their respective real releases. Cloud full release notes are stored in GitHub Releases, and release drafts remain in BeeCount's ignored `.docs/changelogs/cloud-<version>.md`; website App and Cloud pages are paginated and synchronized in English and Chinese. The Cloud repository does not maintain a duplicate `CHANGELOG.md`.

The QA runner reads project skills by default and records the repository SHA, directory content hash, version, and private source snapshot; explicit sources can use `--skill-dir`, with the old `--skill-repo` retained for compatibility. Skill migration does not alter existing runs, databases, emulators, or running services.
