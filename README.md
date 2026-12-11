# Anime Player

本地动画播放器和自动追番工具。Windows 首版使用 Qt Quick、内嵌 libmpv 及 libtorrent。番剧来自 Bangumi，订阅使用 AniBT 的公开作品 RSS。

Windows x64 便携应用。解压后打开 `Anime Player` 子目录并运行 `AnimePlayer.exe`，外层目录可以改名。番剧发现页、代理与缓存说明见 [发现页与网络](docs/发现页与网络.md)。

## Windows

开发需要 Windows x64、Qt 6.8 或更新的 MSVC x64 SDK、MSVC v143、Windows SDK、CMake、Ninja、libmpv 开发包及 vcpkg。开发依赖按 Git 忽略规则置于 `.deps`。libtorrent 依赖版本由 `vcpkg.json` 锁定。

从项目目录运行以下 PowerShell 脚本。现有环境将 Windows SDK 版本固定为 `10.0.26100.0`，其它机器可按所装版本指定。首次配置、vcpkg 和本机使用的 libtorrent 源码构建路径见 [Windows 构建与部署](docs/Windows构建与部署.md)。

```powershell
pwsh -NoProfile -File scripts/Build-Windows.ps1 -SdkVersion 10.0.26100.0
pwsh -NoProfile -File scripts/Package-Windows.ps1 -SdkVersion 10.0.26100.0
```

使用 `--smoke-test` 验证 GUI 启动，使用 `--smoke-video <本地测试视频>` 验证播放，使用 `--smoke-discovery` 验证实时放送表与官网注目动画。便携包生成在本地 `dist`，公开 GitHub 仓库同步工程源代码和文档。

## 使用

- 「发现」可以浏览注目动画、新番网格或本周追番日历，可按热度、评分与名称排序，也可设置包含和排除条件。点击「追番」后，将自动下载全部已有合适资源的集数，并自动预约其余集数待供源后下载。
- 在番剧详情可播放已下载的集数、手动下载已有资源的集数，或预约暂时没有合适资源的集数；左侧「预约」页集中按番剧展示全部预约分集。应用运行或留在托盘时会定期检查预约，供源后自动加入下载队列。
- 实际下载由应用内部 BT 会话多任务并行完成（默认最多 8 集并发下载）。每个任务完成时立即停止分享，全部任务完成后空闲释放会话。下载期间可能发生 BT 分片上传。
- 从片库或详情分集打开视频（支持拖入本地视频）。播放器可加载 ASS/SRT/WebVTT 字幕与本地 XML 弹幕，支持进度、倍速及全屏。
- 「设置」可选择明亮、黑暗或跟随系统，也可启用看完后清理。清理默认保留七天，依赖系统回收站，作用域为应用管理的下载文件。
- Windows 关闭主窗口后可留在托盘，通过托盘菜单退出。便携包把片库、设置、缓存和默认下载目录放在外层目录的 `Local Data`。设置页可更改新下载的存放位置、查看和清理缓存，以及选择是否保留已完成的种子。可在启动前通过 `ANIMEPLAYER_DATA_DIR` 覆盖数据目录。

## 组件

Qt、libmpv、libtorrent 及其依赖分别采用各自许可。发行包应保留实际构建所需的许可、版权和对应源码获取信息。开发用 Windows 预编译 libmpv 的构建说明见 [mpv-winbuild-cmake](https://github.com/shinchiro/mpv-winbuild-cmake)。
