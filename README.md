# 锤子便签 Neo（Smartisan Notes Neo）

纯本地、零广告、120Hz 拟物手感的跨平台私人便签应用。

- **UI 引擎**：Flutter（Impeller 120Hz + GLSL 纸张纤维 Shader + 3D 翻页/拖拽排序/木纹撕纸物理动效）
- **核心引擎**：Rust（SQLite WAL + FTS5 中文分词/拼音检索 + Argon2id/XChaCha20-Poly1305 端到端加密 + 坚果云 WebDAV 增量同步与三方合并 + 多模型流式 AI & 本地混合 RAG）
- **支持平台**：iOS / Android 优先，同步支持 macOS / Windows 自适应三栏工作台

## 快速构建

### 1. 编译 Rust 原生核心库

```bash
./scripts/build_rust.sh all      # 一次性编译 macOS + iOS (真机/模拟器) + Android (arm64-v8a/x86_64)
./scripts/build_rust.sh ios      # 仅编译 iOS
./scripts/build_rust.sh android  # 仅编译 Android
./scripts/build_rust.sh macos    # 仅编译 macOS
```

### 2. 运行与打包

```bash
cd app

# iOS 模拟器
flutter run -d "iPhone 16e"

# iOS 真机（Xcode 签名）
flutter build ios --release

# Android 安装包（APK）
flutter build apk --release

# macOS 桌面应用
flutter build macos --release
```

## 坚果云 WebDAV 同步配置

1. 登录坚果云网页版 →「账户信息」→「安全选项」→「第三方应用管理」→ 添加应用密码。
2. 在 App「设置 → 坚果云 / WebDAV 增量同步」中填入：
   - **地址**：`https://dav.jianguoyun.com/dav/SmartisanNotes/`
   - **账号**：坚果云注册邮箱
   - **密码**：刚生成的应用专用密码（非登录密码）
3. 点击「保存并测试」，通过后即可启用增量同步（单笔记颗粒度 + ETag 零流量校验 + 内容寻址附件 + 三方合并与冲突副本保护）。

## 自由接入 AI（BYOK / 本地 Ollama）

在「设置 → 自由接入 AI」中一键选择 **DeepSeek / OpenAI / Claude / Gemini / 本地 Ollama** 预设，填入 API Key（本地 Ollama 可留空）即可使用：
- 编辑器内流式润色 / 扩写 / 摘要 / 翻译 / 提取待办（含 Diff 对比）
- 顶部火花按钮进入「问笔记 · 本地 RAG」（FTS5 + 拼音 + 向量混合检索，加密私密便签默认绝不参与索引）
