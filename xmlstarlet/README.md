# xmlstarlet

构建脚本：[`build_xmlstarlet.sh`](./build_xmlstarlet.sh)。

上游项目：[xmlstarlet/xmlstarlet](https://github.com/xmlstarlet/xmlstarlet)

XMLStarlet 是用于查询、编辑、转换和校验 XML 文档的命令行工具集，支持 XPath、XSLT、EXSLT、DTD、RelaxNG 和 XML Schema（XSD）。

## 版本获取规则

本仓库每次 Build 均从官方上游动态解析最新稳定版本，不在仓库中锁定目标软件版本、Tag 或 Commit：

1. 通过 `Common/github/latest_stable_release_tag.sh` 访问 `xmlstarlet/xmlstarlet` 的官方 GitHub Releases API，仅接受非 draft、非 prerelease 且符合纯数字版本号格式的最新正式 Release Tag。
2. 通过 `Common/git/resolve_git_commit.sh` 将该 Tag 解析为不可变 Commit SHA。
3. 通过 `Common/git/clone_verified_source.sh` 按该 Tag 克隆官方源码，并核对实际 Checkout 的 HEAD Commit 与动态解析结果一致。
4. 最终实际构建版本仅写入本次构建生成的 `dist/version.txt`，并由共享发布流程更新到 `latest` Release 的 `software_versions.json`。

## 静态构建

上游 `configure.ac` 已提供 `--enable-static-libs` 选项，用于以静态方式链接 `libxml2`、`libxslt` 和 `libexslt`。为避免依赖宿主系统的 glibc 动态库，本仓库按以下方式构建：

1. 使用 GitHub Actions 共享工具链提供的 `musl-gcc` 作为 C 编译器，在本次构建的独立前缀目录内依次静态编译并安装官方源码的 `zlib`（提供 `libz.a`）、`libxml2`（提供 `libxml2.a` 与 `xml2-config`）和 `libxslt`（提供 `libxslt.a`、`libexslt.a` 与 `xslt-config`）。
2. 构建 `libxml2` 时启用 `--with-zlib` 以保留 gzip 压缩 XML 读取能力，显式关闭 `--without-modules`、`--without-python`、`--without-icu` 和 `--without-docs`；构建 `libxslt` 时显式关闭 `--without-python`、`--without-crypto` 和 `--without-plugins`，避免引入动态加载或额外的加密库依赖。
3. 在 `xmlstarlet` 源码目录执行 `autoreconf -fi`，使用 `CC=musl-gcc`、`LDFLAGS="-L<独立前缀>/lib -static"` 以及 `--enable-static-libs --with-libxml-prefix=<独立前缀> --with-libxslt-prefix=<独立前缀> --disable-install-docs` 进行配置，并仅编译主程序 `xml`。
4. 上游 `Makefile.am` 默认生成的二进制文件名为 `xml`；整理产物时使用 `install -Dm755` 复制并重命名为 `dist/xmlstarlet`，执行 `strip` 后统一通过 `Common/build/finalize_static_binary.sh` 校验其为 64 位 x86-64 静态 ELF（不含 ELF interpreter 和动态 `NEEDED` 项）并生成版本与 SHA-256。

## 单文件与功能取舍

最终 Release 固定发布单文件资产：

```text
xmlstarlet
```

经核查上游 `Makefile.am` 与 `doc/doc.mk`，上游标准安装集包含主程序 `xml` 以及可选构建的文档文件（`doc/xmlstarlet.1` man page、`doc/xmlstarlet-ug.html`、`doc/html.css`、`doc/xmlstarlet.txt` 及可选 PDF/PS 手册），不存在核心运行所需的外部配置、数据文件或运行时插件。因此省略文档文件并发布单文件 `xmlstarlet` 不影响任何核心功能。

静态依赖裁剪说明：

- 保留完整的 XML 查询（`sel`）、编辑（`ed`）、转换（`tr`）、校验（`val`）、格式化（`fo`）、规范化（`c14n`）、元素结构查看（`el`）、目录列表（`ls`）、转义（`esc`/`unesc`）以及 XPath、XSLT、EXSLT、DTD/RelaxNG/XSD 校验能力。
- 未启用 `libxslt` 的 EXSLT crypto 扩展（`--without-crypto`）、动态扩展插件（`--without-plugins`）以及 `libxml2` 的动态模块与 ICU 支持；常规 XML/XPath/XSLT 处理不依赖这些可选项。

## 使用方法与安全注意事项

下载并赋予执行权限后即可直接运行：

```bash
chmod +x ./xmlstarlet
./xmlstarlet --version
./xmlstarlet sel -t -v "<XPath表达式>" "<输入文件>.xml"
./xmlstarlet ed -u "<XPath表达式>" -v "<新值>" "<输入文件>.xml"
./xmlstarlet tr "<样式表>.xsl" "<输入文件>.xml"
./xmlstarlet val "<输入文件>.xml"
```

安全提示：

- 处理不可信来源的 XML 或 XSLT 文件时，应避免盲目启用外部实体解析或加载不受信任的外部 DTD/样式表，防止 XXE、外部资源读取或实体扩展导致的资源消耗。
- 使用 `ed --inplace`（`-L`）原地修改重要配置文件前，建议先确认目标文件路径并做好备份。

## License

XMLStarlet 采用 MIT 许可证，本目录保留上游原始许可证正文 [`COPYING`](./COPYING)（对应上游源码仓库中的 `Copyright`）。最终静态二进制同时链接了 `libxml2`（MIT）、`libxslt` / `libexslt`（MIT）和 `zlib`（zlib License）。
