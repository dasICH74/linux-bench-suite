# Publishing this repository on GitHub

This guide assumes the repository is created locally on the machine that runs
the benchmarks and then pushed to GitHub. No GitHub token is required for any
step; all steps work equivalently with SSH keys or the web UI.

## 1. Create the local repository

```sh
cd linux-bench-suite
git init -b main
git add .
git commit -m "Initial public export of bench.fish v11.4"
```

Check what is going into the commit before pushing:

```sh
git ls-files
```

Expected: `bench.fish`, `install.sh`, `README.md`, `CHANGELOG.md`, `LICENSE`,
`.gitignore`, `PUBLISHING.md`, `.github/workflows/syntax-check.yml`.

## 2. Create the empty GitHub repository

Option A (web UI, no token):

1. GitHub → **New repository**
2. Name: `linux-bench-suite`
3. Visibility: public or private
4. Do **not** add a README, license or .gitignore — the repository must stay empty

Option B (GitHub CLI, if installed):

```sh
gh repo create linux-bench-suite --public --source=. --remote=origin --push
```

Option C (REST API with a fine-grained personal access token):

- Create a fine-grained token limited to the new repository (or to your
  account's repository creation) with **Contents: Read and write** and a short
  expiry.
- Never paste the token into a shell command line, a file that gets committed
  or a chat. Export it for the current shell only:

```sh
read -s GH_TOKEN                    # invisible input
export GH_TOKEN
curl -sS -H "Authorization: Bearer $GH_TOKEN" \
     -H "Accept: application/vnd.github+json" \
     https://api.github.com/user/repos \
     -d '{"name":"linux-bench-suite","description":"Portable Linux benchmark suite (fish)","private":false}'
unset GH_TOKEN
```

## 3. Push

With SSH (recommended):

```sh
git remote add origin git@github.com:<your-user>/linux-bench-suite.git
git push -u origin main
```

With HTTPS:

```sh
git remote add origin https://github.com/<your-user>/linux-bench-suite.git
git push -u origin main
```

HTTPS asks for your username and, as password, a personal access token.
Avoid `credential.helper store` if possible; it writes the token in plain text
to `~/.git-credentials`. `credential.helper cache` or SSH is safer.

## 4. Verify

- **Actions** tab: the `syntax-check` workflow runs `fish --no-execute` and
  `shellcheck`. If only `shellcheck` complains, treat it as a lint hint and fix
  it or drop that workflow step.
- GitHub → repository **About**: add description and topics
  (`linux`, `benchmark`, `fish`, `performance`).
- Optional release tag:

```sh
git tag -a v11.4 -m "bench.fish v11.4"
git push origin v11.4
```

## 5. Smoke test before making the repository public

```fish
sudo -v
fish -c 'source ./bench.fish; and bench-run -q -t smoke'
```

Expected: `~/bench/<timestamp>-smoke/results.csv` with 12 metrics; missing
tools show up as `! missing: <tool>` and `nan` values. Only publish after this
passes.
