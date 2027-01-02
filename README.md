<div align="center">

<img src="docs/images/readme/banner.webp" width="100%" alt="Chogumi iOS">

# Chogumi iOS

**好看、流畅的 [Bangumi](https://bgm.tv) 原生 iOS 客户端**  
*原生 Swift + SwiftUI，面向 iOS 26 设计*

<p align="center">
  <img src="https://img.shields.io/badge/iOS-26.0%2B-111111?style=for-the-badge&logo=apple&logoColor=white" alt="iOS 26.0 起">
  <a href="https://github.com/TouhouGO/Chogumi"><img src="https://img.shields.io/badge/Android%20%E7%89%88-Chogumi-3ddc84?style=for-the-badge&logo=android&logoColor=white" alt="Android 版 Chogumi"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/%E5%BC%80%E6%BA%90-GPL--3.0-orange?style=for-the-badge" alt="GPL-3.0"></a>
</p>

</div>

<br>

### 关于「点格子」进度的重要说明

> [!IMPORTANT]
> **Chogumi 的单集进度以「看到此处」为核心逻辑，安装前请知悉：**
>
> 1. **默认向前顺推**：点下某一集，默认将该集及此前的所有单集一并标为「看过」（跨度较大时会先确认，防止误触）。
> 2. **不提供单集细分状态**：不保留网页端对单集分别标记「想看」「抛弃」等细分状态的操作（网页端已标过的仅作展示）。

> [!CAUTION]
> 如果你习惯对单个剧集分别标记不同状态，请勿使用本客户端，以免打乱标记习惯。

---

### 核心体验

- **自由排布的探索页**：没有算法推荐，按题材、年代、制作公司、标签与排序任意组合筛选，任何组合都能固定到探索页并自由拖拽排布。点右上角「整理模块」可为每个分类选择影院、扉页或流幕轮播。
- **轻快的追番与放送**：物理键帽式章节进度、七日放送排期，以及桌面与锁屏交互式小组件，随时随地推进下一话。
- **系列脉络与作品透视**：同系列正传、续作与剧场版横向贯通；作品页集成评分与讨论走势、章节讨论、角色阵容与完整 BBCode 社区阅读。
- **专注模式与清净过滤**：一键隐藏社区、他人评分、全站排名与封面角标（保留自己的打分短评）；支持小组屏蔽、官方绝交名单与 NSFW 开关。
- **个人生涯与实用细节**：故事式个人生涯回顾与分享卡；按需开启的社区与开播系统通知；内置直连与 HTTP / SOCKS5 应用内代理及连接诊断。

<br>

<p align="center">
  <img src="docs/images/readme/overview.webp" alt="探索、作品详情、数据透视、追番进度、每日放送、深色模式" width="100%" />
</p>

<details>
<summary><b>点击展开查看更多界面截图</b></summary>

| 今日 | 多维筛选 | 筛选结果 | 整理模块 |
|:---:|:---:|:---:|:---:|
| <img src="docs/images/readme/today.webp" alt="今日"> | <img src="docs/images/readme/filter.webp" alt="多维筛选"> | <img src="docs/images/readme/search-results.webp" alt="筛选结果"> | <img src="docs/images/readme/arrange.webp" alt="整理模块"> |
| **系列与角色** | **全部章节** | **单集讨论** | **深色详情** |
| <img src="docs/images/readme/subject-series.webp" alt="系列与角色"> | <img src="docs/images/readme/episodes.webp" alt="全部章节"> | <img src="docs/images/readme/discussion.webp" alt="单集讨论"> | <img src="docs/images/readme/subject-dark.webp" alt="深色详情"> |

</details>

---

### 获取与安装

支持 iOS 26.0 及以上的 iPhone 和 iPadOS 26.0 及以上的 iPad。iPad 可横竖屏全屏使用，沿用 iPhone 布局。目前通过 [GitHub Releases](https://github.com/TouhouGO/Chogumi-iOS/releases) 提供未签名 IPA 供自签安装。

<details>
<summary><b>关于账户安全与网页会话</b></summary>

<br>

绝大部分读写走 bgm.tv 官方接口，少数因接口限制依赖网页会话的操作（如移除收藏、取消收藏角色/人物、解除好友、绝交、修改个人资料、删除动态、加入/退出小组、站内短信及发帖/回复人机验证）需配合网页会话完成。

</details>

---

### 关于名字

Bangumi 番组计划在 2008 年起步时，开发代号叫做 **Chobits**；2009 年正式定名为「Bangumi 番组计划」（[Bangumi 编年史](https://bgm.tv/about)）。**Chogumi** 是对前世今生的致敬。

---

<p align="center">
  <a href="PRIVACY.md">隐私说明</a> ｜ <a href="docs/dev/workflow.md">开发与构建</a> ｜ <a href="docs/dev/guide.md">工程结构</a> ｜ <a href="CONTRIBUTING.md">参与贡献</a> ｜ <a href="SECURITY.md">安全问题</a>
</p>

<p align="center">
  <sub>数据来自 <a href="https://bgm.tv">Bangumi 番组计划</a> 与 <a href="https://github.com/bangumi-data/bangumi-data">bangumi-data</a>；以 <a href="LICENSE">GPL-3.0</a> 开源</sub>
</p>
