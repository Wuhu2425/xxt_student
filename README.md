# 学习通作业助手（xxt_student）

<p align="center">
  <img src="assets/icon/app_icon.png" width="128" alt="应用图标" />
</p>

面向学生的**非官方**学习通（超星）跨平台客户端，使用 Flutter 编写，一套代码支持 **Android / iOS / macOS / Windows**。

> ⚠️ 本项目为个人学习 / 技术交流用途的非官方客户端，与超星学习通官方无关。
> 仅用于访问**你自己的账号**，请遵守所在学校的规定及学习通用户协议，不得用于代刷、代考等违规用途。
> 内部接口可能随超星改版而变化，如遇失效欢迎提 Issue。

## 下载安装

👉 **[前往 GitHub Releases 下载](https://github.com/Wuhu2425/xxt_student/releases/latest)**

| 系统 | 下载文件 | 说明 |
|---|---|---|
| Android | [xxt_student-1.0.4-android.apk](https://github.com/Wuhu2425/xxt_student/releases/download/v1.0.4/xxt_student-1.0.4-android.apk) | Android 7.0+，通用 APK；安装时需允许「安装未知来源应用」 |
| Windows | [xxt_student-1.0.4-windows-setup.exe](https://github.com/Wuhu2425/xxt_student/releases/download/v1.0.4/xxt_student-1.0.4-windows-setup.exe) | Windows 10/11 64 位；首次安装默认到 `D:\学习通作业助手`（无 D 盘时回退到用户程序目录），已安装旧版时自动覆盖更新；默认创建桌面快捷方式，无需管理员权限 |
| macOS | [xxt_student-1.0.4-macos.dmg](https://github.com/Wuhu2425/xxt_student/releases/download/v1.0.4/xxt_student-1.0.4-macos.dmg) | macOS 12+，打开 DMG 后将应用拖入 Applications |
| iOS | 暂未提供安装包 | 需自行使用 Xcode 编译安装 |

> 安装提示：Windows / macOS 安装包为未签名测试版本，首次打开可能需要右键选择「打开」或在系统提示中确认继续；Android 安装时请允许安装未知来源应用。

> Windows 说明：安装包已内置 VC++ 运行库，按当前用户安装（无需管理员权限）。首次安装默认目录为 `D:\学习通作业助手`（无 D 盘时回退到 `%LOCALAPPDATA%\Programs\学习通作业助手`）；安装新版时会自动沿用原目录覆盖更新，不再弹出目录选择页，并默认勾选创建桌面快捷方式。可通过「设置 → 应用」或开始菜单中的卸载入口卸载。

## 功能特性

- **登录**
  - 学习通 App 扫码登录（二维码状态轮询）
  - 手机号 / 账号 + 密码登录（AES-128-CBC 加密后提交，Cookie 仅保存在本机）
  - 会话持久化，重启自动恢复登录态
- **作业列表（本学期）**
  - 以「作业中心」数据源拉取本学期作业，自动过滤旧学期遗留条目
  - 自动区分 **未完成 / 超时 / 已完成** 三个分组（超时 = 未提交且已过截止时间）
  - 支持按课程筛选、下拉刷新；标题栏显示当前学年学期
- **作业详情**
  - 展示题量、满分、作答时间、得分
  - 老师附件列表
  - 我的提交记录：第 N 次提交、得分、提交文件（支持已提交附件识别）
- **文件预览与下载**
  - 图片 / PDF / 纯文本 App 内预览
  - Office、压缩包等下载后调用系统应用打开
  - 支持 UTF-8 文件名、302 跳转 CDN 下载及反爬提示
- **在线作答与提交**
  - 支持题型：单选、多选、判断、填空（多空，含题型 9/10 变体）、简答，以及名词解释 / 论述 / 计算等文本类题型
  - 题干与选项富文本渲染：图片加载（携带必要 Referer / Cookie）、**HTML 表格排版（支持 rowspan/colspan 合并单元格）**、加粗斜体上下标等
  - **题目/选项文字可选取复制**：Android 长按选取，桌面端鼠标拖选复制
  - **点击图片放大**：题目、选项、答案中的图片可点击全屏查看并缩放
  - 简答类题型支持**附件上传**（multipart 直传学习通 upload-ans）；图片附件在输入框内显示缩略图预览、文件附件显示为文件条目，可移除/点击放大
  - 支持**暂存草稿**（pyFlag=1）：关闭后再次打开自动回填上次作答（选择/判断/填空/简答及附件）
  - **修改答案 / 查看回答**：已提交作业在截止时间前可点击「修改答案」查看并修改上次作答内容后重新提交；截止时间过后只能「查看回答」（题目、我的答案与附件、正确答案）
  - 提交前二次确认；提交成功自动刷新列表并切换到已提交详情视图
  - 包含暂不支持题型（连线、排序、阅读理解等）时给出提示并禁用提交
- **桌面体验**
  - macOS / Windows / Linux 宽窗口下采用左右分栏（左侧列表收窄 + 右侧详情面板），手机端保持整页跳转
- **检查更新**
  - **应用启动后自动静默检查** GitHub Releases 最新版本（仅发现新版本时弹窗，失败/已是最新不打扰）
  - 右上角菜单「检查更新」可手动检查；有新版时展示更新说明，点击「立即下载」会按当前系统自动下载对应的 Release 安装包（无对应平台资源时回退到 Release 页面）
  - 优先使用 GitHub API；遇到匿名 API 限流（HTTP 403）时自动回退解析 GitHub Releases 页面，确保检查更新可用
- **应用图标**
  - 矢量设计（SVG 源文件位于 `assets/icon/`），已生成 Android 自适应图标、iOS/macOS 全尺寸图标、Windows `.ico`

## 技术栈

- Flutter 3.50+ / Dart 3.14+
- 网络：`dio` + 自实现的多域 CookieJar 与重定向跟随
- HTML/XML 解析：`html`
- 加密：`encrypt`（登录参数 AES 加密）
- 本地存储：`path_provider`、`shared_preferences`
- 文件：`file_picker`（附件选择上传）、`open_filex`（系统应用打开）、`pdfrx`（PDF 内置预览）
- 状态管理：`provider`

## 目录结构

```
lib/
├── core/        网络会话层：CookieJar、ChaoxingHttp（含 multipart 上传）、本地会话存储
├── api/         业务接口：登录、课程、作业列表/详情/提交、附件下载
├── parsing/     HTML/JSON 解析：课程、作业列表、作业详情、附件、提交记录、作答表单
├── models/      数据模型：课程、作业、作业详情、作答表单等
├── state/       ChangeNotifier 控制器：会话、作业列表
├── pages/       登录页、作业列表页、作业详情页、作答页、预览页
└── widgets/     作业卡片、附件条目、富文本内容渲染（图片/表格）
test/            解析器、CookieJar、分组规则、作答表单、富文本表格等单元测试
assets/icon/     应用图标 SVG 源文件与渲染 PNG
```

## 快速开始

环境要求：Flutter 3.50+（Dart 3.14+）。

```bash
git clone https://github.com/<your-name>/xxt_student.git
cd xxt_student
flutter pub get
flutter test
flutter analyze
flutter run -d macos    # 或 android / ios / windows
```

### 各平台构建

```bash
flutter build apk --release          # Android（需 Android SDK，minSdk 24 / targetSdk 36）
flutter build ios --simulator        # iOS 模拟器（真机需 Xcode 签名配置）
flutter build macos --release        # macOS
flutter build windows --release      # Windows（需在 Windows 机器上构建）
```

补充说明：

- **Android**：默认使用 debug 签名以便测试安装，发布前请配置正式签名；项目已配置阿里云 Maven 镜像加速依赖下载。
- **iOS / macOS**：为访问学习通部分 HTTP 接口配置了 ATS 例外；macOS 已开启网络客户端与用户选择文件读写权限。
- **Windows**：构建 `pdfrx` 需要开启 Windows 开发者模式，并安装 Visual Studio 2022「使用 C++ 的桌面开发」工作负载。
- **应用图标重新生成**：修改 `assets/icon/*.svg` 并渲染 PNG 后执行 `dart run flutter_launcher_icons`。

## 测试

```bash
flutter test
```

当前包含 61 个单元测试，覆盖：

- 登录参数 AES 加密
- CookieJar 多域匹配 / Path / Secure / 过期处理
- 课程列表、作业列表（移动端 / 作业中心）、作业详情元数据与附件解析
- 作业状态分组（未完成 / 超时 / 已完成）与截止时间解析
- 作答页表单解析（单选/多选/判断/填空/简答）与提交字段组合
- 附件上传 HTML 片段生成与提交附件（含 textarea 内转义答案）解析
- 富文本表格渲染（Widget 测试）
- 检查更新版本比较、平台安装包匹配与 GitHub 网页兜底解析

## 已知限制

- 本客户端仅调用学习通非公开接口，接口可能随时变动导致功能失效
- 暂未处理人机验证 / 验证码：触发时提示稍后重试
- 作答提交暂不支持连线题、排序题、阅读理解等复杂题型（会在页面内提示前往 App）
- 超时判定与当前学期过滤依赖学习通返回的时间字段与课程数据
- 发布包默认未配置正式签名 / 公证，正式分发需自行处理

## 免责声明

本项目仅供学习交流使用，作者不对使用本工具造成的任何后果负责。请勿将本工具用于任何违反学校规定或学习通用户协议的行为。

## License

[MIT](LICENSE)
