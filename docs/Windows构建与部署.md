# Windows 构建与部署

## 工具链

使用 Windows x64、PowerShell 7、带 C++ 桌面开发工作负载的 Visual Studio 2022 或更高版本、MSVC v143 14.44、Windows SDK、CMake 3.25+、Ninja、Git 和 Python。Visual Studio 自带的 CMake 和 Ninja 会优先被脚本使用。Qt SDK 选 **6.8.3 MSVC 2022 64-bit** 桌面套件，包含 Qt Quick、Qt Network、Qt SQL 和 SQLite 驱动。

以下步骤在仓库根目录运行。默认依赖目录为 `.deps`，中间文件在 `build`，便携包在 `dist`。这些目录都由 Git 忽略。E 盘上的仓库会把这些文件放在 E 盘。

## 准备 SDK 和原生库

如果采用 [Qt 官方安装器](https://doc.qt.io/qt-6.8/qt-online-installation.html)，可将桌面套件装到任意目录，构建时用 `-QtRoot` 提供套件根目录。也可以用 aqt 下载 Qt 发布的二进制模块。以下命令将工具安装到项目内。

```powershell
python -m pip install --target .deps/py aqtinstall==3.3.0
$env:PYTHONPATH = (Resolve-Path .deps/py).Path
python -m aqt install-qt windows desktop 6.8.3 win64_msvc2022_64 -O .deps/qt
Remove-Item Env:PYTHONPATH
```

下载并校验首版测试使用的 libmpv 开发包。开发包提供动态库和 C API 头文件。

```powershell
New-Item -ItemType Directory -Force .deps/mpv | Out-Null
$archive = Join-Path ((Resolve-Path .deps).Path) 'mpv-dev.7z'
$url = 'https://github.com/shinchiro/mpv-winbuild-cmake/releases/download/20261208/mpv-dev-x86_64-20261208-git-afd386480c.7z'
Invoke-WebRequest -Uri $url -OutFile $archive
$sha256 = 'D538B2FA4CB23CCCBC8CACBA2971C6D44CE3B04087503A72EA9EAF3A8FEC256D'
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $sha256) {
    throw 'libmpv archive checksum mismatch'
}
tar.exe -xf $archive -C .deps/mpv
```

使用 vcpkg 安装 `vcpkg.json` 中锁定的依赖。清单关闭 libtorrent 的 WebTorrent 功能，保留常规 BitTorrent、DHT 和 HTTPS Tracker 能力。vcpkg 可使用 Visual Studio 自带的工具，也可在克隆后引导安装。

```powershell
git clone https://github.com/microsoft/vcpkg.git .deps/vcpkg
$baseline = (Get-Content -LiteralPath vcpkg.json -Raw | ConvertFrom-Json).'builtin-baseline'
git -C .deps/vcpkg checkout --detach $baseline
& .deps/vcpkg/bootstrap-vcpkg.bat -disableMetrics
$installed = Join-Path ((Resolve-Path .deps).Path) 'vcpkg-installed'
& .deps/vcpkg/vcpkg.exe install --triplet=x64-windows "--x-install-root=$installed"
```

如需使用其他目录，通过 `-QtRoot`、`-MpvRoot`、`-VcpkgRoot` 和 `-VcpkgInstalled` 指定。多套 Visual Studio 共存时可使用 `-VsPath`。

### 已有 Boost 与 OpenSSL 的源码构建

如果已经有兼容 MSVC x64 的 Boost 和 OpenSSL SDK，可单独从锁定的上游源码构建 libtorrent。该脚本校验源码归档后编译，输出包含 CMake 配置的 libtorrent 安装前缀。本机验证使用已有的 `E:/anaconda/Library`。其他机器请将路径替换为其 SDK 的实际前缀。

```powershell
pwsh -NoProfile -File scripts/Build-Libtorrent-Windows.ps1 -DependencyPrefix E:/anaconda/Library
pwsh -NoProfile -File scripts/Build-Windows.ps1 -LibtorrentRoot .deps/standalone/x64-windows -DependencyPrefix E:/anaconda/Library
```

切换 libtorrent 的两种构建来源时，用 `-BuildDirectory` 指定一个新的构建目录，然后把同一目录传给打包脚本。

## 构建、测试和打包

```powershell
pwsh -NoProfile -File scripts/Build-Windows.ps1
pwsh -NoProfile -File scripts/Package-Windows.ps1
Expand-Archive -LiteralPath dist/release/AnimePlayer-0.4.0-windows-x64.zip -DestinationPath build/package-smoke
pwsh -NoProfile -File scripts/Test-WindowsPackage.ps1 -PackageDirectory build/package-smoke/AnimePlayer-0.4.0-windows-x64
```

本机的 MSVC 使用简体中文诊断信息。若 Ninja 在变更头文件后未重新编译引用它的目标，构建时加 `-Clean`，发布构建使用全量编译。

构建脚本使用 CMake、Ninja 和 v143 编译 Release，并运行 CTest。要使用具体 Windows SDK，可在构建和打包命令后加 `-SdkVersion 10.0.26100.0`。包内含 Qt 的 QML 模块、Windows 平台插件和 SQLite 驱动、与应用一起加载的 VC++ 运行库、libtorrent 及 libmpv。打包脚本在构建目录暂存依赖，并将高压缩率 ZIP 和 SHA-256 写入输出目录。解压后双击 `AnimePlayer.exe` 启动。重复打包时可用 `-OutputDirectory` 指定新目录。

传入 `-ArchiveFormat 7z` 时，使用 Windows 自带的 `tar.exe` 创建 LZMA2 归档。也可用 `tar.exe -xf <文件.7z>` 解压。ZIP 与 7z 使用相同的运行文件。Windows Qt Quick 和 libmpv 都使用 OpenGL，打包省去 DXC、QML 调试插件和其他数据库驱动，并保留 SQLite、软件 OpenGL 及经过验证的播放库。[Qt Windows 图形后端](https://doc.qt.io/qt-6.8/windows-graphics.html#dynamically-loading-opengl)

打包后的冒烟测试打开窗口并检查首帧，从进程环境移除开发机的 Qt 和依赖搜索路径。传入 `-MediaFile 'E:\Media\sample.mp4'` 可验证本地视频播放。传入 `-Catalog` 可验证发布包读取实时 Bangumi 放送表。建议在一台未安装开发工具的 Windows 机器上重复 ZIP 解压与启动验证。

每个 ZIP 附有 SHA-256。公共仓库包含源代码及构建脚本。本地便携包的第三方再分发条件见[第三方依赖与分发](第三方依赖与分发.md)。

## 便携版发放与更新

`dist/release` 存放历次发行的压缩包和校验文件。`dist/current` 只展开当前版本，目录结构如下。

```text
current/
├── Local Data/
│   ├── media/
│   ├── cache/
│   └── library.sqlite
└── Anime Player/
    ├── AnimePlayer.exe
    ├── portable-root
    └── 运行库和文档
```

`Local Data` 中的项目会在运行后生成。更新前从托盘退出应用，校验新包，在独立目录先做冒烟测试，再替换 `dist/current/Anime Player` 整个程序目录。保留 `dist/current/Local Data`，并核对新程序已能打开旧数据。清理 `dist/release` 以外的旧版散落压缩包、校验文件和不用的解压目录。片库数据随外层目录移动，用户在设置中指定的外部片库需要继续可访问。

## 本地存储与排查

- 番剧目录和种子索引使用第三方公开服务。Windows 运行环境需要能访问 `api.bgm.tv` 和 `anibt.net`，下载还需要 BT 网络可达。
- 编辑器终端能看到编译器而 CMake 在编译器检测时卡住时，使用原生 PowerShell 或 Visual Studio 开发者终端重试。Windows 应用沙箱可能阻止 CMake、Ninja 和 MSVC 之间的子进程调用。
- 看到 `QSQLITE driver not loaded` 时检查包内的 `sqldrivers/qsqlite.dll`。无法加载平台插件时检查 `platforms/qwindows.dll`，随后用冒烟测试验证完整包。
