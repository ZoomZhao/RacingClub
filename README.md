# RacingClub

马术路线谜题。Android 使用 Kotlin / Jetpack Compose / Canvas，iOS 使用 Swift / SwiftUI / Canvas，两端都不使用 WebView。另有独立的 Web 版，参照 Android 实现，适配手机、平板和电脑。

仓库：[ZoomZhao/RacingClub](https://github.com/ZoomZhao/RacingClub)（私有）。80 关数据、参考照片和设计素材纳入版本管理；构建缓存、APK 和模拟器录屏不纳入 Git。

## 玩法

- 使用横屏双栏。左侧是 5×4 棋盘和固定操作栏，右侧是路线、拼板托盘和放置反馈。计时器在棋格外。第 1 关会显示可关闭的四步引导，局内可从玩法说明重看。
- 点拼板选中，再点一次转 90°。选中托盘里的拼板后可以先旋转再点空格放置，也可以直接拖入棋盘。拖动时显示落点，越界时保留原位。临时重叠时，点托盘里的下层拼板可将它置顶。消除重叠后才会判定通关。
- 拼板按题面首次出现的顺序排列，重复编号只在托盘里出现一次。路线上的重复障碍仍要逐次跨过。托盘按剩余空间调整列数，必要时局部滚动。
- 旋转绕拼板的一个角进行。只有转出棋盘时才换角或向内收，棋盘中部连续转 4 次回到原格。首页和对局设置都能选择双向、仅顺时针或仅逆时针。
- 三端第 65–80 关都支持自动识别起终点。只剩一组可行组合时自动补齐，存在多组时点入口木牌选择。两端可以相同。若手选端点与棋面冲突，棋面会保留，方便继续修改。
- 路线满足要求并稳定 250 毫秒后起跑。起跑时停表并记录一次成绩。跑动时显示金色轨迹、跨栏进度和跳过按钮。减少动效时可直接进入结算。结算显示奖章、星级、用时、步数、提示和本关最佳，支持重玩、下一关和回到选关。

共 80 关，自由选关。五档难度为入门 01–16、初级 17–32、专家 33–48、大师 49–64、宗师 65–80。首页优先继续所选难度中最近操作的未完成棋局，只选择起点或终点也会保留。没有未完成棋局时推荐首个未通关的关卡。

## 存档与兼容性

三端各自保存本机数据。Android 将 `progress-v1` 迁移到 `progress-v2`，iOS 将 `level-<id>` 逐关迁移到 `level-v2-<id>`，Web 将 `racingclub.web.v1` 迁移到 `racingclub.web.v2`。迁移会核对写入结果，失败保留旧数据。Android 和 Web 对局用时以毫秒存储，iOS 用秒，排行榜统一使用毫秒。

旧档中只有明确的完成标记或已结束的关卡记录才计入完成数。仅有历史成绩时保留最佳纪录。清空全部进度需要再次确认，清空后保留成绩和旋转偏好。每关本机榜保留前 10 条，独立完成优先，再按用时和步数排序。

## Android

工程在 `native/android/`。当前版本 0.1.7（versionCode 8），Android 8.0 / API 26 起。Release 关闭 debuggable，启用 R8 与资源压缩，使用固定签名。

```sh
cd native/android
./gradlew :app:assembleRelease :app:testReleaseUnitTest
```

需要本机 `JAVA_HOME` 与 Android SDK。签名文件在 `native/android/.signing/`，不纳入 Git；新环境参考 `release-signing.properties.example`。APK 位于 `app/build/outputs/apk/release/app-release.apk`。

推送到 GitHub 后，[Android APK](https://github.com/ZoomZhao/RacingClub/actions/workflows/android-apk.yml) 工作流会运行 Android Release 单元测试，构建并验证签名 APK。APK 和测试报告会上传到该次运行的 Artifacts，保留 14 天。

## iOS

工程在 `native/ios/RacingClub.xcodeproj`，部署目标 iOS 17，横屏，支持 iPhone 与 iPad。版本 0.1.7（build 8）。

```sh
sh tools/verify-swift-core.sh
sh tools/verify-swift-layout.sh
node tools/build-ios.mjs
```

iOS 使用 SwiftUI Canvas 绘制透视棋面、立体栏杆和马匹网格，触点复用棋面投影的逆变换。`verify-swift-layout.sh` 在 macOS 离屏渲染实际 SwiftUI 视图并检查触点映射，截图保存在 `output/swift-layout/`。这项测试不覆盖 iOS 真机的安全区、帧率或 VoiceOver。命令行产物是未签名的 `.app`，真机安装需要在 Xcode 中选择开发团队并签名。

## Web 版

```sh
npm start
```

打开 `http://localhost:4173`。默认只监听本机。Web 版包含全部 80 关，规则、提示、排行榜和 3D 棋盘与 Android 一致，用 Canvas 2D 绘制，不依赖第三方库。

- `src/rules.js` 包含规则、对局和存档。中途切到后台、竖屏或窗口太窄时会暂停对局，未完成的拖动会取消。恢复横屏后可以继续。仅在玩家主动进入全屏且浏览器支持时尝试锁定方向。
- `src/app.js`、`src/layout.js` 和 `src/style.css` 实现双栏、托盘、操作栏和弹窗。`src/scene.js` 绘制立体棋盘和马匹。鼠标悬停在空格可预览落点。
- 支持拖拽、点按和键盘操作。聚焦难度标签时左右方向键切换难度。进入对局后用数字选板（0 选 10 号），Enter 放置，R/E/Q 旋转，方向键移动，Delete 移回，Esc 取消选择，Ctrl/⌘ + Z 撤销，H 提示。

## 验证与交付

```sh
npm ci
npm test
npx playwright-core install --only-shell chromium
npm run test:ui
```

`npm run build:web` 生成可部署到静态 HTTP 服务器的 `dist/web/`。`npm run test:ui` 会先构建，再用 Chromium 对发布目录验证八种横屏尺寸和关键流程，截图写入 `output/web-landscape/`。Playwright 仅用于开发测试。

三端规则测试都读取 `shared/session-scenarios.json`，其中包含模拟时间、层级、端点推断、后台暂停与结算。共享检查还会验证三端关卡和马匹模型的字节一致性。独立的 `client-checks.yml` 在相关拉取请求或手动触发时执行 Web 和 iOS 检查。原 Android 签名发布流程保持单独运行。

使用专用模拟器执行 `ANDROID_SERIAL=emulator-5554 bash tools/verify-android-emulator.sh`，按实际端口替换编号。设备测试会清理测试应用的进度、成绩和偏好。验证签名包可在仓库根目录运行 `python3 tools/verify-release-apk.py native/android/app/build/outputs/apk/release/app-release.apk`。

## 数据

`references/level-catalog.json` 与 `references/piece-topology.json` 是题面和道路来源。`node tools/export-game.mjs` 导出 `shared/game-data.json`，并同步到两端原生资源。通关按真实端口和障碍顺序判断，不对照提示答案。

`node tools/generate-hints.mjs` 重新计算没有解答照片的 77–80 关提示。`docs/游戏规则.txt`、`docs/关卡索引.txt` 和 `docs/关卡核对报告.txt` 是逐关核对记录。`references/` 保留原始照片和裁切图。

`shared/service-contract.json` 预留了服务端开局、结算和排行榜接口。目前成绩只存在本机，不是经过服务端验证的线上成绩。

## 第三方素材

- 3D 马：Quaternius《Ultimate Animated Animal Pack》中的 Horse，[CC0](https://quaternius.com/packs/ultimateanimatedanimals.html)。`native/android/tools/bake_horse.py` 把它的 `Gallop` 和 `Gallop_Jump` 动画逐帧烘焙成 `res/raw/horse_quaternius.bin`。重新生成后同步到 `public/assets/web/horse.bin` 和 `native/ios/RacingClub/Resources/horse.bin`。烘焙命令为 `python3 -I native/android/tools/bake_horse.py Horse.gltf native/android/app/src/main/res/raw/horse_quaternius.bin`。
