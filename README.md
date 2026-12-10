# T9 拨号 — iOS 拨号 App（tel: 转接版）

一个 SwiftUI 写的 iPhone 拨号 App，目标 iOS 17.0+，可以在 iOS 26 / 27 上运行。
在原生电话 App 的基础能力之上，增加了 **T9 拨号**：在拨号盘上按数字，就能按拼音
首字母 / 全拼 / 号码实时筛出联系人。

> 这是 **tel: 转接版**，不是 LiveCommunicationKit 默认拨号版。
> 没有使用任何私有 API、没有拨号权限（entitlement）、没有越狱 / 破解代码。

## 功能

| Tab | 内容 |
| --- | --- |
| 拨号 | 拨号盘 1–9、*、0（长按 0 出 `+`）、#、删除键、号码显示、绿色拨号键 |
| 拨号盘 T9 | 输入数字实时过滤联系人；点一下匹配结果就填入该联系人的号码；长按匹配结果弹出复制菜单（复制姓名 / 复制号码 / 复制姓名和号码），复制后顶部短暂显示“已复制”提示 |
| 通讯录 | 通过 `CNContactStore` 读取系统通讯录（需授权），支持搜索、详情页拨号、加星标 |
| 最近通话 | 只显示**用本 App 拨出**的电话，本地保存，最多 100 条，可左滑删除 / 一键清空 |
| 个人收藏 | 星标联系人一键拨号 |

### T9 规则

- 2=ABC、3=DEF、4=GHI、5=JKL、6=MNO、7=PQRS、8=TUV、9=WXYZ
- 匹配联系人**姓名**和**电话号码**：
  - 英文名按字母转数字匹配，例如 `5646` = JOHN，`57` = JS
  - 中文名用 `CFStringTransform` 转拼音后匹配，支持**全拼**和**拼音首字母**，
    例如张三：`94264`（zhang）或 `97`（zs）
  - 号码按子串匹配，输后四位也能找到
- 纯逻辑在 `T9Dialer/T9Engine.swift` 里，不依赖 UIKit / 通讯录，可以直接单元测试，
  测试在 `T9DialerTests/T9EngineTests.swift`。
- T9 索引会保存到本机（Application Support 里的 `t9-index-cache.json`），下次打开
  App 直接用缓存、不用重建；后台会无感比对通讯录，只给新增 / 改动过的联系人重建
  条目，删掉的联系人也会从索引里去掉。诊断页的“通讯录”一节会显示本次同步新增
  了多少联系人和索引条目。

## 诚实说明：这个版本做不到什么

在 Mac 上编译前，请先理解这几点，它们是 iOS 平台的限制，不是这个工程的 bug：

1. **拨号会弹确认框。** 点拨号后，App 打开 `tel://` 链接交给系统，iOS 会弹出
   “呼叫 138…？”的确认框，必须你点确认才会拨出。这是 Apple 在 iOS 10.3+
   之后的规定，没有公开 API 能绕过。只有设为 LiveCommunicationKit 默认拨号
   App 才能免确认，那个版本需要 `com.apple.developer.dialing-app` 权限，
   一般要经过 Apple 审核，本工程 deliberately 没有走那条路。
2. **看不到系统通话记录。** iOS 不允许第三方 App 读取系统通话记录。
   “最近通话”里只有你用本 App 拨出的电话；用原生电话打的、接到的电话都不会出现。
3. **没有语音信箱。** 语音信箱是运营商 / 系统能力，第三方 App 做不了。
4. **不能替换原生电话界面。** 来电界面、锁屏通话界面仍然是系统的；
   本 App 只是一个可以发起呼叫的拨号器。
5. **不能强制指定用哪张卡拨出（双卡）——这是受 iOS 系统限制的
   临时方案。** iOS 没有公开 API 让第三方 App 为 `tel:` 呼叫选卡
   （苹果尚未开放相关接口，双卡管理 API 仍在开发中），实际线路由
   系统决定：用“设置 → 蜂窝网络 → 默认语音号码”，或该联系人在
   系统通讯录里的首选线路。因此本 App 目前只能采用以下临时方案：
   检测出两条线路、让你把它们对应到主号 / 副卡、记下全局默认和
   每个联系人的偏好，并在最近通话里标出你选的是哪张卡（只是你的
   意向，不是实际用的卡）；给某个联系人选了主号 / 副卡后，首次拨打
   时会提示你打开系统名片、把首选线路设一次，设好之后系统就会优先
   用那张卡。如果苹果以后开放了相关接口，这个临时方案应当被直接
   选卡取代。App 里任何地方都不会声称自己能强制选卡。

