# Third-Party Notices

DouFlow is released under the GNU General Public License v3.0 (GPL-3.0).
The on-device signing implementation in `entry/src/main/ets/core/sign/` adapts and ports algorithms studied in the following open-source projects, with deep appreciation to their authors and maintainers:

1. **Evil0ctal/Douyin_TikTok_Download_API**
   - Repository: https://github.com/Evil0ctal/Douyin_TikTok_Download_API
   - License: Apache License 2.0
   - Components referenced: SM3 digest, `a_bogus` (`bdms.js v1.0.1.19-fix.01`) native signer, and `secsdk` `webSignUrl` (`x-secsdk-web-signature`) algorithm.

2. **JoeanAmier/TikTokDownloader**
   - Repository: https://github.com/JoeanAmier/TikTokDownloader
   - License: GNU General Public License v3.0 (GPL-3.0)
   - Components referenced: Douyin Web API query parameter templates, `ttwid` / `webid` registration endpoints, and `a_bogus` / `websign` adaptations.

3. **chawu691/bytedance-nomark**
   - Repository: https://github.com/chawu691/bytedance-nomark
   - Components referenced: HarmonyOS `ArkWeb` cookie capture design pattern for beginner-friendly login.

All HarmonyOS UI components, motion curves, liquid-glass material architecture, 9-level haptics engine, and native AVPlayer controllers are 100% original ArkTS implementations with zero external ohpm package dependencies.
