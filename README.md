# 固件雷达 Firmware Radar

一款原生 iOS / iPadOS 固件查询与签名监控工具，独立设计，不隶属于 Apple 或 IPSW.me。

[![最新版本](https://img.shields.io/github/v/release/zs123456-ai/FirmwareRadar?label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC&color=6366f1)](https://github.com/zs123456-ai/FirmwareRadar/releases/latest)
[![许可证](https://img.shields.io/github/license/zs123456-ai/FirmwareRadar?label=%E8%AE%B8%E5%8F%AF%E8%AF%81&color=22c55e)](LICENSE)
[![平台](https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-iOS%2017%2B%20%7C%20Windows-0ea5e9)](#系统要求)

## 下载

| 版本 | 说明 | 链接 |
|---|---|---|
| iOS / iPadOS | 未签名 IPA，需自签后安装 | [下载最新 IPA](https://github.com/zs123456-ai/FirmwareRadar/releases/latest) |
| Windows | 单文件绿色版，双击运行 | [Actions 产物](https://github.com/zs123456-ai/FirmwareRadar/actions/workflows/build-windows.yml) |

> IPA 未做代码签名，请使用 Sideloadly 或 AltStore 配合自己的 Apple ID 自签，有效期 7 天。签名证书与描述文件不入库，构建所需的 Secrets 由仓库所有者自行配置。

## 功能

- **设备库**：收录 iPhone、iPad、Watch、Apple TV、HomePod、Vision 等设备的 IPSW 与 OTA 双目录，支持分类浏览、搜索与签名筛选。
- **固件详情**：版本、Build、发布日期、文件大小、SHA-1 / MD5 / SHA-256 校验值，以及 Apple 官方下载地址；按大版本折叠，并标记本机当前 Build。
- **本机硬件**：读取机型标识、芯片、内存、存储占用、热状态、电量与当前系统 Build，并直接判断本机 Build 是否仍开放签名。
- **签名监控**：收藏设备后建立签名基线，对比前后状态，区分「重新开放签名」「停止签名」「发现新签名版本」，最多保留 500 条变化记录。多台收藏会分批并发检查，不必逐台等待。
- **本地通知与后台检查**：通过 BGAppRefreshTask 在系统允许的时机检查，签名变化用本地通知提醒，不经过第三方推送服务器。
- **下载中心**：后台下载、暂停与断点续传、实时速度与剩余时间、磁盘空间预检、分块 SHA-256 校验、系统分享。
- **版本对比**：最多同时对比 3 个固件，支持体积差与校验值对照，可导出 CSV / JSON。
- **离线可用**：目录与已查看固件自动缓存（不进入 iCloud 备份），断网时展示缓存时间；设置页可查看缓存占用并一键清除。
- **网络优化**：实时链路状态、指数退避重试、并发请求合并、可关闭蜂窝数据、仅 Wi-Fi 下载。
- **液态玻璃界面**：iOS 26 及以上使用系统 Liquid Glass 的玻璃卡片、胶囊筛选与玻璃按钮，标签栏随滚动收起；旧系统自动回落为自绘玻璃，保持 iOS 17 起的观感一致。

## 系统要求

- iOS / iPadOS 17.0 及以上
- iPhone 与 iPad 通用

## Windows 桌面版（.NET 8 + WPF）

`FirmwareRadarDesktop/` 是独立的 Windows 客户端，与 iOS 工程共享同一套 IPSW.me 数据来源，界面与功能对齐，无需安装运行时即可运行。

- **设备库**：IPSW 与 OTA 目录合并，支持分类筛选、关键词搜索、仅显示开放签名的设备
- **固件详情**：版本、Build、签名状态、大小、发布日期、SHA-256，可下载或复制官方链接
- **签名监控**：收藏设备建立基线，对比前后签名状态，区分重新开放、停止签名与新增签名版本
- **下载中心**：断点续传、实时进度与速度、暂停与继续、下载完成后自动校验 SHA-256
- **本机信息**：Windows 版本与 Build、CPU 型号与核心数、内存、系统盘占用、网络链路类型
- **导出**：按设备导出 CSV（含 BOM）与 JSON

```bash
# 编译
dotnet build FirmwareRadarDesktop/FirmwareRadarDesktop.csproj -c Release

# 发布单文件可执行程序
dotnet publish FirmwareRadarDesktop/FirmwareRadarDesktop.csproj -c Release \
  -r win-x64 --self-contained true -p:PublishSingleFile=true
```

运行数据保存在 `%LOCALAPPDATA%\FirmwareRadar`，下载文件位于其 `downloads` 子目录，异常日志写入 `error.log`。

## 构建

工程为 SwiftUI + Xcode 项目，无第三方依赖。

```bash
xcodebuild build \
  -project FirmwareRadar.xcodeproj \
  -scheme FirmwareRadar \
  -destination 'generic/platform=iOS'
```

### 云端构建 IPA

仓库内置两个 GitHub Actions 工作流，在 macOS 运行器上执行测试与打包：

| 工作流 | 说明 |
| --- | --- |
| 构建未签名 IPA | 运行单元测试、编译 Release 包并产出 `FirmwareRadar-unsigned.ipa` |
| 构建签名 IPA | 导入证书与描述文件，产出可安装的签名 IPA |

未签名工作流会先切换到运行镜像中的 Xcode 26，以便使用 iOS 26 SDK 编译 Liquid Glass 相关 API；若镜像中缺少 Xcode 26 会直接失败并提示。

签名工作流需要三个 Secrets：

- `IOS_P12_BASE64`：`.p12` 证书的 Base64 内容
- `IOS_P12_PASSWORD`：`.p12` 密码
- `IOS_PROVISIONING_PROFILE_BASE64`：`.mobileprovision` 的 Base64 内容

工作流会校验描述文件有效期、App ID 匹配、证书有效期与描述文件类型（Development / Ad Hoc / 企业内部分发），任何一项不满足都会立即失败并给出原因。

## 目录结构

```
FirmwareRadar/
├── App/          应用入口与全局状态
├── Models/       数据模型与签名变化判定
├── Services/     网络客户端、缓存、下载、监控、硬件与网络状态
├── Views/        概览、设备、对比、下载、监控与设置界面
└── Resources/    图标、Info.plist、隐私清单
```

## 数据来源与隐私

- 固件数据来自 [IPSW.me](https://ipsw.me) 公开接口，下载地址指向 Apple 官方 CDN。
- 应用不收集账号信息，不上传设备标识，不使用第三方统计或广告 SDK。
- 隐私清单声明仅使用 UserDefaults（`CA92.1`）与磁盘空间查询（`E174.1`）两类必要 API。

## 免责声明

开放签名仅代表 Apple 当前允许常规验证，不保证每次恢复成功。恢复系统前请备份数据，并再次确认设备标识、Build 与工具兼容性。

Apple、iPhone、iPad、iOS 等名称是 Apple Inc. 的商标，此处仅用于标识兼容设备。