## 工程结构

```
T9Dialer.xcodeproj/          Xcode 工程
T9Dialer/
  T9DialerApp.swift          App 入口，注入两个 Store
  ContentView.swift          四个 Tab：拨号 / 通讯录 / 最近通话 / 个人收藏
  DialPadView.swift          拨号盘 + T9 实时搜索 + tel: 拨号
  T9Engine.swift             纯 T9 逻辑（拼音、全拼、首字母、号码匹配）
  ContactStore.swift         CNContactStore 读取通讯录
  CallHistoryStore.swift     本地最近通话（JSON）+ 收藏（UserDefaults）
  ContactsView.swift         通讯录列表、搜索、详情、拨号、收藏
  RecentsView.swift          最近通话（仅本 App 拨出）
  FavoritesView.swift        收藏一键拨号
  Models.swift               AppContact / CallRecord / FavoriteContact / DialHelper
  DualSIM.swift              双卡线路检测、主号 / 副卡映射与选卡偏好
  CallFormatting.swift       通话类型、颜色、北京时间格式、号码归一化
  AvatarStore.swift          联系人头像（相册）本地保存
  AvatarCrop.swift           头像裁剪（拖动 / 双指缩放、圆形预览）
  ContactSheets.swift        系统新建联系人 / 加到现有联系人 / 系统名片
  T9IndexCache.swift         T9 索引本地缓存与后台增量同步
  Info.plist                 含 NSContactsUsageDescription（通讯录权限说明）
  Assets.xcassets/           AppIcon 占位 + AccentColor
T9DialerTests/
  T9EngineTests.swift        T9 拼音 / 首字母 / 号码匹配测试
```

### ⚠️ 仓库里的文件不要删

- **不要删 `T9DialerTests` 文件夹。** 测试不影响 App 编译，但工程文件
  `project.pbxproj` 里引用了它，删掉它构建就会失败（之前就因此失败过
  两次）。留着它，App 一样能编出来。
- **不要删 `T9Dialer.xcodeproj`、`T9Dialer` 文件夹。** 它们必须在仓库根目录，
  工作流就是从那里找工程编译的；删掉之后构建会报
  `xcodebuild: error: 'T9Dialer.xcodeproj' does not exist`。
- 正确做法：每次都**完整上传整个 `T9Dialer.zip` 的内容**到仓库根目录，
  覆盖同名文件，不要只挑几个文件传，也不要在网页上删文件夹。

- Bundle ID（占位）：`com.noah.t9dialer` —— **必须改成你自己的**，见下文。
- Deployment Target：iOS 17.0；Swift 5；SwiftUI；只支持 iPhone（`TARGETED_DEVICE_FAMILY = 1`）。

## 在 Mac 上编译出 IPA

> 本工程是在 Linux 环境下编写的，**这里没有 Xcode，无法直接编译出 IPA**。
> 下面的步骤需要在 Mac 上完成。你不需要把任何账号、证书发给别人。

1. 把整个 `t9-dialer` 文件夹拷到 Mac，打开 `T9Dialer.xcodeproj`。
2. 选中工程 → Target `T9Dialer` → **Signing & Capabilities**：
   - 勾选 **Automatically manage signing**；
   - **Team** 选你自己的开发者账号（个人免费账号也可以，见注意事项）；
   - **Bundle Identifier** 改成你自己的，例如 `com.你的名字.t9dialer`，
     不能和别人的重复。
3. 确认 **Deployment Target** 是 iOS 17.0（或你手机的版本）。
4. 连接 iPhone（或选一个模拟器先跑通）：
   - 先点 Run（▶），在真机上确认能打开、能授权通讯录、T9 搜索和拨号都正常。
   - 首次在真机运行，手机上要去“设置 → 通用 → VPN 与设备管理”信任你的开发者 App。
5. 导出 IPA：菜单 **Product → Archive**，Archive 完成后点
   **Distribute App → Development**（或 **Ad Hoc**，取决于你的账号类型）
   → 按向导导出，得到 `.ipa` 文件。

### 免费个人账号的注意事项

- 免费账号签出的 App 有效期一般只有 **7 天**，到期要重新签名安装；
  付费 Apple Developer Program 账号（99 美元/年）有效期为 1 年。
- 免费账号同一时间可装的自签名 App 数量有限。
- Bundle ID 改成你自己的之后，之前装的版本会被视为另一个 App。

## 不用 Mac 编译：GitHub Actions（Windows 也能用）

