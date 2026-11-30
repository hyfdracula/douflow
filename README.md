# 抖音山寨版 (DouFlow)

一款 **100% 鸿蒙原生（HarmonyOS NEXT API 26 / ArkTS / ArkUI）** 的极简开源第三方抖音客户端。
一切为刷视频的流畅、清晰与直观服务：彻底移除「发现」页，支持一键关闭热搜榜，控件贴边零遮挡，内置原生扫码与手机验证码登录，零第三方 ohpm 包、零后端服务器依赖。

- **开源协议**：[GPL-3.0](./LICENSE)
- **目标平台**：HarmonyOS NEXT / HarmonyOS 6（API 26，手机 / 折叠屏 / 平板 / 2in1）
- **隐私承诺**：所有登录 Cookie、收藏、历史记录、下载原片与配置均 100% 仅保存在当前设备本地，不经过任何第三方服务器。
- **安装包下载**：[GitHub Releases（最新版 `.hap`）](https://github.com/hyfdracula/douflow/releases/latest) ｜ [仓库直链 `release/DouFlow-v1.1.0-unsigned.hap`](./release/DouFlow-v1.1.0-unsigned.hap)

---

## 小白 3 分钟安装指南（HAP）

前往 **[GitHub Releases](https://github.com/hyfdracula/douflow/releases/latest)** 下载最新未签名安装包（`DouFlow-v1.1.0-unsigned.hap`）。

> **为什么开源鸿蒙项目提供 `unsigned.hap`？**
> HarmonyOS NEXT 强制要求真机安装包携带绑定本机 UDID 的调试签名 Profile，个人调试签名无法跨设备通用。请按下方最适合你的方式 3 分钟装上手机：

### 方式一：零代码小白推荐（免装 DevEco Studio，用 HoKit 一键自签安装）

1. **手机打开开发者模式**：打开手机 **设置 -> 关于本机 -> 连续点击 HarmonyOS 版本 7 次**，返回 **系统 -> 开发者选项**，开启 **USB 调试**（或无线调试）。
2. **准备签名工具**：在电脑上下载开源图形化工具 **HoKit**（或同类鸿蒙一键自签安装器）。
3. **一键重签名并安装**：
   - 用数据线连接手机与电脑，在手机上点「允许调试」；
   - 打开 HoKit，登录你自己的华为账号（工具会自动为你的手机注册调试 Profile）；
   - 将从本仓库 Releases 下载的 `DouFlow-v1.1.0-unsigned.hap` 拖入工具，点击 **一键签名并安装** 即可在桌面看到 **抖音山寨版**。

### 方式二：鸿蒙模拟器极速体验（无需签名）

下载 `DouFlow-v1.1.0-unsigned.hap` 后，在终端执行：

```powershell
hdc install -r DouFlow-v1.1.0-unsigned.hap
```

### 方式三：源码自动签名安装（适合开发者）

1. 使用 **DevEco Studio（HarmonyOS NEXT API 26 SDK）** 打开本项目目录；
2. 连接已开启 USB 调试的鸿蒙真机；
3. 进入 **File -> Project Structure -> Signing Configs**，勾选 **Automatically generate signature** 登录华为账号自动签名；
4. 点击顶部 **Run** 一键安装到真机。

---

## 核心特性（v1.1.0 极简流畅版）

### 1. 极简贴边、一切为看视频服务
- **彻底移除「发现」页**：底部仅保留超薄贴底双 Tab（`首页` | `我的`），顶栏清爽透明无框（`推荐` | `关注`），中心 90%+ 画面 100% 无遮挡。
- **右侧单列贴边互动栏**：去气泡纯图标 + 柔和投影，头像、点赞、评论、收藏与「更多」紧贴右缘；无水印保存、清屏纯净观看、复制链接、倍速切换与屏蔽作者全部收纳至「更多」液态玻璃抽屉。
- **热搜榜随时可关闭**：搜索页右上角或「设置 -> 纯净筛选与热搜开关」一键关闭抖音热搜，关闭后不请求任何热搜接口。
- **经典青红音符桌面图标**：贴近经典视觉的青/红光学重影音符图标，并支持 API 26 动态切换「暗夜音符 / 纯白音符」两套图标。

### 2. 极致流畅的 120Hz 原生播放与省电架构
- **零常驻 Chromium 开销**：`ArkWeb` 护航内核改为按需唤醒并在空闲 12 秒后自动卸载，日常刷视频零浏览器渲染进程占用。
- **视频层零实时模糊过绘**：视频画面之上彻底去除逐帧 GPU 实时模糊，彻底杜绝滑刷掉帧。
- **硬件解码池自动休眠**：仅预热紧邻的下一条视频，离屏距离超过 1 条自动释放底层 `AVPlayer` 解码器，连续滑刷百条不发热不卡顿。
- **极速冷启动**：并行初始化访客凭证，首屏直连高密度推荐接口，一键无水印原片直存系统相册。

### 3. 原生零门槛登录（扫码 + 手机验证码）
- **原生扫码登录**：直出高清官方登录二维码，实时轮询扫码/确认状态；支持鸿蒙原生 `SaveButton` 一键存二维码到相册，同一部手机也能直接打开抖音扫相册登录。
- **原生手机验证码登录**：直接输入 `+86` 手机号与 6 位短信验证码；若触发抖音安全滑块验证，仅在原位平滑展开验证窗口，验证通过后自动续发。
- **多账号本机切换**：右上角抽屉支持多账号一键切换与 Cookie 导入，所有凭据仅存本机。

### 4. HarmonyOS 6 旗舰视觉、物理动效与 9 级触感
- **统一物理弹簧内核**：集中收口物理弹簧与非弹性曲线，支持设置页零重启即时切换 **灵动 / 经典** 动效与 **沉浸光感（液态玻璃）/ 经典实色** 皮肤，内置 8 套主题强调色。
- **全套旗舰动效**：`BloomWaveTracker` 真实空间距离瀑布绽放、二段式 `180°` 图标旋正、顶栏右 -> 左错峰横扫、4 帧 GPU 快照深浅色溶解、评论抽屉软键盘耦合与 9 级线性马达触感。

---

## 本地构建

```powershell
$env:DEVECO_SDK_HOME = 'D:\software\DevEco Studio\sdk'
$env:NODE_HOME       = 'D:\software\DevEco Studio\tools\node'
node 'D:\software\DevEco Studio\tools\hvigor\bin\hvigorw.js' assembleHap -p buildMode=release --no-daemon
```

产物位于：`entry/build/default/outputs/default/entry-default-unsigned.hap`。

---

## 免责声明

本项目为开源技术学习与 HarmonyOS NEXT 原生开发研究作品，与字节跳动 / 抖音官方无任何关联。请合理合规使用，遵守平台服务条款与相关法律法规，尊重创作者版权。详见 [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md) 与 [LICENSE](./LICENSE)。
