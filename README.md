# DouFlow

一款 **100% 鸿蒙原生（HarmonyOS NEXT API 26 / ArkTS / ArkUI）** 的开源第三方抖音客户端。
融合 HarmonyOS 6 **HDS 沉浸光感液态玻璃材质**、**统一物理弹簧动效体系** 与 **端侧双引擎协议层（零后端服务器依赖）**，零第三方 ohpm 包，干净、纯净、开箱即刷。

- **开源协议**：[GPL-3.0](./LICENSE)
- **目标平台**：HarmonyOS NEXT / HarmonyOS 6（API 26，手机 / 折叠屏 / 平板 / 2in1）
- **隐私承诺**：所有登录 Cookie、收藏、历史记录、下载原片与配置均 100% 仅保存在当前设备本地，不经过任何第三方服务器。
- **安装包下载**：[GitHub Releases（最新版 `.hap`）](https://github.com/hyfdracula/douflow/releases/latest) ｜ [仓库直链 `release/DouFlow-v1.0.0-unsigned.hap`](./release/DouFlow-v1.0.0-unsigned.hap)

---

## 小白 3 分钟安装指南（HAP）

前往 **[GitHub Releases](https://github.com/hyfdracula/douflow/releases/latest)** 下载最新未签名安装包（`DouFlow-v1.0.0-unsigned.hap`）。

> **为什么开源鸿蒙项目提供 `unsigned.hap`？**
> HarmonyOS NEXT 强制要求真机安装包携带绑定本机 UDID 的调试签名 Profile，个人调试签名无法跨设备通用。请按下方最适合你的方式 3 分钟装上手机：

### 方式一：零代码小白推荐（免装 DevEco Studio，用 HoKit 一键自签安装）

1. **手机打开开发者模式**：打开手机 **设置 -> 关于本机 -> 连续点击 HarmonyOS 版本 7 次**，返回 **系统 -> 开发者选项**，开启 **USB 调试**（或无线调试）。
2. **准备签名工具**：在电脑上下载开源图形化工具 **HoKit**（或同类鸿蒙一键自签安装器）。
3. **一键重签名并安装**：
   - 用数据线连接手机与电脑，在手机上点「允许调试」；
   - 打开 HoKit，登录你自己的华为账号（工具会自动为你的手机注册调试 Profile）；
   - 将从本仓库 Releases 下载的 `DouFlow-v1.0.0-unsigned.hap` 拖入工具，点击 **一键签名并安装** 即可在桌面看到 DouFlow。

### 方式二：鸿蒙模拟器极速体验（无需签名）

下载 `DouFlow-v1.0.0-unsigned.hap` 后，在终端执行：

```powershell
hdc install -r DouFlow-v1.0.0-unsigned.hap
```

### 方式三：源码自动签名安装（适合开发者）

1. 使用 **DevEco Studio（HarmonyOS NEXT API 26 SDK）** 打开本项目目录；
2. 连接已开启 USB 调试的鸿蒙真机；
3. 进入 **File -> Project Structure -> Signing Configs**，勾选 **Automatically generate signature** 登录华为账号自动签名；
4. 点击顶部 **Run** 一键安装到真机。

---

## 核心特性

### 1. 端侧零依赖「双引擎协议层」（免服务器、免手工复制 Cookie）
- **通道一（纯算 Fast-Path）**：纯 ArkTS 本地实现完整 2026 签名链（SM3 + `a_bogus` + `secsdk` `x-secsdk-web-signature` + 匿名 `ttwid`/`webid` 注册），冷启动游客打开即刷推荐流、精选瀑布流与抖音热榜。
- **通道二（ArkWeb 真内核护航与零门槛登录）**：
  - 后台 1x1 轻量隐形 `ArkWeb` 静默铸造并同步 `UIFID` 身份，遇到高风控接口或点赞/收藏/关注/发评论写操作时无缝由系统内置 Chromium 运行官方 `bdms` 自动签名；
  - 内置面向小白的网页一键/扫码登录页（支持短信验证码与抖音扫码），登录成功自动采集全部凭证并支持多账号本地切换，彻底告别 F12 抓包。

### 2. 影院级原生短视频与图文播放引擎
- **零黑屏竖滑连刷**：`Swiper(vertical)` + `LazyForEach` + `cachedCount(1)` + `AVPlayer` + `MediaSource`（自动注入抖音合法请求头与 `showFirstFrameOnPrepare` 首帧秒出），智能优选 206 直通无水印高码率流并自动容错降级。
- **零拉伸等比渲染**：严格按视频真实宽高比计算舞台尺寸，兼容 9:16 竖屏与 16:9 横屏零变形。
- **完整手势与媒体类型**：单击暂停、双击弹性红心、长按 2.0x 倍速液态玻璃胶囊、清屏纯净模式、底部可拖拽进度条、图文笔记多图横滑 + 原声 BGM 同步播放、以及抖音原生直播间（HLS/FLV）观看。
- **一键无水印保存**：集成鸿蒙原生 `SaveButton` 安全控件，一键将无水印 MP4 或高清原图保存至系统相册。

### 3. HarmonyOS 6 旗舰级视觉、物理动效与触感
- **统一物理弹簧内核**：集中收口 `unifiedElastic (0.44, 0.82)`、`unifiedElasticScroll`、`iconFlyScaleSpring`、`iconFlyRotateSpring`、`springPhysics`、`springSnappy`、`springFollow`、`std` 无回弹贝塞尔，全站快慢有序零跳变。
- **双档动效 + 双皮肤实时零重启切换**：设置页即时切换 **灵动 / 经典** 动效与 **沉浸光感（液态玻璃）/ 经典实色** 皮肤，内置 8 套主题强调色与 API 26 动态切换桌面图标。
- **全套旗舰动效**：`BloomWaveTracker` 真实空间距离瀑布绽放、设置项纯色图标二段式 `180°` 欠阻尼旋正、顶栏右 -> 左错峰横扫、4 帧 `componentSnapshot` GPU 快照深浅色平滑溶解、评论抽屉软键盘 1:1 GPU 耦合 + 原地长文展开、以及 9 级语义线性马达触感引擎。

### 4. 纯净无打扰与小白实用工具
- **纯净筛选引擎**：默认自动过滤广告卡片（`is_ads`）与直播带货插卡，支持最低赞数门槛与自定义关键词黑名单。
- **剪贴板口令直达**：复制微信/QQ 中的 `v.douyin.com` 短链或直播间链接后打开 App，发现页自动浮出可右滑清除的玻璃直达卡，一键解析无水印播放或保存。

---

## 本地构建

```powershell
$env:DEVECO_SDK_HOME = 'D:\software\DevEco Studio\sdk'
$env:NODE_HOME       = 'D:\software\DevEco Studio\tools\node'
node 'D:\software\DevEco Studio\tools\hvigor\bin\hvigorw.js' assembleHap --no-daemon
```

产物位于：`entry/build/default/outputs/default/entry-default-unsigned.hap`。

---

## 免责声明

本项目为开源技术学习与 HarmonyOS NEXT 原生开发研究作品，与字节跳动 / 抖音官方无任何关联。请合理合规使用，遵守平台服务条款与相关法律法规，尊重创作者版权。详见 [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md) 与 [LICENSE](./LICENSE)。
