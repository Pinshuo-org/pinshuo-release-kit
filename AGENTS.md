# pinshuo-release-kit(Agent 指南)

本文件面向编码代理。人类可读的概览见 `README.md`。

## 定位

拼说的发布工具,纯 bash,与 CI 平台无关。产品相关的值(包名、PKGBUILD 路径、源码包地址、仓库 Origin 等)都是命令行参数,不写死在这里;产品仓库里只保留真正属于它的构建脚本。

## 布局

- `bin/release`:入口,把 `release <子命令>` 分发到 `cmd/<子命令>.sh`。
- `cmd/*.sh`:子命令,共 14 个。第 2 行是一句话说明,`bin/release help` 从这一行列出子命令。新增子命令时要写这一行。
- `lib/common.sh`:共用函数(`err`、`notice`、`die`、`load_host`)。
- `lib/host-github.sh`:GitHub 适配层(用 `gh`,由 `GH_TOKEN` 和 `GH_REPO` 决定身份和仓库)。接口写在文件开头。
- `lib/host-fake.sh`:测试用的假适配层。
- `tests/run.sh`:本地测试,用假适配层,不联网,不需要 `gh`。
- `.github/workflows/ci.yml`:GitHub 上的 shellcheck 和测试,只在 `github.server_url` 为 `https://github.com` 时运行。
- `.gitea/workflows/sync-main.yml`:把 NAS 上的 `main` 快进同步到 GitHub 的 `main`,不强推。
- `.shellcheckrc`:关闭了 SC2015,因为 `A && B || die` 的写法是有意的。

## 命令

- `tests/run.sh`:全部本地测试(当前 86 项通过)。
- `shellcheck -x bin/release lib/*.sh cmd/*.sh tests/run.sh`:与 CI 同一条检查。

## 约定

- 子命令不直接调用 `gh`,只调用 `host_*` 函数。换发布平台就写一份 `lib/host-<名字>.sh`,用 `RELEASE_HOST=<名字>` 选择,默认 `github`。
- 每个子命令都要支持 `--help`,参数说明写在那里。
- 测试不联网、不依赖 `gh`,用假适配层。`apt-repo` 的测试需要 `apt-ftparchive` 和 `dpkg-deb`,缺了测试会跳过(CI 里由 `apt-utils` 提供)。
- 渠道发布命令(`images`、`publish-copr`、`publish-aur`、`apt-repo`、`upload-ppa`)依赖真实的机密,还没有在真实发布里跑过。改它们时用测试或 `--dry-run` 验证,不要在本机执行真实的推送、上传或发布。
- 机密通过环境变量传入(如 GPG 私钥、`AUR_SSH_PRIVATE_KEY`),不写进仓库,也不打印。
- 提交和推送按 `local-hub-source` 形态:在 `main` 上提交并推送 `origin`(NAS),由 `sync-main` 同步到 GitHub。不要直接推 `github` 远端,不强推。

## 注意

- 这个仓库没有 `package.json`,也没有构建步骤;改动后跑上面的测试和 shellcheck 即可。
