[English](README.md) · 简体中文

# pinshuo-release-kit

拼说(Pinshuo)的发布工具:把各平台的打包与发布逻辑做成与 CI 平台无关的 bash 子命令。GitHub Actions、本机和其他 CI 调用同一套入口,平台相关的操作收在一个适配层里。

许可证:Apache-2.0,见 [`LICENSE`](LICENSE) 和 [`NOTICE`](NOTICE)。

## 用法

```bash
bin/release help                      # 列出子命令
bin/release meta --tag v1.2.3 --output "$GITHUB_OUTPUT"
bin/release collect-assets --dest assets --label RPM 'dist/pkg-[0-9]*.rpm'
bin/release checksums --dir release-assets '*.exe' '*.rpm' '*.deb'
bin/release upload-assets --tag v1.2.3 --dir release-assets
bin/release verify-assets --tag v1.2.3 --version 1.2.3 --expect .release/assets.expect \
  --checksums SHA256SUMS --download '*.exe' --download SHA256SUMS
```

| 子命令 | 作用 |
| --- | --- |
| `meta` | 校验标签,算出版本号和检出用的 ref;发布必须已存在 |
| `collect-assets` | 按通配符找到恰好一个文件,复制(可改名),多了少了都失败 |
| `stamp-version` | 把脚本里带标记的版本变量写成发布版本号,并回读核对 |
| `checksums` | 为一组文件生成 `SHA256SUMS`,某个模式没匹配到就失败 |
| `upload-assets` | 把目录里的文件挂到发布上 |
| `verify-assets` | 按期望清单核对发布上的资产名,并校验下载文件的 `SHA256SUMS` |
| `fetch-assets` | 把发布上匹配的资产下载到目录(单个发布或所有已发布的),没有匹配也不失败 |
| `configured` | 检查渠道发布需要的机密和变量,输出 `enabled=true/false`,缺配置不让发布失败 |
| `gpg-import` | 把环境变量里的 GPG 私钥导入新钥匙环,写出可 source 的 `GNUPGHOME`、`GPG_KEY`、`GPG_PASSPHRASE_FILE` |
| `publish-copr` | 让 COPR 从标签构建 RPM 并等结果;缺 `COPR_CONFIG` 或 `COPR_PROJECT` 就跳过 |
| `publish-aur` | 把 PKGBUILD 的新版本推到 AUR 包:写入版本和校验和、在 Arch 容器里生成 `.SRCINFO`、提交推送;`--dry-run` 只生成;缺 `AUR_SSH_PRIVATE_KEY` 就跳过 |
| `apt-repo` | 用一批 deb 生成已签名的 APT 仓库静态文件(`dists/`、`pool/`、公钥、安装说明首页) |
| `upload-ppa` | 给源码包签名并用 dput 传到 Launchpad PPA(`--dry-run` 只模拟) |
| `images` | `build` 和 `push`:按清单构建容器镜像、推版本号和 `latest` 两个标签(`push --no-latest` 只推版本号,给预发布用);清单第四列可选,写 `KEY=VALUE` 作为 `--build-arg` |

每个子命令用 `--help` 看参数。期望清单的格式写在 [`cmd/verify-assets.sh`](cmd/verify-assets.sh) 的开头。

## 结构

```
bin/release        入口,把子命令分发到 cmd/
cmd/*.sh           子命令;第 2 行是一句话说明,入口会列出来
lib/common.sh      共用函数(报错、加载适配层)
lib/host-github.sh GitHub 适配层(gh)
lib/host-fake.sh   测试用的假适配层
tests/run.sh       本地测试,不联网
```

### 发布平台适配层

子命令不直接调用 `gh`,只调用 `host_*` 函数(接口写在 [`lib/host-github.sh`](lib/host-github.sh) 开头)。换平台就写一份 `lib/host-<名字>.sh`,用 `RELEASE_HOST=<名字>` 选择,默认 `github`。

## 开发

```bash
tests/run.sh                                            # 全部测试
shellcheck -x bin/release lib/*.sh cmd/*.sh tests/run.sh
```

GitHub 上的 [`ci.yml`](.github/workflows/ci.yml) 在推送到 `main`、每个拉取请求和手动触发时跑同样两条命令。

## 状态

阶段 1 到 3 的通用逻辑都已移到这里,并在 `pinshuo-mini` 的发布里用上。产品相关的值(包名、PKGBUILD 路径、源码包地址、仓库的 Origin 等)都是命令行参数,产品仓库里只剩真正属于它的构建脚本(各平台的打包、PPA 源码包的生成)。渠道发布命令(`images`、`publish-copr`、`publish-aur`、`apt-repo`、`upload-ppa`)依赖真实的机密,只有带标签的发布才会执行,还没有在真实发布里跑过;`apt-repo` 与原来产品里的脚本做过逐文件对比,输出一致。首个使用方是 [`pinshuo-mini`](https://github.com/Pinshuo-org/pinshuo-mini)。
