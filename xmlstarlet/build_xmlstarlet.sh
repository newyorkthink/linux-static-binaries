#!/usr/bin/env bash
############# 初始化脚本 #############
# 启用严格模式，在命令执行失败、引用未定义变量或管道执行失败时退出。
set -Eeuo pipefail

# 获取脚本所在目录的绝对路径。
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# 定义官方上游地址与构建产物名称。
UPSTREAM_REPO='xmlstarlet/xmlstarlet'
UPSTREAM_URL='https://github.com/xmlstarlet/xmlstarlet.git'
BUILD_BASE="${RUNNER_TEMP:-$SCRIPT_DIR/.build}"
DIST_DIR="$SCRIPT_DIR/dist"
ARTIFACT_NAME='xmlstarlet'

############# 获取上游版本 #############
# 读取本次构建使用的上游版本。
# 本程序专属处理：仅接受官方 GitHub 最新正式 Release 的纯数字稳定 Tag，并解析对应不可变 Commit。
UPSTREAM_TAG="$(bash "$SCRIPT_DIR/../Common/github/latest_stable_release_tag.sh" "$UPSTREAM_REPO" '[0-9]+([.][0-9]+)+')"
UPSTREAM_COMMIT="$(bash "$SCRIPT_DIR/../Common/git/resolve_git_commit.sh" "$UPSTREAM_URL" "$UPSTREAM_TAG")"
PACKAGE_VERSION="$UPSTREAM_TAG"

WORK_DIR="$BUILD_BASE/xmlstarlet-$PACKAGE_VERSION"
SOURCE_DIR="$WORK_DIR/xmlstarlet"
MUSL_PREFIX="$WORK_DIR/musl-prefix"

############# 准备构建目录 #############
# 仅清理当前软件的工作目录与输出目录。
rm -rf "$WORK_DIR" "$DIST_DIR"
mkdir -p "$WORK_DIR" "$MUSL_PREFIX" "$DIST_DIR"

############# 准备构建环境 #############
# 本程序专属处理：下载经官方 SHA-256 校验的静态依赖源码，在独立前缀内使用 musl 构建。
bash "$SCRIPT_DIR/../Common/download/download_file.sh" \
    'https://zlib.net/zlib-1.4.tar.xz' "$WORK_DIR/zlib.tar.xz" \
    '4f11c512053d7bab8d9e9b89bde3575add3e4c50a383b42ef6cb837035fc5a7c'
bash "$SCRIPT_DIR/../Common/download/download_file.sh" \
    'https://download.gnome.org/sources/libxml2/2.15/libxml2-2.15.4.tar.xz' "$WORK_DIR/libxml2.tar.xz" \
    '98087fd181d9070724f3fbc65c7377db03038eb92bd882374daff44940138821'
bash "$SCRIPT_DIR/../Common/download/download_file.sh" \
    'https://download.gnome.org/sources/libxslt/1.1/libxslt-1.1.45.tar.xz' "$WORK_DIR/libxslt.tar.xz" \
    '9acfe68419c4d06a45c550321b3212762d92f41465062ca4ea19e632ee5d216e'

# 本程序专属处理：通过仓库公共解包入口展开各静态依赖源码。
bash "$SCRIPT_DIR/../Common/archive/extract_archive.sh" "$WORK_DIR/zlib.tar.xz" "$WORK_DIR/zlib" 1
bash "$SCRIPT_DIR/../Common/archive/extract_archive.sh" "$WORK_DIR/libxml2.tar.xz" "$WORK_DIR/libxml2" 1
bash "$SCRIPT_DIR/../Common/archive/extract_archive.sh" "$WORK_DIR/libxslt.tar.xz" "$WORK_DIR/libxslt" 1

# 本程序专属处理：隔离独立 musl 前缀的检索路径，避免混入宿主 glibc 动态库。
export PATH="$MUSL_PREFIX/bin:$PATH"
export PKG_CONFIG_PATH="$MUSL_PREFIX/lib/pkgconfig"

############# 获取官方源码 #############
# 克隆官方源码并核对实际 Commit。
bash "$SCRIPT_DIR/../Common/git/clone_verified_source.sh" "$UPSTREAM_URL" "$SOURCE_DIR" "$UPSTREAM_COMMIT" \
    "$UPSTREAM_TAG"

############### 静态编译 ###############
# 本程序专属处理：先使用 musl-gcc 构建静态 zlib，供 libxml2 读取压缩 XML。
(
    cd "$WORK_DIR/zlib"
    CC=musl-gcc CFLAGS='-O2' ./configure --prefix="$MUSL_PREFIX" --static
    make -j"$(nproc)"
    make install
)

# 本程序专属处理：使用 musl-gcc 构建静态 libxml2，关闭动态模块、Python 与 ICU，保留核心 XML 能力与 xml2-config。
(
    cd "$WORK_DIR/libxml2"
    CC=musl-gcc CFLAGS='-O2' CPPFLAGS="-I$MUSL_PREFIX/include" LDFLAGS="-L$MUSL_PREFIX/lib" \
        ./configure --prefix="$MUSL_PREFIX" --disable-shared --enable-static --with-zlib="$MUSL_PREFIX" \
        --without-modules --without-python --without-icu --without-docs
    make -j"$(nproc)"
    make install
)

# 本程序专属处理：使用 musl-gcc 构建静态 libxslt 与 libexslt，关闭 Python、crypto 与插件，保留完整 XSLT/EXSLT 能力。
(
    cd "$WORK_DIR/libxslt"
    CC=musl-gcc CFLAGS='-O2' CPPFLAGS="-I$MUSL_PREFIX/include" LDFLAGS="-L$MUSL_PREFIX/lib" \
        ./configure --prefix="$MUSL_PREFIX" --disable-shared --enable-static --with-libxml-prefix="$MUSL_PREFIX" \
        --without-python --without-crypto --without-plugins
    make -j"$(nproc)"
    make install
)

# 按已确认的编译参数构建静态二进制。
# 本程序专属处理：启用上游 --enable-static-libs 链接独立前缀中的静态库，关闭文档构建并仅编译主程序 xml。
(
    cd "$SOURCE_DIR"
    autoreconf -fi
    CC=musl-gcc CFLAGS='-O2' LDFLAGS="-L$MUSL_PREFIX/lib -static" ./configure --enable-static-libs \
        --with-libxml-prefix="$MUSL_PREFIX" --with-libxslt-prefix="$MUSL_PREFIX" --disable-install-docs
    make -j"$(nproc)" xml
)

############### 整理产物 ###############
# 将静态主程序复制到 dist 目录。
# 本程序专属处理：上游 Makefile.am 默认输出程序名为 xml，发布产物统一重命名为 xmlstarlet。
install -Dm755 "$SOURCE_DIR/xml" "$DIST_DIR/$ARTIFACT_NAME"
# 本程序专属处理：去除最终二进制中的可剥离符号。
strip "$DIST_DIR/$ARTIFACT_NAME"

# 统一检查静态 ELF，并生成实际版本与 SHA-256。
bash "$SCRIPT_DIR/../Common/build/finalize_static_binary.sh" "$DIST_DIR/$ARTIFACT_NAME" "$PACKAGE_VERSION"

# 输出本次构建的实际版本和上游 Commit。
printf 'Built %s (%s, upstream commit %s)\n' "$ARTIFACT_NAME" "$PACKAGE_VERSION" "$UPSTREAM_COMMIT"