Xcode 只在 macOS 上跑，Windows 本机装不了。所以这条路是让 GitHub 云端的
Mac 帮你编，编出来的是**未签名的 IPA**，你再用自己的证书走 LCSign 签名安装。
本工程已经带好了配置文件：`.github/workflows/ios-build.yml`。

1. 在 GitHub 上新建一个**私有**仓库（Private，别选 Public，代码只给你自己看）。
2. 把整个 `t9-dialer` 文件夹推上去。Windows 上可以用 GitHub Desktop，
   也可以在命令行里：
   ```
   git init
   git add .
   git commit -m "T9Dialer"
   git branch -M main
   git remote add origin https://github.com/你的用户名/你的仓库名.git
   git push -u origin main
   ```
   注意：不要把 `.p12`、`.mobileprovision`、密码放进仓库。这个工作流不需要它们。
3. 打开仓库页面 → **Actions** → 左边选 **Build unsigned IPA** → 右边点
   **Run workflow**，等它跑完（小工程一般几分钟）。
   也可以直接 push 到 `main` 分支，它会自动跑。
4. 跑完后在那次运行的页面往下翻，找到 **Artifacts**，下载
   `T9Dialer-unsigned-ipa`，里面就是 `T9Dialer-unsigned.ipa`。
5. 把这个未签名的 IPA 传到 iPhone，按下面 LCSign 的步骤，用你自己的证书签名安装。

注意：
- GitHub 的 macOS 机器是按分钟计费的，私有仓库没有公有仓库那么多免费额度，
  跑之前先看一眼当前的价格，一个小工程一次一般就几分钟。
- 这个工作流在写的时候还没有实际跑过，第一次跑如果报错，报错信息里通常会
  直接写明原因（比如 runner 上的 Xcode 版本变了），按报错改就行。
- 工作流只做编译打包，不做签名、不上传 App Store。

## 用 LCSign + 自己的开发者账号侧载安装

1. 在 Mac 上按上面步骤导出 `.ipa` 之后，把 `.ipa` 传到 iPhone。
2. 在 LCSign 里先导入你自己的签名材料：
   - **证书**：你的 `.p12` 文件（从钥匙串 / Xcode 导出的开发者证书）；
   - **描述文件**：与之匹配的 `.mobileprovision`。
   - LCSign 的流程是：导入证书 → 导入 IPA → Sign（签名）→ Install（安装）。
3. 安装后如果打不开，去“设置 → 通用 → VPN 与设备管理”信任对应的开发者 App；
   视 iOS 版本可能还需要开启“开发者模式”（设置 → 隐私与安全性 → 开发者模式）。

### 安全警告（重要）

- **永远不要把 `.p12`、`.mobileprovision`、Apple ID 密码上传到不信任的在线签名网站。**
  `.p12` 里有你的开发者证书私钥，别人拿到就能以你的名义给任意 App 签名。
  只在你自己的 Mac / 你自己的 iPhone 本机上用，证书文件不要发给任何人，
  也不要贴到聊天记录里。本工程里**没有**、也不需要任何证书文件。
- LCSign 厂商声称支持 iOS 17.x 到 iOS 27+，但 **iOS 27 的兼容性没有被独立验证过**，
  在你的设备上以实际安装结果为准。
- 只安装你自己编译出来的 IPA，不要用 LCSign 去签来源不明的 IPA。

## 单元测试

在 Xcode 里按 `Cmd+U` 运行测试，`T9EngineTests` 会覆盖：

- 字母 → 数字映射（`zhang` → `94264`）
- 中文名转拼音：全拼（`zhangsan`）和首字母（`zs`）
- 全拼 / 首字母 / 英文名匹配与不匹配
- 号码子串匹配（后四位也能找到）
- 双卡选卡：线路映射、全局默认与每个联系人的偏好、一次性提示、
  最近通话里选卡的保存与旧版本记录的兼容
- 头像裁剪：基础缩放、缩放上下限、偏移钳制、裁剪渲染（方形输出）
- 双卡说明文案：明确写清是受 iOS 系统限制的临时方案
- 长按复制：T9 结果行的复制文案（姓名 / 号码 / 姓名+号码）、多号码取首选号码、无名联系人的兜底

## 许可证 / 备注

- 本工程遵循 **MIT License** 开源协议（见仓库根目录的 `LICENSE` 文件），任何人可以自由使用、修改和再分发，允许进行二次开发。
- 本工程为你个人使用而写，代码全部是原创的 SwiftUI 代码。
- 如果以后想升级到 LiveCommunicationKit 默认拨号版（免确认拨号、读取成为默认
  拨号后的通话历史），需要另外申请 `com.apple.developer.dialing-app` 权限，
  架构要改动较大，可以再单独做。
