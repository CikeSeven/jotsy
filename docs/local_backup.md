# 本地备份

设置 → 数据管理 → **本地备份**。可配置多个本地备份文件夹（本机目录、SD 卡、外接移动硬盘，或 Syncthing / iCloud Drive / Nextcloud 等同步目录）。每个位置均支持：

- **去重增量备份**（默认）：复用与网盘备份 100% 互通的内容寻址增量格式（`.pack` / `.snap` / `.idx`），媒体按 sha256 去重只存一份，同机恢复直接复用本机未变更媒体；
- **完整 ZIP 备份**：生成独立便携的 `jotsy_backup_YYYYMMDD_HHMMSS.zip`（支持 WinZip AES-256 加密），可随时在任意设备“数据管理 → 导入数据”或本地备份页恢复；
- **定时自动备份**：按位置独立开关与周期（变动时 / 每天 / 每周 / 每月），支持增量与完整 ZIP 两种自动模式；数据指纹无变化时自动跳过，全程静默；
- **保留份数与自动清理**：保留最近 10 / 30 / 100 / 全部份数；完整 ZIP 清理仅删除 Jotsy 标准命名的备份文件，绝不触碰目录内用户的其他文件；
- **一键完整性校验**：
  - 完整 ZIP：后台 isolate 零落盘流式校验全部条目的路径安全、AES HMAC / CRC32 与解压长度，并核对载荷引用的全部日记媒体与设置背景图（`app_backgrounds/`）是否齐全；
  - 增量快照：绕过本机缓存读取目录中的真实 `.idx` 索引，核对快照载荷 SHA-256、载荷引用与索引登记的一致性（检出未入索引的缺失媒体）、所需媒体包齐全度，并深度解包核对每份引用媒体的内容 SHA-256；
- **历史快照导出独立 ZIP**：可将任意历史增量快照重建为单文件便携 ZIP 另存或分享。

## 跨平台持久化目录访问

- **桌面端（Linux / Windows）**：
  - 经系统目录选择器选取本地绝对路径，解析符号链接后对真实目标、真实数据根目录与真实安装目录执行路径安全校验（拒绝磁盘根目录、应用数据根目录或其子目录、应用安装目录），且阻止两个配置指向同一物理目录；
  - 写盘经定长块带背压的流式复制（`RandomAccessFile` 逐块读写）写入 `.jotsy_tmp_<随机>.part` 再原子 `rename` 到最终文件名，崩溃或磁盘满不会留下半成品；
  - 写入前检查可用磁盘空间（Linux 经 `df -Pk`，Windows 经 `kernel32.dll` `GetDiskFreeSpaceExW` 原生 FFI），默认保留至少 100 MiB 安全余量，防止自动备份写满磁盘；
  - 支持“在文件管理器中打开”目录。
- **macOS**：
  - 经原生通道 `macos/Runner/LocalBackupFolder.swift` 调用 `NSOpenPanel` 持久化 App-Scope 安全作用域书签（`com.apple.security.files.bookmarks.app-scope`），重启后自动恢复授权并在书签过期时自动重签写回；
  - 读写、检查与删除在安全作用域内经 `NSFileCoordinator` 协调并原子替换，返回真实解析路径供 Dart 侧执行符号链接/数据根/应用包安全校验与去重；支持在 Finder 中打开目录。
- **Android**：
  - 经原生通道 `com.jotsy.diary/local_backup_folder`（`LocalBackupFolderChannel.kt`）调用存储访问框架 `ACTION_OPEN_DOCUMENT_TREE`，并经 `takePersistableUriPermission` 持久化读写授权，完整兼容 Android 11+ 分区存储、SD 卡与外接存储；
  - 列表采用单次 `buildChildDocumentsUriUsingTree` 游标查询，避免 `DocumentFile.listFiles()` 的 N+1 跨进程开销；
  - 大文件读写均由后台线程按 64 KiB 分块流式复制，绝不经 MethodChannel 传字节；非 ZIP 增量文件使用自定义 MIME 类型 `application/vnd.jotsy.backup`，避免 `FileSystemProvider` 对 `application/octet-stream` 追加 `.bin` 后缀；
  - 同名写入绝不在新文件完整写入前删除既有备份：先写满 `.jotsy_tmp_*.part` 再两阶段重命名替换（失败回滚恢复旧文件）；不支持重命名的提供者对完整 ZIP 保留旧文件并另存不冲突名称；
  - 移除位置且无其他位置引用同一目录树时释放持久化权限；经 `StatFs` 评估剩余空间，授权失效时在界面明确提示一键重新选择。
- **iOS**：
  - 经原生通道 `ios/Runner/LocalBackupFolder.swift` 调用系统文件夹选择器并持久化安全作用域书签（Base64），每次检查、列表、读写与删除均在安全作用域内经 `NSFileCoordinator` 协调完成（兼容 iCloud Drive 按需下载与同步锁）。

## 凭据隔离与本机状态

- 位置列表、路径 / SAF URI / 书签、策略选项与记住的加密密码仅存于单一本机偏好键 `app.local_backup.targets`，绝不随备份导出，也不参与局域网同步。
- 本机指纹、哈希缓存与自动备份记录存放在 `<数据根>/local_backup_state/`：
  - 不在备份媒体目录清单内（不进备份、不被覆盖恢复换走）；
  - 已登记在 `managedDataDirectoryNames`，桌面端迁移数据存储位置前会经 `LocalBackupAutoScheduler.stopAllAndWaitForIdle()` 与 `LocalBackupService.waitForIdle()` 排空并随目录一起迁移。

## 实现位置

- 核心服务（`lib/core/services/`）：
  - `local_backup_models.dart`：模型、策略选项与错误分类；
  - `local_backup_policy.dart`：路径安全校验、自动备份到期判定、完整 ZIP 保留规划（纯函数）；
  - `local_backup_settings_service.dart`：`app.local_backup.targets` 串行持久化；
  - `local_backup_folder_gateway.dart` / `local_backup_dart_folder.dart` / `local_backup_free_space.dart` / `local_backup_channel_folder.dart`：跨平台目录网关、桌面剩余空间查询与流式 `CloudBackupRemote` 适配；
  - `local_backup_verify.dart`：零落盘流式 ZIP 校验、增量深度校验与增量快照重建 ZIP；
  - `local_backup_service.dart` / `local_backup_service_ops.dart`：位置锁、备份、恢复、自动调度与清理编排。
- 原生通道：
  - Android：`android/app/src/main/kotlin/com/jotsy/diary/LocalBackupFolderChannel.kt`；
  - iOS：`ios/Runner/LocalBackupFolder.swift`；
  - macOS：`macos/Runner/LocalBackupFolder.swift`。
- 界面与调度（`lib/ui/settings/`）：
  - 页面：`pages/local_backup_page.dart`、`pages/local_backup_target_page.dart`；
  - 流程与调度：`controllers/local_backup_controller.dart`、`controllers/local_backup_auto_scheduler.dart`、`controllers/local_backup_failure.dart`；
  - 区块与弹窗：`sections/local_backup_folder_card.dart`、`sections/local_backup_policy_section.dart`、`sections/local_backup_list_section.dart`、`widgets/local_backup_dialogs.dart`、`widgets/local_backup_labels.dart`、`widgets/local_backup_state_builder.dart`。
