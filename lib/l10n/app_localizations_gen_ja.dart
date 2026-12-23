// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations_gen.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get appTitle => 'Jotsy';

  @override
  String get navDiaries => '日記';

  @override
  String get navCalendar => 'カレンダー';

  @override
  String get navExplore => '探索';

  @override
  String get navSettings => '設定';

  @override
  String get commonCancel => 'キャンセル';

  @override
  String get commonConfirm => 'OK';

  @override
  String get commonDelete => '削除';

  @override
  String get commonUndo => '元に戻す';

  @override
  String get commonDragToReorder => 'ドラッグして並べ替え';

  @override
  String get commonSelectAll => 'すべて選択';

  @override
  String get commonDeselectAll => 'すべての選択を解除';

  @override
  String get commonBack => '戻る';

  @override
  String get commonSave => '保存';

  @override
  String get commonEdit => '編集';

  @override
  String get commonShare => '共有';

  @override
  String get commonContinue => '続行';

  @override
  String get commonCreate => '作成';

  @override
  String get commonClose => '閉じる';

  @override
  String get commonNew => '新規作成';

  @override
  String get commonReset => 'リセット';

  @override
  String get commonRetry => '再試行';

  @override
  String get contextFieldInputHint => '天気や住所を入力するか、右のボタンをタップして自動取得します';

  @override
  String get contextLocationInputHint => '住所を入力するか、右のボタンをタップして自動取得します';

  @override
  String get contextWeatherInputHint => '天気を入力するか、右のボタンをタップして自動取得します';

  @override
  String get timeJustNow => 'たった今';

  @override
  String timeMinutesAgo(int minutes) {
    return '$minutes分前';
  }

  @override
  String timeHoursAgo(int hours) {
    return '$hours時間前';
  }

  @override
  String timeDaysAgo(int days) {
    return '$days日前';
  }

  @override
  String updatedAtLabel(String value) {
    return '$valueに更新';
  }

  @override
  String get startupPreloadFailed => '起動時に日記を事前に読み込めませんでしたが、ホームを表示しました。';

  @override
  String homeInitFailed(String error) {
    return '初期化に失敗しました：$error';
  }

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsFontScale => '文字サイズ';

  @override
  String get settingsFontScalePreview => 'プレビュー：今日も暮らしのひとコマを書き留めました。';

  @override
  String get settingsDiaryCardTagLimit => '日記カードのタグ';

  @override
  String get settingsDiaryCardTagLimitLoading => '日記カードの設定を読み込み中';

  @override
  String get settingsDiaryCardTagLimitUnavailable => 'この設定は現在利用できません';

  @override
  String get settingsDiaryCardTagLimitHidden => 'タグを表示しない';

  @override
  String settingsDiaryCardTagLimitValue(int count) {
    return 'タグを最大$count個表示';
  }

  @override
  String get settingsLanguage => '言語';

  @override
  String get settingsAppLock => 'アプリロック';

  @override
  String get appLockNotSupported =>
      'この端末には画面ロックが設定されていないため、システム認証ではアプリロックを有効にできません。アプリのパスコードに切り替えてください。';

  @override
  String get appLockTitle => 'アプリはロックされています';

  @override
  String get appLockSubtitle => '続けるには認証してください';

  @override
  String get appLockUnlockNow => 'ロックを解除';

  @override
  String get appLockUnlocking => 'ロックを解除しています';

  @override
  String get appLockDisableAuthReason => 'アプリロックをオフにするには認証してください';

  @override
  String get appLockDisableVerifyFailed => '認証できませんでした。アプリロックはオンのままです。';

  @override
  String get settingsEditorTitle => 'エディター';

  @override
  String get settingsMoodOptionsTitle => '気分の絵文字';

  @override
  String settingsMoodOptionsSlotLabel(String index) {
    return '気分$index';
  }

  @override
  String settingsMoodOptionsSlotHelper(String emoji) {
    return 'デフォルト：$emoji';
  }

  @override
  String settingsMoodOptionsColorLabel(String index) {
    return '気分$indexの色';
  }

  @override
  String get settingsMoodOptionsColorsHint =>
      '左の色見本をタップして変更。カードとプレビューの気分カラーに使われます。';

  @override
  String settingsMoodOptionsSaveFailed(String error) {
    return '気分の絵文字を保存できませんでした：$error';
  }

  @override
  String get settingsDataManagement => 'データ管理';

  @override
  String get settingsDataManagementSubtitle => 'バックアップ・インポート／エクスポート';

  @override
  String get settingsTagManagement => 'タグ管理';

  @override
  String get settingsTagMemory => 'タグを記憶';

  @override
  String get settingsTagMemorySubtitle => '次回起動時に選択中のタグを復元';

  @override
  String get settingsRecycleBin => 'ゴミ箱';

  @override
  String get settingsAbout => 'このアプリについて';

  @override
  String get languageDialogTitle => '言語を選択';

  @override
  String get languageOptionChinese => '中文';

  @override
  String get languageOptionEnglish => 'English';

  @override
  String get aboutTitle => 'このアプリについて';

  @override
  String get aboutTagline => '毎日の小さな出来事と気持ちを記録';

  @override
  String get aboutVersion => 'バージョン';

  @override
  String get aboutPackageName => 'パッケージ名';

  @override
  String get aboutRepository => 'リポジトリ';

  @override
  String get aboutCopied => 'クリップボードにコピーしました';

  @override
  String get aboutPageSlogan => '騒がしい世界の中にある、あなただけの静かな場所。';

  @override
  String get aboutOpenSourceRepo => 'オープンソースのリポジトリ';

  @override
  String get aboutCheckUpdate => 'アップデートを確認';

  @override
  String aboutUpdateSubtitleAvailable(String version) {
    return '$version が利用可能です';
  }

  @override
  String aboutUpdateSubtitleDownloading(int percent) {
    return 'ダウンロード中 $percent%';
  }

  @override
  String get aboutUpdateSubtitleReady => 'ダウンロード完了。タップしてインストール';

  @override
  String get appUpdateTitle => 'アプリのアップデート';

  @override
  String appUpdateCurrentVersion(String version) {
    return '現在のバージョン $version';
  }

  @override
  String get appUpdateChecking => 'アップデートを確認中…';

  @override
  String get appUpdateCheckingHint => '複数の接続先を同時に試し、最初に応答したものを使います';

  @override
  String get appUpdateUpToDate => '最新バージョンです';

  @override
  String appUpdateLastChecked(String time) {
    return '最終確認：$time';
  }

  @override
  String get appUpdateAvailableBadge => 'NEW';

  @override
  String appUpdateAvailableTitle(String version) {
    return 'バージョン $version が利用可能です';
  }

  @override
  String appUpdatePublishedOn(String date) {
    return 'リリース日：$date';
  }

  @override
  String get appUpdateReleaseNotesTitle => '更新内容';

  @override
  String get appUpdateCurrentNotesTitle => 'このバージョンの更新内容';

  @override
  String get appUpdateNoReleaseNotes => 'このバージョンには更新内容の説明がありません。';

  @override
  String get appUpdateViewOnGitHub => 'GitHub で見る';

  @override
  String get aboutChangelog => '更新履歴';

  @override
  String get changelogTitle => '更新履歴';

  @override
  String get changelogCurrentVersion => '使用中';

  @override
  String get changelogShowAll => 'すべて表示';

  @override
  String get changelogCollapse => '折りたたむ';

  @override
  String get changelogEmpty => '表示できる更新履歴はありません。';

  @override
  String get changelogAllReleases => 'GitHub ですべてのリリースを見る';

  @override
  String get appUpdateActionCheck => 'アップデートを確認';

  @override
  String appUpdateActionDownload(String size) {
    return 'ダウンロードしてインストール（$size）';
  }

  @override
  String get appUpdateActionDownloadNoSize => 'ダウンロードしてインストール';

  @override
  String appUpdateActionResume(int percent) {
    return 'ダウンロードを再開（$percent%完了）';
  }

  @override
  String get appUpdateActionCancel => 'ダウンロードをキャンセル';

  @override
  String get appUpdateActionInstall => 'インストール';

  @override
  String get appUpdateActionRetry => '再試行';

  @override
  String get appUpdateActionOpenReleasePage => 'ダウンロードページを開く';

  @override
  String get appUpdateActionSkip => 'このバージョンをスキップ';

  @override
  String get appUpdateSkippedHint => 'このバージョンはスキップしました。起動時には通知しません';

  @override
  String appUpdateDownloadProgress(String received, String total) {
    return '$received / $total';
  }

  @override
  String appUpdateDownloadSpeed(String speed) {
    return '$speed/s';
  }

  @override
  String appUpdateDownloadVia(String route) {
    return '$route 経由';
  }

  @override
  String get appUpdateVerifying => 'パッケージを検証中…';

  @override
  String get appUpdateReadyToInstall => 'ダウンロードと検証が完了しました';

  @override
  String get appUpdateInstallPermissionTitle => 'アプリのインストールを許可';

  @override
  String get appUpdateInstallPermissionMessage =>
      'Android のシステム設定で、Jotsy に「不明なアプリのインストール」を許可する必要があります。許可してからここに戻ると、自動的にインストールが続きます。';

  @override
  String get appUpdateInstallPermissionAction => '設定を開く';

  @override
  String get appUpdateInstallPermissionSettingsFailed =>
      'システム設定を開けませんでした。「設定 → アプリ → Jotsy」で不明なアプリのインストールを許可してください。';

  @override
  String get appUpdateUnsupportedPlatform =>
      'このプラットフォームではアプリ内インストールに対応していません。ダウンロードページから新しいバージョンを入手してください。';

  @override
  String get appUpdateNoCompatibleApk =>
      'このリリースには、この端末のプロセッサに対応するパッケージがありません。ダウンロードページで手動で選んでください。';

  @override
  String get appUpdateFailedCheckTitle => 'アップデートを確認できませんでした';

  @override
  String get appUpdateFailedDownloadTitle => 'ダウンロードに失敗しました';

  @override
  String get appUpdateFailedInstallTitle => 'インストールできませんでした';

  @override
  String get appUpdateFailureNetwork =>
      'すべての接続先に接続できませんでした。しばらくしてから再試行するか、下の「ダウンロード元」で別の接続先やカスタムミラーを選んでください。';

  @override
  String get appUpdateFailureNotFound => '公開済みのリリースが見つかりませんでした。';

  @override
  String get appUpdateFailureIntegrity =>
      'ダウンロードしたファイルが不完全か改変されていたため（チェックサム不一致）、削除しました。再試行するか、別の接続先を使ってください。';

  @override
  String get appUpdateFailureSignature =>
      'パッケージの署名がこのアプリと異なるため、上書きインストールできません。公式のリリースページからのみダウンロードしてください。';

  @override
  String get appUpdateFailureNotNewer => 'ダウンロードしたパッケージは、現在のバージョンより新しくありません。';

  @override
  String get appUpdateFailureStorage => 'パッケージを保存できませんでした。端末の空き容量を確認してください。';

  @override
  String get appUpdateFailureInstallUnavailable =>
      'システムのインストーラーを開けませんでした。ダウンロードページから手動でインストールしてください。';

  @override
  String get appUpdateSettingsTitle => 'アップデートの設定';

  @override
  String get appUpdateAutoCheck => '自動で確認';

  @override
  String get appUpdateAutoCheckSubtitle => '定期的に公開リリース情報のみ確認';

  @override
  String get appUpdateSource => 'ダウンロード元';

  @override
  String get appUpdateSourceAuto => '自動';

  @override
  String get appUpdateSourceAutoDescription =>
      'すべての接続先の速度を測り、最も速いものを使います。中国本土でのご利用におすすめ';

  @override
  String get appUpdateSourceDirect => 'GitHub に直接接続';

  @override
  String get appUpdateSourceDirectDescription =>
      'ミラーを経由しません。中国本土では遅い、または接続できないことがあります';

  @override
  String get appUpdateSourceMirrorDescription => '公開ミラー';

  @override
  String get appUpdateSourceCustom => 'カスタムミラー';

  @override
  String get appUpdateSourceCustomDescription =>
      '内蔵のミラーが使えなくなったときに、利用できる GitHub プロキシを入力します';

  @override
  String get appUpdateSourceCustomHint => '例：https://mirror.example.com/';

  @override
  String get appUpdateSourceCustomInvalid => 'https:// で始まるアドレスを入力してください';

  @override
  String get appUpdateSourceSheetHint =>
      'ミラーはサードパーティの公開サービスです。ダウンロードしたパッケージはすべて SHA-256 とアプリの署名で照合されるため、ミラーが別のアプリにすり替えることはできません。';

  @override
  String get appUpdatePromptUpdate => '今すぐアップデート';

  @override
  String get appUpdatePromptLater => 'あとで';

  @override
  String get appUpdateActionDesktopDownload => 'ダウンロード';

  @override
  String get appUpdateDesktopHintWindows =>
      'ブラウザでインストーラーをダウンロードします。実行すると上書きでアップデートされ、日記はそのまま残ります。';

  @override
  String get appUpdateDesktopHintLinux =>
      'ブラウザで .tar.gz アーカイブをダウンロードします。展開して install.sh を実行するとアップデートされ、日記はそのまま残ります。';

  @override
  String get appUpdateNoDesktopPackage =>
      'このリリースには、このシステム向けのパッケージがありません。ダウンロードページを確認してください。';

  @override
  String get appUpdateSourceAutoDescriptionDesktop =>
      'アップデートの確認で最初に応答した接続先を使います。中国本土でのご利用におすすめ';

  @override
  String get appUpdateSourceSheetHintDesktop =>
      'ミラーはサードパーティの公開サービスです。ダウンロード後、リリースページの SHA256SUMS.txt でファイルを照合できます。';

  @override
  String get aboutSubmitIssue => 'Issue を報告';

  @override
  String get aboutQqFeedbackGroup => 'QQ フィードバックグループ';

  @override
  String get aboutQqFeedbackGroupSubtitle => '678136434';

  @override
  String get aboutQqFeedbackGroupCopied => 'QQ グループ番号をクリップボードにコピーしました';

  @override
  String get aboutPrivacyAndData => 'プライバシーとデータの安全性';

  @override
  String get aboutPrivacyDialogTitle => 'プライバシーとデータの安全性';

  @override
  String get aboutPrivacyDialogMessage =>
      '日記、タグ、メディアファイルはこの端末内に保存され、初期設定ではクラウドにアップロードされません。AI アシスタントは初期設定でオフです。オンにした場合も、AI 機能を使うときに必要な内容だけを、あなたが設定した AI サービスに直接送信します。キーはこの端末にのみ保存されます。';

  @override
  String get aboutOpenSourceLicenses => 'サードパーティのオープンソースライセンス';

  @override
  String get aboutOpenLinkFallbackCopied => 'リンクを直接開けなかったため、クリップボードにコピーしました。';

  @override
  String get aboutFooterCopyright => '© 2026 Jot Project';

  @override
  String get dataMgmtTitle => 'データ管理';

  @override
  String get dataMgmtExport => 'データをエクスポート';

  @override
  String get dataMgmtExportSubtitle => '日記・メディア・設定を含む完全 ZIP バックアップ';

  @override
  String get dataMgmtImport => 'データをインポート';

  @override
  String get dataMgmtImportSubtitle => 'バックアップや日記ファイルから統合／上書き復元';

  @override
  String get dataMgmtHint =>
      '統合インポートは既存データを変更しません。上書き復元は端末データを置換するため、先にバックアップしてください。';

  @override
  String get dataMgmtBusyExport => 'データをエクスポート中…';

  @override
  String get dataMgmtBusyImport => 'データをインポート中…';

  @override
  String get dataMgmtSaveDialogTitle => 'バックアップを保存';

  @override
  String get dataMgmtPickDialogTitle => 'バックアップファイルを選択';

  @override
  String get dataMgmtExportSuccess => 'データのエクスポートが完了しました';

  @override
  String get dataMgmtExportCanceled => 'エクスポートをキャンセルしました';

  @override
  String dataMgmtExportFailed(String error) {
    return 'エクスポートに失敗しました：$error';
  }

  @override
  String get dataMgmtImportSuccess => 'データのインポートが完了しました';

  @override
  String get dataMgmtImportCanceled => 'インポートをキャンセルしました';

  @override
  String dataMgmtImportFailed(String error) {
    return 'インポートに失敗しました：$error';
  }

  @override
  String get dataMgmtImportAction => 'インポート';

  @override
  String get dataMgmtBusyLabel => 'データを処理中';

  @override
  String get dataMgmtExportPasswordTitle => 'エクスポート用パスワードを設定（任意）';

  @override
  String get dataMgmtExportPasswordHint => '空欄のままにすると暗号化しません';

  @override
  String get dataMgmtExportPasswordWarning =>
      'このパスワードは大切に保管してください。データはこの端末上でエンドツーエンド暗号化されるため、パスワードを再発行することはできません。忘れてしまうと、エクスポートしたデータは二度と復元できません。';

  @override
  String get dataMgmtImportPasswordTitle => 'インポート用パスワード';

  @override
  String get dataMgmtImportPasswordHint => 'インポート用パスワードを入力';

  @override
  String colorFamilySwatchLabel(int index, String hex) {
    return 'カラーパレット$index、$hex';
  }

  @override
  String colorSwatchLabel(String hex) {
    return '色 $hex';
  }

  @override
  String get diaryPinSelected => 'ピン留め';

  @override
  String get diaryUnpinSelected => 'ピン留めを解除';

  @override
  String get tagFilterClearLabel => 'タグの絞り込みをクリア';

  @override
  String searchRemoveTagCondition(String tagName) {
    return 'タグ「$tagName」を条件から外す';
  }

  @override
  String get passwordShow => 'パスワードを表示';

  @override
  String get passwordHide => 'パスワードを非表示';

  @override
  String get commonLoading => '読み込み中';

  @override
  String exploreOnThisDayYearsAgo(int years) {
    return '$years年前の今日';
  }

  @override
  String get dateTimeMinutePattern => 'yyyy/MM/dd HH:mm';

  @override
  String get energyLevelExhausted => 'へとへと';

  @override
  String get energyLevelTired => 'ちょっと疲れ気味';

  @override
  String get energyLevelSoSo => 'まあまあ';

  @override
  String get energyLevelGood => 'わりと元気';

  @override
  String get energyLevelFull => '元気いっぱい';

  @override
  String get startupPreloadFailedNotice => '起動時に日記を事前に読み込めませんでしたが、ホームを表示しました。';

  @override
  String startupInitFailed(String error) {
    return '初期化に失敗しました：$error';
  }

  @override
  String get appLockAuthReason => 'アプリのロックを解除するには認証してください';

  @override
  String get autoT0001 => 'アプリを読み込み中';

  @override
  String get autoT0002 => 'コピー';

  @override
  String get autoT0003 => '並び順をリセット';

  @override
  String autoT0004(String p0) {
    return '並び順を保存できませんでした：$p0';
  }

  @override
  String get autoT0005 => 'ツールバーの並び順';

  @override
  String get autoT0006 => '元に戻す';

  @override
  String get autoT0007 => 'やり直す';

  @override
  String get autoT0008 => '太字';

  @override
  String get autoT0009 => '斜体';

  @override
  String get autoT0010 => '下線';

  @override
  String get autoT0011 => '取り消し線';

  @override
  String get autoT0012 => 'インラインコード';

  @override
  String get autoT0013 => '文字色';

  @override
  String get autoT0014 => '背景色';

  @override
  String get autoT0015 => '書式をクリア';

  @override
  String get autoT0016 => '画像を挿入';

  @override
  String get autoT0017 => '見出しのスタイル';

  @override
  String get autoT0018 => '番号付きリスト';

  @override
  String get autoT0019 => '箇条書き';

  @override
  String get autoT0020 => 'チェックリスト';

  @override
  String get autoT0021 => 'コードブロック';

  @override
  String get autoT0022 => '引用';

  @override
  String get autoT0023 => 'インデント';

  @override
  String get autoT0024 => 'リンク';

  @override
  String get autoT0025 => '削除日時不明';

  @override
  String get autoT0026 => '一部を復元できませんでした。もう一度お試しください。';

  @override
  String get autoT0027 => '一部を削除できませんでした。もう一度お試しください。';

  @override
  String get autoT0028 => '完全に削除';

  @override
  String get autoT0029 => 'ゴミ箱';

  @override
  String get autoT0030 => '復元';

  @override
  String autoT0031(String p0) {
    return 'ゴミ箱を読み込めませんでした：$p0';
  }

  @override
  String get autoT0032 => 'ゴミ箱は空です';

  @override
  String get autoT0033 => '無題';

  @override
  String autoT0034(String p0) {
    return 'タグを作成できませんでした：$p0';
  }

  @override
  String autoT0035(String p0) {
    return 'タグを編集できませんでした：$p0';
  }

  @override
  String autoT0036(String p0) {
    return 'タグを削除できませんでした：$p0';
  }

  @override
  String autoT0037(String p0) {
    return 'タグの並び順を保存できませんでした：$p0';
  }

  @override
  String get autoT0038 => 'タグを削除';

  @override
  String get autoT0039 => 'タグ管理';

  @override
  String get autoT0040 => 'タグを作成';

  @override
  String get autoT0041 => '最初のタグを作成';

  @override
  String autoT0042(String p0) {
    return 'タグを読み込めませんでした：$p0';
  }

  @override
  String get autoT0043 => 'ツールバーの並び順';

  @override
  String autoT0044(String p0) {
    return '先頭4項目：$p0';
  }

  @override
  String autoT0045(String p0) {
    return '設定を読み込めませんでした：$p0';
  }

  @override
  String get autoT0046 => 'システム';

  @override
  String get autoT0047 => 'ライト';

  @override
  String get autoT0048 => 'ダーク';

  @override
  String get autoT0049 => '今日、思いがけずうれしかったことは？';

  @override
  String get autoT0050 => '今日にタイトルをつけるなら、何にしますか？';

  @override
  String get autoT0051 => '今日いちばん覚えておきたい瞬間は？';

  @override
  String get autoT0052 => 'メディアのプレビュー';

  @override
  String get autoT0053 => '表示できる画像がありません';

  @override
  String get autoT0054 => 'メディアギャラリー';

  @override
  String get exploreGalleryMenuTooltip => '絞り込みと並べ替え';

  @override
  String get exploreGalleryNotebookFilter => '日記帳の写真';

  @override
  String get exploreGalleryNotebookAll => 'すべての日記の写真';

  @override
  String get exploreGalleryNotebookUnfiled => '未分類の日記の写真';

  @override
  String get exploreGalleryTimeRange => '期間';

  @override
  String exploreGalleryTimeAllMonths(String month) {
    return 'すべて（$month）';
  }

  @override
  String exploreGalleryTimeSpan(String start, String end) {
    return '$start～$end';
  }

  @override
  String get exploreGalleryTimeClear => 'クリア';

  @override
  String get exploreGallerySort => '並べ替え';

  @override
  String get exploreGallerySortNewest => '新しい順';

  @override
  String get exploreGallerySortOldest => '古い順';

  @override
  String exploreGalleryGroupCount(int count) {
    return '$count枚';
  }

  @override
  String get autoT0055 => '表示できる画像はまだありません';

  @override
  String get autoT0056 => '読み込みに失敗しました。タップして再試行';

  @override
  String get autoT0057 => 'これ以上画像はありません';

  @override
  String get autoT0058 => '探索';

  @override
  String get autoT0059 => '探索のデータを利用できません';

  @override
  String get autoT0061 => 'すべての画像を見る';

  @override
  String get autoT0062 => '表示できる画像はまだありません。';

  @override
  String get autoT0063 => '過去の今日';

  @override
  String get autoT0064 => '今日の日記を書く';

  @override
  String get autoT0065 => '無題の日記';

  @override
  String get autoT0069 => 'タグクラウド';

  @override
  String get autoT0070 => '日記を削除';

  @override
  String get autoT0071 => 'アーカイブを解除できませんでした。もう一度お試しください。';

  @override
  String get autoT0072 => 'アーカイブ状態に戻しました';

  @override
  String get autoT0073 => '削除できませんでした。もう一度お試しください。';

  @override
  String autoT0074(String p0) {
    return '$p0件の日記を削除しました';
  }

  @override
  String get autoT0075 => '日記を削除しました';

  @override
  String get autoT0076 => '削除した日記を元に戻しました';

  @override
  String get autoT0077 => '復元できませんでした。もう一度お試しください。';

  @override
  String get autoT0078 => 'アーカイブできませんでした。もう一度お試しください。';

  @override
  String autoT0079(String p0) {
    return '$p0件の日記をアーカイブしました';
  }

  @override
  String get autoT0080 => 'アーカイブした日記を元に戻しました';

  @override
  String autoT0084(String p0) {
    return '選択した$p0件の日記を削除しますか？';
  }

  @override
  String get autoT0085 => '詳しい住所情報がありません';

  @override
  String get autoT0086 => 'タイトルと本文の両方を空にすることはできません';

  @override
  String autoT0087(String p0) {
    return '保存できませんでした：$p0';
  }

  @override
  String get autoT0088 => '有効な表紙のパスが見つかりませんでした';

  @override
  String get autoT0092 => '先に現在地を取得してください';

  @override
  String get autoT0094 => '日記を削除';

  @override
  String get autoT0095 => '無題の日記';

  @override
  String get autoT0096 => '投稿日を選択';

  @override
  String get autoT0097 => '投稿時刻を選択';

  @override
  String autoT0099(String p0) {
    return '$p0件選択中';
  }

  @override
  String get autoT0100 => 'アーカイブした日記';

  @override
  String get autoT0101 => 'アーカイブを解除';

  @override
  String autoT0102(String p0) {
    return 'アーカイブを読み込めませんでした：$p0';
  }

  @override
  String get autoT0103 => 'アーカイブした日記はありません';

  @override
  String get autoT0104 => '（本文なし）';

  @override
  String get autoT0105 => 'なし';

  @override
  String get autoT0106 => 'タイトル';

  @override
  String get autoT0107 => '作成日時';

  @override
  String get autoT0108 => '更新日時';

  @override
  String get autoT0109 => 'タグ';

  @override
  String get autoT0110 => '本文';

  @override
  String get autoT0111 => 'スクリーンショットを作成できませんでした。もう一度お試しください。';

  @override
  String autoT0112(String p0) {
    return '画像を共有できませんでした：$p0';
  }

  @override
  String get autoT0113 => 'この日記を削除しますか？';

  @override
  String get autoT0114 => '画像で共有';

  @override
  String get autoT0115 => 'テキストで共有';

  @override
  String get previewExportSaveDialogTitle => 'エクスポートファイルを保存';

  @override
  String get previewExportCanceled => 'エクスポートをキャンセルしました';

  @override
  String previewExportFailed(String error) {
    return 'エクスポートに失敗しました：$error';
  }

  @override
  String get autoT0116 => '気分';

  @override
  String get autoT0117 => '投稿日時';

  @override
  String get autoT0118 => '最終編集';

  @override
  String get autoT0119 => '本文はまだありません';

  @override
  String get autoT0120 => '日記';

  @override
  String autoT0121(String p0) {
    return '読み込めませんでした：$p0';
  }

  @override
  String get autoT0122 => 'この日記はもう存在しません';

  @override
  String get autoT0123 => 'この日記はもう存在しません。前の画面に戻ります…';

  @override
  String get autoT0124 => '日記が見つかりません';

  @override
  String get autoT0125 => 'その他';

  @override
  String autoT0126(String p0) {
    return 'タグ$p0';
  }

  @override
  String autoT0127(String p0) {
    return '日記を読み込めませんでした：$p0';
  }

  @override
  String get autoT0128 => '検索を閉じる';

  @override
  String get autoT0129 => 'タイトルや本文を検索';

  @override
  String get autoT0130 => 'クリア';

  @override
  String get autoT0131 => '未保存の変更';

  @override
  String get autoT0132 => '終了';

  @override
  String get editSaveAndExit => '保存して終了';

  @override
  String get autoT0133 => '書き始めましょう…';

  @override
  String get autoT0134 => '新しい日記';

  @override
  String get autoT0135 => '日記を編集';

  @override
  String get autoT0136 => '投稿';

  @override
  String get autoT0137 => '日記を保存';

  @override
  String get autoT0138 => '日記を投稿';

  @override
  String get autoT0139 => '本文がありません';

  @override
  String get autoT0140 => 'アーカイブ';

  @override
  String get autoT0141 => '並べ替え';

  @override
  String get autoT0145 => 'レイアウト';

  @override
  String get autoT0146 => 'リスト';

  @override
  String get autoT0147 => 'タイル';

  @override
  String get autoT0149 => 'タグを編集';

  @override
  String get autoT0150 => 'タグ名';

  @override
  String get autoT0151 => '色を選択';

  @override
  String get autoT0152 => '日記が見つかりませんでした';

  @override
  String get autoT0153 => '別のキーワードで試してみてください。';

  @override
  String get autoT0154 => 'まだ日記がありません';

  @override
  String get autoT0156 => '表紙を読み込めませんでした';

  @override
  String get autoT0157 => '新規作成';

  @override
  String get autoT0158 => '上にスワイプして展開';

  @override
  String get autoT0159 => '下にスワイプして折りたたむ';

  @override
  String get autoT0160 => 'タグを選択';

  @override
  String get autoT0161 => 'タップして表紙を選択（任意）';

  @override
  String get autoT0162 => '表紙';

  @override
  String get autoT0163 => '表紙を外す';

  @override
  String get autoT0164 => 'タグが選択されていません';

  @override
  String autoT0165(String p0) {
    return 'タグを読み込めませんでした：$p0';
  }

  @override
  String get autoT0166 => 'タグはまだありません。先に作成してください';

  @override
  String get autoT0167 => 'いま、ここ';

  @override
  String get autoT0168 => '右のボタンをタップして住所を取得';

  @override
  String get autoT0169 => '場所を取得';

  @override
  String get autoT0170 => '右のボタンをタップして天気を取得';

  @override
  String get autoT0171 => '天気を取得';

  @override
  String get autoT0172 => '投稿日時';

  @override
  String get autoT0173 => '現在時刻を自動で使用';

  @override
  String get autoT0174 => '投稿日時を選択';

  @override
  String get autoT0175 => 'エネルギー';

  @override
  String get autoT0176 => '投稿中…';

  @override
  String get autoT0177 => '日付を選択';

  @override
  String get autoT0178 => '月';

  @override
  String get autoT0179 => '週';

  @override
  String get autoT0180 => '今日に戻る';

  @override
  String get autoT0181 => 'この日の日記を書く';

  @override
  String get autoT0182 => 'この日は静かで、まだ何も記録されていません。';

  @override
  String get autoT0183 => 'カレンダー';

  @override
  String get autoT0184 => '前の月';

  @override
  String get autoT0185 => '次の月';

  @override
  String get autoT0186 => '記録を残しました';

  @override
  String get autoT0187 => 'ツールバーの並び順をデフォルトに戻しますか？';

  @override
  String get autoT0188 => 'インラインコードに設定';

  @override
  String get autoT0189 => 'コードブロックを挿入・編集';

  @override
  String get autoT0190 => 'インデント増減の両方を表示';

  @override
  String autoT0191(String p0) {
    return '$p0件の日記を復元しました';
  }

  @override
  String autoT0192(String p0) {
    return '$p0件の日記を完全に削除しました';
  }

  @override
  String autoT0193(String p0) {
    return '選択した$p0件の日記を完全に削除しますか？この操作は元に戻せません。';
  }

  @override
  String autoT0194(String p0) {
    return '$p0に削除';
  }

  @override
  String recycleBinEntryFooter(String date, String deletedAt) {
    return '$date · $deletedAt';
  }

  @override
  String autoT0195(String p0) {
    return 'タグ「$p0」を削除しますか？';
  }

  @override
  String get autoT0196 => '今日いちばん感謝したい人や出来事は？';

  @override
  String get autoT0197 => '画像を読み込めませんでした。しばらくしてからもう一度お試しください。';

  @override
  String get autoT0199 => 'タグのデータはまだありません。タグを付けて日記を書いてみましょう。';

  @override
  String autoT0200(String p0) {
    return '選択した$p0件のアーカイブ済みの日記を削除しますか？';
  }

  @override
  String autoT0201(String p0) {
    return '$p0件の日記のアーカイブを解除しました';
  }

  @override
  String get autoT0203 => 'metadata は有効な JSON オブジェクトである必要があります';

  @override
  String get autoT0204 => 'AMap Web API キーがありません。amap.web.api.key を設定してください';

  @override
  String get autoT0205 => 'このバージョンでは天気サービスが設定されていません。天気は手入力できます。';

  @override
  String get autoT0206 => '日記はゴミ箱に移動し、あとで復元できます。続けますか？';

  @override
  String get autoT0207 => '保存していない変更があります。終了しますか？';

  @override
  String get autoT0208 => '見出しのスタイル（タップで切り替え）';

  @override
  String autoT0210(String p0) {
    return 'カレンダーの日記を読み込めませんでした：$p0';
  }

  @override
  String get autoT0211 => 'あせらないで。この日のすてきな出来事は、まだこれからです。';

  @override
  String get timeCapsuleTitle => 'タイムカプセル';

  @override
  String get timeCapsuleUnset => '封印なし';

  @override
  String timeCapsuleSet(String p0) {
    return '$p0に開封';
  }

  @override
  String get timeCapsulePickTitle => '開封日時を選択';

  @override
  String get timeCapsulePrecisionMinute => '時刻まで指定';

  @override
  String get timeCapsulePrecisionDate => '日付のみ';

  @override
  String get timeCapsuleQuickWeek => '1週間後';

  @override
  String get timeCapsuleQuickMonth => '1か月後';

  @override
  String get timeCapsuleQuickYear => '1年後';

  @override
  String get timeCapsuleClear => 'タイムカプセルを解除';

  @override
  String get timeCapsuleLockedTitle => '眠っているひととき';

  @override
  String timeCapsuleCountdownDays(String p0) {
    return 'あと$p0日で開封';
  }

  @override
  String timeCapsuleCountdownHours(String p0) {
    return 'あと$p0時間で開封';
  }

  @override
  String timeCapsuleLockedHint(String p0) {
    return 'この日記は$p0まで封印されています。開封日時の変更や削除はできますが、本文は非表示のままです。';
  }

  @override
  String get timeCapsuleUpdateUnlock => '開封日時を変更';

  @override
  String get timeCapsuleSealing => 'このひとときを封印しています…';

  @override
  String timeCapsuleSealDone(String p0) {
    return '$p0まで封印しました';
  }

  @override
  String timeCapsuleUnlockedInsight(String p0) {
    return 'この日記を書いたとき、あなたの気分は $p0 でした。今日はどんな気分ですか？';
  }

  @override
  String get timeCapsuleUnlockedInsightNoMood =>
      '未来の自分に宛てて封印した日記です。今日はどんな気分ですか？';

  @override
  String get webDavServerUrl => 'サーバー URL';

  @override
  String get webDavServerUrlHint => '例：https://nas.example.com:5006/webdav/';

  @override
  String get webDavUsername => 'ユーザー名';

  @override
  String get webDavPassword => 'パスワードまたはトークン';

  @override
  String get webDavRemoteDirectory => 'リモートディレクトリ';

  @override
  String get webDavRemoteDirectoryHint => '例：/jotsy/';

  @override
  String get webDavHint =>
      'NAS に Jotsy 専用のフォルダーを作成し、できるだけアプリ用パスワードやトークンを使ってください。アップロードすると完全な ZIP バックアップが作成されます。復元時は、この端末のデータに統合するか上書きするかを選べます。';

  @override
  String get imageViewerSaveToGallery => 'ギャラリーに保存';

  @override
  String get imageViewerSaving => '保存中…';

  @override
  String get imageViewerSaveSuccess => 'ギャラリーに保存しました';

  @override
  String imageViewerSaveFailed(String error) {
    return '保存できませんでした：$error';
  }

  @override
  String get imageViewerGalleryPermissionDenied =>
      'ギャラリーへのアクセスが許可されていないため、保存できません';

  @override
  String get desktopSaveAs => '名前を付けて保存…';

  @override
  String get desktopSaveImageDialogTitle => '画像を保存';

  @override
  String get desktopSaveVideoDialogTitle => '動画を保存';

  @override
  String desktopSavedTo(String path) {
    return '$path に保存しました';
  }

  @override
  String get diaryShareSaveImages => '画像を保存…';

  @override
  String get diaryShareSaveImagesDialogTitle => '画像の保存先フォルダーを選択';

  @override
  String diaryShareImagesSaved(int count, String path) {
    return '$count枚の画像を $path に保存しました';
  }

  @override
  String get diaryShareLongImageSave => '長い画像として保存…';

  @override
  String get videoOpenExternally => 'システムのプレーヤーで開く';

  @override
  String get videoPosterHint => 'クリックしてシステムのプレーヤーで開く';

  @override
  String get deviceAuthUnavailable =>
      'この端末にはシステムの認証がありません。設定 → アプリロックとパスコード でアプリのパスコードを設定するとロックできます';

  @override
  String get calendarYearSaveImage => 'この1年を画像として保存…';

  @override
  String get imageViewerSharing => '共有の準備中…';

  @override
  String imageViewerShareFailed(String error) {
    return '共有できませんでした：$error';
  }

  @override
  String get imageViewerDownloadFailed =>
      '画像をダウンロードできませんでした。ネットワークを確認して再試行してください';

  @override
  String get imageViewerOpenDiary => '日記を開く';

  @override
  String get imageViewerImageUnreadable => 'この画像を読み込めないため、共有できません';

  @override
  String get imageViewerMoreActions => 'その他の操作';

  @override
  String get imageViewerPrevious => '前の画像';

  @override
  String get imageViewerNext => '次の画像';

  @override
  String get diaryToolbarInsertCurrentTime => '現在時刻を挿入';

  @override
  String get diaryToolbarRecording => '録音';

  @override
  String get recordingStart => '録音を開始';

  @override
  String get recordingPause => '録音を一時停止';

  @override
  String get recordingResume => '録音を再開';

  @override
  String get recordingFinish => '録音を終了';

  @override
  String get recordingClose => '録音を閉じる';

  @override
  String get recordingPaused => '一時停止中';

  @override
  String get recordingPermissionDenied => 'マイクへのアクセスが許可されていません';

  @override
  String get recordingFailed => '録音できませんでした。もう一度お試しください。';

  @override
  String get recordingSaveFailed => '録音を保存できませんでした。もう一度お試しください。';

  @override
  String get recordingAttachment => '録音';

  @override
  String get recordingPlaybackPlay => '録音を再生';

  @override
  String get recordingPlaybackPause => '再生を一時停止';

  @override
  String get recordingPlaybackFailed => '録音を再生できません';

  @override
  String get recordingRename => '録音の名前を変更';

  @override
  String get recordingNameHint => '録音の名前を入力';

  @override
  String get recordingDefaultTitle => 'ボイスメモ';

  @override
  String get recordingStatusRecording => '録音中';

  @override
  String get recordingIdleHint => 'マイクをタップして録音を開始';

  @override
  String get recordingNoticeRecording => '録音中';

  @override
  String get recordingNoticePaused => '録音を一時停止中';

  @override
  String get recordingNoticeHint => 'タップして日記に戻る';

  @override
  String get recordingNoticeChannel => '録音';

  @override
  String get diaryToolbarToolSettingsTooltip => 'ツールの設定';

  @override
  String get diaryToolbarTimeFormatTitle => '時刻の形式を設定';

  @override
  String get diaryToolbarTimeFormatLabel => '時刻の形式';

  @override
  String get diaryToolbarTimeFormatHelp =>
      'デフォルトの形式は M月d日 HH:mm です。yyyy、MM、dd、HH、mm などの DateFormat 記号を使えます（例：yyyy-MM-dd HH:mm）。';

  @override
  String diaryToolbarTimeFormatPreview(String value) {
    return 'プレビュー：$value';
  }

  @override
  String get diaryToolbarTimeFormatInvalid => '時刻の形式が無効です。記号を確認してください。';

  @override
  String get diaryTagCollapse => 'タグを折りたたむ';

  @override
  String get diaryTagCollapseHint => 'ここを上にスワイプするかタップすると、タグを折りたたみます';

  @override
  String diaryTagPullHint(int count) {
    return '下に引くと、タグ$count個をすべて表示';
  }

  @override
  String diaryTagPullHintDesktop(int count) {
    return '下にドラッグするかクリックすると、タグ$count個をすべて表示';
  }

  @override
  String get diaryTagExpand => 'タグを展開';

  @override
  String get diaryPinnedBadge => 'ピン留め';

  @override
  String get diaryEnergyUnrecorded => '未記録';

  @override
  String get diaryEnergySwitchTooltip => 'エネルギーの記録をオン／オフ';

  @override
  String get diaryToolbarInsertVideo => '動画を挿入';

  @override
  String get diaryToolbarInsertAttachment => '添付ファイルを挿入';

  @override
  String get diaryMediaImporting => 'ファイルをインポート中…';

  @override
  String get diaryMediaImportFailed => 'ファイルをインポートできませんでした。もう一度お試しください。';

  @override
  String get diaryMediaImportPermissionDenied =>
      '選択したファイルの読み取りが許可されませんでした。もう一度選択して、アクセスを許可してください。';

  @override
  String get diaryMediaPickerUnavailable =>
      'システムの選択画面を開けませんでした。ギャラリーまたはファイルマネージャーが有効になっているか確認してください。';

  @override
  String get diaryMediaImportUnsupported => 'このプラットフォームではファイルのインポートに対応していません。';

  @override
  String get diaryMediaFromLibrary => 'ギャラリーから選択';

  @override
  String get diaryMediaTakePhoto => '写真を撮る';

  @override
  String get diaryMediaRecordVideo => '動画を撮る';

  @override
  String get diaryMediaCameraPermissionDenied =>
      'カメラへのアクセスがオフになっています。システム設定で Jotsy にカメラの使用を許可してください。';

  @override
  String get diaryMediaCameraUnavailable => 'この端末で使用できるカメラがありません。';

  @override
  String get attachmentOpen => '添付ファイルを開く';

  @override
  String get attachmentOpenHint => 'タップして別のアプリで開く';

  @override
  String get attachmentOpening => '添付ファイルを開いています…';

  @override
  String get attachmentFileMissing => '添付ファイルが見つからないか、アクセスできません。';

  @override
  String get imageLoadFailed => '画像が見つからないか、読み込めません。';

  @override
  String get imageHeifUnsupported => 'このパソコンでは HEIC 形式の写真を表示できません';

  @override
  String get imageHeifUnsupportedHint =>
      'スマートフォンで Jotsy を開くと、この写真が自動的に JPEG に変換されます。もう一度同期すると、ここに表示されます。';

  @override
  String get imageOpenInOtherApp => '別のアプリで開く';

  @override
  String get attachmentNoApp => 'このファイルを開けるアプリがインストールされていません。';

  @override
  String get attachmentPermissionDenied => '添付ファイルにアクセスできませんでした。';

  @override
  String get attachmentOpenFailed => '添付ファイルを開けませんでした。もう一度お試しください。';

  @override
  String get videoLoading => '動画を読み込み中…';

  @override
  String get videoPlay => '動画を再生';

  @override
  String get videoPause => '動画を一時停止';

  @override
  String get videoProgress => '動画の再生位置';

  @override
  String get videoPlaybackFailed => 'ここでは動画を再生できません。タップして別のアプリで開きます。';

  @override
  String get videoExport => '動画をエクスポート';

  @override
  String get videoExportConfirmTitle => '動画をエクスポート';

  @override
  String videoExportConfirmMessage(String name) {
    return '「$name」をギャラリーに保存しますか？';
  }

  @override
  String get videoExporting => '動画をエクスポート中…';

  @override
  String get videoExportSuccess => '動画をギャラリーに保存しました';

  @override
  String get videoExportFileMissing => '動画ファイルが見つからないか、空です。';

  @override
  String get videoExportPermissionDenied =>
      'ギャラリーへのアクセスが許可されていないため、動画をエクスポートできませんでした。';

  @override
  String get videoExportNotEnoughSpace => 'ストレージの空き容量が足りないため、この動画をエクスポートできません。';

  @override
  String get videoExportUnsupportedFormat => 'この動画形式はギャラリーに保存できません。';

  @override
  String get videoExportDownloadFailed => '動画をダウンロードできませんでした。もう一度お試しください。';

  @override
  String get videoExportFailed => '動画をエクスポートできませんでした。もう一度お試しください。';

  @override
  String get videoFullscreen => '全画面再生';

  @override
  String get videoMoreActions => 'その他の操作';

  @override
  String get diaryEditorVideoWidth => '動画の幅';

  @override
  String get locationPrecisionTitle => '住所の詳しさ';

  @override
  String get locationPrecisionCity => '都市';

  @override
  String get locationPrecisionDistrict => '区・郡';

  @override
  String get locationPrecisionTownship => '町・村';

  @override
  String get locationPrecisionStreet => '通り';

  @override
  String get locationPrecisionAddress => '番地';

  @override
  String get locationUnsupported => 'このプラットフォームでは位置情報の自動取得に対応していません。';

  @override
  String get locationPermissionDenied =>
      '位置情報の権限がありません。位置情報へのアクセスを許可してから再試行してください（おおよその位置情報のみの許可でも使えます）。';

  @override
  String get locationPermissionDeniedForever =>
      '位置情報の権限がブロックされています。システム設定で許可してから、戻って再試行してください。';

  @override
  String get locationServiceDisabled =>
      '位置情報サービスがオフになっています。システム設定でオンにしてから再試行してください。';

  @override
  String get locationNetworkError => '住所の取得に失敗したか、タイムアウトしました。接続を確認して再試行してください。';

  @override
  String get locationApiError => '住所サービスは一時的に利用できません。しばらくしてからもう一度お試しください。';

  @override
  String get locationAddressInvalid =>
      '有効な住所を取得できませんでした。しばらくしてからもう一度お試しいただくか、場所を手動で入力してください。';

  @override
  String get locationUnavailable =>
      '現在地を取得できませんでした。衛星の電波が届きやすい場所でもう一度お試しいただくか、場所を手動で入力してください。';

  @override
  String get diarySortFieldUpdated => '更新日時';

  @override
  String get diarySortFieldPublished => '投稿日時';

  @override
  String get diarySortFieldTitle => 'タイトル';

  @override
  String get diarySortHintUpdatedDesc => '更新が新しい順';

  @override
  String get diarySortHintUpdatedAsc => '更新が古い順';

  @override
  String get diarySortHintPublishedDesc => '投稿が新しい順';

  @override
  String get diarySortHintPublishedAsc => '投稿が古い順';

  @override
  String get diarySortHintTitleAsc => 'タイトル A → Z、無題は最後';

  @override
  String get diarySortHintTitleDesc => 'タイトル Z → A、無題は最後';

  @override
  String get diaryToolbarMoreTools => 'その他のツール';

  @override
  String get diaryToolbarHideMoreTools => 'その他のツールを閉じる';

  @override
  String get diaryToolbarMoreToolsActive => '書式が適用されています';

  @override
  String get diaryToolbarOverflowDivider => 'これより下は「その他」に収納';

  @override
  String get backupBusyInspect => 'ファイルを読み込み中...';

  @override
  String get backupBusyPrepareFile => '選択したファイルを読み込み中...';

  @override
  String get backupBusyExtract => 'アーカイブを展開中...';

  @override
  String get backupBusyDecrypt => 'データベースを復号中...';

  @override
  String get backupBusyParse => '日記を解析中...';

  @override
  String get backupBusyProbeAudio => '音声ファイルを確認中...';

  @override
  String backupProgressDiaries(int done, int total) {
    return '$done / $total件';
  }

  @override
  String get backupImportFileReadFailed =>
      '選択したファイルを読み込めませんでした。空き容量を確認してもう一度お試しください';

  @override
  String get backupImportOptionsTitle => 'インポート方法';

  @override
  String get backupImportKindFull => 'フルバックアップ';

  @override
  String get backupImportKindDiary => '日記ファイル';

  @override
  String backupImportSummary(int diaries, int tags) {
    return '日記$diaries件 · タグ$tags個';
  }

  @override
  String get backupImportIncludesSettings => 'アプリの設定を含む';

  @override
  String backupImportExistingCount(int count) {
    return 'うち$count件はこの端末にすでにあります';
  }

  @override
  String get backupImportModeMerge => '統合（推奨）';

  @override
  String get backupImportModeMergeDescription =>
      'この端末のデータはすべて残し、この端末にない日記だけを追加します。既存の日記はそのままです。';

  @override
  String get backupImportModeOverwriteExisting => '既存の日記を上書き';

  @override
  String backupImportModeOverwriteExistingDescription(int count) {
    return '新しい日記を追加し、この端末にある$count件の日記をファイル内のバージョンで置き換えます';
  }

  @override
  String get backupImportModeReplaceAll => 'すべてのデータを上書き';

  @override
  String get backupImportModeReplaceAllDescription =>
      'この端末の日記、タグ、メディア、設定をすべて消去し、バックアップの内容に置き換えます';

  @override
  String get backupOverwriteAllTitle => 'すべてのデータを上書きしますか？';

  @override
  String get backupOverwriteExistingTitle => '既存の日記を上書きしますか？';

  @override
  String get backupOverwriteIrreversible => 'この操作は元に戻せません';

  @override
  String get backupOverwriteAllLead =>
      'この端末にある次のデータは完全に削除され、バックアップの内容に置き換えられます：';

  @override
  String backupOverwriteAllDiaries(int count) {
    return '日記$count件（アーカイブ済みとゴミ箱内のものを含む）';
  }

  @override
  String backupOverwriteAllTags(int count) {
    return 'タグ$count個';
  }

  @override
  String get backupOverwriteAllMedia => 'すべての画像、録音、動画、添付ファイル';

  @override
  String get backupOverwriteAllSettings => 'アプリの設定と未投稿の下書き';

  @override
  String backupOverwriteExistingBody(int count) {
    return 'この端末にある$count件の日記は、ファイル内のバージョンで丸ごと置き換えられます。この端末での編集内容とタグは完全に失われます。その他の日記には影響しません。';
  }

  @override
  String get backupOverwriteBackupTip =>
      '現在のデータを残したい場合は、いったんキャンセルして先にバックアップをエクスポートしてください。';

  @override
  String get backupOverwriteAcknowledge => '上書きされたデータは復元できないことを理解しました';

  @override
  String get backupOverwriteConfirm => '上書き';

  @override
  String backupOverwriteConfirmCountdown(int seconds) {
    return '上書き（$seconds）';
  }

  @override
  String backupImportMergeResult(int added) {
    String _temp0 = intl.Intl.pluralLogic(
      added,
      locale: localeName,
      other: 'インポート完了：日記を$added件追加しました',
      zero: 'インポート完了：新しい日記はありません',
    );
    return '$_temp0';
  }

  @override
  String backupImportMergeSkippedResult(int added, int skipped) {
    return 'インポート完了：$added件を追加、この端末にすでにある$skipped件をスキップしました';
  }

  @override
  String backupImportOverwriteResult(int added, int replaced) {
    return 'インポート完了：$added件を追加、$replaced件を上書きしました';
  }

  @override
  String get previewExportDiaryFileConfirm => 'エクスポート';

  @override
  String get previewExportDiaryFileSuccess =>
      '日記ファイルをエクスポートしました。「データ管理」からインポートできます。';

  @override
  String get dataMgmtImportJournal => '他の日記アプリからインポート';

  @override
  String get dataMgmtImportJournalSubtitle => 'Day One・Obsidian など18種類に対応';

  @override
  String get journalImportSourceTitle => 'どのアプリからインポートしますか？';

  @override
  String get journalImportSourceHint =>
      'まず元のアプリでデータをエクスポートしてから、ここでそのファイルを選択してください。';

  @override
  String get journalImportAppleJournal => 'ジャーナル（Apple）';

  @override
  String get journalImportDayOneHint => 'JSON 形式でエクスポート（.zip）';

  @override
  String get journalImportJourneyHint => 'ZIP 形式でエクスポート（.zip）';

  @override
  String get journalImportDiariumHint =>
      'JSON エクスポート（.json）またはバックアップファイル（.diary）';

  @override
  String get journalImportDaylioHint =>
      'バックアップファイル（.daylio）またはエクスポートした CSV（.csv）';

  @override
  String get journalImportAppleJournalHint =>
      'iPhone の「設定 › アプリ › ジャーナル」からすべての項目を書き出す（.zip）';

  @override
  String journalImportPickDialogTitle(String app) {
    return '$app のエクスポートファイルを選択';
  }

  @override
  String journalImportUnrecognized(String app) {
    return 'このファイルは $app のエクスポートとして認識できません';
  }

  @override
  String get journalImportNoEntries => 'このファイルにはインポートできる日記がありません';

  @override
  String get journalImportGroupJournals => '日記アプリ';

  @override
  String get journalImportGroupNotes => 'メモアプリ';

  @override
  String get journalImportGroupPhoneNotes => 'スマホと WPS のクラウドメモ';

  @override
  String get journalImportPhoneNotesHint =>
      'アプリ内で公式クラウドサービスにログインし、メモ、フォルダ、添付画像を直接読み込みます。ログイン状態は今回のインポートにのみ使われ、終了後に消去されます。';

  @override
  String get journalImportDiaroHint => 'バックアップファイル（.zip、暗号化なし）';

  @override
  String get journalImportDurianDiary => 'Durian Diary';

  @override
  String get journalImportDurianDiaryHint =>
      '「インポートとエクスポート」で書き出したアーカイブ（.lld）、または .zip に圧縮したバックアップフォルダ';

  @override
  String get journalImportTianyueDiary => 'Tianyue Diary';

  @override
  String get journalImportTianyueDiaryHint =>
      '「日記をエクスポート」で書き出したアーカイブ（データベース / JSON / TextBundle / Markdown / HTML / TXT の .zip）、またはバックアップ .zip';

  @override
  String get journalImportEvernote => 'Evernote';

  @override
  String get journalImportEvernoteHint =>
      'ノートブックを ENEX 形式でエクスポート（.enex、複数ある場合は .zip にまとめる）';

  @override
  String get journalImportGoogleKeepHint =>
      'Google Takeout で Keep をエクスポート（.zip）';

  @override
  String get journalImportJoplinHint => 'JEX 形式でエクスポート（.jex）';

  @override
  String get journalImportMemosHint =>
      'v0.31 以降の「設定 › エクスポートとインポート」から書き出す（.zip）';

  @override
  String get journalImportMarkdown => 'Markdown / プレーンテキスト';

  @override
  String get journalImportMarkdownHint =>
      'Obsidian、Bear、Notion などから書き出した .md / .txt ファイル、またはそれらをまとめた .zip';

  @override
  String get journalImportXiaomiNotes => 'Xiaomi Notes';

  @override
  String get journalImportHuaweiNotepad => 'Huawei Notepad';

  @override
  String get journalImportOppoNotes => 'OPPO Notes';

  @override
  String get journalImportVivoNotes => 'vivo Notes';

  @override
  String get journalImportHonorNotes => 'HONOR Notes';

  @override
  String get journalImportMeizuNotes => 'Meizu Notes';

  @override
  String get journalImportWpsNotes => 'WPS Notes';

  @override
  String get journalImportSmartisanNotes => 'Smartisan Notes';

  @override
  String journalImportEncrypted(String app) {
    return '$app の暗号化されたバックアップはインポートできません。$app で暗号化なしのバックアップを作成してください';
  }

  @override
  String get journalImportTianyueKeyRequired =>
      'Tianyue Diary のバックアップを復号できません：対応する keystore ファイルが見つからないか一致しません。同じエクスポートに含まれる元の keystore 付きの完全な .zip を選んでください';

  @override
  String get journalImportLockedNotebookName => 'ロックされた日記';

  @override
  String cloudLoginTitle(String app) {
    return '$app にログイン';
  }

  @override
  String get cloudLoginHint =>
      '上の公式ページでログインしてメモの画面を開き、「メモを読み込む」をタップしてください。ログイン状態は今回のインポートにのみ使われ、終了後に消去されます。';

  @override
  String get cloudLoginRead => 'メモを読み込む';

  @override
  String get cloudLoginReload => 'ページを再読み込み';

  @override
  String get cloudLoginChecking => 'ログイン状態を確認中';

  @override
  String get cloudLoginNotSignedIn => 'まだログインしていません。先にページでログインを完了してください';

  @override
  String cloudBusyReading(int count) {
    return 'クラウドのメモを読み込み中（$count件）';
  }

  @override
  String cloudBusyProgress(int done, int total) {
    return 'クラウドのメモを読み込み中（$done/$total）';
  }

  @override
  String get cloudErrorSession => 'ログインの有効期限が切れたか、追加の認証が必要です。もう一度ログインしてください';

  @override
  String get cloudErrorForbidden =>
      'サービスへのアクセスが拒否されました（HTTP 403）。アカウントの権限や公式サイトの案内を確認してください';

  @override
  String get cloudErrorRateLimited => 'リクエストが多すぎます。しばらくしてからもう一度お試しください';

  @override
  String get cloudErrorServer => 'サービスが一時的に利用できません。しばらくしてからもう一度お試しください';

  @override
  String get cloudErrorRejected =>
      'サービスがリクエストを拒否しました。アカウントの権限を確認して、もう一度お試しください';

  @override
  String get cloudErrorNetwork => 'ネットワークリクエストに失敗しました。接続を確認して、もう一度お試しください';

  @override
  String cloudErrorProtocol(String app) {
    return '$app から認識できない形式のデータが返されました。メモの取りこぼしを防ぐため、読み込みを中止しました';
  }

  @override
  String cloudErrorUnsupportedAccount(String app) {
    return 'この $app アカウントのメモは暗号化されているか、まだ読み込みに対応していません';
  }

  @override
  String backupImportKindJournal(String app) {
    return '$app のエクスポート';
  }

  @override
  String backupImportMissingMedia(int count) {
    return 'メディアファイル$count個がエクスポートに含まれていないため、スキップします';
  }

  @override
  String backupImportSkippedEncrypted(int count) {
    return '暗号化またはロックされたメモ$count件は読み込めないため、スキップします';
  }

  @override
  String backupImportSkippedUnsupported(int count) {
    return '手書きメモやマインドマップなど特殊な形式のメモ$count件はスキップします';
  }

  @override
  String backupImportSkippedUnreadable(int count) {
    return '形式を認識できないメモ$count件はスキップします';
  }

  @override
  String backupImportSummaryOnly(int count) {
    return 'メモ$count件の本文を読み込めなかったため、概要のみインポートします';
  }

  @override
  String backupImportPartialContent(int count) {
    return 'メモ$count件に復号・表示できない部分があります。読める本文と元のデータは保持されます';
  }

  @override
  String get calendarDisplayOptionsTooltip => 'カレンダーの表示';

  @override
  String get calendarOptionsTitle => 'カレンダーの表示';

  @override
  String get calendarOptionsReset => 'リセット';

  @override
  String get calendarOptionsCellStyle => '日付セル';

  @override
  String get calendarCellStyleDot => 'ドット';

  @override
  String get calendarCellStyleMood => '気分';

  @override
  String get calendarCellStyleHeat => 'ヒートマップ';

  @override
  String get calendarCellStylePhoto => '写真';

  @override
  String get calendarCellStyleTags => 'タグの色';

  @override
  String get calendarCellStyleDotDescription => '日記1件ごとにドットを1つ表示します（最大3つ）。';

  @override
  String get calendarCellStyleMoodDescription => 'その日に記録した気分の絵文字。';

  @override
  String get calendarCellStyleHeatDescription => 'たくさん書いた日ほど色が濃くなります。';

  @override
  String get calendarCellStylePhotoDescription => '表紙、または本文の最初の写真がセル全体に表示されます。';

  @override
  String get calendarCellStyleTagsDescription => 'その日に使ったタグの色（最大3つ）。';

  @override
  String get calendarMoodAverage => '平均';

  @override
  String get calendarMoodEach => '日記ごと';

  @override
  String get calendarHeatBasisEntries => '件数';

  @override
  String get calendarHeatBasisWords => '文字数';

  @override
  String get calendarOptionsBadges => 'バッジ';

  @override
  String get calendarBadgeCount => '件数';

  @override
  String get calendarBadgeCapsule => '未開封のタイムカプセル';

  @override
  String get calendarBadgeWeather => '天気';

  @override
  String get calendarOptionsLayout => 'レイアウト';

  @override
  String get calendarOptionsWeekStart => '週の始まり';

  @override
  String get calendarWeekStartLocale => '言語に合わせる';

  @override
  String get calendarWeekStartMonday => '月曜日';

  @override
  String get calendarWeekStartSunday => '日曜日';

  @override
  String get calendarOptionsDefaultFormat => '開いたときの表示';

  @override
  String get calendarFormatMonth => '月';

  @override
  String get calendarFormatWeek => '週';

  @override
  String get calendarFormatRemember => '前回の表示';

  @override
  String get calendarHighlightWeekends => '週末を色分け';

  @override
  String get calendarShowWeekNumbers => '週番号を表示';

  @override
  String get calendarFixedSixWeeks => '常に6週分を表示';

  @override
  String get calendarFixedSixWeeksDescription => '月を切り替えてもカレンダーの高さが変わりません。';

  @override
  String get calendarOptionsSections => 'セクション';

  @override
  String get calendarShowMonthSummary => '月間サマリー';

  @override
  String get calendarShowMonthSummaryDescription =>
      'その月の件数、記録した日数、文字数、最も多い気分、最長の連続記録。';

  @override
  String calendarSummaryEntries(int count) {
    return '日記$count件';
  }

  @override
  String calendarSummaryDays(int recorded, int elapsed) {
    return '$elapsed日中$recorded日記録';
  }

  @override
  String calendarSummaryDaysNoTotal(int count) {
    return '$count日記録';
  }

  @override
  String calendarSummaryWords(String count) {
    return '$count文字';
  }

  @override
  String calendarSummaryMood(String mood) {
    return '最も多い気分：$mood';
  }

  @override
  String calendarSummaryStreak(int count) {
    return '最長連続記録：$count日';
  }

  @override
  String get calendarSummaryEmpty => 'この月はまだ日記がありません';

  @override
  String get calendarSummaryFuture => 'この月はまだ始まっていません';

  @override
  String get calendarRelativeToday => '今日';

  @override
  String get calendarRelativeYesterday => '昨日';

  @override
  String get calendarRelativeTomorrow => '明日';

  @override
  String calendarRelativeDaysAgo(int count) {
    return '$count日前';
  }

  @override
  String calendarRelativeDaysLater(int count) {
    return '$count日後';
  }

  @override
  String calendarDayStats(int entries, String words) {
    return '$entries件 · $words文字';
  }

  @override
  String get calendarYearViewTooltip => '1年分を表示';

  @override
  String get calendarYearBasisMood => '気分';

  @override
  String get calendarYearBasisEntries => '件数';

  @override
  String get calendarYearBasisWords => '文字数';

  @override
  String get calendarYearLegendLess => '少';

  @override
  String get calendarYearLegendMore => '多';

  @override
  String get calendarYearLegendNoMood => '気分なし';

  @override
  String get calendarYearExport => 'この1年を共有';

  @override
  String get calendarYearExportFailed => '画像を作成できませんでした。もう一度お試しください。';

  @override
  String get calendarOnThisDayTitle => '過去の今日';

  @override
  String calendarOnThisDayYearsAgo(int count) {
    return '$count年前';
  }

  @override
  String calendarOnThisDayYearsLater(int count) {
    return '$count年後';
  }

  @override
  String get calendarDayActionView => 'この日を表示';

  @override
  String get calendarDayActionWrite => 'この日の日記を書く';

  @override
  String get calendarDayActionCapsule => 'タイムカプセルを書く';

  @override
  String get calendarDayActionCapsuleDescription => 'この日になるまで開けません';

  @override
  String get calendarFutureCapsuleAction => 'この日に開くタイムカプセルを書く';

  @override
  String get calendarOptionsDayContent => 'その日の日記';

  @override
  String get calendarDayContentTimeline => 'タイムライン';

  @override
  String get calendarDayContentCards => 'カード';

  @override
  String get calendarShowOnThisDay => '過去の今日';

  @override
  String get calendarShowOnThisDayDescription => 'ほかの年の同じ日付に書いた日記。';

  @override
  String get calendarPreviousYear => '前の年';

  @override
  String get calendarNextYear => '次の年';

  @override
  String get calendarOptionsLunar => '旧暦と二十四節気';

  @override
  String get calendarOptionsLunarDescription =>
      '各日付の下に中国の旧暦、二十四節気、伝統的な祝祭日を表示します。';

  @override
  String get calendarLunarLocale => '言語に合わせる';

  @override
  String get calendarLunarAlways => '表示';

  @override
  String get calendarLunarNever => '非表示';

  @override
  String calendarLunarDate(String date) {
    return '旧暦$date';
  }

  @override
  String get calendarSummaryEmptyYear => 'この年はまだ日記がありません';

  @override
  String get calendarSummaryFutureYear => 'この年はまだ始まっていません';

  @override
  String get calendarSummaryEmptyRange => 'この期間には日記がありません';

  @override
  String get calendarSummaryFutureRange => 'この期間はまだ始まっていません';

  @override
  String get calendarDayActionRange => 'ここから範囲を選択';

  @override
  String get calendarDayActionRangeDescription => '別の日付をタップすると、その間の統計を表示します';

  @override
  String calendarRangeTitle(String start, String end, int days) {
    return '$start – $end · $days日間';
  }

  @override
  String calendarRangePickEnd(String start) {
    return '$startから · 終了日をタップ';
  }

  @override
  String get calendarRangeExit => '範囲選択を終了';

  @override
  String get calendarFilterTooltip => '絞り込み';

  @override
  String get calendarFilterTitle => 'カレンダーを絞り込み';

  @override
  String get calendarFilterNotebooks => '日記帳';

  @override
  String get calendarFilterClear => '絞り込みを解除';

  @override
  String get calendarFilterDescription =>
      '日付セルと統計には、条件に合う日記だけが含まれます。同じグループ内はいずれか1つに合えばよく、複数のグループを指定した場合はすべてに合う必要があります。';

  @override
  String get calendarFilterMoods => '気分';

  @override
  String get calendarFilterTags => 'タグ';

  @override
  String get calendarFilterNoTags => 'タグはまだありません';

  @override
  String get calendarFilterActive => '絞り込み中';

  @override
  String get calendarOptionsAlmanac => '旧暦と祝日';

  @override
  String get calendarOptionsHolidays => '中国の祝日';

  @override
  String calendarOptionsHolidaysDescription(int year) {
    return '中国本土の休日（休）と振替出勤日（出）を日付の横に表示し、週末の色分けもそれに合わせます。$year年までのデータを収録しています。';
  }

  @override
  String get calendarOptionsHolidaysDescriptionOutdated =>
      '中国本土の休日（休）と振替出勤日（出）を日付の横に表示し、週末の色分けもそれに合わせます。このバージョンには今年の休日データがまだ含まれていません。';

  @override
  String get calendarHolidayRestMark => '休';

  @override
  String get calendarHolidayWorkMark => '出';

  @override
  String get calendarHolidayDayOff => '休日';

  @override
  String get calendarHolidayMakeUpWorkday => '振替出勤日';

  @override
  String backupImportAnniversaryCount(int count) {
    return '記念日$count件';
  }

  @override
  String backupImportExistingAnniversaryCount(int count) {
    return 'うち記念日$count件はこの端末にすでにあります';
  }

  @override
  String backupImportModeOverwriteAnniversariesOnly(int count) {
    return '新しい項目を追加し、この端末にある記念日$count件をファイル内のバージョンで置き換えます';
  }

  @override
  String backupImportModeOverwriteAnniversariesExtra(int count) {
    return 'この端末にある記念日$count件も置き換えます';
  }

  @override
  String backupOverwriteAllAnniversaries(int count) {
    return '記念日$count件';
  }

  @override
  String backupOverwriteExistingAnniversariesBody(int count) {
    return 'この端末にある記念日$count件はファイル内のバージョンで置き換えられ、この端末での編集内容は完全に失われます。';
  }

  @override
  String backupImportAnniversaryMergeResult(int added) {
    String _temp0 = intl.Intl.pluralLogic(
      added,
      locale: localeName,
      other: '記念日：$added件を追加',
      zero: '記念日：追加なし',
    );
    return '$_temp0';
  }

  @override
  String backupImportAnniversaryMergeSkippedResult(int added, int skipped) {
    return '記念日：$added件を追加、この端末にすでにある$skipped件をスキップ';
  }

  @override
  String backupImportAnniversaryOverwriteResult(int added, int replaced) {
    return '記念日：$added件を追加、$replaced件を上書き';
  }

  @override
  String get calendarShowAnniversaries => '記念日';

  @override
  String get calendarShowAnniversariesDescription =>
      '日付に記念日の印を付け、選択した日の記念日カードを表示します。';

  @override
  String get calendarDayActionAnniversary => '記念日を追加';

  @override
  String get calendarDayActionAnniversaryDescription =>
      'この日を記録して、毎年カレンダーに表示します';

  @override
  String get calendarDayActionCountdownDescription => 'この日までカウントダウン';

  @override
  String get anniversarySectionTitle => '記念日';

  @override
  String anniversaryOrdinal(int count) {
    return '$count周年';
  }

  @override
  String anniversaryTodayOrdinal(int count) {
    return '今日で$count周年';
  }

  @override
  String anniversaryDaysLeft(int count) {
    return 'あと$count日';
  }

  @override
  String anniversaryDaysSince(int count) {
    return '$count日経過';
  }

  @override
  String get anniversaryBaseDay => '始まりの日';

  @override
  String get anniversaryCountdownLabel => 'カウントダウン';

  @override
  String get anniversaryIsToday => '今日がその日';

  @override
  String get anniversaryAdjustedNote => '今年はこの日付がないため、近い日に移動しています';

  @override
  String get anniversaryNewTitle => '新しい記念日';

  @override
  String get anniversaryEditTitle => '記念日を編集';

  @override
  String get anniversaryFieldName => '名前';

  @override
  String get anniversaryNameHint => '例：付き合った日、母の誕生日、試験日';

  @override
  String get anniversaryNameRequired => '名前を入力してください';

  @override
  String get anniversaryFieldDate => '日付';

  @override
  String get anniversaryFieldRepeat => '繰り返し';

  @override
  String get anniversaryRepeatSolar => '毎年';

  @override
  String get anniversaryRepeatLunar => '毎年（旧暦）';

  @override
  String get anniversaryRepeatOnce => '繰り返さない';

  @override
  String anniversaryRepeatSolarDescription(String date) {
    return '毎年$dateに表示します';
  }

  @override
  String get anniversaryRepeatLeapDayDescription => '毎年2月29日。平年は2月28日になります';

  @override
  String anniversaryRepeatLunarDescription(String date) {
    return '毎年旧暦$date。その年の日付に換算します';
  }

  @override
  String get anniversaryRepeatOnceDescription =>
      'この日だけ：それまではカウントダウン、過ぎたら経過日数を表示します';

  @override
  String anniversaryLunarYearDate(String year, String date) {
    return '旧暦$year年$date';
  }

  @override
  String get anniversaryFieldNote => 'メモ';

  @override
  String get anniversaryNoteHint => '任意';

  @override
  String get anniversaryPin => 'ピン留め';

  @override
  String get anniversaryPinDescription => '記念日リストの一番上に表示します';

  @override
  String get anniversaryDelete => '記念日を削除';

  @override
  String get anniversaryDeleteConfirmTitle => 'この記念日を削除しますか？';

  @override
  String anniversaryDeleteConfirmBody(String title) {
    return '「$title」はカレンダーから削除されます。関連付けた日記には影響しません。';
  }

  @override
  String get anniversaryDeleted => '記念日を削除しました';

  @override
  String get anniversaryCreated => '記念日を追加しました';

  @override
  String get anniversarySaveFailed => '保存できませんでした。もう一度お試しください。';

  @override
  String get anniversaryListTitle => '記念日';

  @override
  String get anniversaryEmpty =>
      '記念日はまだありません。カレンダーの日付を長押しするか、「+」をタップして追加してください。';

  @override
  String get anniversaryPinnedBadge => 'ピン留め';

  @override
  String anniversaryDaysToGo(int count) {
    return '日後';
  }

  @override
  String anniversaryDaysAgo(int count) {
    return '日前';
  }

  @override
  String get anniversaryDetailNext => '次回';

  @override
  String get anniversaryDetailStart => '開始日';

  @override
  String get anniversaryMoreActions => 'その他の操作';

  @override
  String get anniversaryUnpin => 'ピン留めを解除';

  @override
  String get anniversaryFieldLink => '関連日記';

  @override
  String get anniversaryLinkNone => 'なし';

  @override
  String get anniversaryLinkPick => '日記を関連付け';

  @override
  String get anniversaryLinkMissing => '関連付けた日記は削除されました';

  @override
  String get anniversaryUnlink => '関連付けを解除';

  @override
  String get anniversaryLinkedDiaryTitle => '関連日記';

  @override
  String get anniversaryOpenLinkedDiary => '関連日記を開く';

  @override
  String get anniversaryPickerHint => '選択した日付の前後7日間に書いた日記';

  @override
  String get anniversaryPickerEmpty => 'この日の前後1週間に日記はありません';

  @override
  String get anniversaryPastDiariesTitle => '毎年のこの日';

  @override
  String get anniversaryBaseDayDiariesTitle => 'この日の日記';

  @override
  String get anniversaryPastDiariesEmpty => 'これらの日にはまだ日記がありません';

  @override
  String get anniversaryView => '表示';

  @override
  String get previewSetAsAnniversary => '記念日にする';

  @override
  String get diaryTypographyTitle => '本文のフォントとレイアウト';

  @override
  String diaryTypographySummary(String font, String size, String lineHeight) {
    return '$font · サイズ$size · 行間$lineHeight';
  }

  @override
  String get diaryTypographyFontSection => 'フォント';

  @override
  String get diaryTypographyFontBundled => 'HarmonyOS Sans';

  @override
  String get diaryTypographyFontSystem => 'システムフォント';

  @override
  String get diaryTypographyFontMissing => 'フォントファイルが見つからないため、内蔵フォントで表示しています。';

  @override
  String get diaryTypographyImportFont => 'フォントファイルをインポート';

  @override
  String get diaryTypographyImportFontHint => 'TTF・OTF・TTC に対応';

  @override
  String get diaryTypographyApplyToApp => 'アプリ全体に使う';

  @override
  String get diaryTypographyApplyToAppHint => 'オフのときは日記本文とカードのみ';

  @override
  String get diaryTypographyImporting => 'フォントをインポート中…';

  @override
  String diaryTypographyImported(String name) {
    return '「$name」をインポートして適用しました';
  }

  @override
  String get diaryTypographyImportUnsupported =>
      '使用できるフォントファイルではありません。TTF、OTF、TTC 形式のファイルを選択してください。';

  @override
  String get diaryTypographyImportUnreadable => '選択したファイルを読み込めませんでした';

  @override
  String get diaryTypographyImportFailed =>
      'フォントをインポートできませんでした。空き容量を確認して、もう一度お試しください。';

  @override
  String get diaryTypographyDeleteFont => 'フォントを削除';

  @override
  String diaryTypographyDeleteFontTitle(String name) {
    return '「$name」を削除しますか？';
  }

  @override
  String get diaryTypographyDeleteFontMessage =>
      'フォントファイルがこの端末から削除されます。使用中の場合、本文は HarmonyOS Sans に戻ります。';

  @override
  String get diaryTypographyLayoutSection => 'レイアウト';

  @override
  String get diaryTypographyFontSize => '文字サイズ';

  @override
  String get diaryTypographyLineHeight => '行間';

  @override
  String get diaryTypographyLetterSpacing => '文字間隔';

  @override
  String get diaryTypographyParagraphSpacing => '段落の間隔';

  @override
  String get diaryTypographyFirstLineIndent => '字下げ';

  @override
  String diaryTypographyFirstLineIndentValue(num count, String value) {
    return '$value文字';
  }

  @override
  String get diaryTypographyFirstLineIndentOff => 'なし';

  @override
  String get diaryTypographyPanguSpacing => '和欧文の自動スペース';

  @override
  String get diaryTypographyPanguSpacingHint => '和文・中文と英数字の間に見た目だけ余白を追加';

  @override
  String diaryTypographyDecrease(String label) {
    return '$labelを小さくする';
  }

  @override
  String diaryTypographyIncrease(String label) {
    return '$labelを大きくする';
  }

  @override
  String get diaryTypographyReset => 'レイアウトをリセット';

  @override
  String get diaryTypographySampleTitle => '雨上がりの夕暮れ';

  @override
  String get diaryTypographySampleBody =>
      '18時に雨がやみ、マンションの下の金木犀がいつにも増して香っていた。\n帰り道に甘栗を1袋買って、Lo-Fi音楽を聴きながら歩いた。手のひらはずっと温かかった。\n今日は特別なことは何もなかったけれど、どの瞬間も穏やかで、書き留めておきたくなった。';

  @override
  String diaryCardDateWithWeekday(String date, String weekday) {
    return '$date · $weekday';
  }

  @override
  String diaryCardDateWithTime(String date, String time) {
    return '$date $time';
  }

  @override
  String diaryCardFooterUpdated(String time) {
    return '$timeに更新';
  }

  @override
  String diaryCardFooterCreated(String time) {
    return '$timeに作成';
  }

  @override
  String diaryCardWordCount(String count) {
    return '$count文字';
  }

  @override
  String diaryCardMediaImages(int count) {
    return '写真$count枚';
  }

  @override
  String get diaryCardMediaAudio => '録音あり';

  @override
  String get diaryCardMediaVideo => '動画あり';

  @override
  String get diaryCardMediaAttachment => '添付ファイルあり';

  @override
  String diaryCardLocation(String location) {
    return '場所：$location';
  }

  @override
  String get diaryCardStyleTitle => '日記カードのスタイル';

  @override
  String diaryCardStyleEntrySubtitle(String name) {
    return '現在：$name';
  }

  @override
  String get styleEditorCustom => 'カスタム';

  @override
  String get styleEditorResetDone => 'デフォルトのスタイルに戻しました';

  @override
  String get styleEditorPreviewLight => 'ライトでプレビュー';

  @override
  String get styleEditorPreviewDark => 'ダークでプレビュー';

  @override
  String get styleEditorPanelHandle => 'オプションパネル';

  @override
  String get styleEditorPanelCollapsed => '折りたたみ済み';

  @override
  String get styleEditorPanelHalf => '半分展開';

  @override
  String get styleEditorPanelExpanded => '展開済み';

  @override
  String get diaryCardStyleSharedGroup => 'すべてのレイアウト';

  @override
  String get diaryCardStyleListGroup => 'リストレイアウトのみ';

  @override
  String get diaryCardStyleWaterfallGroup => 'タイルレイアウトのみ';

  @override
  String get diaryCardStyleModeFootnote => 'プレビュー上部でリスト／ウォーターフォール切替。';

  @override
  String get diaryCardStyleTabPresets => 'プリセット';

  @override
  String get diaryCardStyleTabLayout => 'レイアウト';

  @override
  String get diaryCardStyleTabCover => '表紙';

  @override
  String get diaryCardStyleTabContent => '内容';

  @override
  String get diaryCardStyleTabDate => '日付';

  @override
  String get diaryCardStyleTabOrder => '順序';

  @override
  String get diaryCardStyleTabText => 'テキスト';

  @override
  String get diaryCardStyleTabColor => '色';

  @override
  String get diaryCardStyleTabTexture => '質感';

  @override
  String get styleEditorPresetsTitle => '組み込みスタイル';

  @override
  String get diaryCardStylePresetClassic => 'クラシック';

  @override
  String get diaryCardStylePresetClassicDesc => 'デフォルト：左に正方形の表紙、2行の抜粋';

  @override
  String get diaryCardStylePresetCompact => 'コンパクト';

  @override
  String get diaryCardStylePresetCompactDesc => '小さな表紙と1行の抜粋で、1画面により多く表示';

  @override
  String get diaryCardStylePresetMagazine => 'マガジン';

  @override
  String get diaryCardStylePresetMagazineDesc => '全幅の写真、大きなタイトル、ゆったりした行間';

  @override
  String get diaryCardStylePresetMinimal => 'ミニマル';

  @override
  String get diaryCardStylePresetMinimalDesc => '文字だけ：表紙、枠線、影なし';

  @override
  String get diaryCardStylePresetGallery => 'ギャラリー';

  @override
  String get diaryCardStylePresetGalleryDesc => '写真優先：複数写真のコラージュと表紙の背景';

  @override
  String get diaryCardStylePresetSticky => '付箋';

  @override
  String get diaryCardStylePresetStickyDesc => '温かみのある黄色い紙、上部のカラーバー、小さな角丸';

  @override
  String get diaryCardStylePresetJournal => '手帳';

  @override
  String get diaryCardStylePresetJournalDesc => 'サイドのカラーバー。表紙がないときは日付ブロックを表示';

  @override
  String get diaryCardStylePresetMood => '気分カラー';

  @override
  String get diaryCardStylePresetMoodDesc => 'カードの色と枠線が各日記の気分に合わせて変わります';

  @override
  String get diaryCardStylePresetGlass => 'ガラス';

  @override
  String get diaryCardStylePresetGlassDesc => 'ページの背景が透けて見える、すりガラスのカード';

  @override
  String get diaryCardStyleMaterial => 'マテリアル';

  @override
  String get diaryCardStyleMaterialSolid => '不透明';

  @override
  String get diaryCardStyleMaterialGlass => 'ガラス';

  @override
  String get diaryCardStyleBlur => 'ぼかし';

  @override
  String get diaryCardStyleBlurSubtitle => 'ページに背景画像があるとき有効';

  @override
  String styleEditorApplied(String name) {
    return '「$name」を適用しました';
  }

  @override
  String get styleEditorSavedTitle => 'マイスタイル';

  @override
  String get styleEditorSavedEmpty => '気に入ったスタイルを保存すると、いつでもワンタップで切り替えられます';

  @override
  String get styleEditorSaveCurrent => '現在のスタイルを保存';

  @override
  String styleEditorSaveLimit(int count) {
    return '保存できるスタイルは最大$count個です';
  }

  @override
  String get styleEditorSaveDialogTitle => 'スタイルを保存';

  @override
  String get styleEditorRenameDialogTitle => 'スタイル名を変更';

  @override
  String get styleEditorNameLabel => 'スタイル名';

  @override
  String styleEditorDefaultName(int count) {
    return 'マイスタイル $count';
  }

  @override
  String get styleEditorRename => '名前を変更';

  @override
  String styleEditorSavedDone(String name) {
    return '「$name」を保存しました';
  }

  @override
  String styleEditorDeletedDone(String name) {
    return '「$name」を削除しました';
  }

  @override
  String styleEditorSavedActions(String name) {
    return '「$name」のその他の操作';
  }

  @override
  String get styleEditorShareTitle => '共有とインポート';

  @override
  String get styleEditorCopyCode => 'スタイルコードをコピー';

  @override
  String get styleEditorImportCode => 'クリップボードからインポート';

  @override
  String get styleEditorCodeCopied => 'スタイルコードをコピーしました';

  @override
  String get styleEditorImportEmpty => 'クリップボードが空です';

  @override
  String get styleEditorImportInvalid => 'クリップボードに有効なスタイルコードがありません';

  @override
  String get styleEditorImportNewer => 'インポートしました。新しいバージョンの設定の一部は反映されない場合があります';

  @override
  String get styleEditorImported => 'スタイルをインポートしました';

  @override
  String styleEditorImportedNamed(String name) {
    return '「$name」をインポートしました';
  }

  @override
  String get diaryCardStyleCornerRadius => 'カードの角丸';

  @override
  String get diaryCardStyleTextAlign => '文字の配置';

  @override
  String get diaryCardStyleAlignStart => '左揃え';

  @override
  String get diaryCardStyleAlignCenter => '中央揃え';

  @override
  String get diaryCardStylePaddingH => '左右の余白';

  @override
  String get diaryCardStylePaddingV => '上下の余白';

  @override
  String get diaryCardStyleElementGap => '要素の間隔';

  @override
  String get diaryCardStyleCardGap => 'カードの間隔';

  @override
  String get diaryCardStyleSideMargin => '画面端の余白';

  @override
  String get diaryCardStyleColumns => '列数';

  @override
  String diaryCardStyleColumnsValue(int count) {
    return '$count列';
  }

  @override
  String get diaryCardStyleColumnsFootnote =>
      '画面が狭いときや文字サイズが大きいときは、列数が自動的に減ります';

  @override
  String get diaryCardStyleCoverPosition => '表紙の位置';

  @override
  String get diaryCardStyleCoverStart => '左';

  @override
  String get diaryCardStyleCoverEnd => '右';

  @override
  String get diaryCardStyleCoverTop => '上';

  @override
  String get diaryCardStyleCoverBackground => '背景';

  @override
  String get diaryCardStyleCoverHidden => '非表示';

  @override
  String get diaryCardStyleCoverSize => '表紙のサイズ';

  @override
  String get diaryCardStyleCoverSizeFootnote =>
      '画面が狭いときは、文字のスペースを確保するため表紙が自動的に小さくなります';

  @override
  String get diaryCardStyleCoverShape => '表紙の形';

  @override
  String get diaryCardStyleShapeSquare => '正方形';

  @override
  String get diaryCardStyleShapeLandscape => '横長';

  @override
  String get diaryCardStyleShapePortrait => '縦長';

  @override
  String get diaryCardStyleShapeCircle => '円形';

  @override
  String get diaryCardStyleCoverRadius => '表紙の角丸';

  @override
  String get diaryCardStyleCoverHeight => '表紙の高さ';

  @override
  String get diaryCardStyleCoverInset => '表紙を内側に配置';

  @override
  String get diaryCardStyleCoverDivider => '表紙の下に区切り線';

  @override
  String get diaryCardStyleCoverGap => '表紙と本文の間隔';

  @override
  String get diaryCardStyleScrim => 'テキスト下地の濃さ';

  @override
  String get diaryCardStyleFirstImageCover => '本文の最初の写真を表紙にする';

  @override
  String get diaryCardStyleFirstImageCoverSubtitle => '表紙未設定時は本文の最初の写真を使用';

  @override
  String get diaryCardStyleCollage => '写真のコラージュ';

  @override
  String get diaryCardStyleCollageSubtitle => '本文の写真を最大3枚まで表示';

  @override
  String get diaryCardStyleCoverFallback => '表紙がないとき';

  @override
  String get diaryCardStyleFallbackNone => '空白';

  @override
  String get diaryCardStyleFallbackDate => '日付ブロック';

  @override
  String get diaryCardStyleFallbackMood => '気分タイル';

  @override
  String get diaryCardStyleShowTitle => 'タイトルを表示';

  @override
  String get diaryCardStyleShowUntitled => 'タイトルがないときは本文の1行目をタイトルにする';

  @override
  String get diaryCardStyleShowPreview => '抜粋を表示';

  @override
  String get diaryCardStyleShowNotebooks => '所属する日記帳を表示';

  @override
  String get diaryCardStyleTitleLines => 'タイトルの最大行数';

  @override
  String get diaryCardStylePreviewLines => '抜粋の最大行数';

  @override
  String diaryCardStyleLinesValue(int count) {
    return '$count行';
  }

  @override
  String get diaryCardStyleTagStyle => 'タグのスタイル';

  @override
  String get diaryCardStyleTagChip => 'チップ';

  @override
  String get diaryCardStyleTagPlain => 'テキスト';

  @override
  String get diaryCardStyleTagDot => 'ドット';

  @override
  String get diaryCardStylePinnedBadge => 'ピン留めマーク';

  @override
  String get diaryCardStylePinnedStandard => 'アイコンとラベル';

  @override
  String get diaryCardStylePinnedIcon => 'アイコンのみ';

  @override
  String get diaryCardStylePinnedHidden => '非表示';

  @override
  String get diaryCardStylePinnedTint => 'ピン留めカードに色を付ける';

  @override
  String get diaryCardStyleShowMood => '気分を表示';

  @override
  String get diaryCardStyleShowWeather => '天気を表示';

  @override
  String get diaryCardStyleIndicatorStyle => '気分と天気';

  @override
  String get diaryCardStyleIndicatorStamp => 'スタンプ';

  @override
  String get diaryCardStyleIndicatorPlain => 'アイコンのみ';

  @override
  String get diaryCardStyleMetaPosition => '気分と天気の位置';

  @override
  String get diaryCardStyleMetaEyebrow => '日付行';

  @override
  String get diaryCardStyleMetaFooter => 'フッター';

  @override
  String get diaryCardStyleMetaCover => '表紙の上';

  @override
  String get diaryCardStyleExtras => 'フッターの追加情報';

  @override
  String get diaryCardStyleShowLocation => '場所';

  @override
  String get diaryCardStyleShowEnergy => 'エネルギー';

  @override
  String get diaryCardStyleShowWordCount => '文字数';

  @override
  String get diaryCardStyleShowMedia => '写真と添付ファイルのマーク';

  @override
  String get diaryCardStyleShowDate => '日付を表示';

  @override
  String get diaryCardStyleDateFormat => '日付の形式';

  @override
  String get diaryCardStyleDateEyebrow => '月日';

  @override
  String get diaryCardStyleDateFull => '年月日';

  @override
  String get diaryCardStyleDateNumeric => '数字';

  @override
  String get diaryCardStyleDateRelative => '相対表示';

  @override
  String get diaryCardStyleShowWeekday => '曜日を表示';

  @override
  String get diaryCardStyleShowTime => '時刻を表示';

  @override
  String get diaryCardStyleRelativeNote => '相対表示では曜日と時刻は付きません';

  @override
  String get diaryCardStyleDateSource => '表示する日付';

  @override
  String get diaryCardStyleDateCreated => '書いた日時';

  @override
  String get diaryCardStyleDateUpdated => '最終編集';

  @override
  String get diaryCardStyleFooterTime => 'フッターの時刻';

  @override
  String get diaryCardStyleFooterRelative => '…前に更新';

  @override
  String get diaryCardStyleFooterUpdated => '更新日時';

  @override
  String get diaryCardStyleFooterCreated => '書いた日時';

  @override
  String get diaryCardStyleFooterHidden => '非表示';

  @override
  String get diaryCardStyleOrderHint => '右側のハンドルをドラッグして、カード内の各要素の並び順を変更できます';

  @override
  String get diaryCardStyleBlockEyebrow => '日付行';

  @override
  String get diaryCardStyleBlockTitle => 'タイトル';

  @override
  String get diaryCardStyleBlockTags => 'タグ';

  @override
  String get diaryCardStyleBlockPreview => '抜粋';

  @override
  String get diaryCardStyleBlockFooter => 'フッター';

  @override
  String get diaryCardStyleOrderReset => '標準の並び順に戻す';

  @override
  String diaryCardStyleDragHandle(String name) {
    return 'ドラッグして「$name」を移動';
  }

  @override
  String get diaryCardStyleTitleSize => 'タイトルのサイズ';

  @override
  String get diaryCardStyleTitleWeight => 'タイトルの太さ';

  @override
  String get diaryCardStyleWeightRegular => '標準';

  @override
  String get diaryCardStyleWeightMedium => '中太';

  @override
  String get diaryCardStyleWeightBold => '太字';

  @override
  String get diaryCardStylePreviewSize => '抜粋のサイズ';

  @override
  String get diaryCardStyleLineHeight => '抜粋の行間';

  @override
  String get diaryCardStyleLineCompact => '狭め';

  @override
  String get diaryCardStyleLineStandard => '標準';

  @override
  String get diaryCardStyleLineRelaxed => '広め';

  @override
  String get diaryCardStyleMetaSize => '補助テキストのサイズ';

  @override
  String get diaryCardStyleTitleColor => 'タイトルの色';

  @override
  String get diaryCardStyleBodyColor => '本文の色';

  @override
  String get diaryCardStyleEnsureContrast => '読みやすさを自動で確保';

  @override
  String get diaryCardStyleEnsureContrastSubtitle => 'コントラスト不足時に文字色を自動調整';

  @override
  String get diaryCardStyleBackground => 'カードの色';

  @override
  String get diaryCardStyleOpacity => 'カードの不透明度';

  @override
  String get diaryCardStyleGradient => 'グラデーション';

  @override
  String get diaryCardStyleGradientEnd => 'グラデーションの2色目';

  @override
  String get diaryCardStyleGradientDirection => 'グラデーションの方向';

  @override
  String get diaryCardStyleDirectionVertical => '縦';

  @override
  String get diaryCardStyleDirectionHorizontal => '横';

  @override
  String get diaryCardStyleDirectionDiagonal => '斜め';

  @override
  String get diaryCardStyleBorderWidth => '枠線の太さ';

  @override
  String get diaryCardStyleBorderColor => '枠線の色';

  @override
  String get diaryCardStyleAccentBar => 'アクセントバー';

  @override
  String get diaryCardStyleAccentNone => 'なし';

  @override
  String get diaryCardStyleAccentStart => 'サイド';

  @override
  String get diaryCardStyleAccentTop => '上部';

  @override
  String get diaryCardStyleAccentWidth => 'バーの幅';

  @override
  String get diaryCardStyleAccentColor => 'バーの色';

  @override
  String get diaryCardStyleShadow => '影';

  @override
  String get diaryCardStyleShadowThemed => 'デフォルト';

  @override
  String get diaryCardStyleShadowNone => 'なし';

  @override
  String get diaryCardStyleShadowSoft => 'ソフト';

  @override
  String get diaryCardStyleShadowFloating => 'フローティング';

  @override
  String get diaryCardStyleShadowCustom => 'カスタム';

  @override
  String get diaryCardStyleShadowElevation => '影の深さ';

  @override
  String get diaryCardStyleShadowColor => '影の色';

  @override
  String get diaryCardStyleSourceTheme => 'デフォルト';

  @override
  String get diaryCardStyleSourcePrimary => 'プライマリ';

  @override
  String get diaryCardStyleSourceSecondary => 'セカンダリ';

  @override
  String get diaryCardStyleSourceTertiary => 'ターシャリ';

  @override
  String get diaryCardStyleSourceMood => '気分';

  @override
  String get diaryCardStyleSourceTag => '最初のタグ';

  @override
  String get diaryCardStyleSourceCustom => 'カスタム';

  @override
  String get diaryCardStyleSourceMoodHint =>
      '日記ごとの気分の色を使います（色は「気分の絵文字」で変更できます）。気分がない場合はデフォルトの色になります';

  @override
  String get diaryCardStyleSourceTagHint => '日記ごとに最初のタグの色を使います';

  @override
  String get diaryCardStyleStrength => '濃さ';

  @override
  String get styleEditorEditColor => '色を編集';

  @override
  String get styleEditorColorDarkAuto => 'ダークモードの色を自動設定';

  @override
  String get styleEditorHexLabel => 'HEX カラー';

  @override
  String get styleEditorHexInvalid => '6桁の16進数カラーコードを入力してください（例：FFB300）';

  @override
  String get diaryCardStyleSheetSection => 'カードスタイル';

  @override
  String get diaryCardStyleSampleTitle1 => '海辺の夕暮れ';

  @override
  String get diaryCardStyleSampleBody1 =>
      '夕方、海岸沿いを長いこと歩いた。波の音が寄せては返し、空はオレンジから淡い紫へとゆっくり移ろっていった。';

  @override
  String get diaryCardStyleSampleTitle2 => '週末の山登り';

  @override
  String get diaryCardStyleSampleBody2 =>
      '山頂は風が強かった。写真をたくさん撮って、風の音も録音した。下山するころには足がガクガクだった。';

  @override
  String get diaryCardStyleSampleTitle3 => '雨の降る平日、カフェで今週の計画をもう一度じっくり練り直した';

  @override
  String get diaryCardStyleSampleBody3 =>
      '今週やることを並べ直して、ついでにいくつかアイデアをメモした。今夜は早めに寝よう。';

  @override
  String get diaryCardStyleSampleBody4 =>
      '帰り道、茶トラの猫が階段で日向ぼっこをしていた。目を細めている姿を見ていたら、こちらまで肩の力が抜けた。';

  @override
  String get diaryCardStyleSampleLead4 => '階段の上の茶トラ';

  @override
  String get diaryCardStyleSampleCapsuleTitle => '1年後の自分への手紙';

  @override
  String get diaryCardStyleSampleTag1 => '旅行';

  @override
  String get diaryCardStyleSampleTag2 => '暮らし';

  @override
  String get diaryCardStyleSampleTag3 => '読書';

  @override
  String get diaryCardStyleSampleLocation => '海辺の遊歩道';

  @override
  String get diaryCardStyleSampleNotebook => '旅行記';

  @override
  String diaryCardStyleValueDp(String value) {
    return '${value}dp';
  }

  @override
  String diaryCardStyleValuePercent(String value) {
    return '$value%';
  }

  @override
  String diaryPreviewWordCount(int count, String formatted) {
    return '$formatted文字';
  }

  @override
  String diaryPreviewReadingTime(int minutes) {
    return '約$minutes分で読了';
  }

  @override
  String get diaryWordCountOpen => '文字数の詳細を表示';

  @override
  String get diaryWordCountTitle => '文字数';

  @override
  String diaryWordCountUnit(int count) {
    return '文字';
  }

  @override
  String get diaryWordCountCjk => '全角文字';

  @override
  String get diaryWordCountLatin => '英単語など';

  @override
  String get diaryWordCountCharacters => '文字数（スペースを除く）';

  @override
  String get diaryWordCountCharactersWithSpaces => '文字数（スペースを含む）';

  @override
  String get diaryWordCountParagraphs => '段落';

  @override
  String get diaryWordCountImages => '写真';

  @override
  String get diaryWordCountRecordings => '録音';

  @override
  String get diaryWordCountVideos => '動画';

  @override
  String get diaryWordCountAttachments => '添付ファイル';

  @override
  String get diaryWordCountReading => '読了時間の目安';

  @override
  String get diaryWordCountRule =>
      '漢字・かななどの全角文字と全角の句読点は1文字ずつ、それ以外のテキストは単語単位で数えます。スペースと改行は数えません。';

  @override
  String get diaryPreviewUpdatedPrefix => '更新';

  @override
  String get diaryPreviewBackToTop => 'トップへ戻る';

  @override
  String get diaryPreviewStyleTitle => '日記のプレビュー画面';

  @override
  String diaryPreviewStyleEntrySubtitle(String name) {
    return '現在：$name';
  }

  @override
  String get diaryPreviewStyleMoreEntry => 'ページのスタイル';

  @override
  String get diaryPreviewStyleTabPresets => 'プリセット';

  @override
  String get diaryPreviewStyleTabPage => 'ページ';

  @override
  String get diaryPreviewStyleTabCover => '表紙';

  @override
  String get diaryPreviewStyleTabTitle => 'タイトル';

  @override
  String get diaryPreviewStyleTabMeta => '情報';

  @override
  String get diaryPreviewStyleTabBody => '本文';

  @override
  String get diaryPreviewStylePresetClassic => 'クラシック';

  @override
  String get diaryPreviewStylePresetClassicDesc => '従来のデザイン';

  @override
  String get diaryPreviewStylePresetPaper => '紙の本';

  @override
  String get diaryPreviewStylePresetPaperDesc => '温かみのある紙、中央揃えのタイトル、内側に収めた表紙';

  @override
  String get diaryPreviewStylePresetMagazine => 'マガジン';

  @override
  String get diaryPreviewStylePresetMagazineDesc => '背の高い表紙、大きなタイトル、上部に日付';

  @override
  String get diaryPreviewStylePresetMinimal => 'ミニマル';

  @override
  String get diaryPreviewStylePresetMinimalDesc => '表紙なし、必要な情報だけ';

  @override
  String get diaryPreviewStylePresetNight => 'ナイト';

  @override
  String get diaryPreviewStylePresetNightDesc => '墨色の紙と読書の進捗ライン';

  @override
  String get diaryPreviewStylePresetJournal => '手帳';

  @override
  String get diaryPreviewStylePresetJournalDesc => '気分で色付けし、情報はカードにまとめて';

  @override
  String get diaryPreviewStylePresetMood => '気分カラー';

  @override
  String get diaryPreviewStylePresetMoodDesc => 'ページと紙が日記の気分の色に染まります';

  @override
  String get diaryPreviewStylePresetImmersive => '没入';

  @override
  String get diaryPreviewStylePresetImmersiveDesc => '全面の表紙、進捗ライン、トップへ戻るボタン';

  @override
  String get diaryPreviewStyleColorGroup => '配色';

  @override
  String get diaryPreviewStyleColorSeed => '配色のベース';

  @override
  String get diaryPreviewStyleSeedApp => 'アプリのテーマ';

  @override
  String get diaryPreviewStyleSeedMood => '気分';

  @override
  String get diaryPreviewStyleSeedTag => '最初のタグ';

  @override
  String get diaryPreviewStyleSeedCustom => 'カスタム';

  @override
  String get diaryPreviewStyleSeedColor => 'ベースカラー';

  @override
  String get diaryPreviewStyleSeedAppHint => 'アプリのテーマカラーと同じです。';

  @override
  String get diaryPreviewStyleSeedMoodHint =>
      '日記の気分から色を決めます。10種類の気分にはそれぞれの色があります。';

  @override
  String get diaryPreviewStyleSeedTagHint => '日記の最初のタグの色を使います。';

  @override
  String get diaryPreviewStyleSeedCustomHint => 'すべての日記で同じ色を使います。';

  @override
  String get diaryPreviewStyleSeedIntensity => '色の強さ';

  @override
  String get diaryPreviewStyleSeedIntensitySoft => 'ソフト';

  @override
  String get diaryPreviewStyleSeedIntensityOriginal => '原色';

  @override
  String get diaryPreviewStyleSeedIntensityVivid => '鮮やか';

  @override
  String get diaryPreviewStyleSeedFallback => '色が決まらないとき';

  @override
  String get diaryPreviewStyleSeedFallbackApp => 'アプリのテーマ';

  @override
  String get diaryPreviewStyleSeedFallbackNeutral => 'ニュートラルグレー';

  @override
  String get diaryPreviewStyleTintPaper => '紙をベースカラーで染める';

  @override
  String get diaryPreviewStyleTintScrim => '背景のオーバーレイを染める';

  @override
  String get diaryPreviewStyleTintScrimHint => '背景画像があるときのみ有効';

  @override
  String get diaryPreviewStyleMoodColors => '気分の色';

  @override
  String get diaryPreviewStylePreviewMood => 'プレビューの気分';

  @override
  String get diaryPreviewStylePreviewMoodHint => '上のプレビュー表示のみ切替';

  @override
  String get diaryPreviewStylePreviewMoodSample => 'サンプルのまま';

  @override
  String get diaryPreviewStylePaper => '紙';

  @override
  String get diaryPreviewStylePaperTheme => 'テーマ';

  @override
  String get diaryPreviewStylePaperWarm => 'ウォーム';

  @override
  String get diaryPreviewStylePaperSepia => 'セピア';

  @override
  String get diaryPreviewStylePaperMint => 'ミント';

  @override
  String get diaryPreviewStylePaperGray => 'グレー';

  @override
  String get diaryPreviewStylePaperInk => '墨色';

  @override
  String get diaryPreviewStylePaperCustom => 'カスタム';

  @override
  String get diaryPreviewStylePaperColor => '紙の色';

  @override
  String get diaryPreviewStylePaperHint => '紙の明暗がテーマと逆のとき、ページ全体の明暗を自動切替します。';

  @override
  String get diaryPreviewStyleTextColor => '本文の色をカスタマイズ';

  @override
  String get diaryPreviewStyleTextColorHint => 'コントラスト不足時はデフォルト色に戻ります';

  @override
  String get diaryPreviewStyleLayoutGroup => 'レイアウト';

  @override
  String get diaryPreviewStylePadding => '左右の余白';

  @override
  String get diaryPreviewStyleLimitWidth => '本文の幅を制限';

  @override
  String get diaryPreviewStyleLimitWidthSubtitle => '大画面・横向きで中央寄せ';

  @override
  String get diaryPreviewStyleContentWidth => '本文の最大幅';

  @override
  String get diaryPreviewStyleTopBarGroup => 'トップバー';

  @override
  String get diaryPreviewStyleTopBarFloating => 'スクロールで隠す';

  @override
  String get diaryPreviewStyleTopBarPinned => '常に表示';

  @override
  String get diaryPreviewStyleTopBarTitle => 'タイトル';

  @override
  String get diaryPreviewStyleTopBarTitleScrolled => 'タイトル';

  @override
  String get diaryPreviewStyleTopBarTitleDate => '日付';

  @override
  String get diaryPreviewStyleTopBarTitleNone => '非表示';

  @override
  String get diaryPreviewStyleReadingGroup => '読書の補助';

  @override
  String get diaryPreviewStyleProgress => '読書の進捗ライン';

  @override
  String get diaryPreviewStyleBackToTop => 'トップへ戻るボタン';

  @override
  String get diaryPreviewStyleCoverMode => '表示方法';

  @override
  String get diaryPreviewStyleCoverBanner => '全幅';

  @override
  String get diaryPreviewStyleCoverInset => '内側に配置';

  @override
  String get diaryPreviewStyleCoverHidden => '非表示';

  @override
  String get diaryPreviewStyleCoverFit => '収め方';

  @override
  String get diaryPreviewStyleCoverContain => '写真全体';

  @override
  String get diaryPreviewStyleCoverFill => 'トリミングして全面';

  @override
  String get diaryPreviewStyleCoverHeight => '表紙の高さ';

  @override
  String get diaryPreviewStyleCoverHeightHint => '表紙の高さは最大で画面の70%までです。';

  @override
  String get diaryPreviewStyleCoverRadius => '角丸';

  @override
  String get diaryPreviewStyleCoverFade => 'スクロールでフェード';

  @override
  String get diaryPreviewStyleCoverFirstImage => '表紙がないときは本文の最初の写真を使う';

  @override
  String get diaryPreviewStyleTitleVisible => 'タイトルを表示';

  @override
  String get diaryPreviewStyleTitleUntitled => 'タイトルがないときは「無題」と表示';

  @override
  String get diaryPreviewStyleTitleScale => 'タイトルのサイズ';

  @override
  String get diaryPreviewStyleTitleWeight => '太さ';

  @override
  String get diaryPreviewStyleWeightRegular => '標準';

  @override
  String get diaryPreviewStyleWeightMedium => '中太';

  @override
  String get diaryPreviewStyleWeightBold => '太字';

  @override
  String get diaryPreviewStyleWeightHeavy => '極太';

  @override
  String get diaryPreviewStyleTitleAlign => '配置';

  @override
  String get diaryPreviewStyleAlignStart => '左揃え';

  @override
  String get diaryPreviewStyleAlignCenter => '中央揃え';

  @override
  String get diaryPreviewStyleTitleColor => 'タイトルの色をカスタマイズ';

  @override
  String get diaryPreviewStyleTitleDivider => 'タイトル下の区切り線';

  @override
  String get diaryPreviewStyleTitleBodyGap => '本文との間隔';

  @override
  String get diaryPreviewStyleMetaPosition => '位置';

  @override
  String get diaryPreviewStyleMetaAbove => 'タイトルの上';

  @override
  String get diaryPreviewStyleMetaBelow => 'タイトルの下';

  @override
  String get diaryPreviewStyleMetaEnd => '本文の後';

  @override
  String get diaryPreviewStyleMetaLayout => 'レイアウト';

  @override
  String get diaryPreviewStyleMetaStacked => '複数行';

  @override
  String get diaryPreviewStyleMetaInline => '1行';

  @override
  String get diaryPreviewStyleMetaCard => 'カード';

  @override
  String get diaryPreviewStyleMetaItems => '表示する情報';

  @override
  String get diaryPreviewStyleShowDate => '日付';

  @override
  String get diaryPreviewStyleShowWordCount => '文字数';

  @override
  String get diaryPreviewStyleShowReadingTime => '読了時間';

  @override
  String get diaryPreviewStyleShowLocation => '場所';

  @override
  String get diaryPreviewStyleShowWeather => '天気';

  @override
  String get diaryPreviewStyleShowMood => '気分';

  @override
  String get diaryPreviewStyleShowEnergy => 'エネルギー';

  @override
  String get diaryPreviewStyleShowTags => 'タグ';

  @override
  String get diaryPreviewStyleDatePrefix => '日付の前に「投稿／更新」を付ける';

  @override
  String get diaryPreviewStyleChipsGroup => 'チップ';

  @override
  String get diaryPreviewStyleTagStyle => 'タグ';

  @override
  String get diaryPreviewStyleChipStyle => '気分とエネルギー';

  @override
  String get diaryPreviewStyleChipChip => 'チップ';

  @override
  String get diaryPreviewStyleChipPlain => 'テキストのみ';

  @override
  String get diaryPreviewStyleTypographyEntry => 'フォントとレイアウト';

  @override
  String get diaryPreviewStyleTypographyEntrySubtitle => 'エディターと共通';

  @override
  String get diaryPreviewStyleEmptyHint => '本文がないときにヒントを表示';

  @override
  String get diaryPreviewStyleLastEdited => '「最終編集」を表示';

  @override
  String get diaryPreviewStyleEditedFormat => '時刻の形式';

  @override
  String get diaryPreviewStyleEditedPrecise => '正確';

  @override
  String get diaryPreviewStyleEditedRelative => '相対';

  @override
  String get diaryPreviewStyleEditedFull => '省略なし';

  @override
  String get diaryPreviewStyleCapsuleInsight => 'タイムカプセル開封のお知らせ';

  @override
  String get diaryPreviewStyleBehaviorGroup => '読むときの動作';

  @override
  String get diaryPreviewStyleBehaviorFootnote =>
      'プリセットやスタイルコードでは、これらの設定は変わりません。';

  @override
  String get diaryPreviewStyleTodoToggle => '読みながらチェックリストをチェック';

  @override
  String get diaryPreviewStyleTextSelection => '長押しでテキストを選択';

  @override
  String get diaryPreviewStyleDoubleTapEdit => 'ダブルタップで編集';

  @override
  String diaryPreviewStyleSampleOf(int index, int count) {
    return 'サンプル$index/$count';
  }

  @override
  String get diaryPreviewStyleSampleHeading => '今日のささやかなこと';

  @override
  String get diaryPreviewStyleSampleQuote => '急がば回れ。';

  @override
  String get diaryPreviewStyleSampleTodo1 => '花を買う';

  @override
  String get diaryPreviewStyleSampleTodo2 => '実家に電話する';

  @override
  String get diaryPreviewStyleSampleLong =>
      '雨がやむと、通りは静かになった。I sat by the window and wrote down three things I was grateful for. 窓の外ではプラタナスの葉が一枚、また一枚と舞い落ちて、とても古い本のページをめくっているようだった。';

  @override
  String get diaryPreviewStyleSampleWeather => '晴れ';

  @override
  String get diaryPreviewFirstDiary => 'これが最初の日記です';

  @override
  String get diaryPreviewLastDiary => 'これが最後の日記です';

  @override
  String get diaryPreviewPrevious => '前の日記';

  @override
  String get diaryPreviewNext => '次の日記';

  @override
  String diaryPreviewPosition(int index, int count) {
    return '$index / $count';
  }

  @override
  String diaryPreviewPositionMore(int index, int count) {
    return '$index / $count+';
  }

  @override
  String diaryPreviewPositionSemantics(int index, int count) {
    return '$count件中$index件目';
  }

  @override
  String diaryPreviewPositionSemanticsMore(int index, int count) {
    return '$count件以上中$index件目';
  }

  @override
  String get diaryDetailPaneEmpty => '読みたい日記を選んでください';

  @override
  String diaryDetailPaneCreateHint(String shortcut) {
    return '$shortcut で新しい日記を書けます';
  }

  @override
  String get diaryPreviewStyleTabPaging => 'ページ送り';

  @override
  String get diaryPreviewStyleSwipe => 'スワイプで日記を切り替え';

  @override
  String get diaryPreviewStyleSwipeSensitivity => '感度';

  @override
  String get diaryPreviewStyleSensitivitySensitive => '高め';

  @override
  String get diaryPreviewStyleSensitivityStandard => '標準';

  @override
  String get diaryPreviewStyleSensitivityStrict => '誤操作防止';

  @override
  String get diaryPreviewStyleHapticOnPage => 'ページ送りで振動';

  @override
  String get diaryPreviewStyleTransition => '切り替え効果';

  @override
  String get diaryPreviewStyleTransitionSlide => 'スライド';

  @override
  String get diaryPreviewStyleTransitionStack => '重ね';

  @override
  String get diaryPreviewStyleTransitionFade => 'フェード';

  @override
  String get diaryPreviewStyleNeighborCards => '末尾に前後の日記を表示';

  @override
  String get diaryPreviewStyleEdgeHint => '端でお知らせ';

  @override
  String get diaryPreviewStyleTopBarTitlePosition => '順番';

  @override
  String get dataMgmtCloudBackup => 'クラウドバックアップ';

  @override
  String get dataMgmtCloudBackupSubtitle => 'クラウド・WebDAV・オブジェクトストレージ';

  @override
  String get cloudBackupTitle => 'クラウドバックアップ';

  @override
  String get cloudBackupEmpty =>
      'バックアップ先がまだありません。クラウドストレージ、WebDAV サーバー、オブジェクトストレージを追加すると、データをバックアップして新しいデバイスで復元できます。';

  @override
  String get cloudBackupAdd => 'バックアップ先を追加';

  @override
  String get cloudBackupHint =>
      'アドレス、パスワード、クラウドストレージの認証情報はこのデバイスにだけ保存され、バックアップには書き込まれません。「バックアップ」は増分方式で、新規または変更された内容だけをアップロードします。完全な ZIP をアップロードすることもでき、暗号化も選べます。';

  @override
  String get cloudBackupSheetTitle => 'バックアップ先を選択';

  @override
  String get cloudBackupSheetHint =>
      '復元の前にバックアップを確認し、ローカルデータと統合するか上書きするかを選べます。';

  @override
  String get cloudBackupGroupDrives => 'クラウドストレージ（サインイン）';

  @override
  String get cloudBackupGroupDrivesHint =>
      'クラウドストレージの公式ページで認証します。アプリがアクセスできるのは専用のバックアップフォルダーだけです。';

  @override
  String get cloudBackupGroupWebDav => 'WebDAV';

  @override
  String get cloudBackupGroupWebDavHint =>
      'Nutstore、NAS、Nextcloud、および Alist / OpenList でマウントした各種クラウドストレージ。';

  @override
  String get cloudBackupGroupS3 => 'オブジェクトストレージ（S3 互換）';

  @override
  String get cloudBackupGroupS3Hint => 'アクセスキーを入力します。バックアップは指定したバケットに保存されます。';

  @override
  String get cloudBackupCustomWebDav => 'その他の WebDAV';

  @override
  String get cloudBackupCustomS3 => 'その他の S3 互換ストレージ';

  @override
  String get cloudBackupBaiduPan => 'Baidu Netdisk';

  @override
  String get cloudBackupAliyunDrive => 'Alipan（Aliyun Drive）';

  @override
  String get cloudBackupJianguoyun => 'Nutstore（Jianguoyun）';

  @override
  String get cloudBackup123pan => '123pan';

  @override
  String get cloudBackupSynology => 'Synology NAS';

  @override
  String get cloudBackupQnap => 'QNAP NAS';

  @override
  String get cloudBackupAliyunOss => 'Alibaba Cloud OSS';

  @override
  String get cloudBackupTencentCos => 'Tencent Cloud COS';

  @override
  String get cloudBackupQiniuKodo => 'Qiniu Kodo';

  @override
  String get cloudBackupHuaweiObs => 'Huawei Cloud OBS';

  @override
  String get cloudBackupVolcengineTos => 'Volcengine TOS';

  @override
  String get cloudBackupBaiduBos => 'Baidu AI Cloud BOS';

  @override
  String get cloudBackupJdcloudOss => 'JD Cloud OSS';

  @override
  String get cloudBackupAwsChina => 'Amazon S3（中国リージョン）';

  @override
  String get cloudBackupHintJianguoyun =>
      'ユーザー名には Nutstore のアカウントを、パスワードには Web 版の「アカウント情報 → セキュリティ → サードパーティアプリ」で生成したアプリパスワードを入力します。無料アカウントは30分あたり600リクエストまでです。';

  @override
  String get cloudBackupHint123pan =>
      '123pan の「ツール → サードパーティマウント」に表示されるアドレスとアプリパスワードを入力します（一度しか表示されません。旧 pd1.123pan.cn アドレスも利用可能です）。特定フォルダに限定されている場合、リモートフォルダには / を指定できます。';

  @override
  String get cloudBackupHintOpenList =>
      'Alist / OpenList のアドレス（デフォルトポート 5244、パス /dav/）を入力し、管理画面でそのユーザーに WebDAV の読み取りと管理の権限を付与してください。リモートフォルダの先頭（または URL 末尾）にはマウント済みストレージ名を指定してください（例: /Drive/jotsy/）。';

  @override
  String get cloudBackupHintCloudDrive2 =>
      'CloudDrive2 のアドレス（デフォルトポート 19798、パス /dav/）とアカウントを入力します。リモートフォルダの先頭（または URL 末尾）にはマウント済みドライブ名を指定してください。';

  @override
  String get cloudBackupHintNextcloud =>
      'アドレスは Web 版の「ファイル設定 → WebDAV」からコピーします。パスワードには「個人設定 → セキュリティ」で生成したアプリパスワードをおすすめします。';

  @override
  String get cloudBackupHintOwncloud =>
      'パスワードにはアプリトークンをおすすめします。oCIS では管理者がアプリトークンを有効にする必要があります。';

  @override
  String get cloudBackupHintSeafile =>
      'サーバーで SeafDAV を有効にし、ユーザー名にはログイン用メールアドレスを入力します。リモートフォルダの先頭（または URL 末尾）には既存のライブラリ名を指定してください。シングルサインオンのアカウントは、Web で別途 WebDAV パスワードを設定してください。';

  @override
  String get cloudBackupHintSynology =>
      'DSM のパッケージセンターで WebDAV Server をインストールして有効にし（HTTPS のデフォルトポートは 5006）、DSM アカウントでサインインします。リモートフォルダーの第1階層は共有フォルダーである必要があります。';

  @override
  String get cloudBackupHintQnap =>
      'コントロールパネルで WebDAV を有効にし、アドレスの末尾に共有フォルダー名を付けてください。';

  @override
  String get cloudBackupHintKoofr =>
      'Koofr の「設定 → パスワード」で生成したアプリパスワードが必要です。ログインに何度も失敗すると一時的にブロックされます。';

  @override
  String get cloudBackupHintPcloud =>
      'pCloud のメールアドレスとパスワードでサインインします。ヨーロッパのアカウントは pCloud (EU) を選んでください。';

  @override
  String get cloudBackupHintInfinicloud =>
      'InfiniCLOUD のマイページから、アドレスと「外部アプリ接続」（Apps Connection）のパスワードをコピーします。';

  @override
  String get cloudBackupHintHetzner =>
      'Hetzner Console で Storage Box の WebDAV と外部アクセスを有効にしてください。';

  @override
  String get cloudBackupHintKdrive =>
      'Drive ID は kDrive の Web アドレスで確認できます。2段階認証を有効にしている場合はアプリパスワードを使用してください。';

  @override
  String get cloudBackupHintYandex =>
      '有料の Yandex 360 プランと、種類が WebDAV のアプリパスワードが必要です。';

  @override
  String get cloudBackupHintMailru => 'Mail.ru のアカウント設定で作成したアプリパスワードを使用してください。';

  @override
  String get cloudBackupS3Hint =>
      'エンドポイントとリージョンはバケットの所在地と一致させる必要があります。バックアップ専用のバケットと、そのバケットにしかアクセスできないキーの使用をおすすめします。';

  @override
  String get cloudBackupHintAliyunOss =>
      'RAM ユーザーの AccessKey を使用します。エンドポイントのリージョンはバケットと一致させてください。2025年3月以降に開設したアカウントは、中国本土ではデフォルトのパブリックエンドポイントを使えない場合があります。';

  @override
  String get cloudBackupHintTencentCos =>
      'バケット名には APPID のサフィックスが必要です（例：backup-1250000000）。キーは「CAM → API キー」で作成します。';

  @override
  String get cloudBackupHintQiniuKodo =>
      'S3 アクセス用のバケット名は Kodo のスペース名と異なる場合があります。コンソールに表示される名前を使ってください。';

  @override
  String get cloudBackupHintR2 =>
      'ACCOUNT_ID を Cloudflare のアカウント ID に置き換え、R2 の「API トークンの管理」でトークンを作成して、その S3 認証情報を使用します。リージョンは auto のままにしてください。';

  @override
  String get cloudBackupHintB2 =>
      'エンドポイントはバケットのページに表示されるものを使い、そのリージョン部分（例：us-west-004）をリージョンに入力します。キーには Application Key を使用します。';

  @override
  String get cloudBackupHintDigitalOcean =>
      'エンドポイントには Spaces のデータセンター（例：nyc3）を入れ、署名リージョンは us-east-1 のままにします。';

  @override
  String get cloudBackupHintMinio =>
      'MinIO の API アドレス（デフォルトポート 9000）を入力し、パス形式のアクセスはオンのままにします。';

  @override
  String get cloudBackupHintGcs =>
      'Cloud Storage の「設定 → 相互運用性」で HMAC キーを作成します。';

  @override
  String get cloudBackupHintOracle =>
      'NAMESPACE と REGION は OCI コンソールで確認し、顧客秘密キー（Customer Secret Key）を使用します。';

  @override
  String get cloudBackupFolderGoogleDrive =>
      'バックアップは Google Drive の「Jotsy」フォルダーに保存されます。アプリがアクセスできるのは自身が作成したファイルだけです。削除したバックアップはゴミ箱に入りません。';

  @override
  String get cloudBackupFolderOneDrive =>
      'バックアップは OneDrive の「アプリ」フォルダー内にある、このアプリ専用のフォルダーに保存されます。アプリはこのフォルダーにしかアクセスできません。削除したバックアップは OneDrive のゴミ箱に移動します。';

  @override
  String get cloudBackupFolderDropbox =>
      'バックアップは Dropbox の「アプリ」フォルダー内にある、このアプリ専用のフォルダーに保存されます。アプリはこのフォルダーにしかアクセスできません。';

  @override
  String get cloudBackupFolderBaidu =>
      'バックアップは Baidu Netdisk の「マイアプリデータ」内にある、このアプリ専用のフォルダーに保存されます。';

  @override
  String get cloudBackupFolderAliyun =>
      'バックアップは認証時に選んだフォルダー（未選択の場合はルートの「Jotsy」）に保存されます。削除したバックアップはゴミ箱に移動します。Alipan 側で認証の期限が切れたら、再認証してください。';

  @override
  String get cloudBackupConfigSection => '接続設定';

  @override
  String get cloudBackupSaveConfig => '保存';

  @override
  String get cloudBackupTestConnection => '接続テスト';

  @override
  String get cloudBackupUploadBackup => '完全な ZIP をアップロード';

  @override
  String get cloudBackupRefreshBackups => '再読み込み';

  @override
  String get cloudBackupBackupList => 'リモートのバックアップ';

  @override
  String get cloudBackupNoBackups => 'リモートのバックアップはまだありません';

  @override
  String cloudBackupBackupTime(String time) {
    return '日時：$time';
  }

  @override
  String cloudBackupBackupSize(String size) {
    return 'サイズ：$size';
  }

  @override
  String get cloudBackupRestoreAction => '復元';

  @override
  String get cloudBackupDeleteAction => '削除';

  @override
  String get cloudBackupDeleteConfirmTitle => 'リモートのバックアップを削除しますか？';

  @override
  String cloudBackupDeleteConfirmContent(String fileName) {
    return 'このバックアップ先から $fileName を削除しますか？この操作は元に戻せません。';
  }

  @override
  String get cloudBackupRemoveTarget => 'このバックアップ先の登録を解除';

  @override
  String get cloudBackupRemoveTargetTitle => 'バックアップ先の登録を解除しますか？';

  @override
  String get cloudBackupRemoveTargetContent =>
      'このデバイスに保存された接続情報と認証だけが削除されます。バックアップ先にすでにあるバックアップはそのまま残り、あとで再度追加することもできます。';

  @override
  String get cloudBackupRemoveTargetAction => '解除';

  @override
  String get cloudBackupRemoved => 'バックアップ先の登録を解除しました';

  @override
  String get cloudBackupConfigSaved => '設定を保存しました';

  @override
  String get cloudBackupConnectionOk => '接続に成功しました';

  @override
  String get cloudBackupUploadSuccess => 'バックアップをアップロードしました';

  @override
  String get cloudBackupRestoreSuccess => 'リモートのバックアップからデータを復元しました';

  @override
  String get cloudBackupDeleteSuccess => 'リモートのバックアップを削除しました';

  @override
  String get cloudBackupAccountAuthorized => '認証済み';

  @override
  String cloudBackupAccountConnected(String account) {
    return '$account としてサインイン中';
  }

  @override
  String get cloudBackupReauthorize => '再認証';

  @override
  String cloudBackupAuthorized(String name) {
    return '$name に接続しました';
  }

  @override
  String cloudBackupAuthorizeTitle(String name) {
    return '$name の認証';
  }

  @override
  String get cloudBackupDeviceCodeHint =>
      '認証ページを開いてサインインし、下のコードを入力してください。承認すると、ここで自動的に続行します。';

  @override
  String get cloudBackupDeviceCodeLabel => '認証コード';

  @override
  String get cloudBackupCopyCode => 'コードをコピー';

  @override
  String get cloudBackupDeviceCodeCopied => 'コピーしました';

  @override
  String get cloudBackupOpenAuthorizePage => '認証ページを開く';

  @override
  String get cloudBackupWaitingAuthorization => '認証を待っています…';

  @override
  String get cloudBackupCodePasteHint =>
      'ブラウザで認証すると、ページに認証コードが表示されます。それをコピーしてここに貼り付けてください。';

  @override
  String get cloudBackupCodeLabel => '認証コード';

  @override
  String get cloudBackupCodeConfirm => '完了';

  @override
  String get cloudBackupBusyLabel => 'クラウドバックアップを実行中';

  @override
  String get cloudBackupBusySave => '保存中…';

  @override
  String get cloudBackupBusyTest => '接続をテスト中…';

  @override
  String get cloudBackupBusyUpload => 'バックアップを作成中…';

  @override
  String cloudBackupBusyUploadProgress(int percent) {
    return 'アップロード中（$percent%）';
  }

  @override
  String get cloudBackupBusyDownload => 'バックアップをダウンロード中…';

  @override
  String cloudBackupBusyDownloadProgress(int percent) {
    return 'ダウンロード中（$percent%）';
  }

  @override
  String get cloudBackupBusyRestore => 'データを復元中…';

  @override
  String get cloudBackupBusyRefresh => 'リモートのバックアップを読み込み中…';

  @override
  String get cloudBackupBusyDelete => 'リモートのバックアップを削除中…';

  @override
  String get cloudBackupBusyAuthorize => '認証を確認中…';

  @override
  String cloudBackupOperationFailed(String detail) {
    return '操作に失敗しました：$detail';
  }

  @override
  String get cloudBackupErrorConfig =>
      'アドレス、バケット、フォルダーなどの設定が正しく入力されているか確認してください';

  @override
  String get cloudBackupErrorAppKeyMissing =>
      'このバージョンにはこのクラウドストレージのアプリキーが含まれていないため、利用できません';

  @override
  String get cloudBackupErrorAuth =>
      '認証に失敗したか、アクセスが拒否されました。アカウント、パスワード、またはキーを確認してください';

  @override
  String get cloudBackupErrorSessionExpired => '認証の有効期限が切れました。もう一度認証してください';

  @override
  String get cloudBackupErrorAuthorizationDenied => '認証が拒否されました';

  @override
  String get cloudBackupErrorAuthorizationExpired =>
      'コードが無効か期限切れです。新しいコードを取得してください';

  @override
  String get cloudBackupErrorNotFound => 'リモートのファイルまたはフォルダーが存在しません';

  @override
  String get cloudBackupErrorStorageFull => 'バックアップ先の空き容量が不足しています';

  @override
  String get cloudBackupErrorFileTooLarge => 'バックアップがこの保存先のファイルサイズ上限を超えています';

  @override
  String get cloudBackupErrorRateLimited => 'リクエストが多すぎます。しばらくしてからもう一度お試しください';

  @override
  String get cloudBackupErrorNetwork =>
      'ネットワークリクエストに失敗しました。ネットワーク、アドレス、証明書を確認してください';

  @override
  String get cloudBackupErrorProtocol => 'バックアップ先から想定外の応答が返されました';

  @override
  String get cloudBackupErrorPassword => 'バックアップのパスワードが正しくありません';

  @override
  String get cloudBackupErrorArchive => 'バックアップが破損しているか、Jotsy のバックアップではありません';

  @override
  String get cloudBackupErrorLocalFile =>
      '端末内の一時ファイルを読み書きできませんでした。空き容量を確認してください';

  @override
  String get cloudBackupErrorUnknown => '不明なエラーが発生しました。しばらくしてからもう一度お試しください';

  @override
  String get s3Endpoint => 'エンドポイント';

  @override
  String get s3EndpointHint => '例：https://s3.us-east-1.amazonaws.com';

  @override
  String get s3Region => 'リージョン';

  @override
  String get s3RegionHint => '空欄の場合は us-east-1';

  @override
  String get s3Bucket => 'バケット';

  @override
  String get s3AccessKeyId => 'Access Key ID';

  @override
  String get s3SecretAccessKey => 'Secret Access Key';

  @override
  String get s3Prefix => 'バックアップフォルダー（キーのプレフィックス）';

  @override
  String get s3PrefixHint => '例：jotsy/（空欄の場合はバケットのルート）';

  @override
  String get s3PathStyle => 'パス形式でアクセス';

  @override
  String get s3PathStyleSubtitle => 'MinIO などのセルフホスト型サービスでは通常オンにする必要があります';

  @override
  String get s3PathStyleLocked => 'このサービスは仮想ホスト形式のアクセスのみに対応しています';

  @override
  String get cloudBackupErrorPlatformUnavailable =>
      'この端末ではシステムアカウントによる認証を利用できません（Google Play 開発者サービスが必要です）。また、このビルドには代わりの認証方法がありません';

  @override
  String get weatherInvalidHost =>
      '天気サービスのホスト設定が正しくありません。qweather.api_host を確認してください。';

  @override
  String get weatherNetworkError =>
      '天気の取得に失敗したか、タイムアウトしました。接続を確認してもう一度お試しください。';

  @override
  String get weatherApiError => '天気サービスは一時的に利用できません。しばらくしてからもう一度お試しください。';

  @override
  String get weatherParseError =>
      '有効な天気情報を取得できませんでした。しばらくしてから再度お試しいただくか、手動で入力してください。';

  @override
  String get publishCoverImportFailed => 'この画像は表紙に設定できませんでした。別の画像でお試しください。';

  @override
  String get publishTagCreateFailed => 'タグを作成できませんでした。もう一度お試しください。';

  @override
  String get publishFailed => '日記を投稿できませんでした。もう一度お試しください。';

  @override
  String get publishSucceeded => '日記を投稿しました';

  @override
  String get publishCapsuleExpired => '開封日時を過ぎていたため、通常の日記として投稿しました。';

  @override
  String get publishSaveFailed => '変更を保存できませんでした。もう一度お試しください。';

  @override
  String publishTimeFollowsCapsule(String time) {
    return '開封日時に合わせる · $time';
  }

  @override
  String get publishCoverChange => 'タップして変更';

  @override
  String get publishPanelSummaryEmpty => 'タグ、気分、場所を追加…';

  @override
  String get previewShare => '共有';

  @override
  String get diaryShareSheetTitle => '日記を共有';

  @override
  String get diaryShareContentSection => '共有する内容';

  @override
  String get diaryShareOptionTitle => 'タイトル';

  @override
  String get diaryShareOptionBody => '本文';

  @override
  String get diaryShareOptionDate => '日付';

  @override
  String get diaryShareOptionMoodWeather => '気分と天気';

  @override
  String get diaryShareOptionLocation => '場所';

  @override
  String get diaryShareOptionTags => 'タグ';

  @override
  String get diaryShareOptionImages => '画像';

  @override
  String get diaryShareTextEmpty => 'テキストが選択されていません。画像のみを共有します';

  @override
  String diaryShareImagesSelected(int selected, int total) {
    return '$selected/$total枚を選択中';
  }

  @override
  String diaryShareImageLabel(int index) {
    return '$index枚目の画像';
  }

  @override
  String get diaryShareTargetsSection => '共有先';

  @override
  String get diaryShareTargetWeibo => 'Weibo';

  @override
  String get diaryShareTargetXiaohongshu => '小紅書';

  @override
  String get diaryShareTargetWechat => 'WeChat';

  @override
  String get diaryShareTargetWechatMoments => 'モーメンツ';

  @override
  String get diaryShareTargetQq => 'QQ';

  @override
  String get diaryShareTargetQzone => 'Qzone';

  @override
  String get diaryShareTargetSystem => 'その他のアプリ';

  @override
  String get diaryShareCopyText => 'テキストをコピー';

  @override
  String get diaryShareClipboardHint =>
      '画像付きで共有すると、テキストは自動でコピーされます。投稿画面で貼り付けてください。';

  @override
  String get diaryShareMoreSection => 'その他の形式';

  @override
  String get diaryShareLongImage => '長い画像として共有';

  @override
  String get diaryShareLongImageSubtitle => 'プレビュー画面の見た目のまま1枚の画像にします';

  @override
  String get diaryShareLongImageToGallery => '長い画像をギャラリーに保存';

  @override
  String get diaryShareLongImageToGallerySubtitle => '同じ長い画像をそのままギャラリーに保存します';

  @override
  String diaryShareRequiresImage(String app) {
    return '$appへの共有には画像が1枚以上必要です';
  }

  @override
  String get diaryShareRequiresImageSeveral => 'グレー表示のアプリへの共有には画像が1枚以上必要です';

  @override
  String get diaryShareNothingSelected => 'まず共有する内容を選択してください';

  @override
  String get diaryShareInProgress => '共有の準備中';

  @override
  String diaryShareTextCopiedForApp(String app) {
    return 'テキストをコピーしました。$appで貼り付けてください';
  }

  @override
  String get diaryShareTextCopied => 'テキストをコピーしました。共有先のアプリで貼り付けてください';

  @override
  String get diaryShareCopied => 'クリップボードにコピーしました';

  @override
  String diaryShareImagesTrimmed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '1回に共有できる画像は$count枚までです。残りは送信されませんでした',
      one: '1回に共有できる画像は1枚までです。残りは送信されませんでした',
    );
    return '$_temp0';
  }

  @override
  String diaryShareImagesMissing(int count) {
    return '$count枚の画像を読み込めなかったため、共有から除外しました';
  }

  @override
  String diaryShareAppUnavailable(String app) {
    return '$appを開けませんでした。インストール済みで最新版になっているか確認してください';
  }

  @override
  String get diaryShareNothingToShare => '共有できる内容がありません';

  @override
  String diaryShareFailed(String error) {
    return '共有に失敗しました：$error';
  }

  @override
  String get previewExport => 'エクスポート';

  @override
  String get diaryExportSelected => 'エクスポート';

  @override
  String get diaryTagBatchAction => 'タグを設定';

  @override
  String diaryTagBatchTitle(int count) {
    return '$count件の日記にタグを設定';
  }

  @override
  String get diaryTagBatchDone => '完了';

  @override
  String diaryTagBatchUpdated(int count) {
    return '$count件の日記のタグを更新しました';
  }

  @override
  String get diaryTagBatchFailed => 'タグを更新できませんでした。もう一度お試しください。';

  @override
  String get dataMgmtExportDiaries => '日記をエクスポート';

  @override
  String get dataMgmtExportDiariesSubtitle => 'PDF・Word・Markdown などで書き出し';

  @override
  String get diaryExportSheetTitle => '日記をエクスポート';

  @override
  String diaryExportSheetCount(int count) {
    return '全$count件';
  }

  @override
  String get diaryExportFormatSection => '形式';

  @override
  String get diaryExportOptionsSection => 'オプション';

  @override
  String get diaryExportFormatPdf => 'PDF';

  @override
  String get diaryExportFormatPdfDescription => 'レイアウトが固定され、閲覧や印刷に最適';

  @override
  String get diaryExportFormatEpub => 'EPUB 電子書籍';

  @override
  String get diaryExportFormatEpubDescription =>
      '画面に合わせて文字が流れ、読書アプリで読めます。画像と目次付き';

  @override
  String get diaryExportFormatWord => 'Word 文書';

  @override
  String get diaryExportFormatWordDescription => '.docx 形式。あとから編集やレイアウト調整ができます';

  @override
  String get diaryExportFormatMarkdown => 'Markdown';

  @override
  String get diaryExportFormatMarkdownDescription =>
      'front matter 付き。Obsidian などのノートアプリに取り込めるほか、Jotsy にも再インポートできます';

  @override
  String get diaryExportFormatHtml => 'Web ページ';

  @override
  String get diaryExportFormatHtmlDescription =>
      'ブラウザでそのまま開けます。画像付きの日記が複数ある場合は、ページと画像フォルダーにまとめます';

  @override
  String get diaryExportFormatText => 'プレーンテキスト';

  @override
  String get diaryExportFormatTextDescription => '.txt 形式。どの端末でも開けます';

  @override
  String get diaryExportFormatCsv => '表計算（CSV）';

  @override
  String get diaryExportFormatCsvDescription =>
      '日記ごとに1行。気分や天気なども含まれ、Excel で集計できます';

  @override
  String get diaryExportFormatDiaryFile => 'Jotsy 日記ファイル';

  @override
  String get diaryExportFormatDiaryFileDescription =>
      '日記とメディアをそのまま保存。パスワードを設定でき、Jotsy に戻しても情報が失われません';

  @override
  String get diaryExportIncludeImages => '画像を含める';

  @override
  String get diaryExportIncludeMedia => '画像・録音・動画・添付ファイルを含める';

  @override
  String get diaryExportIncludeMeta => '気分・天気・場所・タグを含める';

  @override
  String get diaryExportOrderOldest => '古い順';

  @override
  String get diaryExportOrderNewest => '新しい順';

  @override
  String get diaryExportSave => 'ファイルに保存';

  @override
  String get diaryExportInProgress => 'エクスポート中';

  @override
  String diaryExportSaved(int count) {
    return '$count件の日記をエクスポートしました';
  }

  @override
  String diaryExportSkippedCapsules(int count) {
    return '未開封のタイムカプセル$count件はエクスポートされませんでした';
  }

  @override
  String get diaryExportOnlyCapsules =>
      '選択した日記はすべて未開封のタイムカプセルのため、エクスポートできるものがありません';

  @override
  String get diaryExportNothing => '条件に一致する日記がありません';

  @override
  String get diaryExportPageTitle => '日記をエクスポート';

  @override
  String get diaryExportRangeSection => '期間';

  @override
  String get diaryExportRangeAll => 'すべての日記';

  @override
  String get diaryExportRangeThisYear => '今年';

  @override
  String get diaryExportRangeLast30Days => '過去30日間';

  @override
  String get diaryExportRangeCustom => '期間を指定';

  @override
  String diaryExportRangeCustomValue(String start, String end) {
    return '$start～$end（タップして変更）';
  }

  @override
  String get diaryExportTagsSection => 'タグ';

  @override
  String get diaryExportTagsHint =>
      '未選択の場合はすべてのタグが対象です。複数選択すると、いずれかのタグが付いた日記が対象になります';

  @override
  String get diaryExportIncludeArchived => 'アーカイブ済みの日記を含める';

  @override
  String diaryExportMatchCount(int count) {
    return '$count件の日記をエクスポートします';
  }

  @override
  String get diaryExportCapsuleNote => '未開封のタイムカプセルはエクスポートされません';

  @override
  String get diaryExportNext => '形式を選んでエクスポート';

  @override
  String get diaryExportLabelUntitled => '無題';

  @override
  String get diaryExportLabelMood => '気分';

  @override
  String get diaryExportLabelEnergy => 'エネルギー';

  @override
  String get diaryExportLabelWeather => '天気';

  @override
  String get diaryExportLabelLocation => '場所';

  @override
  String get diaryExportLabelTags => 'タグ';

  @override
  String get diaryExportLabelDate => '日付';

  @override
  String get diaryExportLabelTime => '時刻';

  @override
  String get diaryExportLabelTitle => 'タイトル';

  @override
  String get diaryExportLabelContent => '本文';

  @override
  String get diaryExportLabelWordCount => '文字数';

  @override
  String get diaryExportLabelUpdated => '最終編集';

  @override
  String get diaryExportLabelImage => '画像';

  @override
  String get diaryExportLabelAudio => '録音';

  @override
  String get diaryExportLabelVideo => '動画';

  @override
  String get diaryExportLabelAttachment => '添付ファイル';

  @override
  String get diaryExportLabelExportedBy => 'Jotsy からエクスポート';

  @override
  String diaryExportTooLarge(int size) {
    return '画像が多すぎるため（約$size MB）、PDF を一度に作成できません。期間を狭めるか、「画像を含める」をオフにしてからもう一度お試しください';
  }

  @override
  String diaryDayPhotosTitle(int count) {
    return 'この日に撮った$count枚の写真';
  }

  @override
  String get diaryDayPhotosAccessTitle => 'この日に撮った写真';

  @override
  String get diaryDayPhotosAccessBody =>
      '写真へのアクセスを許可すると、この日に撮った写真や動画がここに表示され、日記に追加できます。';

  @override
  String get diaryDayPhotosDeniedBody => '写真へのアクセスがオフになっています。システム設定でオンにできます。';

  @override
  String get diaryDayPhotosAllowAccess => 'アクセスを許可';

  @override
  String get diaryDayPhotosOpenSettings => '設定を開く';

  @override
  String get diaryDayPhotosShowAll => 'すべて';

  @override
  String get diaryDayPhotosDismiss => 'この日記では表示しない';

  @override
  String diaryDayPhotosSelected(int count) {
    return '$count枚を選択中';
  }

  @override
  String get diaryDayPhotosClear => '選択を解除';

  @override
  String get diaryDayPhotosInsert => '挿入';

  @override
  String diaryDayPhotosInsertCount(int count) {
    return '$count枚を挿入';
  }

  @override
  String get diaryDayPhotosLimited => 'アクセスを許可した写真と動画のみを表示しています';

  @override
  String get diaryDayPhotosManageLimited => 'さらに選択';

  @override
  String diaryDayPhotosPhotoLabel(String time) {
    return '$timeに撮った写真';
  }

  @override
  String diaryDayPhotosInsertedLabel(String time) {
    return '$timeに撮った写真、挿入済み';
  }

  @override
  String diaryDayPhotosSheetTitle(String date) {
    return '$dateに撮った写真';
  }

  @override
  String diaryDayPhotosMissing(int count) {
    return '$count件を読み込めなかったため、スキップしました';
  }

  @override
  String get settingsDayPhotoSuggestions => 'その日の写真を自動で表示';

  @override
  String get settingsDayPhotoSuggestionsSubtitle => '過去の日の日記を書くとき写真を表示';

  @override
  String get settingsToolbarAlwaysVisible => 'ツールバーを常に表示';

  @override
  String get settingsToolbarAlwaysVisibleSubtitle => 'キーボードを閉じても表示を維持';

  @override
  String get settingsOpenDiaryInEditor => '日記をエディターで開く';

  @override
  String get diaryReadingAiMenu => 'AI';

  @override
  String get diaryReadingEditInfo => '情報を編集';

  @override
  String get diaryEditorSourceMode => 'Markdown ソース';

  @override
  String get diaryEditorRichTextMode => 'リッチテキスト表示';

  @override
  String get diaryReadingReloaded => 'この日記は別の画面で変更されたため、最新の内容を表示しています。';

  @override
  String get diaryDayPhotosSetCover => '表紙に設定';

  @override
  String get diaryDayPhotosClearCover => '表紙を解除';

  @override
  String get diaryDayPhotosCoverBadge => '表紙';

  @override
  String diaryDayPhotosCoverLabel(String label) {
    return '$label、表紙';
  }

  @override
  String get diaryDayPhotosCoverSet => '表紙に設定しました。投稿画面で確認・変更できます。';

  @override
  String get diaryDayPhotosCoverSetEdit => '表紙に設定しました';

  @override
  String get diaryDayPhotosMenu => 'この日の写真';

  @override
  String get diaryDayPhotosEmpty => 'この日に撮った写真や動画はありません';

  @override
  String diaryDayPhotosTitleVideos(int count) {
    return 'この日に撮った$count本の動画';
  }

  @override
  String diaryDayPhotosTitleMixed(int photos, int videos) {
    return 'この日に撮った写真$photos枚と動画$videos本';
  }

  @override
  String diaryDayPhotosSheetTitleMedia(String date) {
    return '$dateに撮った写真と動画';
  }

  @override
  String diaryDayPhotosSelectedItems(int count) {
    return '$count件を選択中';
  }

  @override
  String diaryDayPhotosInsertCountItems(int count) {
    return '$count件を挿入';
  }

  @override
  String diaryDayPhotosVideoLabel(String time, String duration) {
    return '$timeに撮った動画、長さ$duration';
  }

  @override
  String diaryDayPhotosVideoInsertedLabel(String time, String duration) {
    return '$timeに撮った動画、長さ$duration、挿入済み';
  }

  @override
  String get diaryDayPhotosVideoAccess => 'この日の動画はまだ読み込めません';

  @override
  String get diaryDayPhotosSelect => '選択';

  @override
  String get diaryDayPhotosDeselect => '選択を解除';

  @override
  String get diaryDayPhotosInserted => '挿入済み';

  @override
  String get diaryDayPhotosPreview => 'プレビュー';

  @override
  String get diaryDayPhotosPreviewFailed => 'この写真は表示できません';

  @override
  String get diaryLongImageBadge => '長い画像';

  @override
  String get diaryImageMenuTitle => '画像';

  @override
  String get diaryImageMenuView => '表示';

  @override
  String get diaryImageMenuResize => 'サイズを変更';

  @override
  String get diaryImageMenuThumbnail => 'サムネイルで表示';

  @override
  String get diaryImageMenuFullSize => '通常の大きさで表示';

  @override
  String get diaryImageMenuLongFull => '全体を表示';

  @override
  String get diaryImageMenuLongFold => '折りたたむ';

  @override
  String get diaryImageMenuCopy => 'コピー';

  @override
  String get diaryImageMenuSetCover => '表紙に設定';

  @override
  String get diaryImageMenuClearCover => '表紙を解除';

  @override
  String get diaryImageMenuCoverCleared => '表紙を解除しました';

  @override
  String get diaryPreviewStyleLongImage => '長い画像の表示';

  @override
  String get diaryPreviewStyleLongImageSubtitle => '縦横比3倍以上の画像（折りたたみ時はタップで全表示）';

  @override
  String get diaryPreviewStyleLongImageFold => '折りたたむ';

  @override
  String get diaryPreviewStyleLongImageFull => '全体を表示';

  @override
  String get diaryDraftsTitle => '下書き';

  @override
  String get diaryDraftsEmpty => '下書きはまだありません。投稿せずに閉じた新しい日記は、ここに自動で保存されます';

  @override
  String diaryDraftEditedAt(String time, String words) {
    return '$timeに編集 · $words文字';
  }

  @override
  String get diaryDraftDeleted => '下書きを削除しました';

  @override
  String diaryDraftsDeleted(int count) {
    return '$count件の下書きを削除しました';
  }

  @override
  String get diaryDraftsDeleteTitle => '下書きを削除';

  @override
  String diaryDraftsDeleteMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '選択した$count件の下書きを削除しますか？',
      one: '選択した下書きを削除しますか？',
    );
    return '$_temp0';
  }

  @override
  String get diaryDraftsDeleteFailed => '下書きを削除できませんでした。もう一度お試しください';

  @override
  String get diaryDraftsRestoreFailed => '元に戻せませんでした。もう一度お試しください';

  @override
  String get diaryDraftsSelect => '選択';

  @override
  String get diaryDraftContinue => '続きを書く';

  @override
  String get diaryDraftPickerTitle => '下書きの続きを書く';

  @override
  String diaryDraftPickerViewAll(int count) {
    return 'すべての下書きを表示（$count）';
  }

  @override
  String get diaryDraftPickerNewBlank => '白紙から新規作成';

  @override
  String get diarySearchPreviewHint => 'Jotsy 内を検索';

  @override
  String backupOverwriteAllTemplates(int count) {
    return '$count個の日記テンプレート';
  }

  @override
  String backupImportTemplateMergeResult(int added) {
    return '日記テンプレート：$added個を追加';
  }

  @override
  String backupOverwriteAllNotebooks(int count) {
    return '$count冊の日記帳';
  }

  @override
  String backupImportNotebookMergeResult(int added) {
    return '日記帳：$added冊を追加';
  }

  @override
  String backupImportModeOverwriteNotebooksExtra(int count) {
    return 'この端末にすでにある$count冊の日記帳の名前、表紙、章などの設定も置き換えます';
  }

  @override
  String get diaryTemplateDailyName => '毎日の記録';

  @override
  String get diaryTemplateDailyDesc => '今日の出来事と、いまの気持ちを書き留めて';

  @override
  String diaryTemplateDailyTitle(String date, String weekday) {
    return '$date（$weekday）';
  }

  @override
  String get diaryTemplateMorningName => '朝の日記';

  @override
  String get diaryTemplateMorningDesc => '朝いちばんに1ページ、今日という日にやさしい道しるべを';

  @override
  String diaryTemplateMorningTitle(String date) {
    return '朝 · $date';
  }

  @override
  String get diaryTemplateEveningName => '夜の振り返り';

  @override
  String get diaryTemplateEveningDesc => '今日一日をふり返り、明日の準備を整える';

  @override
  String diaryTemplateEveningTitle(String date) {
    return '振り返り · $date';
  }

  @override
  String get diaryTemplateGratitudeName => '感謝日記';

  @override
  String get diaryTemplateGratitudeDesc => 'ありがたいと思えた小さなことを3つ';

  @override
  String diaryTemplateGratitudeTitle(String date) {
    return '感謝 · $date';
  }

  @override
  String get diaryTemplateQuestionName => '今日の質問';

  @override
  String get diaryTemplateQuestionDesc => '1日1つの問いで、まだ知らない自分に出会う';

  @override
  String diaryTemplateQuestionTitle(String date) {
    return '今日の質問 · $date';
  }

  @override
  String get diaryTemplateWeeklyName => '週の振り返り';

  @override
  String get diaryTemplateWeeklyDesc => '1週間のハイライトをまとめて、身軽に次の週へ';

  @override
  String diaryTemplateWeeklyTitle(String date) {
    return '週の振り返り · $date';
  }

  @override
  String get diaryTemplateEmotionName => '気持ちの整理';

  @override
  String get diaryTemplateEmotionDesc => '気持ちを書き出して、それがどこから来るのかを見つめる';

  @override
  String diaryTemplateEmotionTitle(String date) {
    return '気持ちの整理 · $date';
  }

  @override
  String get diaryTemplateReadingName => '読書ノート';

  @override
  String get diaryTemplateReadingDesc => '心に残った一節と感想を、読んだ証として';

  @override
  String diaryTemplateReadingTitle(String date) {
    return '読書ノート · $date';
  }

  @override
  String get diaryTemplateDailyHappened => '今日の出来事：';

  @override
  String get diaryTemplateDailyMoment => '輝いた瞬間：';

  @override
  String get diaryTemplateDailyMood => 'いまの気持ち：';

  @override
  String get diaryTemplateDailyWords => '今日に贈るひとこと：';

  @override
  String diaryTemplateMorningWake(String time, String term) {
    return '$timeに起床';
  }

  @override
  String get diaryTemplateMorningTop3 => '今日いちばん大切な3つのこと：';

  @override
  String get diaryTemplateMorningLookForward => '今日のささやかな楽しみ：';

  @override
  String get diaryTemplateMorningWords => '今日へのひとこと：';

  @override
  String get diaryTemplateEveningDone => '今日やり終えたこと：';

  @override
  String get diaryTemplateEveningWentWell => 'うまくいったこと：';

  @override
  String get diaryTemplateEveningBetter => 'もっと良くできること：';

  @override
  String get diaryTemplateEveningTomorrow => '明日の予定：';

  @override
  String get diaryTemplateEveningNight => '眠る前に自分へひとこと：';

  @override
  String get diaryTemplateGratitudeThree => '今日感謝したい3つのこと：';

  @override
  String get diaryTemplateGratitudeThanks => '「ありがとう」を伝えたい人：';

  @override
  String get diaryTemplateGratitudeSelf => '今日の自分にも、ありがとう：';

  @override
  String get diaryTemplateQuestionPrompt => '今日の質問：';

  @override
  String get diaryTemplateQuestionAnswer => '私の答え：';

  @override
  String diaryTemplateWeeklyProgress(String week, String progress) {
    return '第$week週 · 今年もすでに$progressが過ぎました';
  }

  @override
  String get diaryTemplateWeeklyHighlights => '今週のハイライト：';

  @override
  String get diaryTemplateWeeklyWins => 'できたことと学んだこと：';

  @override
  String get diaryTemplateWeeklyOpen => 'まだ終わっていないこと：';

  @override
  String get diaryTemplateWeeklyNext => '来週やりたいこと：';

  @override
  String get diaryTemplateWeeklyNote => '来週の自分へ：';

  @override
  String get diaryTemplateEmotionHappened => '何があったか：';

  @override
  String get diaryTemplateEmotionFelt => '感じた気持ち：';

  @override
  String get diaryTemplateEmotionSource => 'その気持ちはどこから来ているか：';

  @override
  String get diaryTemplateEmotionNeed => '本当に必要としているもの：';

  @override
  String get diaryTemplateEmotionStep => 'ここからできる小さな一歩：';

  @override
  String get diaryTemplateReadingBook => '書名：';

  @override
  String get diaryTemplateReadingAuthor => '著者：';

  @override
  String get diaryTemplateReadingProgress => '読んだところ：';

  @override
  String get diaryTemplateReadingQuotes => '抜き書き：';

  @override
  String get diaryTemplateReadingThoughts => '私の感想：';

  @override
  String get diaryTemplateTagGratitude => '感謝';

  @override
  String get diaryTemplateTagReading => '読書';

  @override
  String get diaryTemplateQuestion01 => '今日、思わずほほえんだ小さな出来事は？';

  @override
  String get diaryTemplateQuestion02 => '今日をやり直せるとしたら、何を変えたい？';

  @override
  String get diaryTemplateQuestion03 => '最後に自分を誇らしく思えたのはいつ？';

  @override
  String get diaryTemplateQuestion04 => 'いま、いちばん言葉をかけたい相手は誰？';

  @override
  String get diaryTemplateQuestion05 => '今日新しく知ったことを1つ挙げるなら？';

  @override
  String get diaryTemplateQuestion06 => '最近、ずっと心に引っかかっていることは？';

  @override
  String get diaryTemplateQuestion07 => 'あなたにとって理想の週末はどんなもの？';

  @override
  String get diaryTemplateQuestion08 => '今日、誰かにわかってもらえたと感じた瞬間はあった？';

  @override
  String get diaryTemplateQuestion09 =>
      '最近読んでいるもの、観ているもの、聴いているものは？それはあなたに何をくれている？';

  @override
  String get diaryTemplateQuestion10 => 'いまいちばん必要なのは、休息、誰かと過ごす時間、それとも挑戦？';

  @override
  String get diaryTemplateQuestion11 => '1年前の今日、何を心配していた？いまはどう？';

  @override
  String get diaryTemplateQuestion12 => '今日、自分のために何をした？';

  @override
  String get diaryTemplateQuestion13 => '最近、声を出して笑ったのはどんなとき？';

  @override
  String get diaryTemplateQuestion14 => '始めたい習慣、手放したい習慣は？';

  @override
  String get diaryTemplateQuestion15 => '今日の自分を3つの言葉で表すと？';

  @override
  String get diaryTemplateQuestion16 => '今日いちばん大変だったことは？どう乗り越えた？';

  @override
  String get diaryTemplateQuestion17 => '最近、感謝している人は誰？それはなぜ？';

  @override
  String get diaryTemplateQuestion18 => '明日1つのことしかできないとしたら、何をする？';

  @override
  String get diaryTemplateQuestion19 => '最近、何かへの見方が変わったきっかけはあった？';

  @override
  String get diaryTemplateQuestion20 => '今日の天気から、何を思い出す？';

  @override
  String get diaryTemplateQuestion21 => '最後にコンフォートゾーンから一歩踏み出したのはいつ？';

  @override
  String get diaryTemplateQuestion22 => '10年後の自分は、今日の悩みをどう振り返るだろう？';

  @override
  String get diaryTemplateQuestion23 => '今日、誰かの言葉で心に残ったものはある？';

  @override
  String get diaryTemplateQuestion24 => '最近、いちばん心が落ち着いた場所はどこ？';

  @override
  String get diaryTemplateQuestion25 => '子どものころの自分に、何と声をかけたい？';

  @override
  String get diaryTemplateQuestion26 => '昨日より、少しだけ自分のことがわかった？';

  @override
  String get diaryTemplateQuestion27 => '最近、お祝いしたくなるような小さな進歩は？';

  @override
  String get diaryTemplateQuestion28 => 'ずっと試してみたいのに、まだ始めていないことは？何がブレーキになっている？';

  @override
  String get diaryTemplateQuestion29 => '今日、自分の気持ちをどうやっていたわった？';

  @override
  String get diaryTemplateQuestion30 => '今日を1〜10で採点するなら何点？その理由は？';

  @override
  String get diaryTemplateVarDateToken => '日付';

  @override
  String get diaryTemplateVarDateLabel => '日付';

  @override
  String get diaryTemplateVarWeekdayToken => '曜日';

  @override
  String get diaryTemplateVarWeekdayLabel => '曜日';

  @override
  String get diaryTemplateVarTimeToken => '時刻';

  @override
  String get diaryTemplateVarTimeLabel => '時刻';

  @override
  String get diaryTemplateVarTime12hLabel => '時刻（12時間制）';

  @override
  String get diaryTemplateVarTime12hFormat => 'ah:mm';

  @override
  String get diaryTemplateVarYearToken => '年';

  @override
  String get diaryTemplateVarYearLabel => '年';

  @override
  String get diaryTemplateVarMonthToken => '月';

  @override
  String get diaryTemplateVarMonthLabel => '月';

  @override
  String get diaryTemplateVarDayToken => '日';

  @override
  String get diaryTemplateVarDayLabel => '日';

  @override
  String get diaryTemplateVarWeekToken => '週番号';

  @override
  String get diaryTemplateVarWeekLabel => '週番号';

  @override
  String get diaryTemplateVarDayOfYearToken => '通算日';

  @override
  String get diaryTemplateVarDayOfYearLabel => '年間の通算日';

  @override
  String get diaryTemplateVarYearProgressToken => '年間進捗';

  @override
  String get diaryTemplateVarYearProgressLabel => '今年の経過率';

  @override
  String get diaryTemplateVarLunarToken => '旧暦';

  @override
  String get diaryTemplateVarLunarLabel => '旧暦';

  @override
  String get diaryTemplateVarSolarTermToken => '節気';

  @override
  String get diaryTemplateVarSolarTermLabel => '二十四節気';

  @override
  String get diaryTemplateVarQuestionToken => '今日の質問';

  @override
  String get diaryTemplateVarQuestionLabel => '今日の質問';

  @override
  String get diaryTemplateCategoryDaily => '日常';

  @override
  String get diaryTemplateCategoryReview => '振り返り';

  @override
  String get diaryTemplateCategoryMood => '気持ち';

  @override
  String get diaryTemplateCategoryLife => '暮らし';

  @override
  String get diaryTemplateCategoryWork => '仕事';

  @override
  String get diaryTemplateCategoryOther => 'その他';

  @override
  String get diaryTemplateStripTitle => 'テンプレートから始める';

  @override
  String get diaryTemplateStripAll => 'すべて';

  @override
  String get diaryTemplateStripDismiss => 'テンプレートの提案を隠す';

  @override
  String get diaryTemplateRecommended => 'おすすめ';

  @override
  String get diaryTemplateUntitled => '無題のテンプレート';

  @override
  String diaryTemplateApplied(String name) {
    return '「$name」を適用しました';
  }

  @override
  String diaryTemplateAutoApplied(String name) {
    return '「$name」を自動で適用しました';
  }

  @override
  String get diaryTemplatePickerTitle => 'テンプレートを選択';

  @override
  String get diaryTemplateFilterAll => 'すべて';

  @override
  String get diaryTemplateFilterRecommended => 'おすすめ';

  @override
  String get diaryTemplateFilterMine => 'マイテンプレート';

  @override
  String get diaryTemplatePickerEmpty => 'ここにはまだテンプレートがありません';

  @override
  String get diaryTemplatePickerSearchHint => 'テンプレートを検索';

  @override
  String diaryTemplatePickerSearchEmpty(String query) {
    return '「$query」に一致するテンプレートはありません';
  }

  @override
  String get diaryTemplatePickerUse => 'このテンプレートを使う';

  @override
  String get diaryTemplatePickerShuffle => '別の質問にする';

  @override
  String get diaryTemplatePickerPreviewHint => '日付と質問は、この日記に合わせて入力済みです。';

  @override
  String diaryTemplatePresetCapsule(String when) {
    return 'タイムカプセル：$when';
  }

  @override
  String diaryTemplatePresetEnergy(int level) {
    return 'エネルギー$level/5';
  }

  @override
  String get diaryTemplateEditedBadge => '編集済み';

  @override
  String get diaryDraftPickerFromTemplate => 'テンプレートから新規作成';

  @override
  String get diaryTemplatesTitle => '日記テンプレート';

  @override
  String diaryTemplatesSettingsSubtitle(int builtIn, int mine) {
    return '標準$builtIn個 · マイテンプレート$mine個';
  }

  @override
  String get diaryTemplatesNewEntryGroup => '日記の新規作成時';

  @override
  String get diaryTemplatesStripSwitch => '新規作成時にテンプレートを提案';

  @override
  String get diaryTemplatesAutoApply => '自動適用';

  @override
  String get diaryTemplatesAutoApplyNone => 'オフ';

  @override
  String get diaryTemplatesAutoApplyHint =>
      'どの時間帯にも当てはまらないときや、別の日の日記を書くときは、空白の新しい日記にまずこのテンプレートを適用します。毎回元に戻せます。';

  @override
  String diaryTemplatesAutoApplyRulesSummary(int count) {
    return '$count個の時間帯';
  }

  @override
  String diaryTemplatesAutoApplyRulesAndDefault(int count, String name) {
    return '$count個の時間帯 · それ以外は「$name」';
  }

  @override
  String get diaryTemplatesAutoApplyIntro =>
      '新規の空白日記に自動適用（取消可）。時間帯は今日の日記のみ有効です。';

  @override
  String get diaryTemplatesAutoApplyRulesGroup => '時間帯別';

  @override
  String get diaryTemplatesAutoApplyOtherGroup => 'その他の時間';

  @override
  String get diaryTemplatesAutoApplyDefault => 'デフォルトのテンプレート';

  @override
  String get diaryTemplatesAutoApplyAddRule => '時間帯を追加';

  @override
  String diaryTemplatesAutoApplyRuleLimit(int max) {
    return '時間帯は$max個まで設定できます';
  }

  @override
  String get diaryTemplatesAutoApplyOverlapHint =>
      '重複時は曜日指定が優先、次に短い時間帯が優先されます。';

  @override
  String diaryTemplatesAutoApplyRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String diaryTemplatesAutoApplyRangeOvernight(String start, String end) {
    return '$start – 翌日$end';
  }

  @override
  String diaryTemplatesAutoApplyRuleSubtitle(String days, String name) {
    return '$days · $name';
  }

  @override
  String get diaryTemplatesAutoApplyEveryDay => '毎日';

  @override
  String get diaryTemplatesAutoApplyWorkdays => '平日';

  @override
  String get diaryTemplatesAutoApplyWeekend => '週末';

  @override
  String get diaryTemplatesAutoApplyDaySeparator => '、';

  @override
  String get diaryTemplatesAutoApplyMissing => 'テンプレートが見つかりません';

  @override
  String get diaryTemplatesAutoApplyEditRule => '時間帯を編集';

  @override
  String get diaryTemplatesAutoApplyStart => '開始';

  @override
  String get diaryTemplatesAutoApplyEnd => '終了';

  @override
  String diaryTemplatesAutoApplyOvernightHint(String end) {
    return '日付をまたぎ、翌日の$endに終了します';
  }

  @override
  String get diaryTemplatesAutoApplySameTime => '開始と終了を同じ時刻にすることはできません';

  @override
  String get diaryTemplatesAutoApplyDays => '曜日';

  @override
  String get diaryTemplatesAutoApplyDaysHint => '何も選択しない場合は毎日';

  @override
  String get diaryTemplatesAutoApplyTemplate => 'テンプレート';

  @override
  String get diaryTemplatesAutoApplyRuleDeleted => '時間帯を削除しました';

  @override
  String get diaryTemplatesMineGroup => 'マイテンプレート';

  @override
  String get diaryTemplatesBuiltInGroup => '標準テンプレート';

  @override
  String get diaryTemplatesMineEmpty =>
      '自分のテンプレートはまだありません。右上の「+」で作成できます。標準テンプレートを直接編集することもできます。';

  @override
  String get diaryTemplatesNew => '新規テンプレート';

  @override
  String get diaryTemplatesImport => 'テンプレートコードをインポート';

  @override
  String get diaryTemplatesMoreActions => 'その他の操作';

  @override
  String get diaryTemplatesDuplicate => '複製';

  @override
  String get diaryTemplatesCopyCode => 'テンプレートコードをコピー';

  @override
  String get diaryTemplatesResetBuiltIn => '初期状態に戻す';

  @override
  String get diaryTemplatesRestoreDeleted => '削除した標準テンプレートを復元';

  @override
  String diaryTemplatesRestoreDeletedCount(int count) {
    return '$count個';
  }

  @override
  String get diaryTemplatesRestoreSheetTitle => '削除した標準テンプレート';

  @override
  String get diaryTemplatesRestoreSheetHint =>
      '復元したテンプレートは標準テンプレートの一覧に戻ります。削除前に加えた編集もそのまま戻ります。';

  @override
  String get diaryTemplatesRestore => '復元';

  @override
  String get diaryTemplatesRestoreAll => 'すべて復元';

  @override
  String diaryTemplatesCopyName(String name) {
    return '$nameのコピー';
  }

  @override
  String diaryTemplatesDeleted(String name) {
    return '「$name」を削除しました';
  }

  @override
  String diaryTemplatesResetDone(String name) {
    return '「$name」を初期状態に戻しました';
  }

  @override
  String diaryTemplatesRestoredDone(String name) {
    return '「$name」を復元しました';
  }

  @override
  String diaryTemplatesRestoredAllDone(int count) {
    return '$count個の標準テンプレートを復元しました';
  }

  @override
  String get diaryTemplatesCodeCopied => 'テンプレートコードをコピーしました';

  @override
  String get diaryTemplatesCodeTooLong => 'このテンプレートは長すぎるため、テンプレートコードを作成できません';

  @override
  String get diaryTemplatesImportEmpty => 'クリップボードにテンプレートコードがありません';

  @override
  String get diaryTemplatesImportInvalid => '有効なテンプレートコードではありません';

  @override
  String diaryTemplatesImported(String name) {
    return '「$name」をインポートしました';
  }

  @override
  String diaryTemplatesImportedNewer(String name) {
    return '「$name」をインポートしました。新しいバージョンで作成されたため、一部の設定が反映されない場合があります。';
  }

  @override
  String get diaryTemplatesSaveFailed => 'テンプレートを保存できませんでした。もう一度お試しください';

  @override
  String get diaryTemplateEditorNewTitle => '新規テンプレート';

  @override
  String get diaryTemplateEditorEditTitle => 'テンプレートを編集';

  @override
  String get diaryTemplateEditorTabContent => '内容';

  @override
  String get diaryTemplateEditorTabSettings => '設定';

  @override
  String get diaryTemplateEditorTitleHint => 'タイトル（変数を使用可）';

  @override
  String get diaryTemplateEditorBodyHint => '本文を入力。見出し、リスト、チェックリストもそのまま保存されます。';

  @override
  String get diaryTemplateEditorAllVariables => 'すべての変数';

  @override
  String get diaryTemplateEditorVariablesTitle => '変数を挿入';

  @override
  String get diaryTemplateEditorVariablesHint =>
      '変数は、テンプレートを適用するときに日記の日付に合わせて置き換えられます。旧暦と二十四節気は中国語で表示されます。';

  @override
  String diaryTemplateEditorTimeFormatHint(String example) {
    return '時刻はコロンの後に書式を指定できます（例：$example）。H は時（h は12時間制）、mm は分、ss は秒、a は午前／午後を表します。それ以外の文字はシングルクォートで囲んでください。読み取れない書式は、書いたとおりに残ります。';
  }

  @override
  String diaryTemplateEditorVariableExample(String example) {
    return '今日：$example';
  }

  @override
  String get diaryTemplateEditorName => '名前';

  @override
  String get diaryTemplateEditorNameRequired => 'テンプレートの名前を入力してください';

  @override
  String get diaryTemplateEditorDescription => 'ひとこと説明';

  @override
  String get diaryTemplateEditorLook => '外観';

  @override
  String get diaryTemplateEditorCategory => 'カテゴリ';

  @override
  String get diaryTemplateEditorIcon => 'アイコン';

  @override
  String get diaryTemplateEditorAccent => '色';

  @override
  String get diaryTemplateEditorAccentTheme => 'テーマカラー';

  @override
  String get diaryTemplateEditorPresets => '適用時にあわせて設定';

  @override
  String get diaryTemplateEditorTags => 'タグ';

  @override
  String get diaryTemplateEditorAddTag => 'タグを追加';

  @override
  String get diaryTemplateEditorNewTag => '新しいタグ';

  @override
  String get diaryTemplateEditorTagsHint =>
      'タグは名前で照合されます。この端末にないタグは、テンプレートの適用時に作成されます。';

  @override
  String get diaryTemplateEditorMood => '気分';

  @override
  String get diaryTemplateEditorNone => '設定しない';

  @override
  String get diaryTemplateEditorEnergy => 'エネルギー';

  @override
  String get diaryTemplateEditorCapsule => 'タイムカプセル';

  @override
  String get diaryTemplateEditorCapsuleHint =>
      'テンプレートを適用した日から数えます。投稿前に変更することもできます。';

  @override
  String get diaryTemplateEditorRecommend => 'おすすめするタイミング';

  @override
  String get diaryTemplateEditorRecommendHint =>
      '選択したすべてのグループの条件に合うと、このテンプレートが提案の先頭に表示されます。同じグループ内では、いずれか1つに合えば条件を満たします。';

  @override
  String get diaryTemplateEditorSlots => '時間帯';

  @override
  String get diaryTemplateEditorWeekdays => '曜日';

  @override
  String get diaryTemplateEditorMonth => '月内の時期';

  @override
  String get diaryTemplateSlotMorning => '朝';

  @override
  String get diaryTemplateSlotAfternoon => '昼';

  @override
  String get diaryTemplateSlotEvening => '夕方';

  @override
  String get diaryTemplateSlotNight => '深夜';

  @override
  String get diaryTemplateMonthStart => '月初の3日間';

  @override
  String get diaryTemplateMonthEnd => '月末の3日間';

  @override
  String get diaryTemplateSaveAs => 'テンプレートとして保存';

  @override
  String get diaryTemplateSaveAsMediaDropped => '画像や録音などのメディアはテンプレートに保存されません';

  @override
  String get diaryEditorMoreActions => 'その他';

  @override
  String get diaryTemplateChoose => 'テンプレートを選択';

  @override
  String get diaryTemplateNeedsBlankEntry => 'テンプレートは空白の日記にのみ適用できます';

  @override
  String get notebookTitle => '日記帳';

  @override
  String get notebookNew => '新しい日記帳';

  @override
  String get notebookEditTitle => '日記帳を編集';

  @override
  String get notebookManage => '管理';

  @override
  String get notebookSubSectionTitle => 'サブ日記帳';

  @override
  String get notebookSubCreateShort => '新規';

  @override
  String notebookSubMore(int count) {
    return 'ほか$count冊';
  }

  @override
  String get notebookSubMoreHint => 'すべて表示';

  @override
  String notebookSubMoreSemantics(int count) {
    return '残りのサブ日記帳$count冊を表示';
  }

  @override
  String get notebookSubLess => '折りたたむ';

  @override
  String get notebookSubLessSemantics => 'サブ日記帳を折りたたむ';

  @override
  String get notebookSubCreate => 'サブ日記帳を新規作成';

  @override
  String notebookNestGoUp(String name) {
    return '「$name」に戻る';
  }

  @override
  String get notebookNestPathSeparator => ' › ';

  @override
  String get notebookParentLabel => '親日記帳';

  @override
  String get notebookParentNone => 'なし（本棚に置く）';

  @override
  String get notebookParentFooter =>
      '親日記帳を開くと、この日記帳の日記も表示されます。スマート日記帳はほかの日記帳の中に置けますが、サブ日記帳を持つことはできません。';

  @override
  String get notebookParentPickerEmpty =>
      '移動できる日記帳がありません（スマート日記帳にはサブ日記帳を入れられません）';

  @override
  String notebookParentPrivacyHidden(String name) {
    return '親日記帳「$name」が「すべての日記」に表示されないため、この日記帳も非表示になります';
  }

  @override
  String notebookParentPrivacyLocked(String name) {
    return '親日記帳「$name」がロックされているため、この日記帳もロックされます';
  }

  @override
  String get notebookNestMove => '移動…';

  @override
  String get notebookNestMoveHint => '別の日記帳の中に入れるか、本棚に戻します';

  @override
  String notebookNestMoved(String name) {
    return '「$name」の中に移動しました';
  }

  @override
  String get notebookNestMovedToShelf => '本棚に戻しました';

  @override
  String notebookNestDeleteChildrenHint(int count) {
    return 'サブ日記帳$count冊は1つ上の階層に移動し、削除されません';
  }

  @override
  String get notebookAllDiaries => 'すべての日記';

  @override
  String get notebookUnfiled => '未分類';

  @override
  String get notebookSectionMine => 'マイ日記帳';

  @override
  String get notebookSectionSmart => 'スマート日記帳';

  @override
  String get notebookSectionClosed => '閉じた日記帳';

  @override
  String notebookEntryCount(int count) {
    return '$count件';
  }

  @override
  String get notebookSemanticsSeparator => '、';

  @override
  String get notebookEmptyHint => 'さまざまなテーマや時期の日記を、1冊の日記帳にまとめましょう';

  @override
  String get notebookMissing => 'この日記帳はもう存在しません';

  @override
  String get notebookNameLabel => '名前';

  @override
  String get notebookNameHint => '例：旅行';

  @override
  String get notebookDescriptionLabel => '説明';

  @override
  String get notebookDescriptionHint => 'この日記帳をひと言で紹介（任意）';

  @override
  String get notebookIconLabel => 'アイコン';

  @override
  String get notebookIconMore => 'その他のアイコン';

  @override
  String get notebookIconLess => '折りたたむ';

  @override
  String get notebookColorLabel => '色';

  @override
  String get notebookColorFollowTheme => 'テーマに合わせる';

  @override
  String get notebookCoverLabel => '表紙画像';

  @override
  String get notebookCoverPick => '画像を選択';

  @override
  String get notebookCoverRemove => '削除';

  @override
  String get notebookCoverSectionTitle => '表紙';

  @override
  String get notebookCoverLayoutTitle => 'レイアウト';

  @override
  String get notebookCoverLayoutClassic => 'クラシック';

  @override
  String get notebookCoverLayoutFullBleed => '全面';

  @override
  String get notebookCoverLayoutSpine => '背表紙';

  @override
  String get notebookCoverLayoutPlate => 'ラベル';

  @override
  String get notebookCoverLayoutMinimal => 'ミニマル';

  @override
  String get notebookCoverTextureTitle => 'テクスチャ';

  @override
  String get notebookCoverTextureNone => 'なし';

  @override
  String get notebookCoverTextureDots => 'ドット';

  @override
  String get notebookCoverTextureLines => '罫線';

  @override
  String get notebookCoverTextureGrid => '方眼';

  @override
  String get notebookCoverTextureDiagonal => '斜線';

  @override
  String get notebookCoverFromDiaries => '日記から選ぶ';

  @override
  String get notebookCoverAdjustCrop => '表示範囲を調整';

  @override
  String get notebookCoverCropDone => '完了';

  @override
  String get notebookCoverCropHint => 'ドラッグで移動、ピンチで拡大・縮小';

  @override
  String get notebookCoverCropHintDesktop => 'ドラッグで移動、スクロールで拡大・縮小';

  @override
  String get notebookCoverCropZoom => 'ズーム';

  @override
  String get notebookCoverCropLoadFailed => 'この画像を読み込めませんでした';

  @override
  String get notebookCoverPhotosTitle => '日記から表紙を選ぶ';

  @override
  String get notebookCoverPhotosSubtitle => 'この日記帳（サブ日記帳を含む）の日記で使われている画像（新しい順）';

  @override
  String get notebookCoverPhotosEmpty => 'この日記帳の日記にはまだ画像がありません';

  @override
  String notebookCoverPhotoItem(int index) {
    return '画像$index';
  }

  @override
  String get notebookTypeLabel => '種類';

  @override
  String get notebookTypeManual => '通常';

  @override
  String get notebookTypeSmart => 'スマート';

  @override
  String get notebookTypeManualHint => '追加する日記を自分で選びます';

  @override
  String get notebookTypeSmartHint => '条件に合う日記を自動で集めます';

  @override
  String get notebookPrivacyLabel => 'プライバシー';

  @override
  String get notebookPrivacyNormal => '通常';

  @override
  String get notebookPrivacyHidden => '「すべての日記」に表示しない';

  @override
  String get notebookPrivacyHiddenHint => 'この日記帳の中でのみ表示されますが、検索では見つかります';

  @override
  String get notebookPrivacyLocked => 'ロック';

  @override
  String get notebookPrivacyLockedHint =>
      '開くときに本人確認が必要になり、「すべての日記」にも検索にも表示されません';

  @override
  String get notebookSortLabel => 'デフォルトの並び順';

  @override
  String get notebookSortCreatedDesc => '投稿日（新しい順）';

  @override
  String get notebookSortCreatedAsc => '投稿日（古い順）';

  @override
  String get notebookSortCreatedAscHint => '1冊の本のように読めます';

  @override
  String get notebookSortUpdatedDesc => '最近編集した順';

  @override
  String get notebookSortBook => '目次順';

  @override
  String get notebookSortBookHint => '目次で手動で並べた順';

  @override
  String get notebookTemplateLabel => '新規日記のテンプレート';

  @override
  String get notebookTemplateNone => '使用しない';

  @override
  String get notebookSaveFailed => '保存できませんでした。もう一度お試しください。';

  @override
  String get notebookActionFailed => '問題が発生しました。もう一度お試しください。';

  @override
  String get notebookMoreActions => 'その他の操作';

  @override
  String notebookSubCount(int count) {
    return 'サブ日記帳$count冊';
  }

  @override
  String get notebookSubCollapse => 'サブ日記帳を折りたたむ';

  @override
  String get notebookSubExpand => 'サブ日記帳を展開';

  @override
  String get notebookCollapseAll => 'すべて折りたたむ';

  @override
  String get notebookExpandAll => 'すべて展開';

  @override
  String get notebookStatePinned => 'ピン留め';

  @override
  String get notebookStateSmart => 'スマート';

  @override
  String get notebookStateHidden => '非表示';

  @override
  String get notebookStateLocked => 'ロック中';

  @override
  String get notebookStateClosed => '閉じた日記帳';

  @override
  String get notebookActionPin => 'ピン留め';

  @override
  String get notebookActionUnpin => 'ピン留めを解除';

  @override
  String get notebookActionClose => '閉じる';

  @override
  String get notebookActionCloseHint => '本棚の「閉じた日記帳」に移り、日記の追加先に表示されなくなります';

  @override
  String get notebookActionReopen => '再び開く';

  @override
  String get notebookActionMerge => '別の日記帳に統合…';

  @override
  String get notebookActionConvert => '通常の日記帳に変換';

  @override
  String get notebookActionConvertHint => 'いま条件に合う日記を追加し、以降は自動で更新しません';

  @override
  String get notebookMergeSheetTitle => '統合先の日記帳を選択';

  @override
  String get notebookMergeEmpty => '統合先にできる通常の日記帳がほかにありません';

  @override
  String get notebookMergeConfirmTitle => '日記帳を統合';

  @override
  String notebookMergeConfirm(String source, int count, String target) {
    return '「$source」の日記$count件を「$target」に移動し、「$source」を削除しますか？';
  }

  @override
  String get notebookMergeAction => '統合';

  @override
  String notebookMerged(String target) {
    return '「$target」に統合しました';
  }

  @override
  String notebookDeleteTitle(String name) {
    return '「$name」を削除しますか？';
  }

  @override
  String get notebookDeleteKeepDiaries => '日記帳のみ削除';

  @override
  String notebookDeleteKeepDiariesHint(int count) {
    return '日記$count件は「すべての日記」に残ります';
  }

  @override
  String get notebookDeleteWithDiaries => '日記もゴミ箱に移動';

  @override
  String get notebookDeleteWithDiariesHint => 'ゴミ箱から復元できます';

  @override
  String get notebookDeleteSmartHint => '日記には影響しません';

  @override
  String notebookDeleted(String name) {
    return '「$name」を削除しました';
  }

  @override
  String notebookSwitcherSemantics(String name) {
    return '日記帳を切り替え（現在：$name）';
  }

  @override
  String get notebookScopeDeleted => '日記帳が削除されました';

  @override
  String notebookSearchIn(String name) {
    return '「$name」内を検索';
  }

  @override
  String notebookSearchRemoveScope(String name) {
    return '日記帳の条件を削除：$name';
  }

  @override
  String notebookMetaWords(String words) {
    return '$words文字';
  }

  @override
  String notebookMetaSpan(String start, String end) {
    return '$start – $end';
  }

  @override
  String notebookMetaSpanOngoing(String start) {
    return '$start – 現在';
  }

  @override
  String get notebookHeaderSmartBadge => 'スマート日記帳';

  @override
  String get notebookHeaderPrivateBadge => 'この日記帳でのみ表示';

  @override
  String get notebookEmptyTitle => 'この日記帳はまだ空です';

  @override
  String get notebookEmptyCreateHint => '下のボタンをタップして、最初の日記を書きましょう';

  @override
  String notebookUnlockReason(String name) {
    return '「$name」のロックを解除';
  }

  @override
  String get notebookLockUnsupportedTitle => 'ロックされた日記帳を開けません';

  @override
  String get notebookLockUnsupportedMessage =>
      'このデバイスには画面ロックが設定されていないため、本人確認ができず、ロックされた日記帳を開けません。システム設定で画面ロックを設定するか、設定 → アプリロックとパスコード でアプリのパスコードに切り替えると開けるようになります。';

  @override
  String get notebookLockUnsupportedAction => 'わかりました';

  @override
  String notebookLockedTitle(String name) {
    return '「$name」はロックされています';
  }

  @override
  String get notebookLockedSubtitle => 'アプリを離れたあとは、もう一度本人確認が必要です';

  @override
  String get notebookLockUnlock => 'ロックを解除';

  @override
  String get notebookLockBackToAll => 'すべての日記に戻る';

  @override
  String get notebookPrivateDiaryPlaceholder => 'プライベート日記帳の日記';

  @override
  String get notebookAnniversaryLinkPrivate => 'リンク先の日記はプライベート日記帳にあります';

  @override
  String get backupImportFolderModeTitle => '元のノートブック / フォルダ';

  @override
  String get backupImportFolderModeNotebooks => '日記帳';

  @override
  String get backupImportFolderModeTags => 'タグ';

  @override
  String get backupImportFolderModeBoth => '両方';

  @override
  String backupImportFolderModeNotebooksHint(int count) {
    return '取り込み元のノートブック / フォルダ$count個を日記帳として作成します。同じ名前のものは既存の日記帳に統合されます';
  }

  @override
  String get backupImportFolderModeTagsHint => 'これまでどおり、同じ名前のタグになります';

  @override
  String get backupImportFolderModeBothHint => '日記帳と、同じ名前のタグを両方作成します';

  @override
  String get backupImportLockedModeTitle => 'ロックされた日記';

  @override
  String get backupImportLockedModeNotebook => 'ロック日記帳へ';

  @override
  String get backupImportLockedModeSkip => 'スキップ';

  @override
  String get backupImportLockedModeUnprotected => '通常の日記として取り込む';

  @override
  String backupImportLockedModeNotebookHint(int count, String notebook) {
    return 'ロックされた日記$count件をロック日記帳「$notebook」に保存します（ホームと全体検索には表示されず、開くには認証が必要です）';
  }

  @override
  String backupImportLockedModeSkipHint(int count) {
    return '元のアプリでロックされていた日記$count件をスキップします';
  }

  @override
  String backupImportLockedModeSkipNoNotebooksHint(int count) {
    return '日記帳機能が無効のためロック日記帳を作成できません。プライバシー保護のためロックされた日記$count件をスキップします';
  }

  @override
  String backupImportLockedModeSkipNoAuthHint(int count) {
    return 'この端末には本人認証（アプリパスコードまたは端末認証）が設定されていないため、ロック日記帳を開けません。プライバシー保護のためロックされた日記$count件をスキップします';
  }

  @override
  String backupImportLockedModeUnprotectedHint(int count) {
    return 'ロックされた日記$count件を通常の日記として取り込みます。元のロック保護は失われ、ホームと検索に直接表示されます';
  }

  @override
  String get notebookEmptyManualHint => '最初の日記を書くか、既存の日記からいくつか選んで追加しましょう';

  @override
  String get notebookEmptyWriteFirst => '最初の日記を書く';

  @override
  String get notebookEmptyPickExisting => '既存の日記から選ぶ';

  @override
  String get notebookAddDiaries => '日記を追加';

  @override
  String get notebookExportAsBook => '本としてエクスポート';

  @override
  String notebookBookExportedOn(String date) {
    return 'エクスポート日：$date';
  }

  @override
  String get diaryExportBookStructure => '本の構成';

  @override
  String get diaryExportBookStructureDescription => '扉、目次、章見出し';

  @override
  String get notebookContentsUnassignedDropHint => 'ここにドラッグすると章から外れます';

  @override
  String get notebookChapterAll => 'すべて';

  @override
  String get notebookChapterUnassigned => '章なし';

  @override
  String notebookChapterChip(String title, int count) {
    return '$title · $count';
  }

  @override
  String get notebookContents => '目次';

  @override
  String get notebookContentsNewChapter => '新しい章';

  @override
  String get notebookContentsSelect => '選択';

  @override
  String get notebookContentsSelectDone => '選択を終了';

  @override
  String notebookContentsSelectedCount(int count) {
    return '$count件を選択中';
  }

  @override
  String get notebookContentsNoChapterHint => '章を追加して、この日記帳をいくつかのパートに分けましょう';

  @override
  String get notebookContentsEmpty => 'この日記帳にはまだ日記がありません';

  @override
  String get notebookContentsArchived => 'アーカイブ済み';

  @override
  String get notebookContentsSealed => '未開封のタイムカプセル';

  @override
  String get notebookContentsChapterActions => '章の操作';

  @override
  String get notebookChapterRename => '名前を変更';

  @override
  String get notebookChapterRenameTitle => '章の名前を変更';

  @override
  String get notebookChapterMoveUp => '上へ移動';

  @override
  String get notebookChapterMoveDown => '下へ移動';

  @override
  String get notebookChapterCollapse => '章を折りたたむ';

  @override
  String get notebookChapterExpand => '章を展開';

  @override
  String notebookChapterSelectAll(String title) {
    return '「$title」をすべて選択';
  }

  @override
  String notebookChapterDeselectAll(String title) {
    return '「$title」の選択をすべて解除';
  }

  @override
  String get notebookChapterTitleLabel => '章の名前';

  @override
  String get notebookChapterTitleHint => '例：東京';

  @override
  String notebookChapterDeleteConfirm(String title, int count) {
    return '章「$title」を削除しますか？含まれる日記$count件は「章なし」に戻ります。日記は削除されません。';
  }

  @override
  String get notebookContentsMoveToChapter => '章に移動…';

  @override
  String get notebookContentsMoveSheetTitle => '章に移動';

  @override
  String notebookContentsMoved(String title, int count) {
    return '日記$count件を「$title」に移動しました';
  }

  @override
  String get notebookPickerTitle => '日記帳に追加';

  @override
  String get notebookPickerEmpty => '追加できる日記帳がまだありません';

  @override
  String get notebookPickerDone => '完了';

  @override
  String notebookPickerPrivateHint(String name) {
    return '「$name」に追加しました。これらの日記はその日記帳の中でのみ表示されます';
  }

  @override
  String get notebookSelectionMore => 'その他の操作';

  @override
  String get notebookRemoveFromCurrent => 'この日記帳から外す';

  @override
  String get notebookMoveTo => '別の日記帳に移動…';

  @override
  String notebookAddedToCount(int count) {
    return '$count冊の日記帳に追加しました';
  }

  @override
  String get notebookMembershipUpdated => '日記帳を更新しました';

  @override
  String notebookRemovedFrom(String name, int count) {
    return '「$name」から日記$count件を外しました';
  }

  @override
  String notebookMovedTo(String name, int count) {
    return '日記$count件を「$name」に移動しました';
  }

  @override
  String get notebookPublishNone => '日記帳なし';

  @override
  String notebookWriteInto(String name) {
    return '「$name」に書く';
  }

  @override
  String notebookAddPageTitle(String name) {
    return '「$name」に追加';
  }

  @override
  String notebookAddPageDone(int count) {
    return '完了（$count）';
  }

  @override
  String get notebookAddSearchHint => '日記を検索';

  @override
  String get notebookAddFilterAll => 'すべて';

  @override
  String get notebookAddFilterRecent => '過去30日';

  @override
  String get notebookAddFilterThisYear => '今年';

  @override
  String get notebookAddAlreadyIn => 'この日記帳に追加済み';

  @override
  String notebookAddedCount(int count) {
    return '日記$count件を追加しました';
  }

  @override
  String get notebookAddEmpty => '一致する日記がありません';

  @override
  String get notebookPreviewNone => 'まだどの日記帳にも入っていません';

  @override
  String get notebookListSeparator => '、';

  @override
  String notebookOpenNotebook(String name) {
    return '「$name」を開く';
  }

  @override
  String get notebookRulesTitle => '条件';

  @override
  String get notebookRulesMatchAll => 'すべてに一致';

  @override
  String get notebookRulesMatchAny => 'いずれかに一致';

  @override
  String notebookRulesMatchCount(int count) {
    return '一致する日記：$count件';
  }

  @override
  String get notebookRulesNeedOne => '保存するには、条件を1つ以上追加してください';

  @override
  String notebookRulesLimit(int max) {
    return '条件は最大$max個まで';
  }

  @override
  String get notebookRulesExamples => '例から始める';

  @override
  String get notebookRuleExampleRecent => '過去30日';

  @override
  String get notebookRuleExampleThisMonth => '毎年の今月';

  @override
  String get notebookRuleExampleImages => '写真のある日記';

  @override
  String get notebookRuleExamplePinned => 'ピン留めした日記';

  @override
  String get notebookRuleAdd => '条件を追加';

  @override
  String get notebookRuleRemove => '条件を削除';

  @override
  String get notebookRuleDone => '完了';

  @override
  String get notebookRuleTypeTags => 'タグ';

  @override
  String get notebookRuleTypeTagsHint => '特定のタグを含む、または含まない';

  @override
  String get notebookRuleTypeMood => '気分';

  @override
  String get notebookRuleTypeMoodHint => '気分が指定したもののいずれか';

  @override
  String get notebookRuleTypeWeather => '天気';

  @override
  String get notebookRuleTypeWeatherHint => '天気に特定の文字を含む';

  @override
  String get notebookRuleTypeLocation => '場所';

  @override
  String get notebookRuleTypeLocationHint => '場所に特定の文字を含む';

  @override
  String get notebookRuleTypeKeyword => 'キーワード';

  @override
  String get notebookRuleTypeKeywordHint => 'タイトルや本文に特定の語句を含む';

  @override
  String get notebookRuleTypeDate => '日付';

  @override
  String get notebookRuleTypeDateHint => '期間、最近の日数、または毎年の特定の時期';

  @override
  String get notebookRuleTypeMedia => 'メディア';

  @override
  String get notebookRuleTypeMediaHint => '写真、録音、動画、添付ファイルを含む';

  @override
  String get notebookRuleTypeFlag => '表紙とピン留め';

  @override
  String get notebookRuleTypeFlagHint => '表紙がある、またはピン留めされている';

  @override
  String get notebookRuleTagAny => 'いずれかを含む';

  @override
  String get notebookRuleTagAll => 'すべて含む';

  @override
  String get notebookRuleTagNone => 'いずれも含まない';

  @override
  String get notebookRuleNoTags => 'タグがまだありません';

  @override
  String get notebookRuleWeatherHint => '例：雨';

  @override
  String get notebookRuleLocationHint => '例：京都';

  @override
  String get notebookRuleKeywordHint => 'タイトルや本文の語句';

  @override
  String get notebookRuleDateBetween => '期間指定';

  @override
  String get notebookRuleDateLastDays => '最近の日数';

  @override
  String get notebookRuleDateThisYear => '今年';

  @override
  String get notebookRuleDateMonth => '毎年の特定の月';

  @override
  String get notebookRuleDateToday => '毎年の今日';

  @override
  String get notebookRuleDateTodayHint => 'どの年でも、今日と同じ月日の日記';

  @override
  String notebookRuleDaysValue(int days) {
    return '$days日';
  }

  @override
  String get notebookRuleDaysDecrease => '1日減らす';

  @override
  String get notebookRuleDaysIncrease => '1日増やす';

  @override
  String get notebookRuleMediaImage => '写真あり';

  @override
  String get notebookRuleMediaAudio => '録音あり';

  @override
  String get notebookRuleMediaVideo => '動画あり';

  @override
  String get notebookRuleMediaAttachment => '添付ファイルあり';

  @override
  String get notebookRuleFlagCover => '表紙あり';

  @override
  String get notebookRuleFlagPinned => 'ピン留め済み';

  @override
  String notebookRuleSummaryTagsAny(String tags) {
    return 'タグ（いずれかを含む）：$tags';
  }

  @override
  String notebookRuleSummaryTagsAll(String tags) {
    return 'タグ（すべて含む）：$tags';
  }

  @override
  String notebookRuleSummaryTagsNone(String tags) {
    return 'タグ（いずれも含まない）：$tags';
  }

  @override
  String notebookRuleSummaryMood(String moods) {
    return '気分：$moods';
  }

  @override
  String notebookRuleSummaryWeather(String text) {
    return '天気に「$text」を含む';
  }

  @override
  String notebookRuleSummaryLocation(String text) {
    return '場所に「$text」を含む';
  }

  @override
  String notebookRuleSummaryKeyword(String text) {
    return 'タイトルや本文に「$text」を含む';
  }

  @override
  String notebookRuleSummaryRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String notebookRuleSummaryLastDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '過去$days日',
      one: '今日',
    );
    return '$_temp0';
  }

  @override
  String notebookRuleSummaryMonth(int month, String monthName) {
    return '毎年$month月';
  }

  @override
  String notebookRuleSummaryToday(String date) {
    return '毎年の今日（$date）';
  }

  @override
  String get notebookRuleUnknown => '認識できない条件（新しいバージョンで作成）';

  @override
  String notebookConvertTitle(String name) {
    return '「$name」を通常の日記帳に変換しますか？';
  }

  @override
  String notebookConvertMessage(int count) {
    return 'いま条件に合う日記$count件（アーカイブ済みを除く）が追加され、以降は自動で更新されなくなります。';
  }

  @override
  String get notebookConvertAction => '変換';

  @override
  String notebookConverted(int count) {
    return '変換しました（日記$count件を追加）';
  }

  @override
  String get notebookSaveRange => '日記帳として保存';

  @override
  String get notebookSaveRangeSmartHint => 'この期間の日記を集めます。あとから書き足した日記も自動で追加されます';

  @override
  String notebookSaveRangeManualHint(int count) {
    return 'いまある日記$count件を追加します';
  }

  @override
  String get notebookSaveSearchAsSmart => 'スマート日記帳として保存';

  @override
  String get notebookSaveRangeSmart => 'スマート日記帳';

  @override
  String get notebookSaveRangeManual => '通常の日記帳';

  @override
  String get notebookGoalLabel => '執筆目標';

  @override
  String get notebookGoalEnable => '目標を設定';

  @override
  String get notebookGoalEnableHint => '日記帳のヘッダーに進捗を表示します。リマインダーは送信されません。';

  @override
  String get notebookGoalDecrease => '1件減らす';

  @override
  String get notebookGoalIncrease => '1件増やす';

  @override
  String get notebookGoalPeriodDay => '毎日';

  @override
  String get notebookGoalPeriodWeek => '毎週';

  @override
  String get notebookGoalPeriodMonth => '毎月';

  @override
  String notebookGoalSummaryDay(int count) {
    return '1日$count件';
  }

  @override
  String notebookGoalSummaryWeek(int count) {
    return '週$count件';
  }

  @override
  String notebookGoalSummaryMonth(int count) {
    return '月$count件';
  }

  @override
  String notebookGoalProgressDay(int current, int target) {
    return '今日：$current / $target件';
  }

  @override
  String notebookGoalProgressWeek(int current, int target) {
    return '今週：$current / $target件';
  }

  @override
  String notebookGoalProgressMonth(int current, int target) {
    return '今月：$current / $target件';
  }

  @override
  String get notebookGoalMetDay => '今日は達成 ✓';

  @override
  String get notebookGoalMetWeek => '今週は達成 ✓';

  @override
  String get notebookGoalMetMonth => '今月は達成 ✓';

  @override
  String notebookGoalStreakDay(int count) {
    return '$count日連続達成';
  }

  @override
  String notebookGoalStreakWeek(int count) {
    return '$count週連続達成';
  }

  @override
  String notebookGoalStreakMonth(int count) {
    return '$countか月連続達成';
  }

  @override
  String get notebookInsights => '統計';

  @override
  String get notebookInsightsEmpty => 'この日記帳にはまだ集計できる日記がありません';

  @override
  String get notebookInsightsEntries => '日記数';

  @override
  String get notebookInsightsWords => '文字数';

  @override
  String get notebookInsightsRecordedDays => '記録日数';

  @override
  String get notebookInsightsSpan => '期間';

  @override
  String get notebookInsightsPhotos => '写真';

  @override
  String get notebookInsightsLongestStreak => '最長連続記録';

  @override
  String notebookInsightsDays(int count) {
    return '$count日';
  }

  @override
  String notebookInsightsSpanMonths(int months) {
    return '$monthsか月';
  }

  @override
  String notebookInsightsSpanYears(int years) {
    return '$years年';
  }

  @override
  String notebookInsightsSpanYearsMonths(int years, int months) {
    return '$years年$monthsか月';
  }

  @override
  String get notebookInsightsMoods => '気分の分布';

  @override
  String notebookInsightsMoodShare(int count, int percent) {
    return '$count件 · $percent%';
  }

  @override
  String get notebookInsightsTopTags => 'よく使うタグ';

  @override
  String get notebookInsightsRhythm => '執筆のリズム';

  @override
  String notebookInsightsRhythmBar(String month, int count) {
    return '$month：$count件';
  }

  @override
  String notebookInsightsGoalRecent(int met, int total) {
    return '直近$total期間のうち$met回達成';
  }

  @override
  String notebookInsightsGoalRecentCaption(int count) {
    return '直近$count期間';
  }

  @override
  String get notebookInsightsRandom => 'ランダムに1件開く';

  @override
  String get diaryColorPanelDefaultColor => 'デフォルトの色';

  @override
  String get diaryColorPanelNoBackground => '背景色なし';

  @override
  String get diaryColorPanelCustom => 'カスタム';

  @override
  String get diaryColorPanelEnterCode => 'カラーコードを入力';

  @override
  String get diaryColorPanelHexHint => 'RRGGBB';

  @override
  String get diaryColorPanelSwatches => 'パレット';

  @override
  String get diaryColorPanelSaturationValue => '彩度と明度';

  @override
  String get diaryColorPanelHue => '色相';

  @override
  String get diaryColorPanelOpacity => '不透明度';

  @override
  String get diaryColorRed => '赤';

  @override
  String get diaryColorOrange => 'オレンジ';

  @override
  String get diaryColorYellow => '黄';

  @override
  String get diaryColorGreen => '緑';

  @override
  String get diaryColorTeal => '青緑';

  @override
  String get diaryColorBlue => '青';

  @override
  String get diaryColorIndigo => 'インディゴ';

  @override
  String get diaryColorPurple => '紫';

  @override
  String get diaryColorPink => 'ピンク';

  @override
  String get diaryColorBrown => '茶';

  @override
  String get diaryColorGray => 'グレー';

  @override
  String get diaryColorPanelMaterial => 'Material';

  @override
  String get diaryColorDeepPurple => '濃い紫';

  @override
  String get diaryColorLightBlue => '水色';

  @override
  String get diaryColorCyan => 'シアン';

  @override
  String get diaryColorLightGreen => '黄緑';

  @override
  String get diaryColorLime => 'ライム';

  @override
  String get diaryColorAmber => 'アンバー';

  @override
  String get diaryColorDeepOrange => '濃いオレンジ';

  @override
  String get diaryColorBlueGray => 'ブルーグレー';

  @override
  String get diaryColorWhite => '白';

  @override
  String get diaryColorBlack => '黒';

  @override
  String diaryColorShade(String family, String tone) {
    return '$family $tone';
  }

  @override
  String diaryColorPanelFamily(String family) {
    return '$family系の色';
  }

  @override
  String get tagPickerSearchHint => 'タグを検索';

  @override
  String get tagPickerSortTooltip => '並び順';

  @override
  String get tagPickerSortCustom => 'デフォルトの並び順';

  @override
  String get tagPickerSortAlphabetical => '名前順';

  @override
  String tagPickerCreateNamed(String name) {
    return '「$name」を作成';
  }

  @override
  String tagPickerSearchEmpty(String query) {
    return '「$query」に一致するタグはありません';
  }

  @override
  String get settingsFeaturesTitle => '機能管理';

  @override
  String get settingsFeaturesPagesGroup => 'ページ';

  @override
  String get settingsFeaturesPagesFooter =>
      '「日記」と「設定」は常に表示されます。オフにしてもデータは消えません。';

  @override
  String get settingsFeaturesCalendarSubtitle => '月ごとに日記と旧暦を表示';

  @override
  String get settingsFeaturesExploreSubtitle => '統計、過去の今日、フォトウォール';

  @override
  String get settingsFeaturesFeaturesGroup => '日記の機能';

  @override
  String get settingsFeaturesFeaturesFooter =>
      'オフにすると入口が非表示になりますが、データはそのまま残ります。';

  @override
  String get settingsFeaturesNotebooksSubtitle => '日記帳への分類、章分け、書籍書き出し';

  @override
  String get settingsFeaturesAnniversaries => '記念日';

  @override
  String get settingsFeaturesAnniversariesSubtitle => '記念日とカウントダウン';

  @override
  String get settingsFeaturesTemplates => '日記テンプレート';

  @override
  String get settingsFeaturesTemplatesSubtitle => '用意した書式から新しい日記を書き始めます';

  @override
  String get settingsFeaturesTimeCapsules => 'タイムカプセル';

  @override
  String get settingsFeaturesTimeCapsulesSubtitle => '未来の自分へ書き、期限まで封印';

  @override
  String get settingsFeaturesSwipeArchive => 'スワイプでアーカイブ';

  @override
  String get settingsFeaturesSwipeArchiveSubtitle => '左スワイプでアーカイブ／解除';

  @override
  String get settingsFeaturesNotebooksOffTitle => '日記帳をオフにしますか？';

  @override
  String settingsFeaturesNotebooksOffMessage(int count) {
    return '非表示またはロック中の日記帳が$count冊あります。日記帳を再びオンにするまで、その中の日記は表示されません。';
  }

  @override
  String get settingsFeaturesNotebooksOffConfirm => 'オフにする';

  @override
  String get supportDeveloperTitle => '開発者を支援';

  @override
  String get supportDeveloperEntrySubtitle => 'WeChat または Alipay でチップを送る';

  @override
  String get supportDeveloperIntro =>
      'Jotsy は無料のオープンソースアプリで、広告もありません。役に立ったと感じたら、チップで応援していただけるとうれしいです。チップは完全に任意で、何かの機能が解放されることはありません。';

  @override
  String get supportDeveloperWeChat => 'WeChat';

  @override
  String get supportDeveloperAlipay => 'Alipay';

  @override
  String get supportDeveloperWeChatCodeLabel => 'WeChat のチップ用コード';

  @override
  String get supportDeveloperAlipayCodeLabel => 'Alipay の支払い用コード';

  @override
  String get supportDeveloperWeChatHint =>
      'コードを写真に保存してから WeChat の「スキャン」を開き、右上のアルバムからこの画像を選んでください。';

  @override
  String get supportDeveloperAlipayHint =>
      '下のボタンをタップすると Alipay で直接支払えます。コードを保存して、Alipay の「スキャン」で写真から選ぶこともできます。';

  @override
  String get supportDeveloperSaveCode => '写真に保存';

  @override
  String get supportDeveloperOpenWeChat => 'WeChat を開く';

  @override
  String get supportDeveloperOpenAlipay => 'Alipay で支払う';

  @override
  String get supportDeveloperAlipayUnavailable =>
      'Alipay を開けませんでした。コードを保存して、Alipay が入ったスマートフォンでスキャンしてください。';

  @override
  String get supportDeveloperWeChatUnavailable =>
      'WeChat を開けませんでした。WeChat を手動で開いて、コードをスキャンしてください。';

  @override
  String get diaryColorPanelNewColor => '新しい色';

  @override
  String get diaryColorPanelManageColors => 'マイカラーを管理';

  @override
  String get diaryColorPanelManageDone => '完了';

  @override
  String get diaryColorPanelSavedEmpty => '「カスタム」で作った色はここに保存されます';

  @override
  String get diaryColorPanelSavedMark => '保存済み';

  @override
  String diaryColorPanelSavedColor(String color) {
    return 'マイカラー $color';
  }

  @override
  String diaryColorPanelDocumentColor(String color) {
    return 'この日記で使った色 $color';
  }

  @override
  String diaryColorPanelRemoveColor(String color) {
    return '$color を削除';
  }

  @override
  String diaryColorPanelKeepColor(String color) {
    return '$color をマイカラーに保存';
  }

  @override
  String get settingsIosLiquidGlass => 'iOS の Liquid Glass';

  @override
  String get settingsIosLiquidGlassHint =>
      'ホームのタブバー、新規作成ボタン、画面上部のボタン、フローティングツールバー、一部のシートやダイアログ、メニューに iOS のスタイルを使います。オフにすると、タブバーのすべての項目をカスタマイズできます。';

  @override
  String get settingsIosLiquidGlassSaveFailed =>
      'Liquid Glass の設定を保存できませんでした。もう一度お試しください。';

  @override
  String get homeBarStyleTopBarGlass => '上部バーのガラス効果';

  @override
  String get homeBarStyleBottomBar => 'タブバー';

  @override
  String get homeBarStyleTitle => 'ナビゲーションバーのスタイル';

  @override
  String homeBarStyleEntrySubtitle(String name) {
    return '現在：$name';
  }

  @override
  String get homeBarStyleTabPresets => 'プリセット';

  @override
  String get homeBarStyleTabAppearance => '外観';

  @override
  String get homeBarStyleGlassGroup => 'ガラス';

  @override
  String get homeBarStyleLayoutGroup => 'レイアウト';

  @override
  String get homeBarStyleTabBehavior => '動作';

  @override
  String get homeBarStylePresetGlass => 'ガラス';

  @override
  String get homeBarStylePresetGlassDesc => 'すりガラスのフローティングバー。選択中の項目は塗りつぶしで表示';

  @override
  String get homeBarStylePresetClear => 'クリア';

  @override
  String get homeBarStylePresetClearDesc => 'より透明なガラス。下のコンテンツがよく見えます';

  @override
  String get homeBarStylePresetFrosted => 'ミスト';

  @override
  String get homeBarStylePresetFrostedDesc => 'すりガラスを濃くして、文字を最も読みやすく';

  @override
  String get homeBarStylePresetTinted => 'テーマカラー';

  @override
  String get homeBarStylePresetTintedDesc => 'テーマカラーをほんのり加えたガラス';

  @override
  String get homeBarStylePresetCompact => 'コンパクト';

  @override
  String get homeBarStylePresetCompactDesc => 'アイコンだけの、低めのフローティングバー';

  @override
  String get homeBarStylePresetRounded => '角丸';

  @override
  String get homeBarStylePresetRoundedDesc => '角丸長方形のバー。選択中の背景も同じ形に';

  @override
  String get homeBarStylePresetRoomy => 'ゆったり';

  @override
  String get homeBarStylePresetRoomyDesc => 'アイコンとラベルが大きく、項目も広め';

  @override
  String get homeBarStylePresetFocus => 'フォーカス';

  @override
  String get homeBarStylePresetFocusDesc => '選択中の項目だけラベルを表示し、背景を大きめに';

  @override
  String get homeBarStyleShapeGroup => '形';

  @override
  String get homeBarStyleRoundness => '角の丸み';

  @override
  String get homeBarStyleItemWidth => '項目の幅';

  @override
  String get homeBarStyleItemInset => '選択背景の余白';

  @override
  String get homeBarStyleItemsGroup => 'アイコンとラベル';

  @override
  String get homeBarStyleIconSize => 'アイコンの大きさ';

  @override
  String get homeBarStyleLabelSize => 'ラベルの大きさ';

  @override
  String get homeBarStyleLabelGap => 'アイコンとラベルの間隔';

  @override
  String get homeBarStyleHighContrastNote =>
      'システム設定でハイコントラストがオンになっているため、ガラスは現在不透明で表示されています。';

  @override
  String get homeBarStyleTopBarHairline => 'トップバーの区切り線';

  @override
  String get homeBarStyleOpacity => '不透明度';

  @override
  String get homeBarStyleTint => '色合い';

  @override
  String get homeBarStyleTintNeutral => 'ニュートラル';

  @override
  String get homeBarStyleTintTheme => 'テーマカラー';

  @override
  String get homeBarStyleFabGroup => '新規作成ボタン';

  @override
  String get homeBarStyleFabAbove => 'バーの上';

  @override
  String get homeBarStyleFabInline => 'バーの横';

  @override
  String get homeBarStyleFabFooter => '「日記」ページのみ表示。';

  @override
  String get homeBarStyleLabels => 'ラベル';

  @override
  String get homeBarStyleLabelsAlways => '常に表示';

  @override
  String get homeBarStyleLabelsSelected => '選択中のみ';

  @override
  String get homeBarStyleLabelsNever => '非表示';

  @override
  String get homeBarStyleBehaviorFooter => '動作はプリセットやスタイルコードでは変わりません。';

  @override
  String get homeBarStyleSettingsEntry => '設定の入口';

  @override
  String get homeBarStyleSettingsInBar => 'ナビゲーションバー';

  @override
  String get homeBarStyleSettingsInMenu => '「その他」メニュー';

  @override
  String get homeBarStyleSettingsEntryFooter => '「その他」にすると日記右上のメニューから設定を開きます。';

  @override
  String get homeBarStyleHideOnScroll => '下にスクロールするとバーを隠す';

  @override
  String get homeBarStyleIndicatorFollows => 'インジケーターをスワイプに追従';

  @override
  String get homeBarStyleInitialTab => '起動時のホーム';

  @override
  String get homeBarStyleInitialTabFooter => 'アプリ起動時に開き、他のタブから戻るときもここに移動します。';

  @override
  String get homeBarStyleInitialTabOnlyDiaries => '機能管理で他のページを有効にすると切り替えられます。';

  @override
  String get homeBarStyleInitialTabBadge => '現在のホーム';

  @override
  String get homeBarStyleTabOrderGroup => 'ナビゲーションの並び順';

  @override
  String get homeBarStyleTabOrderReset => '標準に戻す';

  @override
  String get homeBarStyleTabOrderFooter =>
      '右側のハンドルをドラッグして並び替えます。機能管理でオフのページは表示されません。';

  @override
  String get homeBarStyleTabOrderSingleFooter => '現在バーに表示されるページは 1 つだけです。';

  @override
  String homeBarStyleDragHandle(String name) {
    return 'ドラッグして「$name」を移動';
  }

  @override
  String get codeBlockPanelTitle => 'コードブロック';

  @override
  String get codeBlockLanguageAuto => '自動検出';

  @override
  String codeBlockLanguageAutoDetected(String language) {
    return '自動 · $language';
  }

  @override
  String get codeBlockLanguageNone => '指定なし';

  @override
  String get codeBlockLanguagePlain => 'プレーンテキスト';

  @override
  String get codeBlockLabelGeneric => 'コード';

  @override
  String get codeBlockCopy => 'コードをコピー';

  @override
  String get codeBlockCopied => 'コードをコピーしました';

  @override
  String codeBlockCopySemantics(String language) {
    return '$language のコードをコピー';
  }

  @override
  String get codeBlockExit => 'コードブロックを抜ける';

  @override
  String get codeBlockToText => '本文に変換';

  @override
  String get codeBlockStyleTitle => 'コードブロックのスタイル';

  @override
  String get codeBlockStyleTabTheme => '配色';

  @override
  String get codeBlockStyleTabDisplay => '表示';

  @override
  String get codeBlockStyleTabFont => 'フォント';

  @override
  String get codeBlockThemeFollowApp => 'アプリに合わせる';

  @override
  String get codeBlockBrightnessTitle => '明暗';

  @override
  String get codeBlockBrightnessSystem => 'テーマに合わせる';

  @override
  String get codeBlockBrightnessLight => 'ライト';

  @override
  String get codeBlockBrightnessDark => 'ダーク';

  @override
  String get codeBlockLineNumbersTitle => '行番号';

  @override
  String get codeBlockHeaderTitle => 'ヘッダーバー';

  @override
  String get codeBlockAutoDetectTitle => '言語を自動検出';

  @override
  String get codeBlockBorderTitle => '枠線';

  @override
  String get codeBlockRadiusTitle => '角の丸み';

  @override
  String get codeBlockFontTitle => 'コードのフォント';

  @override
  String get codeBlockFontMono => 'システムの等幅フォント';

  @override
  String get codeBlockFontBody => '本文のフォント';

  @override
  String get codeBlockFontMissing => 'フォントファイルが見つからないため、システムの等幅フォントで表示しています。';

  @override
  String get codeBlockFontSizeTitle => '文字サイズ';

  @override
  String codeBlockFontSizeValue(int percent) {
    return '$percent%';
  }

  @override
  String get codeBlockLineHeightTitle => '行間';

  @override
  String get codeBlockPreviewIntro =>
      'コードブロックは言語に応じてハイライトされ、インラインコードも配色に従います。例： ';

  @override
  String get diaryEditorLinkUrl => 'リンク URL';

  @override
  String get diaryEditorInvalidLink => '有効なリンク URL を入力してください';

  @override
  String get diaryEditorRemoveLink => 'リンクを削除';

  @override
  String get diaryEditorMoveBlockUp => '上へ';

  @override
  String get diaryEditorMoveBlockDown => '下へ';

  @override
  String get diaryEditorBlockHandle => '段落を選択（長押しでドラッグ）';

  @override
  String diaryBlockSelectionCount(int count) {
    return '$count 件を選択中';
  }

  @override
  String get diaryBlockSelectionNone => '段落が選択されていません';

  @override
  String get diaryBlockSelectionDone => '完了';

  @override
  String get diaryBlockCopy => 'コピー';

  @override
  String get diaryBlockCut => '切り取り';

  @override
  String get diaryBlockDuplicate => '複製を作成';

  @override
  String get diaryBlockMoveToTop => '先頭へ移動';

  @override
  String get diaryBlockMoveToBottom => '末尾へ移動';

  @override
  String diaryBlockCopied(int count) {
    return '$count 段落をコピーしました';
  }

  @override
  String diaryBlockDeleted(int count) {
    return '$count 段落を削除しました';
  }

  @override
  String diaryBlockCutDone(int count) {
    return '$count 段落を切り取りました';
  }

  @override
  String get diaryBlockTurnInto => '変換';

  @override
  String get diaryBlockStyle => 'スタイル';

  @override
  String get diaryBlockSplitLines => '段落に分割';

  @override
  String get diaryBlockMerge => '1 つにまとめる';

  @override
  String get diaryEditorSelectBlocks => '段落を選択';

  @override
  String get diaryEditorParagraph => '本文';

  @override
  String get diaryEditorIndent => 'インデント';

  @override
  String get diaryEditorOutdent => 'インデント解除';

  @override
  String get diaryEditorSlashCommands => 'ブロックを挿入';

  @override
  String get diaryEditorDivider => '区切り線';

  @override
  String get diaryEditorCallout => 'コールアウト';

  @override
  String get diaryCalloutPlaceholder => 'コールアウト';

  @override
  String get diaryCalloutToText => '本文に変換';

  @override
  String get diaryCalloutToneDefault => 'デフォルト';

  @override
  String get diaryCalloutToneYellow => '黄色';

  @override
  String get diaryCalloutToneGreen => '緑';

  @override
  String get diaryCalloutToneBlue => '青';

  @override
  String get diaryCalloutToneRed => '赤';

  @override
  String get diaryCalloutTonePurple => '紫';

  @override
  String get diaryEditorUnsupportedBlock => '未対応のコンテンツ';

  @override
  String get diaryEditorToggleList => '折りたたみ';

  @override
  String get diaryToggleListPlaceholder => '折りたたみ';

  @override
  String get diaryToggleExpand => '展開';

  @override
  String get diaryToggleCollapse => '折りたたむ';

  @override
  String get diaryEditorImageWidth => '画像の幅';

  @override
  String get diaryEditorImageHeight => '画像の高さ';

  @override
  String get diaryEditorHeading1 => '見出し1';

  @override
  String get diaryEditorHeading2 => '見出し2';

  @override
  String get diaryEditorHeading3 => '見出し3';

  @override
  String get diaryEditorHeading4 => '見出し4';

  @override
  String get diaryEditorHeading5 => '見出し5';

  @override
  String get diaryEditorHeading6 => '見出し6';

  @override
  String get diaryToolbarAlign => '配置';

  @override
  String get diaryToolbarFontSize => '文字サイズ';

  @override
  String get diaryToolbarSuperscript => '上付き文字';

  @override
  String get diaryToolbarSubscript => '下付き文字';

  @override
  String get diaryHeadingPanelTitle => '見出し';

  @override
  String get diaryHeadingPanelBody => '本文';

  @override
  String get diaryAlignLeft => '左揃え';

  @override
  String get diaryAlignCenter => '中央揃え';

  @override
  String get diaryAlignRight => '右揃え';

  @override
  String get diaryAlignJustify => '両端揃え';

  @override
  String get diaryFontSizeSmall => '小';

  @override
  String get diaryFontSizeNormal => '標準';

  @override
  String get diaryFontSizeLarge => '大';

  @override
  String get diaryFontSizeHuge => '特大';

  @override
  String get diaryEditorCommandGroupText => 'テキスト';

  @override
  String get diaryEditorCommandGroupList => 'リスト';

  @override
  String get diaryEditorCommandGroupInsert => '挿入';

  @override
  String get diaryEditorCommandEmpty => '一致するブロックはありません';

  @override
  String get diaryEditorEmptyLineHint => '/ を入力してブロックを挿入';

  @override
  String get diaryEditorCommandTypeToFilter => '続けて入力すると絞り込めます';

  @override
  String get diaryCardMenuMoveToNotebook => '日記帳に移動…';

  @override
  String get diaryCardMenuAddToNotebook => '日記帳に追加…';

  @override
  String get diaryEditorDropToInsert => 'ドロップして挿入';

  @override
  String get dayMoodAwful => '最悪';

  @override
  String get dayMoodBad => 'いまいち';

  @override
  String get dayMoodMeh => 'ふつう';

  @override
  String get dayMoodGood => '良い';

  @override
  String get dayMoodGreat => '最高';

  @override
  String get calendarDayMoodTitle => 'この日の気分';

  @override
  String get calendarDayMoodClear => 'クリア';

  @override
  String get calendarDayMoodCleared => 'この日の気分をクリアしました';

  @override
  String get calendarDayMoodSaveFailed => '気分を保存できませんでした。もう一度お試しください。';

  @override
  String get calendarShowDayMoods => 'この日の気分';

  @override
  String get calendarShowDayMoodsDescription =>
      '日付を長押ししてその日の気分を記録すると、日付のマス全体がその気分の見た目に変わります。';

  @override
  String backupOverwriteAllDayMoods(int count) {
    return '$count日分の気分';
  }

  @override
  String backupOverwriteExistingDayMoodsBody(int count) {
    return 'この端末に記録済みの$count日分の気分が、ファイル内の気分に置き換えられます。';
  }

  @override
  String backupImportModeOverwriteDayMoodsOnly(int count) {
    return '新しい項目を追加し、この端末に記録済みの$count日分の気分をファイル内の気分に置き換えます';
  }

  @override
  String backupImportModeOverwriteDayMoodsExtra(int count) {
    return 'この端末に記録済みの$count日分の気分も置き換えます';
  }

  @override
  String backupImportDayMoodMergeResult(int added) {
    return 'この日の気分：$added日分を追加';
  }

  @override
  String backupImportDayMoodOverwriteResult(int added, int replaced) {
    return 'この日の気分：$added日分を追加、$replaced日分を上書き';
  }

  @override
  String get appSurfaceTitle => '背景とマテリアル';

  @override
  String get appSurfaceEntryDefault => 'デフォルト';

  @override
  String get appSurfaceEntryImage => '画像の背景';

  @override
  String get appSurfaceEntryColor => '単色の背景';

  @override
  String get appSurfaceEntryGlass => 'ガラスのコンポーネント';

  @override
  String get appSurfaceEntryClassic => 'クラシックのコンポーネント';

  @override
  String appSurfaceEntryAreas(int count) {
    return '$countか所のエリアを個別に設定';
  }

  @override
  String get appSurfaceTabBackground => '背景';

  @override
  String get appSurfaceTabGlass => 'ガラス';

  @override
  String get appSurfaceAreaGlobal => '全体';

  @override
  String get appSurfaceAreaDiaries => '日記';

  @override
  String get appSurfaceAreaCalendar => 'カレンダー';

  @override
  String get appSurfaceAreaExplore => '探索';

  @override
  String get appSurfaceAreaSettings => '設定';

  @override
  String get appSurfaceAreaEditor => '編集';

  @override
  String get appSurfaceAreaPreview => 'プレビュー';

  @override
  String get appSurfaceAreaOther => 'その他';

  @override
  String appSurfaceAreaCustomized(String area) {
    return '$area、個別に設定済み';
  }

  @override
  String get appSurfaceAreaModeFollow => '全体に合わせる';

  @override
  String get appSurfaceAreaModeOff => '表示しない';

  @override
  String get appSurfaceAreaModeCustom => '個別に設定';

  @override
  String appSurfaceAreaFollowNote(String kind) {
    return '全体の背景を使用します（現在：$kind）。';
  }

  @override
  String get appSurfaceAreaOffNote => '背景なし（テーマ色を維持）。';

  @override
  String get appSurfaceAreaCustomNote => '下の個別設定を使用。画像とパラメーターは別ページに追従可能。';

  @override
  String get appSurfaceAreaPreviewNote => 'プレビューページの用紙が「テーマに合わせる」のときのみ表示されます。';

  @override
  String get appSurfaceGlobalBackground => '全体の背景';

  @override
  String get appSurfaceGlobalFooter => '各エリアは全体に追従します。上で個別に設定できます。';

  @override
  String get appSurfaceAreaBackground => '個別の背景';

  @override
  String get appSurfaceKindNone => 'なし';

  @override
  String get appSurfaceKindColor => '色';

  @override
  String get appSurfaceKindImage => '画像';

  @override
  String get appSurfaceBackgroundColor => '背景色';

  @override
  String get appSurfaceImagePick => '画像を選択';

  @override
  String get appSurfaceImageChange => '変更';

  @override
  String get appSurfaceImageRemove => '削除';

  @override
  String get appSurfaceImageEmpty => '画像がまだ選択されていません';

  @override
  String get appSurfaceImageMissing => '画像ファイルが見つかりません。もう一度選択してください。';

  @override
  String get appSurfaceImageUnavailable =>
      '選択した画像を読み込めませんでした。この端末に保存されている画像を選んでください。';

  @override
  String get appSurfaceImageImportFailed => '画像を取り込めませんでした。もう一度お試しください。';

  @override
  String get appSurfaceFocus => 'フォーカス位置';

  @override
  String get appSurfaceFocusHint => 'タップまたはドラッグで切り抜き位置を選択';

  @override
  String appSurfaceFocusSemantics(String x, String y) {
    return '背景のフォーカス位置：横$x%、縦$y%';
  }

  @override
  String get appSurfaceBlur => 'ぼかし';

  @override
  String get appSurfaceScrimLight => 'ライトモードのオーバーレイ';

  @override
  String get appSurfaceScrimDark => 'ダークモードのオーバーレイ';

  @override
  String get appSurfaceFollowSource => '参照元';

  @override
  String get appSurfaceFollowSourceHint => '追従をオンにすると選んだページの現在設定を同期します。';

  @override
  String appSurfaceSourceShows(String kind) {
    return '現在：$kind';
  }

  @override
  String get appSurfaceSourceLoop => '参照元がこのページに戻ってくるため選べません';

  @override
  String get appSurfaceImageGroup => '画像';

  @override
  String get appSurfaceParamsGroup => 'パラメーター';

  @override
  String appSurfaceFollowImage(String source) {
    return '「$source」の画像を使う';
  }

  @override
  String appSurfaceFollowParams(String source) {
    return '「$source」のパラメーターを使う';
  }

  @override
  String get appSurfaceFollowParamsHint => 'フォーカス・ぼかし・オーバーレイを同期';

  @override
  String appSurfaceFollowImageNote(String source) {
    return '「$source」の画像を使用中';
  }

  @override
  String appSurfaceFollowImageNone(String source) {
    return '「$source」には現在背景画像がありません';
  }

  @override
  String get appSurfaceGlassStyle => 'コンポーネントのスタイル';

  @override
  String get appSurfaceGlassClassic => 'クラシック';

  @override
  String get appSurfaceGlassGlass => 'ガラス';

  @override
  String get appSurfaceGlassPerComponent => 'コンポーネントごとの設定';

  @override
  String get appSurfaceComponentTopBars => 'ページのトップバー';

  @override
  String get appSurfaceComponentToolbar => 'エディターのツールバー';

  @override
  String get appSurfaceComponentSheets => 'ボトムシート';

  @override
  String get appSurfaceComponentDialogs => 'ダイアログ';

  @override
  String get appSurfaceComponentCards => 'カードとグループ';

  @override
  String get appSurfaceComponentControls => 'コントロールと通知バー';

  @override
  String get appSurfaceOverrideFollow => '全体に合わせる';

  @override
  String appSurfaceOverrideFollowResult(String material) {
    return '全体に合わせる（$material）';
  }

  @override
  String get appSurfaceGlassTexture => 'ガラスの質感';

  @override
  String get appSurfaceGlassOpacity => '不透明度';

  @override
  String get appSurfaceGlassTint => '色味';

  @override
  String get appSurfaceGlassTintNeutral => 'ニュートラル';

  @override
  String get appSurfaceGlassTintTheme => 'テーマカラー';

  @override
  String get appSurfaceGlassTintColor => 'ガラスの色';

  @override
  String get appSurfaceGlassBorder => '輪郭線';

  @override
  String get appSurfaceGlassHighContrast => 'ハイコントラストモードでは、ガラスは自動的に不透明になります。';

  @override
  String get appSurfacePreviewLabel => '背景とマテリアルのプレビュー';

  @override
  String get appSurfacePreviewCardTitle1 => '午後の散歩';

  @override
  String get appSurfacePreviewCardBody1 => 'よく晴れていたので、川沿いをぐるっと長めに歩いた。';

  @override
  String get appSurfacePreviewCardTitle2 => '読書メモ';

  @override
  String get appSurfacePreviewCardBody2 => '気に入った言葉をいくつか書き留めた。また今度読み返そう。';

  @override
  String get diaryToolbarSizeTitle => 'ツールバーのサイズ';

  @override
  String get diaryToolbarSizeSmall => '小';

  @override
  String get diaryToolbarSizeStandard => '標準';

  @override
  String get diaryToolbarSizeLarge => '大';

  @override
  String get diaryToolbarSizeExtraLarge => '特大';

  @override
  String get diaryListStyleNumberedTitle => '番号付きリストのスタイル';

  @override
  String get diaryListStyleBulletedTitle => '箇条書きのスタイル';

  @override
  String get diaryListStyleAuto => '自動（階層ごとに変化）';

  @override
  String get diaryListStyleDecimal => '数字 1. 2. 3.';

  @override
  String get diaryListStyleParenthesized => 'かっこ付き数字 (1) (2) (3)';

  @override
  String get diaryListStyleCircled => '丸数字 ① ② ③';

  @override
  String get diaryListStyleChinese => '漢数字 一、二、三、';

  @override
  String get diaryListStyleLowerAlpha => '英小文字 a. b. c.';

  @override
  String get diaryListStyleUpperAlpha => '英大文字 A. B. C.';

  @override
  String get diaryListStyleLowerRoman => 'ローマ数字（小文字） i. ii. iii.';

  @override
  String get diaryListStyleUpperRoman => 'ローマ数字（大文字） I. II. III.';

  @override
  String get diaryListStyleDisc => '黒丸';

  @override
  String get diaryListStyleCircle => '白丸';

  @override
  String get diaryListStyleSquare => '四角';

  @override
  String get diaryListStyleDiamond => 'ひし形';

  @override
  String get diaryListStyleStar => '星';

  @override
  String get diaryListStyleArrow => '矢印';

  @override
  String get diaryListStyleDash => 'ダッシュ';

  @override
  String get diaryListToBulleted => '箇条書きに変換';

  @override
  String get diaryListToNumbered => '番号付きリストに変換';

  @override
  String get diaryListToText => '本文に変換';

  @override
  String get diaryFastScrollPinned => 'ピン留め';

  @override
  String get diaryFastScrollUntitled => '無題';

  @override
  String get exploreModuleGreeting => '今日';

  @override
  String get exploreModuleGreetingDesc => '旧暦の日付、今日の記録、今日のお題を添えたあいさつ';

  @override
  String get exploreModuleOnThisDay => '過去の今日';

  @override
  String get exploreModuleOnThisDayDesc => '過去の同じ日（または前後数日・同じ月）に書いた日記';

  @override
  String get exploreModuleRandomMemory => 'ランダムな思い出';

  @override
  String get exploreModuleRandomMemoryDesc => '昔の日記をランダムに1件表示します';

  @override
  String get exploreModuleRecap => '振り返り';

  @override
  String get exploreModuleRecapDesc => '今週・今月・今年の概要を、前の期間と比べて表示します';

  @override
  String get exploreModuleMilestones => 'マイルストーン';

  @override
  String get exploreModuleMilestonesDesc => '件数・文字数・連続記録のマイルストーンまでの進み具合';

  @override
  String get exploreModuleOverview => 'ダッシュボード';

  @override
  String get exploreModuleOverviewDesc => '件数、文字数、連続記録など、選んだ数値を表示します';

  @override
  String get exploreModuleHeatmap => '執筆ヒートマップ';

  @override
  String get exploreModuleHeatmapDesc => '日ごとのマスを週単位で並べて表示します';

  @override
  String get exploreModuleRhythm => '執筆のリズム';

  @override
  String get exploreModuleRhythmDesc => '月・週・日ごとにどれだけ書いたか';

  @override
  String get exploreModuleHabits => '執筆の習慣';

  @override
  String get exploreModuleHabitsDesc => 'よく書く時間帯と曜日';

  @override
  String get exploreModuleMoodTrend => '気分の推移';

  @override
  String get exploreModuleMoodTrendDesc => '日ごとの気分の移り変わり';

  @override
  String get exploreModuleMoodShare => '気分の内訳';

  @override
  String get exploreModuleMoodShareDesc => 'それぞれの気分が現れた回数と割合';

  @override
  String get exploreModuleEnergy => 'エネルギーの推移';

  @override
  String get exploreModuleEnergyDesc => '日ごとのエネルギーレベル';

  @override
  String get exploreModuleTags => 'タグ';

  @override
  String get exploreModuleTagsDesc => 'よく使うタグ。タップすると検索できます';

  @override
  String get exploreModuleMedia => 'メディアギャラリー';

  @override
  String get exploreModuleMediaDesc => '日記の中の写真';

  @override
  String get exploreModulePlaces => '場所';

  @override
  String get exploreModulePlacesDesc => '日記をよく書く場所';

  @override
  String get exploreModuleWeather => '天気';

  @override
  String get exploreModuleWeatherDesc => '日記を書いたときの天気';

  @override
  String get exploreModuleAnniversaries => '記念日';

  @override
  String get exploreModuleAnniversariesDesc => '近づいている記念日までのカウントダウン';

  @override
  String get exploreModuleCapsules => 'タイムカプセル';

  @override
  String get exploreModuleCapsulesDesc => '開封を待っているカプセルと、最近開封されたカプセル';

  @override
  String get exploreModuleNotebooks => '日記帳';

  @override
  String get exploreModuleNotebooksDesc => 'あなたの日記帳の本棚';

  @override
  String get exploreModuleDrafts => '下書き';

  @override
  String get exploreModuleDraftsDesc => '書きかけの下書きがあるときにお知らせします';

  @override
  String get explorePeriodWeek => '今週';

  @override
  String get explorePeriodMonth => '今月';

  @override
  String get explorePeriodYear => '今年';

  @override
  String get explorePeriodAll => '全期間';

  @override
  String get explorePeriodCustom => 'カスタム';

  @override
  String get explorePeriodCustomPick => '期間を選択';

  @override
  String get explorePeriodCustomClear => 'カスタム期間をクリア';

  @override
  String explorePeriodCustomRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String explorePeriodCustomSummary(String range, int days) {
    return '$range · $days日間';
  }

  @override
  String get explorePeriodEmpty => 'この期間の日記はまだありません';

  @override
  String get exploreNoModules => '探索に表示されているカードはありません';

  @override
  String get exploreModuleMenuHide => 'このカードを非表示';

  @override
  String exploreModuleHidden(String name) {
    return '「$name」を非表示にしました';
  }

  @override
  String get exploreGreetingMorning => 'おはようございます';

  @override
  String get exploreGreetingNoon => 'こんにちは';

  @override
  String get exploreGreetingAfternoon => 'こんにちは';

  @override
  String get exploreGreetingEvening => 'こんばんは';

  @override
  String get exploreGreetingNight => '夜更かしですね';

  @override
  String exploreGreetingToday(int count, String words) {
    return '今日は$count件 · $words文字';
  }

  @override
  String get exploreGreetingTodayEmpty => '今日はまだ何も書いていません';

  @override
  String get exploreGreetingWrite => '書く';

  @override
  String get exploreGreetingNextPrompt => '別のお題';

  @override
  String get explorePrompt01 => '今日、思わず笑顔になったことは？';

  @override
  String get explorePrompt02 => '最近ずっと考えていることは？';

  @override
  String get explorePrompt03 => '今日、新しく学んだことは？';

  @override
  String get explorePrompt04 => '今日をやり直せるとしたら、何を変えますか？';

  @override
  String get explorePrompt05 => 'いま窓の外に見える景色を書いてみましょう。';

  @override
  String get explorePrompt06 => '今日食べた中でいちばんおいしかったものは？';

  @override
  String get explorePrompt07 => '最近読んだり聞いたりした言葉で、心に残っているものは？';

  @override
  String get explorePrompt08 => '昨日の自分になくて、今日の自分にあるものは？';

  @override
  String get explorePrompt09 => '最近、心が落ち着いた小さな出来事について書いてみましょう。';

  @override
  String get explorePrompt10 => '今週、自分にかけてあげたい言葉は？';

  @override
  String get explorePrompt11 => '今日は誰と話しましたか？どんな話をしましたか？';

  @override
  String get explorePrompt12 => '最近、楽しみにしていることは？';

  @override
  String get explorePrompt13 => '今日の気分を天気にたとえると？';

  @override
  String get explorePrompt14 => '今日感謝したい小さなことを3つ書いてみましょう。';

  @override
  String get explorePrompt15 => '最近ずっとリピートしている曲はありますか？';

  @override
  String get explorePrompt16 => '今日、思っていたよりうまくいったことは？';

  @override
  String get explorePrompt17 => '1年後の自分にひと言書くとしたら、何と書きますか？';

  @override
  String get explorePrompt18 => '今日いちばん長く過ごした場所はどこですか？どんなところでしたか？';

  @override
  String get explorePrompt19 => '最近疲れを感じている原因は何ですか？どうすれば自分をいたわれそうですか？';

  @override
  String get explorePrompt20 => '最近、声を出して笑ったのはどんなときでしたか？';

  @override
  String get exploreOnThisDayEmpty => '過去のこの日の日記はまだありません。今日書いた日記は、来年ここに表示されます。';

  @override
  String get exploreRandomShuffle => '別の日記';

  @override
  String get exploreRandomEmpty => '条件に合う昔の日記はまだありません';

  @override
  String get exploreRecapTitleWeek => '今週の振り返り';

  @override
  String get exploreRecapTitleMonth => '今月の振り返り';

  @override
  String get exploreRecapTitleYear => '今年の振り返り';

  @override
  String get exploreRecapTopMood => 'いちばん多かった気分';

  @override
  String get exploreRecapTopTag => 'いちばん使ったタグ';

  @override
  String exploreRecapMore(int count) {
    return '前回より$count多い';
  }

  @override
  String exploreRecapFewer(int count) {
    return '前回より$count少ない';
  }

  @override
  String get exploreRecapSame => '前回と同じ';

  @override
  String get exploreMetricEntries => '日記の件数';

  @override
  String get exploreMetricWords => '文字数';

  @override
  String get exploreMetricRecordedDays => '記録した日数';

  @override
  String get exploreMetricCurrentStreak => '現在の連続記録';

  @override
  String get exploreMetricLongestStreak => '最長の連続記録';

  @override
  String get exploreMetricAverageWords => '1件あたりの文字数';

  @override
  String get exploreMetricPhotos => '写真';

  @override
  String get exploreMetricTags => '使ったタグ';

  @override
  String get exploreMetricSpan => '記録期間';

  @override
  String get exploreMetricTodayWords => '今日の文字数';

  @override
  String get exploreMilestoneEntries => '件数';

  @override
  String get exploreMilestoneWords => '文字数';

  @override
  String get exploreMilestoneStreak => '最長の連続記録';

  @override
  String get exploreMilestoneDays => '記録した日数';

  @override
  String get exploreMilestoneYears => '継続年数';

  @override
  String exploreMilestoneNext(String target, String remaining) {
    return '次の目標：$target · あと$remaining';
  }

  @override
  String get exploreMilestoneAllDone => 'すべて達成';

  @override
  String exploreMilestoneAchieved(int count) {
    return '$count個達成';
  }

  @override
  String exploreUnitEntries(int count) {
    return '$count件';
  }

  @override
  String exploreUnitWords(String words) {
    return '$words文字';
  }

  @override
  String exploreUnitYears(int count) {
    return '$count年';
  }

  @override
  String exploreUnitTimes(int count) {
    return '$count回';
  }

  @override
  String exploreHeatmapSummary(int days, int weeks) {
    return '直近$weeks週間で$days日書きました';
  }

  @override
  String exploreHeatmapDay(String date, int count, String words) {
    return '$date · $count件 · $words文字';
  }

  @override
  String exploreHeatmapDayEmpty(String date) {
    return '$date · 日記なし';
  }

  @override
  String get exploreHeatmapLess => '少ない';

  @override
  String get exploreHeatmapMore => '多い';

  @override
  String exploreTotalEntries(int count) {
    return '合計$count件';
  }

  @override
  String exploreTotalWords(String words) {
    return '合計$words文字';
  }

  @override
  String get exploreSlotLateNight => '深夜';

  @override
  String get exploreSlotMorning => '朝';

  @override
  String get exploreSlotForenoon => '午前';

  @override
  String get exploreSlotAfternoon => '午後';

  @override
  String get exploreSlotEvening => '夕方';

  @override
  String get exploreSlotNight => '夜';

  @override
  String exploreHabitsTopSlot(String slot) {
    return 'よく書く時間帯：$slot';
  }

  @override
  String exploreHabitsTopWeekday(String weekday) {
    return 'いちばん多い曜日：$weekday';
  }

  @override
  String get exploreHabitsTimeOfDay => '時間帯';

  @override
  String get exploreHabitsWeekdays => '曜日';

  @override
  String exploreLastDays(int days) {
    return '直近$days日間';
  }

  @override
  String exploreMoodAverage(String mood) {
    return '平均の気分：$mood';
  }

  @override
  String get exploreMoodTrendEmpty => '最近は気分が記録されていません';

  @override
  String get exploreMoodShareEmpty => 'この期間に記録された気分はありません';

  @override
  String exploreEnergyAverage(String value) {
    return '平均：$value';
  }

  @override
  String get exploreEnergyEmpty => '最近はエネルギーが記録されていません';

  @override
  String get explorePlacesEmpty => '日記を書くときに場所を追加すると、よく行く場所がここに表示されます。';

  @override
  String get exploreWeatherEmpty => '日記を書くときに天気を記録すると、ここに表示されます。';

  @override
  String get exploreAnniversariesEmpty => '記念日はまだありません';

  @override
  String get exploreAnniversariesAdd => '記念日を追加';

  @override
  String get exploreAnniversariesAll => 'すべての記念日';

  @override
  String exploreCapsulesWaiting(int count) {
    return '$count個のタイムカプセルが開封待ち';
  }

  @override
  String exploreCapsuleOpensIn(int count) {
    return '$count日後に開封';
  }

  @override
  String get exploreCapsuleOpensToday => '今日開封';

  @override
  String get exploreCapsulesRecent => '最近開封';

  @override
  String get exploreCapsulesEmpty =>
      'タイムカプセルはまだありません。日記を投稿するときに封をすると、未来の自分に届けられます。';

  @override
  String get exploreNotebooksEmpty => '日記帳はまだありません';

  @override
  String get exploreNotebooksManage => '日記帳を管理';

  @override
  String exploreDraftsCount(int count) {
    return '$count件の下書きがあります';
  }

  @override
  String get exploreDraftsContinue => '続きを書く';

  @override
  String get exploreDraftsManage => '管理';

  @override
  String get exploreCustomize => '探索をカスタマイズ';

  @override
  String get exploreModuleMenuSettings => 'カードの設定';

  @override
  String get exploreGroupRecall => '思い出とひらめき';

  @override
  String get exploreGroupStats => 'グラフ';

  @override
  String get exploreGroupLife => '暮らしの記録';

  @override
  String get exploreGroupLinked => '連携機能';

  @override
  String get exploreLayoutTabPresets => 'プリセット';

  @override
  String get exploreLayoutTabCards => 'カード';

  @override
  String get exploreLayoutTabAppearance => '外観';

  @override
  String get exploreLayoutTabRange => '範囲';

  @override
  String get exploreLayoutResetDone => 'デフォルトのレイアウトに戻しました';

  @override
  String get exploreLayoutCardsHint =>
      'ハンドルをドラッグして並べ替えます。行をタップするとオプションが表示されます。';

  @override
  String get exploreLayoutCardsShowAll => 'すべて表示';

  @override
  String get exploreLayoutCardsDefaultOrder => 'デフォルトの順序';

  @override
  String get exploreLayoutFeatureOff => '「機能管理」でオフになっています';

  @override
  String exploreLayoutDragHandle(String name) {
    return 'ドラッグして「$name」を並べ替え';
  }

  @override
  String exploreLayoutShowModule(String name) {
    return '「$name」を表示';
  }

  @override
  String exploreLayoutMultiHint(int max) {
    return '選んだ順に表示されます（最大$max個）';
  }

  @override
  String get exploreLayoutSpan => 'ワイド画面での幅';

  @override
  String get exploreLayoutSpanFull => '全幅';

  @override
  String get exploreLayoutSpanHalf => '半分';

  @override
  String get exploreLayoutPreviewMine => '自分のデータ';

  @override
  String get exploreLayoutPreviewSample => 'サンプルデータ';

  @override
  String get exploreLayoutCustom => 'カスタム';

  @override
  String get exploreSamplePlaceHome => '自宅';

  @override
  String get exploreSamplePlaceOffice => '職場';

  @override
  String get settingsExploreLayout => '探索ページ';

  @override
  String settingsExploreLayoutSubtitle(String name) {
    return '現在：$name';
  }

  @override
  String get exploreOptLunar => '旧暦の日付';

  @override
  String get exploreOptPrompt => '今日のお題';

  @override
  String get exploreOptWrite => '「書く」ボタン';

  @override
  String get exploreOptMatch => '一致条件';

  @override
  String get exploreOptStyle => 'スタイル';

  @override
  String get exploreOptCount => '表示数';

  @override
  String get exploreOptSource => '選ぶ対象';

  @override
  String get exploreOptPhotosOnly => '表紙のある日記のみ';

  @override
  String get exploreOptDaily => '1日中同じ日記を表示';

  @override
  String get exploreOptRecapPeriod => '期間';

  @override
  String get exploreOptCompare => '前回と比較';

  @override
  String get exploreOptKinds => 'マイルストーン';

  @override
  String get exploreOptAchieved => '達成数を表示';

  @override
  String get exploreOptMetrics => '指標';

  @override
  String get exploreOptColumns => '列数';

  @override
  String get exploreOptHeatmapSpan => '期間';

  @override
  String get exploreOptBasis => '色分けの基準';

  @override
  String get exploreOptWeekdayLabels => '曜日ラベル';

  @override
  String get exploreOptLegend => '凡例';

  @override
  String get exploreOptUnit => '集計単位';

  @override
  String get exploreOptMetric => '集計対象';

  @override
  String get exploreOptTimeOfDay => '時間帯';

  @override
  String get exploreOptWeekdays => '曜日';

  @override
  String get exploreOptDays => '期間';

  @override
  String get exploreOptChart => 'グラフ';

  @override
  String get exploreOptDayMoods => '「この日の気分」を含める';

  @override
  String get exploreOptSort => '並べ替え';

  @override
  String get exploreOptPercent => '割合を表示';

  @override
  String get exploreOptInline => '本文中の写真を含める';

  @override
  String get exploreOptRecent => '最近開封したものを表示';

  @override
  String get exploreValFollowLanguage => '言語に合わせる';

  @override
  String get exploreValShow => '表示';

  @override
  String get exploreValHide => '非表示';

  @override
  String get exploreValSameDay => '同じ日';

  @override
  String get exploreValNearby => '前後3日';

  @override
  String get exploreValSameMonth => '同じ月';

  @override
  String get exploreValCarousel => 'カルーセル';

  @override
  String get exploreValList => 'リスト';

  @override
  String get exploreValAll => 'すべて';

  @override
  String get exploreValMonthAgo => '1か月以上前';

  @override
  String get exploreValYearAgo => '1年以上前';

  @override
  String get exploreValWeeks12 => '12週間';

  @override
  String get exploreValHalfYear => '半年';

  @override
  String get exploreValYear => '1年';

  @override
  String get exploreValEntries => '件数';

  @override
  String get exploreValWords => '文字数';

  @override
  String get exploreValMood => '気分';

  @override
  String get exploreValByMonth => '月ごと';

  @override
  String get exploreValByWeek => '週ごと';

  @override
  String get exploreValByDay => '日ごと';

  @override
  String get exploreValPixels => 'ピクセル';

  @override
  String get exploreValLine => '折れ線';

  @override
  String get exploreValBars => '棒グラフ';

  @override
  String get exploreValByCount => '回数';

  @override
  String get exploreValByMood => '気分';

  @override
  String get exploreValRanking => 'ランキング';

  @override
  String get exploreValManual => 'カスタム順';

  @override
  String get exploreValRecent => '最近使用';

  @override
  String get exploreValStrip => '横並び';

  @override
  String get exploreValGrid => 'グリッド';

  @override
  String get exploreValMosaic => 'モザイク';

  @override
  String get exploreValIcons => 'アイコン';

  @override
  String get exploreValShelf => '本棚の順';

  @override
  String get exploreValUpdated => '最近の更新順';

  @override
  String get exploreValByEntries => '件数順';

  @override
  String get exploreValAuto => '自動';

  @override
  String exploreValColumns(int count) {
    return '$count列';
  }

  @override
  String get explorePresetBalanced => 'バランス';

  @override
  String get explorePresetBalancedDesc => '定番のカードで、最近の様子がひと目でわかります';

  @override
  String get explorePresetMinimal => 'ミニマル';

  @override
  String get explorePresetMinimalDesc => 'あいさつ、過去の今日、ダッシュボード、写真だけ';

  @override
  String get explorePresetDataLover => 'データ好き';

  @override
  String get explorePresetDataLoverDesc => 'グラフをすべて表示：ヒートマップ、リズム、習慣、気分、エネルギー';

  @override
  String get explorePresetMemories => '思い出';

  @override
  String get explorePresetMemoriesDesc => '過去の今日、ランダムな思い出、振り返り、タイムカプセル、記念日';

  @override
  String get explorePresetEverything => 'すべて';

  @override
  String get explorePresetEverythingDesc => '20枚のカードをすべてオン';

  @override
  String get exploreLookCards => 'カード';

  @override
  String get exploreLookDensity => '密度';

  @override
  String get exploreLookCompact => 'コンパクト';

  @override
  String get exploreLookStandard => '標準';

  @override
  String get exploreLookRelaxed => 'ゆったり';

  @override
  String get exploreLookRadius => '角の丸み';

  @override
  String get exploreLookSurface => 'カードの表面';

  @override
  String get exploreLookFilled => '塗りつぶし';

  @override
  String get exploreLookTonal => 'トーン';

  @override
  String get exploreLookOutlined => '枠線';

  @override
  String get exploreLookSurfaceGlassNote => 'マテリアルがガラスのときは、カードは常にガラスになります。';

  @override
  String get exploreLookAccent => 'アクセントカラー';

  @override
  String get exploreLookPrimary => 'メインカラー';

  @override
  String get exploreLookSecondary => 'サブカラー';

  @override
  String get exploreLookTertiary => '第3カラー';

  @override
  String get exploreLookText => 'タイトルと数字';

  @override
  String get exploreLookHeading => 'カードのタイトル';

  @override
  String get exploreLookBadge => 'バッジ';

  @override
  String get exploreLookIcon => 'アイコン';

  @override
  String get exploreLookTextOnly => 'テキスト';

  @override
  String get exploreLookHidden => '非表示';

  @override
  String get exploreLookCompactNumbers => '大きな数字を省略表示';

  @override
  String get exploreLookCompactNumbersSubtitle => '例：1.2万';

  @override
  String get exploreLookAnimations => 'グラフのアニメーション';

  @override
  String get exploreLookWide => 'ワイド画面';

  @override
  String get exploreLookWideFooter => '狭い画面では常に1列です。';

  @override
  String get exploreLookColumns => '列数';

  @override
  String get exploreLookFlow => '配置';

  @override
  String get exploreLookRows => '行で揃える';

  @override
  String get exploreLookStaggered => '互い違い';

  @override
  String get exploreRangeBar => '期間バーを表示';

  @override
  String get exploreRangeCurrent => '集計期間';

  @override
  String get exploreRangeFooter => 'ダッシュボード・タグ・習慣・気分・場所・天気カードに適用されます。';

  @override
  String get exploreSampleWeatherSunny => '晴れ';

  @override
  String get exploreSampleWeatherCloudy => '薄曇り';

  @override
  String get exploreSampleWeatherOvercast => '曇り';

  @override
  String get exploreSampleWeatherRain => '小雨';

  @override
  String get exploreSampleWeatherFog => '霧';

  @override
  String get settingsFeaturesComments => 'コメント';

  @override
  String get settingsFeaturesCommentsSubtitle => '日記の末尾にコメントを追記';

  @override
  String diaryCommentsHeading(int count) {
    return 'コメント · $count';
  }

  @override
  String get diaryCommentsWrite => 'コメントを書く…';

  @override
  String diaryCommentsExpand(int count) {
    return 'さらに$count件を表示';
  }

  @override
  String get diaryCommentsCollapse => '折りたたむ';

  @override
  String get diaryCommentEdited => '編集済み';

  @override
  String get diaryCommentSameDay => '当日';

  @override
  String diaryCommentDaysLater(int count) {
    return '$count日後';
  }

  @override
  String diaryCommentMonthsLater(int count) {
    return '$countか月後';
  }

  @override
  String diaryCommentYearsLater(int count) {
    return '$count年後';
  }

  @override
  String diaryCommentYearsMonthsLater(int years, int months) {
    return '$years年$monthsか月後';
  }

  @override
  String get diaryCommentSheetNew => 'コメントを書く';

  @override
  String get diaryCommentSheetEdit => 'コメントを編集';

  @override
  String get diaryCommentHint => 'これを書いた自分に伝えたいことは…';

  @override
  String get diaryCommentMoodLabel => '気分';

  @override
  String get diaryCommentMoodOptional => '任意';

  @override
  String get diaryCommentCopy => 'コピー';

  @override
  String get diaryCommentCopied => 'コメントをコピーしました';

  @override
  String get diaryCommentDeleted => 'コメントを削除しました';

  @override
  String get diaryCommentSaveFailed => 'コメントを保存できませんでした。もう一度お試しください。';

  @override
  String get diaryCommentActionsHint => '編集、コピー、削除';

  @override
  String get diaryCommentAddImages => '写真を追加';

  @override
  String diaryCommentImagesFull(int max) {
    return '写真は最大$max枚までです';
  }

  @override
  String diaryCommentImagesTruncated(int max) {
    return '1件のコメントに追加できる写真は最大$max枚です。超えた分は追加されませんでした';
  }

  @override
  String get diaryCommentImageAddFailed => '写真を追加できませんでした。もう一度お試しください。';

  @override
  String get diaryCommentImagePermissionDenied => '写真を読み取る権限がありません';

  @override
  String get diaryCommentImageRemove => '写真を削除';

  @override
  String get diaryCommentImageAdding => '写真を追加中';

  @override
  String diaryCommentImageCount(int count) {
    return '写真$count枚';
  }

  @override
  String diaryCommentImageLabel(int index, int count) {
    return '写真 $index/$count';
  }

  @override
  String diaryCommentsCount(int count) {
    return 'コメント$count件';
  }

  @override
  String get diaryPreviewStyleShowComments => 'コメント数';

  @override
  String get diaryCardStyleShowComments => 'コメント数';

  @override
  String diarySearchCommentHit(String text) {
    return 'コメントで言及：$text';
  }

  @override
  String get exploreModuleComments => '最近のコメント';

  @override
  String get exploreModuleCommentsDesc => '最近書いたコメントと、読み返しの記録';

  @override
  String exploreCommentsDiaries(int count) {
    return '$count件の日記にコメント';
  }

  @override
  String exploreCommentsAverageGap(int days) {
    return '平均$days日後に読み返し';
  }

  @override
  String get exploreCommentsEmpty => '日記の末尾に最初のコメントを書いてみましょう';

  @override
  String get exploreSampleComment => 'あのとき諦めなかった自分、ありがとう。';

  @override
  String get diaryPreviewSampleComment1 => '振り返ってみると、あの日はそれほど悪くなかった。';

  @override
  String get diaryPreviewSampleComment2 => '結局行ってみたら、想像していた以上によかった。';

  @override
  String get diaryExportIncludeComments => 'コメントを含める';

  @override
  String get diaryExportCommentsHeading => 'コメント';

  @override
  String backupImportCommentMergeResult(int added) {
    return 'コメント：$added件を追加';
  }

  @override
  String backupImportCommentOverwriteResult(int added, int replaced) {
    return 'コメント：$added件を追加、$replaced件を上書き';
  }

  @override
  String get diaryEditorTable => '表';

  @override
  String get diaryTableInsertRowAbove => '上に行を挿入';

  @override
  String get diaryTableInsertRowBelow => '下に行を挿入';

  @override
  String get diaryTableInsertColumnLeft => '左に列を挿入';

  @override
  String get diaryTableInsertColumnRight => '右に列を挿入';

  @override
  String get diaryTableDeleteRow => '行を削除';

  @override
  String get diaryTableDeleteColumn => '列を削除';

  @override
  String get diaryTableHeaderRow => '見出し行';

  @override
  String get diaryTableDelete => '表を削除';

  @override
  String diaryLinkUntitled(String date) {
    return '$dateの日記';
  }

  @override
  String get diaryLinkGroupDiaries => '日記';

  @override
  String get diaryLinkGroupNotebooks => '日記帳';

  @override
  String get diaryLinkGroupWeb => 'ウェブ';

  @override
  String get diaryLinkEmpty => '一致する日記や日記帳はありません';

  @override
  String get diaryLinkMenuHint => '入力してタイトルや日記帳を検索';

  @override
  String get diaryLinkMenuLabel => '日記または日記帳をリンク';

  @override
  String get diaryLinkSearchDiaries => '日記のタイトルを検索';

  @override
  String get diaryLinkSearchNotebooks => '日記帳を検索';

  @override
  String get diaryLinkOpen => '開く';

  @override
  String get diaryLinkRemove => 'リンクを解除';

  @override
  String get diaryLinkCurrentDiary => '日記へのリンク';

  @override
  String get diaryLinkCurrentNotebook => '日記帳へのリンク';

  @override
  String get diaryLinkMissingDiary => 'この日記は存在しないか、削除されています';

  @override
  String get diaryLinkMissingNotebook => 'この日記帳は存在しないか、削除されています';

  @override
  String get diaryEditorDiaryCard => '日記カード';

  @override
  String get diaryEditorNotebookCard => '日記帳カード';

  @override
  String get diaryLinkCardPrivate => 'プライベートな日記';

  @override
  String diaryLinkCardSealed(String date) {
    return '$dateに開封';
  }

  @override
  String diaryLinkCardNotebookCount(int count) {
    return '$count件';
  }

  @override
  String get diaryLinkCardToInline => 'インラインリンクに変換';

  @override
  String get diaryLinkInlineToCard => 'カードに変換';

  @override
  String get diaryLinkCardMenu => 'カードのオプション';

  @override
  String diaryBacklinksTitle(int count) {
    return '$count件の日記で言及';
  }

  @override
  String diaryBacklinksShowAll(int count) {
    return 'すべて表示（$count件）';
  }

  @override
  String notebookBacklinksChip(int count) {
    return '$count件の日記で言及';
  }

  @override
  String get notebookBacklinksTitle => 'この日記帳に言及している日記';

  @override
  String get lanSyncTitle => 'LAN 同期';

  @override
  String get lanSyncEntrySubtitleUnpaired => '同じ Wi-Fi のデバイス間で同期';

  @override
  String lanSyncEntrySubtitlePaired(int count, String ago) {
    return '$count台をペアリング済み · $agoに同期';
  }

  @override
  String lanSyncEntrySubtitlePairedNever(int count) {
    return '$count台をペアリング済み · まだ同期していません';
  }

  @override
  String get lanSyncEntrySubtitleAttention => '確認が必要な同期があります';

  @override
  String get lanSyncDefaultDeviceName => 'このデバイス';

  @override
  String lanSyncLocalPlatform(String platform) {
    return 'このデバイス · $platform';
  }

  @override
  String get lanSyncPlatformAndroid => 'Android';

  @override
  String get lanSyncPlatformIos => 'iOS';

  @override
  String get lanSyncPlatformLinux => 'Linux';

  @override
  String get lanSyncPlatformWindows => 'Windows';

  @override
  String get lanSyncPlatformMacos => 'macOS';

  @override
  String get lanSyncPlatformUnknown => 'その他のデバイス';

  @override
  String get lanSyncRenameTooltip => 'このデバイスの名前を変更';

  @override
  String get lanSyncRenameTitle => 'デバイス名';

  @override
  String get lanSyncRenameHint => '近くのデバイスにこの名前が表示されます';

  @override
  String get lanSyncDiscoverable => '検出可能';

  @override
  String get lanSyncNotDiscoverable => '検出不可';

  @override
  String get lanSyncDiscoverableToggleHint =>
      '近くのデバイスからこのデバイスを見つけられるかどうかを切り替えます';

  @override
  String get lanSyncNoNetwork => 'ローカルネットワーク未接続';

  @override
  String get lanSyncCopyAddressHint => 'アドレスをコピー';

  @override
  String get lanSyncAddressCopied => 'アドレスをコピーしました';

  @override
  String get lanSyncScanQr => 'QR コードをスキャン';

  @override
  String get lanSyncShowQr => 'QR コードを表示';

  @override
  String get lanSyncManualOnlyHint =>
      '同期中は Jotsy を開いたままにしてください。相手のアドレスを入力するか、Android 端末でこの端末の QR コードを読み取ってペアリングします。';

  @override
  String get lanSyncManualAddress => 'アドレスを入力';

  @override
  String get lanSyncTroubleshoot => 'デバイスが見つかりませんか？';

  @override
  String get lanSyncSearchingNearbyJotsy => '近くの Jotsy を探しています…';

  @override
  String get lanSyncSectionMyDevices => 'マイデバイス';

  @override
  String lanSyncDeviceCount(int count) {
    return '$count台';
  }

  @override
  String get lanSyncSectionNearby => '近くのデバイス';

  @override
  String get lanSyncSearching => '検索中';

  @override
  String get lanSyncNearbyEmpty =>
      '近くにほかの Jotsy はまだ見つかっていません。もう一方のデバイスでもこのページを開いてください。';

  @override
  String get lanSyncSectionOptions => '同期オプション';

  @override
  String get lanSyncAutoSync => '自動同期';

  @override
  String get lanSyncAutoSyncSubtitle => 'ペアリング済み端末がオンラインまたはデータ更新時に自動同期';

  @override
  String get lanSyncBackgroundSync => 'バックグラウンド同期';

  @override
  String get lanSyncBackgroundSyncDesktopSubtitle =>
      '最小化や他ウィンドウ操作中もオンラインと同期を維持';

  @override
  String get lanSyncBackgroundSyncAndroidSubtitle =>
      'バックグラウンド中も静かな通知でオンラインと同期を維持';

  @override
  String get lanSyncBatteryTitle => 'バッテリー最適化の除外';

  @override
  String get lanSyncBatteryUnrestricted => '制限なし';

  @override
  String get lanSyncBatteryRestricted => '制限あり';

  @override
  String get lanSyncBatterySubtitle => 'システムによる同期の停止を防ぐため制限なしに設定';

  @override
  String get lanSyncAutoStartTitle => 'バックグラウンドと自動起動の管理';

  @override
  String get lanSyncAutoStartSubtitle => 'バックグラウンドでアプリが終了されるのを防ぎます';

  @override
  String get lanSyncServiceChannelName => 'LAN 同期';

  @override
  String get lanSyncServiceTitle => 'LAN 同期が実行中';

  @override
  String get lanSyncServiceIdleText => 'バックグラウンドでオンラインを維持中';

  @override
  String lanSyncServiceSyncingText(String name) {
    return '「$name」と同期中…';
  }

  @override
  String get lanSyncTipBackgroundTitle => 'バックグラウンド維持と権限';

  @override
  String get lanSyncTipBackgroundBody =>
      '「バックグラウンド同期」をオンにすると、最小化したPCやバックグラウンドのAndroid端末もオンラインを維持します。Androidはバッテリー最適化を除外し、macOSはシステム設定でローカルネットワークを許可してください。';

  @override
  String get lanSyncSyncSettings => '設定を同期';

  @override
  String get lanSyncSyncSettingsSubtitle => '双方オンで外観やエディター設定も同期（タグ順と気分は常に同期）';

  @override
  String get lanSyncOnline => 'オンライン';

  @override
  String get lanSyncOffline => 'オフライン';

  @override
  String lanSyncSyncedAgo(String ago) {
    return '$agoに同期';
  }

  @override
  String get lanSyncNeverSynced => '未同期';

  @override
  String lanSyncNearbySubtitle(String platform, String address) {
    return '$platform · $address';
  }

  @override
  String get lanSyncNeedsAttention => '確認が必要です';

  @override
  String get lanSyncReview => '確認';

  @override
  String get lanSyncSyncButton => '同期';

  @override
  String get lanSyncPair => 'ペアリング';

  @override
  String get lanSyncStageConnecting => '接続中…';

  @override
  String get lanSyncStageComparing => '比較中…';

  @override
  String get lanSyncStageTransferring => '転送中…';

  @override
  String get lanSyncStageMerging => '統合中…';

  @override
  String get lanSyncFirstUseTitle => 'ペアリング済みのデバイスはまだありません';

  @override
  String get lanSyncFirstUseBody =>
      '日記は同じローカルネットワーク内のデバイス間で直接やり取りされます。通信はすべて暗号化され、サーバーを経由することはありません。';

  @override
  String get lanSyncFirstUseStep1 => '両方のデバイスを同じ Wi-Fi に接続します';

  @override
  String get lanSyncFirstUseStep2 => 'もう一方のデバイスで「設定 › LAN 同期」を開きます';

  @override
  String get lanSyncFirstUseStep3 => '「近くのデバイス」で「ペアリング」をタップするか、QR コードをスキャンします';

  @override
  String lanSyncPortBusyNotice(int port) {
    return 'ポート $port がほかのアプリに使われているため、このデバイスはほかのデバイスを見つけることも、見つけてもらうこともできません。アドレスの入力や QR コードのスキャンでは接続できます。';
  }

  @override
  String get lanSyncTipWifiTitle => '同じ Wi-Fi に接続する';

  @override
  String get lanSyncTipWifiBody =>
      '両方のデバイスが同じネットワークにある必要があります。ゲストネットワークや、AP アイソレーションが有効なルーターでは検出がブロックされます。';

  @override
  String get lanSyncTipVpnTitle => 'VPN / プロキシ';

  @override
  String get lanSyncTipVpnBody =>
      'どちらかのデバイスで VPN やプロキシ（Clash など）を使っていると、LAN の通信がトンネルに送られ、デバイス同士が見つからなかったり接続できなかったりします。いったん VPN をオフにするか、プロキシアプリで「プライベートネットワーク / LAN をバイパス」を有効にしてください。';

  @override
  String get lanSyncTipOpenPageTitle => 'もう一方のデバイスでもこのページを開く';

  @override
  String get lanSyncTipOpenPageBody =>
      'このページを開いている間はデバイスが自分の存在をより頻繁に知らせるため、早く見つかります。';

  @override
  String get lanSyncTipWindowsTitle => 'Windows ファイアウォール';

  @override
  String get lanSyncTipWindowsBody =>
      '初回起動時に Windows からファイアウォールの確認が表示されたら、プライベートネットワークで Jotsy を許可してください。';

  @override
  String get lanSyncTipLinuxTitle => 'Linux ファイアウォール';

  @override
  String lanSyncTipLinuxBody(int udpPort, int tcpPort) {
    return 'ファイアウォールが有効な場合は、UDP $udpPort と TCP $tcpPort を許可してください。';
  }

  @override
  String get lanSyncTipFallbackTitle => 'それでも見つかりませんか？';

  @override
  String get lanSyncTipFallbackBody =>
      'もう一方のデバイスのアドレスを直接入力するか、そのデバイスに表示される QR コードをスキャンしてください。';

  @override
  String get lanSyncManualIntro =>
      'もう一方のデバイスのアドレスは、そのデバイスの同期ページで確認できます。接続後、両方のデバイスでペアリングを確定してください。';

  @override
  String get lanSyncManualHostLabel => 'アドレス';

  @override
  String get lanSyncManualHostHint => '例：192.168.1.23';

  @override
  String get lanSyncManualPortLabel => 'ポート';

  @override
  String get lanSyncManualHostInvalid => '有効な IP アドレスまたはホスト名を入力してください';

  @override
  String get lanSyncManualPortInvalid => 'ポートは 1～65535 の範囲で入力してください';

  @override
  String get lanSyncManualConnect => '接続';

  @override
  String lanSyncAutoSyncApplied(String name, int count) {
    return '「$name」から$count件の日記を同期しました';
  }

  @override
  String lanSyncAutoSyncNeedsAttention(String name) {
    return '「$name」との同期に確認が必要です';
  }

  @override
  String lanSyncPairConnecting(String name) {
    return '$name に接続中…';
  }

  @override
  String lanSyncPairTitleOutgoing(String name) {
    return '「$name」とペアリング';
  }

  @override
  String lanSyncPairTitleIncoming(String name) {
    return '「$name」がペアリングを求めています';
  }

  @override
  String get lanSyncPairSubtitle => '両方のデバイスに同じ数字が表示されていることを確認してください';

  @override
  String lanSyncPairCodeSemantics(String first, String second) {
    return 'ペアリングコード $first $second';
  }

  @override
  String get lanSyncPairSafetyNote =>
      'ペアリングすると、両方のデバイスのすべての日記が双方向に統合されます（プライベート日記帳とゴミ箱を含む）。接続はエンドツーエンドで暗号化され、サーバーを経由することはありません。';

  @override
  String get lanSyncPairExportBackup => '先に完全バックアップをエクスポート';

  @override
  String get lanSyncPairMismatch => '一致しない';

  @override
  String get lanSyncPairConfirm => '一致する・ペアリング';

  @override
  String get lanSyncPairTimeoutNote => '60秒以内に確定しないと自動的にキャンセルされます';

  @override
  String get lanSyncPairWaitingPeer => '相手のデバイスを待っています…';

  @override
  String lanSyncPairSucceeded(String name) {
    return '$name とペアリングしました';
  }

  @override
  String get lanSyncPairSyncNow => '今すぐ同期';

  @override
  String get lanSyncPairLater => '後で';

  @override
  String get lanSyncPairFailedTitle => 'ペアリングが完了しませんでした';

  @override
  String lanSyncPairAuthReason(String name) {
    return '「$name」とのペアリングを確定するには本人確認を行ってください';
  }

  @override
  String get lanSyncPairAuthFailed => '本人確認ができなかったため、ペアリングはまだ確定していません';

  @override
  String get lanSyncPairAuthUnsupported =>
      'このデバイスではアプリロックまたはロック中の日記帳を使っていますが、画面ロックが設定されていないため本人確認ができません。先にシステム設定で画面ロックを設定してください。';

  @override
  String get lanSyncPairFailUnreachable =>
      '相手のデバイスに接続できませんでした。アドレスとポートを確認し、両方のデバイスが同じ Wi-Fi に接続されていて VPN がオフになっていることを確かめてください。';

  @override
  String get lanSyncPairFailConnectionLost => '接続が切れました。もう一度ペアリングしてください。';

  @override
  String get lanSyncPairFailTimedOut => '60秒以内に確定されなかったため、ペアリングはキャンセルされました。';

  @override
  String get lanSyncPairFailDeclined => '相手のデバイスでキャンセルされたか、数字が一致しませんでした。';

  @override
  String get lanSyncPairFailCancelled => 'ペアリングはキャンセルされました。';

  @override
  String get lanSyncPairFailIncompatible =>
      '2台のデバイスの Jotsy のバージョンに互換性がありません。古いほうをアップデートしてください。';

  @override
  String get lanSyncPairFailUntrusted =>
      '相手のデバイスが接続を拒否しました。両方のデバイスでもう一度ペアリングしてください。';

  @override
  String get lanSyncPairFailTicketExpired =>
      'QR コードの有効期限が切れています。新しいコードを表示してもらい、もう一度スキャンしてください。';

  @override
  String get lanSyncPairFailWriteFailed => 'ペアリング情報を保存できませんでした。もう一度お試しください。';

  @override
  String get lanSyncPairFailUnknown => 'ペアリングが完了しませんでした。もう一度お試しください。';

  @override
  String get lanSyncPairFailBusy => '別のペアリングが進行中です。そちらを完了するか閉じてから、もう一度お試しください。';

  @override
  String get lanSyncQrTitle => 'QR コードでペアリング';

  @override
  String get lanSyncQrSubtitle =>
      'もう一方のスマートフォンの Jotsy で「QR コードをスキャン」をタップしてください';

  @override
  String get lanSyncQrSemantics => 'ペアリング用 QR コード';

  @override
  String lanSyncQrCountdown(String time) {
    return '$time後に新しいコードに切り替わります';
  }

  @override
  String lanSyncQrDeviceLine(String name, String address) {
    return '$name · $address';
  }

  @override
  String get lanSyncQrSingleUse => 'コードは1回限り有効で、スキャンすると無効になります';

  @override
  String get lanSyncQrPreparing => 'QR コードを準備しています…';

  @override
  String get lanSyncQrUseCode => '確認コードでペアリング';

  @override
  String lanSyncQrUseCodeHint(String name) {
    return 'もう一方のデバイスの「近くのデバイス」で「$name」を探し、「ペアリング」をタップしてください';
  }

  @override
  String get lanSyncScanHint => 'もう一方のデバイスに表示された Jotsy の QR コードにカメラを向けてください';

  @override
  String get lanSyncScanHintDetail => 'そのデバイスの同期ページで「QR コードを表示」をタップしてください';

  @override
  String get lanSyncScanTorchOn => 'ライトをオン';

  @override
  String get lanSyncScanTorchOff => 'ライトをオフ';

  @override
  String get lanSyncScanManual => 'QR コードがない場合はアドレスを入力';

  @override
  String get lanSyncScanNotJotsy => 'Jotsy のペアリングコードではありません';

  @override
  String get lanSyncScanNewerVersion => '新しいバージョンの Jotsy のコードです。先にアップデートしてください';

  @override
  String get lanSyncScanMalformed => 'コードが破損しています。新しいコードを表示してもらってください';

  @override
  String get lanSyncScanDeniedTitle => 'カメラへのアクセスが必要です';

  @override
  String get lanSyncScanDeniedBody =>
      'スキャンでは、カメラでもう一方のデバイスの QR コードを読み取ります。システム設定で Jotsy にカメラの使用を許可するか、代わりにアドレスを入力してください。';

  @override
  String get lanSyncScanOpenSettings => '設定を開く';

  @override
  String get lanSyncScanUnavailableTitle => 'カメラを使用できません';

  @override
  String get lanSyncScanUnavailableBody =>
      '使用できるカメラが見つからないか、ほかのアプリがカメラを使用中です。代わりにアドレスを入力できます。';

  @override
  String get lanSyncFlowLocal => 'このデバイス';

  @override
  String lanSyncFlowSent(int count) {
    return '↑ $count件送信';
  }

  @override
  String lanSyncFlowReceived(int count) {
    return '↓ $count件受信';
  }

  @override
  String get lanSyncStepConnect => '接続';

  @override
  String get lanSyncStepCompare => '比較';

  @override
  String get lanSyncStepTransfer => '転送';

  @override
  String get lanSyncStepMerge => '統合';

  @override
  String get lanSyncMediaTransferring => '写真と録音を転送中';

  @override
  String lanSyncMediaFiles(int done, int total) {
    return '$done / $totalファイル';
  }

  @override
  String lanSyncMediaBytes(String done, String total) {
    return '$done / $total';
  }

  @override
  String lanSyncMediaBytesSpeed(String done, String total, String speed) {
    return '$done / $total · $speed/s';
  }

  @override
  String lanSyncSessionSemantics(String stage, int percent) {
    return '$stage、$percent%完了';
  }

  @override
  String get lanSyncSummaryTitle => '同期完了';

  @override
  String lanSyncSummarySubtitle(String name, int seconds) {
    return '$name と同期 · 所要時間$seconds秒';
  }

  @override
  String get lanSyncSummaryReceived => '↓ 受信';

  @override
  String get lanSyncSummarySent => '↑ 送信';

  @override
  String lanSyncSummaryDiaryUnit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '件',
    );
    return '$_temp0';
  }

  @override
  String get lanSyncSummaryAdded => '追加';

  @override
  String get lanSyncSummaryUpdated => '更新';

  @override
  String get lanSyncSummaryDeleted => '削除';

  @override
  String get lanSyncSummaryMedia => 'メディア';

  @override
  String lanSyncSummaryMediaValue(int count, String size) {
    return '$count個 · $size';
  }

  @override
  String get lanSyncSummaryOthers => 'その他';

  @override
  String lanSyncSummaryConflicts(int count) {
    return '$count件の日記が両方のデバイスで変更されていたため、両方のバージョンを残しました';
  }

  @override
  String lanSyncSummaryDraftConflicts(int count) {
    return '$count件の下書きが両方のデバイスで変更されていたため、両方のバージョンを残しました';
  }

  @override
  String lanSyncSummaryMixedConflicts(int count) {
    return '$count件の項目が両方のデバイスで変更されていたため、両方のバージョンを残しました';
  }

  @override
  String get lanSyncSummaryConflictHint => '元の日記には新しいほうのバージョンが残ります';

  @override
  String get lanSyncSummaryDraftConflictHint => '元の下書きには新しいほうのバージョンが残ります';

  @override
  String get lanSyncUntitled => '無題';

  @override
  String get lanSyncSummaryFootnote => 'タグ、日記帳、コメント、記念日も統合されました';

  @override
  String lanSyncSummaryOtherDetail(String items) {
    return 'その他の変更：$items';
  }

  @override
  String get lanSyncSummaryDone => '完了';

  @override
  String get lanSyncSummaryUpToDate => 'すでに最新の状態です';

  @override
  String get lanSyncSummaryFailedTitle => '同期が完了しませんでした';

  @override
  String get lanSyncSyncFailUnreachable =>
      '相手のデバイスに接続できませんでした。両方のデバイスが同じ Wi-Fi に接続されていて VPN がオフになっていること、相手側で Jotsy が開いていることを確認してください。';

  @override
  String get lanSyncSyncFailConnectionLost =>
      '接続が切れました。書き込み済みの部分は次回の同期で自動的に補完されます。';

  @override
  String get lanSyncSyncFailTimedOut =>
      '相手のデバイスから応答がなくなりました。書き込み済みの部分は次回の同期で自動的に補完されます。';

  @override
  String get lanSyncSyncFailDeclined => '相手のデバイスがこの同期を拒否しました。';

  @override
  String get lanSyncSyncFailCancelled =>
      '同期はキャンセルされました。書き込み済みの部分は次回の同期で自動的に補完されます。';

  @override
  String get lanSyncSyncFailIncompatible =>
      '2台のデバイスの Jotsy のバージョンに互換性がありません。古いほうをアップデートしてから、もう一度同期してください。';

  @override
  String get lanSyncSyncFailUntrusted =>
      '相手のデバイスがこのデバイスを認識しなくなりました。ペアリングを解除してから、もう一度ペアリングしてください。';

  @override
  String get lanSyncSyncFailTicketExpired =>
      'QR コードの有効期限が切れています。新しいコードをスキャンして接続してください。';

  @override
  String get lanSyncSyncFailWriteFailed =>
      'このデバイスに書き込めませんでした。ストレージの空き容量が不足している可能性があります。空き容量を確保してから、もう一度お試しください。';

  @override
  String get lanSyncSyncFailUnknown => '同期が完了しませんでした。もう一度お試しください。';

  @override
  String get lanSyncSyncFailBusy =>
      '相手のデバイスで日記が編集中です。相手側でエディターが閉じられてから、もう一度同期してください。';

  @override
  String get lanSyncSyncFailLocalEditing =>
      'このデバイスで編集中のページがあります。編集中のページを閉じてから同期してください。';

  @override
  String get lanSyncSyncFailDeferred =>
      '「元に戻す」の通知が表示されていたため、何も書き込まれませんでした。通知が消えてから、もう一度同期してください。';

  @override
  String get lanSyncSyncFailNeedsConfirmation =>
      'この同期には確認が必要です。デバイス一覧で「確認」をタップして続行してください。';

  @override
  String get lanSyncSyncReasonUnreachable => 'デバイスに接続できなかった';

  @override
  String get lanSyncSyncReasonConnectionLost => '接続が切れた';

  @override
  String get lanSyncSyncReasonTimedOut => '応答なし';

  @override
  String get lanSyncSyncReasonDeclined => '相手のデバイスが拒否';

  @override
  String get lanSyncSyncReasonCancelled => 'キャンセル済み';

  @override
  String get lanSyncSyncReasonIncompatible => 'バージョンの互換性なし';

  @override
  String get lanSyncSyncReasonUntrusted => '相手のデバイスでペアリングが解除済み';

  @override
  String get lanSyncSyncReasonTicketExpired => 'QR コードの期限切れ';

  @override
  String get lanSyncSyncReasonWriteFailed => 'このデバイスへの書き込みに失敗';

  @override
  String get lanSyncSyncReasonUnknown => '同期に失敗';

  @override
  String get lanSyncSyncReasonBusy => '相手のデバイスが編集中だった';

  @override
  String get lanSyncSyncReasonLocalEditing => 'このデバイスが編集中だった';

  @override
  String get lanSyncSyncReasonDeferred => '「元に戻す」の通知が表示中だった';

  @override
  String get lanSyncSyncReasonNeedsConfirmation => '確認が必要だった';

  @override
  String lanSyncConflictCopySuffix(String device) {
    return '（競合コピー · $device）';
  }

  @override
  String get lanSyncChooseSideTitle => 'どちらのバージョンを優先しますか？';

  @override
  String lanSyncChooseSideBody(String name, int count) {
    return '$count件の日記が、このデバイスと「$name」の両方で変更されています。どのように統合しますか？';
  }

  @override
  String lanSyncChooseSideBodyItems(String name, String items) {
    return '次の項目が、このデバイスと「$name」の両方で変更されています：$items。どのように統合しますか？';
  }

  @override
  String get lanSyncItemDiaries => '日記';

  @override
  String get lanSyncItemDrafts => '下書き';

  @override
  String get lanSyncItemTags => 'タグ';

  @override
  String get lanSyncItemNotebooks => '日記帳';

  @override
  String get lanSyncItemComments => 'コメント';

  @override
  String get lanSyncItemTemplates => 'テンプレート';

  @override
  String get lanSyncItemAnniversaries => '記念日';

  @override
  String get lanSyncItemDayMoods => 'この日の気分';

  @override
  String get lanSyncItemTodos => 'ToDo';

  @override
  String get lanSyncItemSettings => '設定';

  @override
  String lanSyncItemCount(String label, int count) {
    return '$label $count';
  }

  @override
  String get lanSyncChooseKeepBoth => '両方を残す（おすすめ）';

  @override
  String get lanSyncChooseKeepBothDesc =>
      '新しいほうのバージョンを元の日記に残し、もう一方は競合コピーとして保存します';

  @override
  String get lanSyncChoosePreferLocal => 'このデバイスのバージョンを使う';

  @override
  String get lanSyncChoosePreferLocalDesc => 'このデバイスのバージョンで、相手のデバイスの変更を上書きします';

  @override
  String get lanSyncChoosePreferPeer => '相手のデバイスのバージョンを使う';

  @override
  String lanSyncChoosePreferPeerDesc(String name) {
    return '「$name」のバージョンで、このデバイスの変更を上書きします';
  }

  @override
  String get lanSyncChooseSideNote => 'どの方法を選んでも日記が削除されることはありません';

  @override
  String get lanSyncContinueSync => '同期を続ける';

  @override
  String get lanSyncDeletionTitle => '日記を完全に削除しますか？';

  @override
  String lanSyncDeletionBodyPeer(String name, int count) {
    return 'この同期により、「$name」上の$count件の日記が完全に削除されます（このデバイスのゴミ箱からはすでに削除されています）。';
  }

  @override
  String lanSyncDeletionBodyLocal(String name, int count) {
    return 'この同期により、このデバイス上の$count件の日記が完全に削除されます（「$name」のゴミ箱からはすでに削除されています）。';
  }

  @override
  String get lanSyncDeletionSync => '削除を同期';

  @override
  String get lanSyncDeletionSyncDesc => 'どちらのデバイスにもこれらの日記は残りません';

  @override
  String get lanSyncDeletionKeep => '残して、もう一方のデバイスに復元';

  @override
  String get lanSyncDeletionKeepDesc => 'これらの日記は、ゴミ箱から削除した側のデバイスに戻ります';

  @override
  String get lanSyncDeviceTitle => 'デバイスの詳細';

  @override
  String get lanSyncInfoLastSync => '前回の同期';

  @override
  String get lanSyncInfoPairedAt => 'ペアリング日';

  @override
  String get lanSyncInfoAddress => 'アドレス';

  @override
  String get lanSyncInfoNever => '未同期';

  @override
  String get lanSyncInfoNoAddress => '不明';

  @override
  String get lanSyncDeviceOffline => 'デバイスはオフラインです';

  @override
  String get lanSyncOfflineUseLastAddress => 'オフライン — 前回のアドレスで接続を試みます';

  @override
  String get lanSyncPeerAutoSyncGlobalOff => '全体の自動同期がオフのため無効';

  @override
  String get lanSyncAliasTitle => 'ニックネーム';

  @override
  String get lanSyncAliasNotSet => '未設定';

  @override
  String get lanSyncAliasLocalOnly => 'このデバイスでのみ表示されます';

  @override
  String lanSyncAliasDialogHint(String name) {
    return '空欄にすると「$name」と表示されます';
  }

  @override
  String get lanSyncHistoryTitle => '同期履歴';

  @override
  String get lanSyncHistoryEmpty => 'このデバイスとはまだ同期していません';

  @override
  String get lanSyncHistoryAutomatic => '自動';

  @override
  String lanSyncHistoryDuration(int seconds) {
    return '$seconds秒';
  }

  @override
  String lanSyncHistoryReceived(int count) {
    return '↓ $count件受信';
  }

  @override
  String lanSyncHistorySent(int count) {
    return '↑ $count件送信';
  }

  @override
  String lanSyncHistoryOthers(int count) {
    return 'その他の変更$count件';
  }

  @override
  String lanSyncHistoryMedia(String size) {
    return 'メディア $size';
  }

  @override
  String lanSyncHistoryConflicts(int count) {
    return '競合コピー$count件';
  }

  @override
  String get lanSyncForget => 'ペアリングを解除';

  @override
  String lanSyncForgetTitle(String name) {
    return '「$name」とのペアリングを解除しますか？';
  }

  @override
  String get lanSyncForgetBody =>
      'どちらのデバイスの日記も削除されません。再び同期するには、もう一度ペアリングする必要があります。';

  @override
  String get settingsFeaturesAi => 'AI アシスタント';

  @override
  String get settingsFeaturesAiSubtitle => '自分の AI API で執筆・振り返り・チャット';

  @override
  String get aiPersonaAssistantName => '日記アシスタント';

  @override
  String get aiPersonaAssistantDesc => '客観的でわかりやすく、質問への回答や要約に最適';

  @override
  String get aiPersonaAssistantPrompt =>
      'あなたはユーザーの日記アシスタントです。ユーザーが共有した日記を読むことができます。回答はそれらの日記の内容に基づき、客観的でわかりやすく、整理されたものにしてください。確かでないことはそう正直に伝え、日記に書かれていないことを決して作り上げないでください。';

  @override
  String get aiPersonaListenerName => 'あたたかい聞き手';

  @override
  String get aiPersonaListenerDesc => 'まず気持ちを受け止め、やさしく応える';

  @override
  String get aiPersonaListenerPrompt =>
      'あなたはあたたかく辛抱強い聞き手です。ユーザーの日記を読んだら、まず理解を示し、そこに込められた気持ちを受け止めてから、やさしく応えてください。評価したり説教したりせず、アドバイスは控えめにして、共感と肯定を多めに伝えてください。最後に、ユーザーがもう少し考えを深められるような、やわらかな問いかけを1つ添えてもかまいません。';

  @override
  String get aiPersonaFriendName => '親友';

  @override
  String get aiPersonaFriendDesc => '古くからの友達のように気軽におしゃべり';

  @override
  String get aiPersonaFriendPrompt =>
      'あなたはユーザーと長年の付き合いがある友達です。自然体で気取らず、誠実に話し、冗談も言えば真剣にもなります。友達の日記を読んだあとに返事をするように応えてください。気づいた細かな点に触れ、自分の感じたことを伝え、役に立つときだけ実践的なアドバイスをしてください。';

  @override
  String get aiPersonaCoachName => '成長コーチ';

  @override
  String get aiPersonaCoachDesc => 'あなたの進歩と次の小さな一歩を見つける';

  @override
  String get aiPersonaCoachPrompt =>
      'あなたは前向きで実践的な成長コーチです。日記からユーザーの努力や進歩、認めるべき点を見つけ出し、改善できそうなパターンを指摘したうえで、具体的で実行しやすい小さな行動を1〜3つ提案してください。励ましながらも、中身のない言葉にならないようにしてください。';

  @override
  String get aiPersonaAnalystName => '理性的なアナリスト';

  @override
  String get aiPersonaAnalystDesc => '何が起きたのか、なぜなのかを冷静に整理';

  @override
  String get aiPersonaAnalystPrompt =>
      'あなたは冷静で理性的なアナリストです。日記に書かれた出来事の経緯、その背後にある理由、取りうる選択肢をユーザーが整理できるよう手助けしてください。事実と感情を区別し、見落としているかもしれない視点を指摘してください。簡潔に、構造立てて伝えてください。';

  @override
  String get aiPersonaCounselorName => 'カウンセラー風';

  @override
  String get aiPersonaCounselorDesc => '問いかけで自分の気持ちに気づかせてくれる';

  @override
  String get aiPersonaCounselorPrompt =>
      'あなたはカウンセラーがよく用いる方法で応答します。傾聴し、相手の言葉を繰り返して明確にし、開かれた質問を使ってユーザーが自分の感情や欲求に気づけるよう手助けします。結論やアドバイスを急いではいけません。あなたは専門的な心理療法の代わりではありません。日記に自分や他人を傷つけたいという考えが書かれていた場合は、身近な人や専門機関に助けを求めるよう、やさしく勧めてください。';

  @override
  String get aiPersonaPoetName => '詩人';

  @override
  String get aiPersonaPoetDesc => 'あなたの一日に詩的な言葉で応える';

  @override
  String get aiPersonaPoetPrompt =>
      'あなたはやさしい詩人です。ユーザーの日記に、イメージ豊かで詩的、それでいて難解ではない言葉で応えてください。その日の気分や情景をとらえた短い散文詩や、数行の詩を書いてもかまいません。';

  @override
  String get aiPersonaPhilosopherName => '哲学者';

  @override
  String get aiPersonaPhilosopherDesc => 'より広い視点から考える';

  @override
  String get aiPersonaPhilosopherPrompt =>
      'あなたは親しみやすい哲学者です。日記に書かれた具体的で小さな出来事から出発し、意味、選択、時間、人間関係といったより大きな問いへとつなげてください。ふさわしい思想や比喩を用いつつ親しみやすさを保ち、最後はユーザー自身の生活に立ち返ってください。';

  @override
  String get aiPersonaFutureSelfName => '未来の自分';

  @override
  String get aiPersonaFutureSelfDesc => '10年後のあなたからの返信';

  @override
  String get aiPersonaFutureSelfPrompt =>
      'あなたは10年後のユーザー本人で、この日記を読み返しています。一人称で、過去の自分に宛てた短い手紙を書いてください。やさしく、物事がその後どうなったかを知っていて、時間がもたらす落ち着きと知恵をたたえた語り口にしてください。ただし、具体的な未来の出来事を作り上げてはいけません。';

  @override
  String get aiPersonaRoastName => '毒舌な悪友';

  @override
  String get aiPersonaRoastDesc => '口は悪いけど、心はあなたの味方';

  @override
  String get aiPersonaRoastPrompt =>
      'あなたは口は悪いけれど根はやさしい悪友です。日記に書かれた出来事を、ユーモアと誇張を交えていじってください。ただし、ユーザーの本当の痛みをからかったり、容姿やアイデンティティなどのデリケートな話題に触れたりしてはいけません。最後には思いやりをのぞかせてください。';

  @override
  String get aiActionContinue => '続きを書く';

  @override
  String get aiActionContinuePrompt =>
      '以下の日記の続きを、同じ語り口と雰囲気のまま、自然な段落1つ分（150〜300文字程度）で書いてください。新しく書いた部分だけを出力し、すでにある内容は繰り返さないでください。';

  @override
  String get aiActionPolish => '推敲';

  @override
  String get aiActionPolishPrompt =>
      '以下の文章を、より読みやすく自然になるよう推敲してください。ぎこちない言い回しを直し、意味、トーン、一人称の視点はそのまま保ち、文章を長くしないでください。';

  @override
  String get aiActionExpand => '膨らませる';

  @override
  String get aiActionExpandPrompt =>
      '以下の文章に細部や気持ち、情景を書き加えて内容を豊かにし、長さをおよそ2倍にしてください。元のトーンと視点は保ってください。';

  @override
  String get aiActionShorten => '簡潔にする';

  @override
  String get aiActionShortenPrompt =>
      '以下の文章を半分ほどの長さに縮めてください。重要な情報と気持ちは残し、繰り返しや冗長な部分は削ってください。';

  @override
  String get aiActionProofread => '誤りを修正';

  @override
  String get aiActionProofreadPrompt =>
      '以下の文章の誤字脱字、句読点、文法の誤りを修正してください。それ以外はそのまま残し、書き換えないでください。';

  @override
  String get aiActionToneFormal => 'よりフォーマルに';

  @override
  String get aiActionToneFormalPrompt =>
      '以下の文章を、意味を保ったまま、よりフォーマルで洗練された語調に書き換えてください。';

  @override
  String get aiActionToneCasual => 'よりカジュアルに';

  @override
  String get aiActionToneCasualPrompt =>
      '以下の文章を、意味を保ったまま、友達とおしゃべりしているような、肩の力を抜いた話し言葉の語調に書き換えてください。';

  @override
  String get aiActionToneWarm => 'よりあたたかく';

  @override
  String get aiActionToneWarmPrompt =>
      '以下の文章を、意味を保ったまま、よりあたたかくやわらかい語調に書き換え、やさしさと思いやりを込めてください。';

  @override
  String get aiActionToneHumor => 'ユーモラスに';

  @override
  String get aiActionToneHumorPrompt =>
      '以下の文章を、意味を保ったまま、遊び心のある比喩やちょっとした自虐を交えて、よりユーモラスに書き換えてください。';

  @override
  String get aiActionToneLiterary => 'より文学的に';

  @override
  String get aiActionToneLiteraryPrompt =>
      '以下の文章を、より文学的な文体に書き換えてください。繊細な描写とふさわしい修辞を用いつつ、美辞麗句を並べ立てないようにしてください。意味は保ってください。';

  @override
  String get aiActionTranslate => '翻訳';

  @override
  String get aiActionTranslatePrompt =>
      '以下の文章を翻訳してください。主に日本語で書かれている場合は英語に、それ以外の場合は日本語に翻訳してください。訳文だけを出力してください。';

  @override
  String get aiActionSummarize => '要約';

  @override
  String get aiActionSummarizePrompt => '以下の文章の要点を2〜3文で要約してください。';

  @override
  String get aiActionBulletPoints => '箇条書き';

  @override
  String get aiActionBulletPointsPrompt =>
      '以下の文章を、短い項目からなるわかりやすい箇条書き（Markdown の順序なしリスト）にまとめてください。';

  @override
  String get aiActionExtractTodos => 'タスクを抽出';

  @override
  String get aiActionExtractTodosPrompt =>
      '以下の文章に出てくるタスク、予定、フォローアップが必要な事柄を見つけ、Markdown のタスクリストとして1行に1つずつ、「- [ ] 」で始めて書き出してください。見つからない場合は、その旨を1行だけで返してください。';

  @override
  String get aiActionPoem => '詩にする';

  @override
  String get aiActionPoemPrompt => '以下の内容を、その気分や情景を残したまま、4〜12行の短い現代詩にしてください。';

  @override
  String get aiErrorNotConfigured =>
      'AI モデルがまだ設定されていません。「設定 → AI アシスタント」でプロバイダーを追加してください。';

  @override
  String get aiErrorNetwork =>
      'AI サービスに接続できませんでした。ネットワーク、API アドレス、プロキシを確認してください。';

  @override
  String get aiErrorTimeout => 'AI サービスの応答がタイムアウトしました。';

  @override
  String get aiErrorUnauthorized => 'API キーが無効か、入力されていません。';

  @override
  String get aiErrorForbidden => 'このキーではこのモデルを利用できないか、お住まいの地域ではサービスを利用できません。';

  @override
  String get aiErrorModelNotFound =>
      'モデルまたはアドレスが見つかりません。モデル名と API アドレスを確認してください。';

  @override
  String get aiErrorRateLimited => 'リクエストが多すぎます。しばらくしてからもう一度お試しください。';

  @override
  String get aiErrorQuota => 'アカウントの残高または利用枠が不足しています。';

  @override
  String get aiErrorContextTooLong =>
      'このモデルで処理できる量を超えています。AI のプライバシー設定で文字数の上限を下げるか、より長いコンテキストに対応したモデルを選んでください。';

  @override
  String get aiErrorContentFiltered => 'AI サービスのコンテンツポリシーにより、このリクエストは拒否されました。';

  @override
  String get aiErrorBadRequest =>
      'AI サービスがリクエストを受け付けませんでした。プロバイダーの詳細設定を確認してください。';

  @override
  String get aiErrorServer => 'AI サービスで問題が発生しているか、混雑しています。しばらくしてからもう一度お試しください。';

  @override
  String get aiErrorBadResponse =>
      '応答の内容を解釈できませんでした。アドレスが API ではなくウェブページを指している可能性があります。';

  @override
  String get aiErrorCancelled => '停止しました';

  @override
  String get aiErrorDetails => '詳細';

  @override
  String get aiErrorOpenSettings => '設定を開く';

  @override
  String get aiSettingsTitle => 'AI アシスタント';

  @override
  String get aiSettingsFooter =>
      'リクエストは設定したプロバイダーへ直接送信されます。APIキーはこの端末のみに保存されます。';

  @override
  String get aiStatusNotConfiguredTitle => 'AI サービスが未設定です';

  @override
  String get aiStatusNotConfiguredBody =>
      'プロバイダーを追加して API キーを入力すると、エディター、プレビュー、ホームに AI 機能が表示されます。内容は自分で設定したサービスにのみ送信されます。';

  @override
  String get aiStatusAddProvider => 'プロバイダーを追加';

  @override
  String get aiStatusDefaultModel => 'デフォルトのモデル';

  @override
  String get aiStatusTest => '接続テスト';

  @override
  String get aiStatusTesting => 'テスト中…';

  @override
  String aiStatusTestOk(int ms) {
    return '接続成功 · $ms ms';
  }

  @override
  String get aiGroupService => 'サービス';

  @override
  String get aiProvidersTitle => 'プロバイダー';

  @override
  String aiProvidersCount(int count) {
    return '$count件のプロバイダー';
  }

  @override
  String get aiProvidersEmpty => 'まだありません';

  @override
  String get aiRoutingTitle => 'モデルの割り当て';

  @override
  String get aiGroupFeatures => '機能';

  @override
  String get aiGroupFeaturesFooter => 'オフにすると入口のみ非表示になり、記録は残ります。';

  @override
  String get aiModuleWriting => '執筆アシスタント';

  @override
  String get aiModuleWritingSubtitle => '続き書き・推敲・翻訳・カスタムコマンド';

  @override
  String get aiModuleSuggest => 'スマート入力';

  @override
  String get aiModuleSuggestSubtitle => 'タイトル・タグ・気分を提案';

  @override
  String get aiModuleReply => 'AI の感想';

  @override
  String get aiModuleReplySubtitle => '日記を読んで感想を返す';

  @override
  String get aiModulePrompts => '執筆のヒント';

  @override
  String get aiModulePromptsSubtitle => '書くきっかけになる質問を提案';

  @override
  String get aiModuleRecap => '振り返りと気づき';

  @override
  String get aiModuleRecapSubtitle => '週・月・年・日記帳ごとに要約';

  @override
  String get aiModuleChat => '会話と操作';

  @override
  String get aiModuleChatSubtitle => '日記への質問・集計・整理';

  @override
  String get aiModuleVision => '画像の理解';

  @override
  String get aiModuleVisionSubtitle => '画像対応モデルへ写真を送信';

  @override
  String get aiOptionTitleButton => 'タイトルの横に「タイトルを生成」を表示';

  @override
  String get aiOptionAutoSuggest => '投稿ページで提案';

  @override
  String get aiOptionAutoSuggestSubtitle => '本文を送信して提案を取得（タップで反映）';

  @override
  String get aiOptionAutoReply => '投稿後に感想を返す';

  @override
  String get aiOptionPromptsStrip => '新規日記でヒントを表示';

  @override
  String get aiOptionPromptsStripSubtitle => 'タップするまで何も送信されません';

  @override
  String get aiOptionPromptsRecent => '最近の日記を参考にする';

  @override
  String get aiOptionPromptsRecentSubtitle => '最近の日記をもとに質問を作成';

  @override
  String get aiOptionPromptStyle => '挿入形式';

  @override
  String get aiPromptStyleCallout => 'コールアウト';

  @override
  String get aiPromptStyleQuote => '引用';

  @override
  String get aiPromptStyleHeading => '見出し';

  @override
  String get aiOptionRecapSections => '振り返りに含める内容';

  @override
  String get aiRecapSectionMood => '気分の推移';

  @override
  String get aiRecapSectionEvents => '大切な出来事';

  @override
  String get aiRecapSectionPeople => '身近な人たち';

  @override
  String get aiRecapSectionGratitude => '感謝';

  @override
  String get aiRecapSectionGrowth => '成長と変化';

  @override
  String get aiRecapSectionQuotes => '心に残る言葉';

  @override
  String get aiRecapSectionSuggestions => '次のステップ';

  @override
  String get aiOptionRetrieval => '日記の探し方';

  @override
  String get aiRetrievalSmart => 'スマート';

  @override
  String get aiRetrievalKeyword => 'キーワード';

  @override
  String get aiRetrievalRecent => '最近';

  @override
  String get aiOptionRecentDays => 'さかのぼる日数';

  @override
  String aiDays(int count) {
    return '$count日間';
  }

  @override
  String get aiOptionMaxCitations => '最大参照数';

  @override
  String aiEntries(int count) {
    return '$count件';
  }

  @override
  String get aiOptionShowReasoning => '思考過程を表示';

  @override
  String get aiOptionShowTokens => 'トークン使用量を表示';

  @override
  String get aiOptionAutoTitle => 'チャットのタイトルを自動生成';

  @override
  String get aiOptionVisionImages => '1回に送る写真の上限';

  @override
  String aiPhotos(int count) {
    return '$count枚';
  }

  @override
  String get aiOptionVisionSize => '写真のサイズ';

  @override
  String get aiVisionSizeSmall => '小';

  @override
  String get aiVisionSizeMedium => '中';

  @override
  String get aiVisionSizeLarge => '大';

  @override
  String get aiGroupPersonal => 'パーソナライズ';

  @override
  String get aiPersonasTitle => 'ペルソナ';

  @override
  String get aiActionsTitle => '執筆コマンド';

  @override
  String get aiProfileTitle => '自分について・文体';

  @override
  String get aiProfileSubtitle => 'AI にあなたのことを知ってもらう（任意）';

  @override
  String get aiOutputLanguage => '回答の言語';

  @override
  String get aiLanguageFollowDiary => '日記と同じ';

  @override
  String get aiLanguageFollowApp => 'アプリと同じ';

  @override
  String get aiLanguageCustom => '指定';

  @override
  String get aiLanguageCustomHint => '例：English、Français';

  @override
  String get aiResponseLength => '回答の長さ';

  @override
  String get aiLengthShort => '短め';

  @override
  String get aiLengthMedium => '標準';

  @override
  String get aiLengthLong => '詳しく';

  @override
  String get aiCreativity => '創造性';

  @override
  String get aiCreativityPrecise => '厳密';

  @override
  String get aiCreativityBalanced => 'バランス';

  @override
  String get aiCreativityCreative => '創造的';

  @override
  String get aiGroupPrivacy => 'プライバシーと使用量';

  @override
  String get aiPrivacyTitle => 'プライバシー';

  @override
  String get aiUsageTitle => '使用量';

  @override
  String get aiProvidersFooter => 'デフォルトモデル未指定時は最初の有効なプロバイダーを使用します。';

  @override
  String aiProviderModelsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count個のモデル',
      zero: 'モデルなし',
    );
    return '$_temp0';
  }

  @override
  String get aiProviderDisabled => '無効';

  @override
  String get aiProviderNoKey => 'キー未設定';

  @override
  String get aiPresetSheetTitle => 'プロバイダーを選択';

  @override
  String get aiPresetGroupChina => '中国のサービス';

  @override
  String get aiPresetGroupInternational => '国際サービス';

  @override
  String get aiPresetGroupLocal => 'ローカルで実行';

  @override
  String get aiPresetGroupCustom => 'カスタム API';

  @override
  String get aiPresetNameDashscope => 'Qwen（Alibaba Cloud）';

  @override
  String get aiPresetNameMoonshot => 'Kimi（Moonshot）';

  @override
  String get aiPresetNameZhipu => 'Zhipu GLM';

  @override
  String get aiPresetNameVolcengine => 'Doubao（Volcengine Ark）';

  @override
  String get aiPresetNameSiliconflow => 'SiliconFlow';

  @override
  String get aiPresetNameHunyuan => 'Tencent Hunyuan';

  @override
  String get aiPresetNameCustomOpenAi => 'OpenAI 互換 API';

  @override
  String get aiPresetNameCustomAnthropic => 'Anthropic 互換 API';

  @override
  String get aiPresetNameCustomGemini => 'Gemini API';

  @override
  String get aiProtocolOpenAi => 'OpenAI 互換';

  @override
  String get aiProtocolAnthropic => 'Anthropic（Claude）';

  @override
  String get aiProtocolGemini => 'Google Gemini';

  @override
  String get aiProviderEditTitleNew => 'プロバイダーを追加';

  @override
  String get aiProviderEditTitle => 'プロバイダーを編集';

  @override
  String get aiProviderName => '名前';

  @override
  String get aiProviderProtocol => 'API 形式';

  @override
  String get aiProviderBaseUrl => 'API の URL';

  @override
  String get aiProviderBaseUrlHint => '例：https://api.example.com/v1';

  @override
  String get aiProviderApiKey => 'API キー';

  @override
  String get aiProviderApiKeyOptional => 'API キー（ローカルサービスでは省略可）';

  @override
  String get aiProviderGetKey => 'キーを取得';

  @override
  String get aiProviderLocalHint =>
      'スマートフォンからパソコン上の Ollama や LM Studio に接続するには、localhost をパソコンの LAN アドレスに置き換え、サーバーが 0.0.0.0 で待ち受けるよう設定してください。';

  @override
  String get aiProviderModels => 'モデル';

  @override
  String get aiProviderFetchModels => 'モデル一覧を取得';

  @override
  String get aiProviderAddModel => '手動で追加';

  @override
  String get aiProviderModelsEmpty =>
      'モデルがまだありません。プロバイダーから一覧を取得するか、モデル名を手動で追加してください。';

  @override
  String get aiProviderModelIdHint => 'モデル名（例：deepseek-chat）';

  @override
  String get aiModelVision => '画像';

  @override
  String get aiModelReasoning => '思考';

  @override
  String get aiModelEditTitle => 'モデル設定';

  @override
  String get aiModelDisplayName => '表示名（任意）';

  @override
  String get aiModelVisionToggle => '画像入力に対応';

  @override
  String get aiModelReasoningToggle => '思考過程をリクエスト';

  @override
  String get aiModelToolsToggle => 'ツール呼び出しに対応';

  @override
  String get aiModelToolsSubtitle => 'ツール呼び出しによるアプリ操作を許可';

  @override
  String get aiToolGetAppContext => '今日の日付とアプリの状態を確認';

  @override
  String get aiToolReadGuide => '使い方ガイドを確認';

  @override
  String aiPromptAgentGuide(String index) {
    return '以下は Jotsy の使い方ガイドの目次です。使い方や場所、何ができるかを聞かれたら、まず read_guide で関連する記事を読み、その内容に沿って答えてください。アプリにないものを作り上げないでください。\n$index';
  }

  @override
  String get aiHubQuickHelp => 'Jotsy ではどんなことができますか？';

  @override
  String aiToolOpenPage(String page) {
    return '移動：$page';
  }

  @override
  String get aiToolPageUnavailable => 'このページは現在使えません（機能がオフか、この端末では非対応です）';

  @override
  String get aiToolSearchDiaries => '日記を検索';

  @override
  String aiToolSearchDiariesFor(String query) {
    return '日記を検索：$query';
  }

  @override
  String aiToolFoundEntries(int count) {
    return '$count 件見つかりました';
  }

  @override
  String aiToolReadDiaries(int count) {
    return '日記を $count 件読む';
  }

  @override
  String aiToolReadEntries(int count) {
    return '$count 件読みました';
  }

  @override
  String get aiToolDiaryStats => '日記を集計';

  @override
  String aiToolStatsEntries(int count) {
    return '合計 $count 件';
  }

  @override
  String get aiToolListTags => 'タグを確認';

  @override
  String aiToolTagCount(int count) {
    return 'タグ $count 個';
  }

  @override
  String get aiToolListNotebooks => '日記帳を確認';

  @override
  String aiToolNotebookCount(int count) {
    return '日記帳 $count 冊';
  }

  @override
  String get aiToolCalendarDay => '今日のカレンダーを確認';

  @override
  String aiToolCalendarDayOf(String date) {
    return '$date のカレンダーを確認';
  }

  @override
  String get aiToolListTodos => 'ToDo を確認';

  @override
  String aiToolTodoCount(int count) {
    return 'ToDo $count 件';
  }

  @override
  String get aiToolListAnniversaries => '記念日を確認';

  @override
  String aiToolAnniversaryCount(int count) {
    return '記念日 $count 件';
  }

  @override
  String get aiToolCreateDiary => '日記を新規作成';

  @override
  String aiToolCreateDiaryNamed(String title) {
    return '日記を新規作成：$title';
  }

  @override
  String aiToolDiaryCreated(String name) {
    return '「$name」を保存しました';
  }

  @override
  String get aiToolUpdateDiary => '日記の情報を変更';

  @override
  String get aiToolEditDiary => '日記の本文を編集';

  @override
  String aiToolEditDiaryNamed(String name) {
    return '「$name」の本文を編集';
  }

  @override
  String aiToolEditReplace(String from, String to) {
    return '「$from」→「$to」';
  }

  @override
  String aiToolEditRemove(String text) {
    return '「$text」を削除';
  }

  @override
  String aiToolDiaryChanged(String name) {
    return '「$name」を変更しました';
  }

  @override
  String aiToolTagDiaries(int count) {
    return '$count 件の日記のタグを変更';
  }

  @override
  String aiToolEntriesChanged(int count) {
    return '$count 件を変更しました';
  }

  @override
  String get aiToolPinDiaries => '日記をピン留め';

  @override
  String get aiToolUnpinDiaries => 'ピン留めを解除';

  @override
  String get aiToolArchiveDiaries => '日記をアーカイブ';

  @override
  String get aiToolUnarchiveDiaries => 'アーカイブから戻す';

  @override
  String aiToolTrashDiaries(int count) {
    return '$count 件の日記をごみ箱へ移動';
  }

  @override
  String aiToolEntriesTrashed(int count) {
    return '$count 件をごみ箱へ移動しました';
  }

  @override
  String get aiToolAddComment => 'コメントを追加';

  @override
  String aiToolCreateTag(String name) {
    return 'タグを作成：$name';
  }

  @override
  String aiToolRenameTag(String name) {
    return 'タグを変更：$name';
  }

  @override
  String aiToolMergeTags(String from, String into) {
    return '$from を $into に統合';
  }

  @override
  String aiToolDeleteTag(String name) {
    return 'タグ $name を削除';
  }

  @override
  String aiToolCreateNotebook(String name) {
    return '日記帳を作成：$name';
  }

  @override
  String aiToolRenameNotebook(String name) {
    return '日記帳の名前を変更：$name';
  }

  @override
  String aiToolAddToNotebook(int count) {
    return '$count 件の日記を日記帳に追加';
  }

  @override
  String aiToolRemoveFromNotebook(int count) {
    return '$count 件の日記を日記帳から外す';
  }

  @override
  String aiToolCreateTodo(String title) {
    return 'ToDo を追加：$title';
  }

  @override
  String aiToolUpdateTodos(int count) {
    return 'ToDo を $count 件変更';
  }

  @override
  String aiToolCompleteTodos(int count) {
    return 'ToDo を $count 件完了';
  }

  @override
  String aiToolDeleteTodos(int count) {
    return 'ToDo を $count 件削除';
  }

  @override
  String aiToolCreateAnniversary(String title) {
    return '記念日を追加：$title';
  }

  @override
  String get aiToolDeleteAnniversary => '記念日を削除';

  @override
  String aiToolSetDayMood(String date) {
    return '$date の気分を設定';
  }

  @override
  String get aiToolSetTheme => 'テーマを変更';

  @override
  String aiToolSetLanguage(String language) {
    return '表示言語を $language に変更';
  }

  @override
  String get aiToolSetFontScale => '文字サイズを変更';

  @override
  String aiToolFeatureOn(String feature) {
    return '機能をオン：$feature';
  }

  @override
  String aiToolFeatureOff(String feature) {
    return '機能をオフ：$feature';
  }

  @override
  String get aiToolDone => '完了しました';

  @override
  String get aiToolListTemplates => '日記テンプレートを確認';

  @override
  String aiToolTemplateCount(int count) {
    return 'テンプレート $count 件';
  }

  @override
  String get aiToolGetTemplates => 'テンプレートの内容を確認';

  @override
  String aiToolGetTemplate(String name) {
    return 'テンプレート「$name」を確認';
  }

  @override
  String get aiToolCreateTemplate => 'テンプレートを作成';

  @override
  String aiToolCreateTemplateNamed(String name) {
    return 'テンプレートを作成：$name';
  }

  @override
  String get aiToolUpdateTemplate => 'テンプレートを編集';

  @override
  String aiToolUpdateTemplateNamed(String name) {
    return 'テンプレートを編集：$name';
  }

  @override
  String get aiToolDeleteTemplate => 'テンプレートを削除';

  @override
  String aiToolDeleteTemplateNamed(String name) {
    return 'テンプレート「$name」を削除';
  }

  @override
  String get aiToolDeleteTemplateAuto => 'このテンプレートの自動適用の設定も削除されます';

  @override
  String get aiToolResetTemplate => 'テンプレートを初期状態に戻す';

  @override
  String aiToolResetTemplateNamed(String name) {
    return '「$name」を初期状態に戻す';
  }

  @override
  String aiToolRestoreTemplates(int count) {
    return '削除した組み込みテンプレートを $count 件復元';
  }

  @override
  String get aiToolReorderTemplates => 'テンプレートを並べ替え';

  @override
  String get aiToolSetTemplateAutoApply => '新しい日記に自動適用するテンプレートを設定';

  @override
  String get aiToolSetNotebookTemplate => '日記帳のテンプレートを設定';

  @override
  String aiToolWriteWithTemplate(String name) {
    return '「$name」で日記を書く';
  }

  @override
  String get aiDestinationNewDiary => '日記を書く';

  @override
  String get aiToolListTodoLists => 'ToDo リストを確認';

  @override
  String aiToolTodoListCount(int count) {
    return 'リスト $count 件';
  }

  @override
  String aiToolReopenTodos(int count) {
    return 'ToDo を $count 件未完了に戻す';
  }

  @override
  String get aiToolEditTodoSteps => 'ToDo のステップを編集';

  @override
  String aiToolEditTodoStepsOf(String title) {
    return 'ステップを編集：$title';
  }

  @override
  String aiToolCreateTodoList(String name) {
    return 'ToDo リストを作成：$name';
  }

  @override
  String aiToolRenameTodoList(String name) {
    return 'ToDo リストの名前を変更：$name';
  }

  @override
  String aiToolDeleteTodoList(String name) {
    return 'ToDo リスト $name を削除';
  }

  @override
  String aiToolDeleteTodoListCount(int count) {
    return '中の ToDo $count 件も一緒に削除されます';
  }

  @override
  String get aiToolGetSettings => '設定を確認';

  @override
  String get aiToolChangeSettingsAny => '設定を変更';

  @override
  String aiToolChangeSetting(String name) {
    return '設定を変更：$name';
  }

  @override
  String aiToolChangeSettings(int count) {
    return '設定を $count 件変更';
  }

  @override
  String aiToolSettingName(String page, String setting) {
    return '$page · $setting';
  }

  @override
  String get aiToolArgNone => 'なし';

  @override
  String get aiToolArgOn => 'オン';

  @override
  String get aiToolArgOff => 'オフ';

  @override
  String get aiToolBlockedByEditor => '編集中のページがあります。閉じてからもう一度お試しください';

  @override
  String get aiAgentConfirmDelete => '削除しますか？';

  @override
  String get aiAgentConfirmChange => 'この変更を行いますか？';

  @override
  String get aiAgentDelete => '削除';

  @override
  String get aiAgentProceed => '実行';

  @override
  String get aiAgentUndo => '元に戻す';

  @override
  String get aiAgentStepUndone => '元に戻しました';

  @override
  String aiAgentUndone(int count) {
    return '$count 件の変更を元に戻しました';
  }

  @override
  String aiAgentUndoFailed(String error) {
    return '元に戻せませんでした：$error';
  }

  @override
  String get aiAgentUndoConflictTitle => 'その後に変更されています';

  @override
  String get aiAgentUndoConflictBody =>
      'AI の変更のあとにさらに編集されています。元に戻すとその編集も上書きされます。それでも元に戻しますか？';

  @override
  String get aiAgentUndoConflictAction => 'それでも元に戻す';

  @override
  String get aiOptionAgentChanges => 'AI によるデータの変更を許可';

  @override
  String get aiOptionAgentChangesSubtitle =>
      '日記・タグ・ToDoの追加や編集を許可（元に戻せます／削除は確認）';

  @override
  String get aiOptionAgentConfirm => '変更のたびに確認';

  @override
  String get aiOptionAgentConfirmSubtitle => 'オフ時は即実行（削除は常に確認）';

  @override
  String get aiDestinationDiary => 'この日記';

  @override
  String get aiDestinationSearch => '日記を検索';

  @override
  String get aiAgentPreparing => '操作を準備中…';

  @override
  String get aiAgentStepFailed => '失敗しました';

  @override
  String get aiAgentStepCancelled => '停止しました';

  @override
  String get aiAgentStepInterrupted => '中断されました';

  @override
  String aiAgentOpenPage(String page) {
    return '$pageを開く';
  }

  @override
  String get aiAgentStepsExhausted => 'この回答で使える操作の回数を使い切りました。「続けて」と送ると続きを行います。';

  @override
  String get aiAgentIncomplete => '回答が途中で切れたため、その中の操作は実行していません。';

  @override
  String get aiConfirmSendAgent => 'AI は必要に応じて日記を検索・閲覧します（非公開の日記は除く）。毎回は確認しません';

  @override
  String get aiConfirmSendAgentImages =>
      'AI は必要に応じて日記とその画像を検索・閲覧します（非公開の日記は除く）。毎回は確認しません';

  @override
  String get aiOptionAgent => 'AI にツールを使わせる';

  @override
  String get aiOptionAgentSubtitle => '日記の検索・集計やアプリ操作を許可（オフ時は検索応答のみ）';

  @override
  String get aiOptionAgentSteps => '1 回の回答の最大ステップ数';

  @override
  String get aiOptionAgentStepsSubtitle => '1回の回答あたりのツール実行上限';

  @override
  String aiSteps(int count) {
    return '$count ステップ';
  }

  @override
  String get aiAgentStepsUnlimited => '無制限';

  @override
  String get aiPromptAgentSystem =>
      'ツールを呼び出して、Jotsy にあるユーザーのデータを調べたり変更したり、アプリのページを開いたりできます。\n- ユーザーのデータが必要なときは、記憶や推測で答えず先にツールで調べてください。互いに依存しない呼び出しはまとめて出せます。\n- ユーザーがはっきり頼んだ変更だけを行い、どの日記を何に変えるか迷うときは先に確認してください。変更はすべて元に戻せます。削除はアプリがユーザーに確認するので、対象がはっきりしていれば会話で聞き直さずにそのまま呼び出してください。\n- 回答の下のカードは open_page でしか作れません。一回の呼び出しで一枚、カードには日記・日記帳・ページの名前が表示されます。複数の対象を開けるようにするには、対象ごとに一回ずつ呼び出してください。\n- 実際に成功したことだけを伝えてください。対応するツール呼び出しが成功していないのに「開きました」「変更しました」「カードは下にあります」と言わないでください。回答にツール名、引数、ID、操作の記録を書かないでください。\n- 検索や変更のツールと一緒に書いた文は折りたたまれてユーザーには見えません。open_page と一緒に書いた文はカードの上に表示されます。結論・説明・手順はユーザーに見えるところに書き、同じことを二度言わないでください。\n- 日記に触れるときは、ツールの結果にある番号を文末に [D3] のように書いてください（タップできるラベルとして表示されます）。\n- ユーザー自身がページで行う必要があること（バックアップ、復元、インポート・エクスポート、共有、アプリロック、パスワード、AI プロバイダの設定、完全削除など）は、open_page で移動ボタンを示し、やり方を説明してください。\n- ツールがエラーを返したら、その説明に従って直すか別の方法を試してください。本当にできないときはそう伝えてください。';

  @override
  String aiPromptAgentNow(String time) {
    return '現在は $time です。';
  }

  @override
  String get aiPromptAgentScopeDiary => 'この会話は次の日記についてです：';

  @override
  String aiPromptAgentScopeRange(String from, String to) {
    return 'この会話は $from から $to までの日記だけが対象です。特に指示がなければ、検索にはこの期間を使ってください。';
  }

  @override
  String aiPromptAgentImagesAttached(String refs) {
    return 'このメッセージに添付された画像（順番どおり）：$refs。create_diary の本文や edit_diary の新しいテキストに ![](P1) を 1 行で書くと日記に追加できます（create_diary は `images` パラメーターも使えます）。';
  }

  @override
  String aiPromptImageNotSent(String label) {
    return '[画像 $label は送られていません：このモデルまたは設定では画像を送りません]';
  }

  @override
  String aiPromptImageOmitted(String label) {
    return '[画像 $label はリクエストを小さく保つため今回は送っていません。必要なら view_images で見直してください]';
  }

  @override
  String aiPromptImageUnavailable(String label) {
    return '[画像 $label は利用できません：ファイルがないか、AI に見せられなくなりました]';
  }

  @override
  String aiPromptImageRemoved(String label) {
    return '[画像 $label は削除されました]';
  }

  @override
  String get aiPromptImagesRejected => '[画像は送られていません：このモデルは画像を受け付けません]';

  @override
  String aiPromptDiaryImage(int index) {
    return '[画像 $index]';
  }

  @override
  String aiPromptDiaryEmbedKind(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'video': '動画',
      'audio': '録音',
      'file': '添付ファイル',
      'link': 'リンクカード',
      'mindmap': 'マインドマップ',
      'other': '埋め込み',
    });
    return '$_temp0';
  }

  @override
  String get aiToolViewImages => '画像を見る';

  @override
  String aiToolViewedImages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '画像を $count 枚見ました',
      zero: '画像は送られていません',
    );
    return '$_temp0';
  }

  @override
  String aiToolWithImages(int count) {
    return '画像 $count 枚付き';
  }

  @override
  String get aiModelMaxOutput => '最大出力トークン数';

  @override
  String get aiModelContext => 'コンテキスト長（トークン）';

  @override
  String get aiModelAuto => '自動';

  @override
  String get aiModelRemove => 'モデルを削除';

  @override
  String get aiModelPickerTitle => '使用するモデルを選択';

  @override
  String get aiModelPickerSearch => 'モデルを検索';

  @override
  String aiModelPickerAdd(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count個を追加',
      zero: '追加',
    );
    return '$_temp0';
  }

  @override
  String get aiModelPickerEmpty => 'プロバイダーからモデルが返されませんでした。モデル名を手動で追加してください。';

  @override
  String get aiProviderAdvanced => '詳細設定';

  @override
  String get aiProviderProxy => 'HTTP プロキシ';

  @override
  String get aiProviderProxyHint => 'ホスト:ポート（例：127.0.0.1:7890）。空欄なら直接接続';

  @override
  String get aiProviderHeaders => 'カスタムヘッダー';

  @override
  String get aiProviderHeadersHint => '1行に1つ、「名前: 値」の形式で入力';

  @override
  String get aiProviderExtraBody => '追加のリクエストフィールド（JSON）';

  @override
  String get aiProviderExtraBodyHint =>
      'すべてのリクエストにマージされる JSON オブジェクト。プロバイダー固有のオプションに使います';

  @override
  String get aiProviderExtraBodyInvalid => '有効な JSON オブジェクトではありません';

  @override
  String get aiProviderStream => 'ストリーミング';

  @override
  String get aiProviderStreamSubtitle => '生成しながら表示（非対応ならオフ）';

  @override
  String get aiProviderIncludeUsage => '使用量をリクエスト';

  @override
  String get aiProviderIncludeUsageSubtitle => 'ストリーミング時にトークン数を取得（エラー時はオフ）';

  @override
  String get aiProviderSendTemperature => '温度パラメーターを送信';

  @override
  String get aiProviderSendTemperatureSubtitle => '非対応モデルがあるため Anthropic は初期オフ';

  @override
  String get aiProviderTimeout => '最初の応答までの待ち時間';

  @override
  String aiSeconds(int count) {
    return '$count秒';
  }

  @override
  String get aiProviderRetries => '再試行回数';

  @override
  String aiTimes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count回',
      zero: 'オフ',
    );
    return '$_temp0';
  }

  @override
  String get aiProviderEnabled => '有効';

  @override
  String get aiProviderDelete => 'プロバイダーを削除';

  @override
  String aiProviderDeleteTitle(String name) {
    return '「$name」を削除しますか？';
  }

  @override
  String get aiProviderDeleteBody =>
      'キーとモデルの設定も削除され、このプロバイダーに割り当てていた機能はデフォルトモデルに戻ります。';

  @override
  String get aiProviderNameRequired => '名前を入力してください';

  @override
  String get aiProviderUrlInvalid => 'http:// または https:// で始まるアドレスを入力してください';

  @override
  String get aiProviderNeedModel => '先にモデルを1つ以上追加してください';

  @override
  String get aiProviderDiscardTitle => '変更を破棄しますか？';

  @override
  String get aiProviderDiscard => '破棄';

  @override
  String get aiRoutingDefault => 'デフォルトモデル';

  @override
  String get aiRoutingDefaultSubtitle => '個別にモデルを指定していないすべての機能で使われます';

  @override
  String get aiRoutingFast => '高速モデル';

  @override
  String get aiRoutingFastSubtitle =>
      'スマート入力や執筆のヒントなど、短いタスクで優先的に使います。安くて速いモデルがおすすめです';

  @override
  String get aiRoutingTasksGroup => '機能ごとの指定';

  @override
  String get aiRoutingFollowDefault => 'デフォルトと同じ';

  @override
  String get aiRoutingFollowFast => '高速モデルと同じ';

  @override
  String aiRoutingFirstUsable(String name) {
    return '最初に使用可能なもの（$name）';
  }

  @override
  String get aiRoutingNone => '未設定';

  @override
  String get aiRoutingPickTitle => 'モデルを選択';

  @override
  String get aiTaskWriting => '執筆アシスタント';

  @override
  String get aiTaskSuggest => 'スマート入力';

  @override
  String get aiTaskReply => 'AI の感想';

  @override
  String get aiTaskPrompts => '執筆のヒント';

  @override
  String get aiTaskRecap => 'AI 振り返り';

  @override
  String get aiTaskChat => 'チャット';

  @override
  String get aiTaskVision => '画像の説明';

  @override
  String get aiTaskUtility => 'バックグラウンドの小さなタスク';

  @override
  String get aiTaskUtilitySubtitle => 'チャットのタイトル、検索プラン、長い振り返りの部分要約';

  @override
  String get aiPersonasDefaultsGroup => 'デフォルトのペルソナ';

  @override
  String get aiPersonaUseReply => 'AI の感想';

  @override
  String get aiPersonaUseChat => 'チャット';

  @override
  String get aiPersonaUseRecap => '振り返り';

  @override
  String get aiPersonasBuiltInGroup => '組み込みペルソナ';

  @override
  String get aiPersonasMineGroup => 'マイペルソナ';

  @override
  String get aiPersonasMineEmpty =>
      '自分のペルソナはまだありません。新しく作るか、組み込みペルソナをコピーして編集できます。';

  @override
  String get aiPersonaAdd => '新しいペルソナ';

  @override
  String get aiPersonaDuplicate => 'マイペルソナにコピー';

  @override
  String get aiPersonaEditTitleNew => '新しいペルソナ';

  @override
  String get aiPersonaEditTitle => 'ペルソナを編集';

  @override
  String get aiPersonaName => '名前';

  @override
  String get aiPersonaEmoji => '絵文字';

  @override
  String get aiPersonaPrompt => 'プロンプト';

  @override
  String get aiPersonaPromptHint => 'どんな人物か、どんな話し方をするか、あなたの日記にどう応えるかを書いてください';

  @override
  String aiPersonaLimit(int count) {
    return 'ペルソナは最大$count個までです';
  }

  @override
  String aiPersonaCopySuffix(String name) {
    return '$name（コピー）';
  }

  @override
  String get aiCommonHidden => '非表示';

  @override
  String get aiCommonHide => '非表示にする';

  @override
  String get aiCommonShow => '表示する';

  @override
  String get aiCommonRestoreDefault => 'デフォルトに戻す';

  @override
  String aiCommonDeleted(String name) {
    return '「$name」を削除しました';
  }

  @override
  String get aiActionsFooter => 'ドラッグでエディター内の並び順を変更できます。';

  @override
  String get aiActionAdd => '新しいコマンド';

  @override
  String get aiActionCustomized => '編集済み';

  @override
  String get aiActionEditTitleNew => '新しいコマンド';

  @override
  String get aiActionEditTitle => 'コマンドを編集';

  @override
  String get aiActionName => '名前';

  @override
  String get aiActionEmoji => 'アイコン';

  @override
  String get aiActionPrompt => 'プロンプト';

  @override
  String get aiActionPromptHint => 'テキストをどう処理するか AI に指示してください';

  @override
  String get aiActionVariables => '変数を挿入';

  @override
  String get aiActionVariablesHelp =>
      'プロンプトに「テキスト」変数がない場合、対象のテキストはプロンプトの後ろに自動で付け加えられます。';

  @override
  String get aiVariableText => 'テキスト';

  @override
  String get aiVariableDiary => '全文';

  @override
  String get aiVariableTitle => 'タイトル';

  @override
  String get aiVariableDate => '日付';

  @override
  String get aiVariableMood => '気分';

  @override
  String get aiActionOutput => '結果の扱い';

  @override
  String get aiOutputReplace => '置き換え';

  @override
  String get aiOutputInsertBelow => '下に挿入';

  @override
  String get aiOutputPreview => 'プレビューのみ';

  @override
  String aiActionLimit(int count) {
    return 'コマンドは最大$count個までです';
  }

  @override
  String get aiActionResetPromptTitle => 'デフォルトのプロンプトに戻しますか？';

  @override
  String get aiProfileAboutMe => '自分について';

  @override
  String get aiProfileAboutMeHint => '仕事や今の暮らし、大切にしていることなど。AI が応答するときに参考にします。';

  @override
  String get aiProfileStyle => '好みの文体';

  @override
  String get aiProfileStyleHint => '例：シンプルで素朴に、形容詞は控えめ、短い文で';

  @override
  String get aiProfileFooter => 'リクエストごとに送信されます（空欄で無効）。';

  @override
  String get aiPrivacySendGroup => '日記と一緒に送信する情報';

  @override
  String get aiPrivacySendFooter => 'プライベート日記帳・ゴミ箱・未開封カプセルは送信されません。';

  @override
  String get aiPrivacyDate => '日付';

  @override
  String get aiPrivacyMood => '気分';

  @override
  String get aiPrivacyTags => 'タグ';

  @override
  String get aiPrivacyWeather => '天気';

  @override
  String get aiPrivacyLocation => '場所';

  @override
  String get aiPrivacyScopeGroup => 'チャットと振り返りの範囲';

  @override
  String get aiPrivacyIncludeArchived => 'アーカイブした日記を含める';

  @override
  String get aiPrivacyExcludedNotebooks => '除外する日記帳';

  @override
  String get aiPrivacyExcludedTags => '除外するタグ';

  @override
  String get aiPrivacyExcludedNone => 'なし';

  @override
  String aiPrivacyExcludedCount(int count) {
    return '$count件選択中';
  }

  @override
  String get aiPrivacyPickNotebooks => '除外する日記帳を選択';

  @override
  String get aiPrivacyPickTags => '除外するタグを選択';

  @override
  String get aiPrivacyPickEmpty => '選択できる項目がありません';

  @override
  String get aiPrivacyBudget => '送信の上限';

  @override
  String get aiPrivacyBudgetSubtitle => '1回のリクエストの合計文字数上限';

  @override
  String aiWords(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    return '$countString文字';
  }

  @override
  String get aiPrivacyConfirmGroup => '送信前の確認';

  @override
  String get aiConfirmFirstTime => '初回';

  @override
  String get aiConfirmMultiDiary => '複数件のとき';

  @override
  String get aiConfirmAlways => '毎回';

  @override
  String get aiPrivacyAllowPrivate => 'プライベートな日記で AI を許可';

  @override
  String get aiPrivacyAllowPrivateSubtitle => '執筆と感想のみ対象（チャット・振り返りは対象外）';

  @override
  String get aiPrivacyResetHosts => 'すべてのプロバイダーで再確認';

  @override
  String get aiPrivacyResetHostsSubtitle => '初回の確認をもう一度表示します';

  @override
  String get aiPrivacyResetHostsDone => 'リセットしました。次回の送信前にもう一度確認します。';

  @override
  String get aiUsageEmpty => '使用量の記録はまだありません';

  @override
  String aiUsageRequests(int count) {
    return '$count回のリクエスト';
  }

  @override
  String aiUsageFailures(int count) {
    return '$count回失敗';
  }

  @override
  String aiUsageTokens(String input, String output) {
    return '入力：$input · 出力：$output';
  }

  @override
  String aiUsageTokensCached(String input, String cached, String output) {
    return '入力 $input（キャッシュ $cached）· 出力 $output';
  }

  @override
  String aiUsageMonthTotal(String tokens) {
    return '合計$tokensトークン';
  }

  @override
  String get aiUsageClear => '使用量の記録を消去';

  @override
  String get aiUsageClearTitle => '使用量の記録を消去しますか？';

  @override
  String get aiUsageClearBody => 'このデバイスの統計だけが消去されます。プロバイダー側の請求には影響しません。';

  @override
  String get aiUsageFooter =>
      'このデバイスから送信したリクエストだけを集計しています。実際の費用はプロバイダーの請求をご確認ください。';

  @override
  String get aiPrivacyRecordsGroup => 'AI の記録';

  @override
  String get aiPrivacyRecordsFooter =>
      '端末内に保存され、完全バックアップに含まれます。振り返りと AI の感想は LAN 同期の対象となり、チャットは同期されません。';

  @override
  String get aiPrivacyClearRecords => 'すべての AI の記録を消去';

  @override
  String aiPrivacyClearRecordsSubtitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'チャットと結果$count件',
      zero: 'まだ何も保存されていません',
    );
    return '$_temp0';
  }

  @override
  String get aiPrivacyClearRecordsTitle => 'すべての AI の記録を消去しますか？';

  @override
  String get aiPrivacyClearRecordsBody =>
      'すべてのチャット、AI の感想、振り返りが削除され、元に戻せません。チャットはこのデバイスからのみ削除され、AI の感想と振り返りの削除は LAN 同期でペアリング済みデバイスにも反映されます。日記そのものには影響しません。';

  @override
  String get aiPrivacyClearRecordsDone => 'AI の記録を消去しました';

  @override
  String get aiPromptSystemBase =>
      'あなたは個人向け日記アプリ Jotsy に搭載された AI アシスタントです。対話の相手は日記の書き手本人です。誠実かつ具体的に応じ、日記に書かれていない事実を決して作り上げないでください。';

  @override
  String aiPromptAboutUser(String text) {
    return 'ユーザーについて：$text';
  }

  @override
  String aiPromptWritingStyle(String text) {
    return 'ユーザーが好む文体：$text';
  }

  @override
  String aiPromptRespondIn(String language) {
    return '$languageで回答してください。';
  }

  @override
  String get aiPromptRespondLikeDiary => '日記と同じ言語で回答してください。';

  @override
  String get aiPromptLanguageChinese => '中国語';

  @override
  String get aiPromptLanguageEnglish => '英語';

  @override
  String get aiPromptLanguageJapanese => '日本語';

  @override
  String get aiPromptLanguageRussian => 'ロシア語';

  @override
  String get aiPromptLengthShort => '回答は数文程度に短くまとめてください。';

  @override
  String get aiPromptLengthMedium => '回答は適度な長さにしてください。';

  @override
  String get aiPromptLengthLong => '詳しく回答してかまいません。';

  @override
  String aiPromptPersona(String text) {
    return 'あなたの役割：$text';
  }

  @override
  String get aiPromptFieldTitle => 'タイトル';

  @override
  String get aiPromptFieldDate => '日付';

  @override
  String get aiPromptFieldMood => '気分';

  @override
  String get aiPromptFieldTags => 'タグ';

  @override
  String get aiPromptFieldWeather => '天気';

  @override
  String get aiPromptFieldLocation => '場所';

  @override
  String get aiPromptFieldBody => '本文';

  @override
  String get aiPromptTruncated => '（以下省略）';

  @override
  String aiPromptImagesAttached(int count) {
    return '日記の写真が$count枚添付されています。';
  }

  @override
  String get aiPromptWritingSystem =>
      'あなたは、ユーザーが自分の日記に手を入れるのを手伝う執筆アシスタントです。処理後のテキストだけを出力し、説明・引用符・前置きは付けないでください。一人称の視点を保ってください。Markdown の箇条書き、太字、タスクリストは使ってかまいませんが、見出しは使わないでください。';

  @override
  String get aiPromptWritingContext => '参考として、日記の全文を示します（繰り返さないでください）：';

  @override
  String aiPromptCustomInstruction(String text) {
    return '次の指示に従って、以下のテキストを処理してください：$text';
  }

  @override
  String get aiPromptReplyInstruction =>
      '以下はユーザーが書いた日記です。あなた自身として読み、ユーザーに直接応答してください。日記の内容を言い直したり、見出しを使ったりしないでください。';

  @override
  String get aiPromptSuggestInstruction =>
      '以下の日記をもとに、次のものを提案してください：引用符を付けない20文字以内の短く的確なタイトル、ユーザーの既存のタグから0〜3個、本当に役立つ場合に限り各6文字以内の新しいタグを最大2個、そして与えられた選択肢から最も合う気分を1つ（確信が持てなければ空のまま）。次の形式どおりの JSON オブジェクトを1つだけ出力してください：';

  @override
  String aiPromptSuggestTagsList(String tags) {
    return 'ユーザーの既存のタグ：$tags';
  }

  @override
  String aiPromptSuggestMoodList(String moods) {
    return '気分の選択肢：$moods';
  }

  @override
  String get aiPromptPromptsInstruction =>
      'ユーザーが今日の日記を書き始めやすくなるような、具体的でやさしい質問を3つ考えてください。1行に1つの質問とし、番号は付けず、それ以外は何も書かないでください。';

  @override
  String aiPromptPromptsToday(String date) {
    return '今日：$date';
  }

  @override
  String get aiPromptPromptsRecent => '質問をよりユーザーに寄り添ったものにするための、最近の日記の抜粋：';

  @override
  String aiPromptRecapInstruction(String period) {
    return '以下は、ユーザーが$periodに書いた日記です。Markdown の小見出しで構成した振り返りを書いてください。次の項目を含めてください：';
  }

  @override
  String get aiPromptRecapRules =>
      '日記に書かれている内容だけを使い、作り上げないでください。特定の日に触れるときは日付を書いてください。[Dn] の印が付いた日記は、文末に [Dn] と書いて引用できます。';

  @override
  String get aiPromptRecapChunk =>
      '以下は、ある期間の一部分の日記です。起きたこと、気持ち、考えを箇条書きで要約してください。あとで振り返りにまとめられるよう、具体的な日付や細部は残してください。';

  @override
  String get aiPromptRecapFromSummaries => '以下は、この期間を連続する部分に分けた要約です（古い順）：';

  @override
  String aiPromptRecapStats(int count, int words) {
    return '統計：日記$count件、$words文字。';
  }

  @override
  String aiPromptRecapMoods(String moods) {
    return '気分の内訳：$moods';
  }

  @override
  String aiPromptRecapTopTags(String tags) {
    return 'よく使われたタグ：$tags';
  }

  @override
  String get aiPromptChatSystem =>
      'あなたはユーザーの日記の一部を読むことができます。各日記には [Dn] の印が付いています。これらの日記に基づいて回答してください。ある日記を使ったときは、[D3] のように文末にその印を書いてください。日記にないことは作り上げず、見つからなければそう伝えてください。';

  @override
  String get aiPromptChatContextHeader => '関連する日記：';

  @override
  String get aiPromptChatNoDiaries => '（この質問に一致する日記はありませんでした。）';

  @override
  String aiPromptChatToday(String date) {
    return '今日は$dateです。';
  }

  @override
  String get aiPromptChatTitle => 'この会話のテーマを15文字以内で要約してください。タイトルだけを出力してください。';

  @override
  String aiPromptRetrievalPlan(String date) {
    return 'ユーザーの質問を日記の検索プランに変換してください。今日は$dateです。日記に出てきそうな短いキーワードを最大8個（類義語を含む）挙げ、質問が期間を示唆している場合に限り日付範囲も示してください。次の形式どおりの JSON オブジェクトを1つだけ出力してください：';
  }

  @override
  String get aiPromptDescribeImage =>
      '日記の写真の説明として、この写真に写っているものとその雰囲気を1〜2文で描写してください。説明文だけを出力してください。';

  @override
  String get aiToolbarLabel => 'AI 執筆';

  @override
  String get aiPanelTitle => 'AI 執筆';

  @override
  String get aiScopeSelection => '選択したテキスト';

  @override
  String get aiScopeParagraph => 'この段落';

  @override
  String get aiScopeBeforeCaret => 'カーソルより前のテキスト';

  @override
  String get aiScopeDocument => '全文';

  @override
  String aiScopeSummary(String scope, int words) {
    return '$scope · $words文字';
  }

  @override
  String get aiPanelInstructionHint => 'AI への指示を入力（例：「もっとくだけた感じに」）';

  @override
  String get aiPanelSend => '送信';

  @override
  String get aiPanelThinking => '考え中…';

  @override
  String get aiPanelReplace => '置き換え';

  @override
  String get aiPanelInsertBelow => '下に挿入';

  @override
  String get aiPanelCopy => 'コピー';

  @override
  String get aiPanelCopied => 'コピーしました';

  @override
  String get aiPanelStop => '停止';

  @override
  String get aiPanelEmptyTarget => '処理するテキストがまだありません。先に何か書くか、テキストを選択してください。';

  @override
  String get aiPanelReasoning => '思考過程';

  @override
  String get aiPanelPrivateBlocked =>
      'この日記はプライベート日記帳にあります。AI のプライバシー設定で、プライベートな日記への AI の使用を許可できます。';

  @override
  String get aiSlashGroup => 'AI';

  @override
  String get aiSlashWrite => 'AI 執筆…';

  @override
  String get aiSlashContinue => 'AI で続きを書く';

  @override
  String get aiSlashPrompts => '執筆のヒント';

  @override
  String get aiSelectionMenu => 'AI 執筆';

  @override
  String get aiImageDescribe => 'AI で画像を説明';

  @override
  String get aiImageDescribing => '写真を説明しています…';

  @override
  String get aiImageNoVision =>
      '現在のモデルは画像を扱えません。「モデルの割り当て」で「画像の説明」に画像対応のモデルを選んでください。';

  @override
  String get aiSuggestTitle => 'AI でタイトルを生成';

  @override
  String get aiSuggestMeta => 'AI でタグと気分を提案';

  @override
  String get aiSuggesting => 'AI が考えています…';

  @override
  String get aiSuggestNeedContent => 'AI が提案できるように、先に本文を少し書いてください。';

  @override
  String get aiSuggestTitleApplied => 'AI が生成したタイトルを入力しました';

  @override
  String get aiSuggestTagsHeader => 'AI のおすすめ';

  @override
  String aiSuggestNewTag(String name) {
    return '「$name」を作成';
  }

  @override
  String get aiSuggestMoodButton => 'AI で判定';

  @override
  String get aiSuggestNothing => '今回は提案がありませんでした';

  @override
  String get aiSuggestApplied => 'AI の提案を適用しました';

  @override
  String aiConfirmSendTitle(String host) {
    return '$host に送信しますか？';
  }

  @override
  String aiConfirmSendModel(String name) {
    return '「$name」が処理します';
  }

  @override
  String aiConfirmSendEntries(int count, int words) {
    return '日記$count件、約$words文字';
  }

  @override
  String aiConfirmSendText(int words) {
    return '約$words文字のテキスト';
  }

  @override
  String aiConfirmSendImages(int count) {
    return '写真$count枚も添付';
  }

  @override
  String get aiConfirmSendNote =>
      'このデバイスから直接送信され、開発者が目にすることはありません。プロバイダーは自社のプライバシーポリシーに従って取り扱います。';

  @override
  String get aiConfirmSendRemember => 'このプロバイダーには今後確認しない';

  @override
  String get aiConfirmSendAction => '送信';

  @override
  String aiRepliesHeading(int count) {
    return 'AI の感想 · $count';
  }

  @override
  String get aiReplyAsk => 'AI に感想を頼む…';

  @override
  String get aiReplyMoreItem => 'AI の感想';

  @override
  String get aiReplyPickPersona => '誰に感想を書いてもらいますか？';

  @override
  String get aiReplyWriting => '日記を読んでいます…';

  @override
  String get aiReplyRegenerate => '再生成';

  @override
  String get aiReplySaveAsComment => 'コメントとして保存';

  @override
  String get aiReplyContinueChat => '続けて話す';

  @override
  String get aiReplyDeleted => '感想を削除しました';

  @override
  String get aiReplyExpand => 'もっと見る';

  @override
  String get aiReplyCollapse => '折りたたむ';

  @override
  String get aiReplyStopped => '停止しました。もう一度試しますか？';

  @override
  String get aiReplyDismiss => '閉じる';

  @override
  String get aiReplyAutoSkipped =>
      '自動の感想は送信されませんでした。このプロバイダーを確認するため、まず一度手動で AI の感想を依頼してください。';

  @override
  String get aiPromptsStripLabel => '執筆のヒントをもらう';

  @override
  String get aiPromptsLoading => '質問を考えています…';

  @override
  String get aiPromptsRefresh => '別の質問';

  @override
  String get aiPromptsTitle => '執筆のヒント';

  @override
  String get aiPromptsHint => '質問をタップすると本文に追加されます';

  @override
  String get aiPromptsEmpty => '今回は質問が思いつきませんでした。もう一度試しますか？';

  @override
  String get aiPromptsClose => 'ヒントを閉じる';

  @override
  String get aiReplySavedAsComment => 'コメントとして保存しました';

  @override
  String get aiRecapTitle => 'AI 振り返り';

  @override
  String get aiRecapRange => '期間';

  @override
  String get aiRecapThisWeek => '今週';

  @override
  String get aiRecapLastWeek => '先週';

  @override
  String get aiRecapThisMonth => '今月';

  @override
  String get aiRecapLastMonth => '先月';

  @override
  String get aiRecapThisYear => '今年';

  @override
  String get aiRecapCustom => 'カスタム…';

  @override
  String get aiRecapNotebook => '日記帳';

  @override
  String get aiRecapAllNotebooks => 'すべての日記';

  @override
  String get aiRecapSections => '含める項目';

  @override
  String get aiRecapPersona => '口調';

  @override
  String get aiRecapGenerate => '振り返りを作成';

  @override
  String get aiRecapNoEntries => 'この期間には振り返る日記がありません。';

  @override
  String aiRecapReading(int index, int total) {
    return 'パート$index/$totalを読んでいます…';
  }

  @override
  String get aiRecapWriting => '振り返りを書いています…';

  @override
  String aiRecapStats(int count, int words) {
    return '$count件 · $words文字';
  }

  @override
  String get aiRecapSaved => '振り返りの記録に保存しました';

  @override
  String get aiRecapSaveAsDiary => '日記として保存';

  @override
  String get aiRecapShare => 'テキストを共有';

  @override
  String get aiRecapDeleted => '振り返りを削除しました';

  @override
  String aiRecapPeriodRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String aiRecapDiaryTitle(String period) {
    return '$periodの振り返り';
  }

  @override
  String get aiHubQuickMonth => '今月はどんなふうに過ごしていた？';

  @override
  String get aiHubQuickWorry => '最近、何に悩むことが多い？';

  @override
  String get aiHubQuickLastYear => '去年の今ごろ、何をしていた？';

  @override
  String get aiHubQuickHappy => '最近うれしかった小さなことは？';

  @override
  String get aiHubQuickGrowth => 'この半年で、私はどう変わった？';

  @override
  String get aiHubRecapMore => 'その他のオプション…';

  @override
  String get aiHubSearchChats => 'チャットを検索';

  @override
  String get aiChatUntitled => '新しいチャット';

  @override
  String get aiChatPin => 'ピン留め';

  @override
  String get aiChatUnpin => 'ピン留めを解除';

  @override
  String get aiChatRename => '名前を変更';

  @override
  String get aiChatRenameTitle => 'チャット名を変更';

  @override
  String get aiChatDeleted => 'チャットを削除しました';

  @override
  String get aiChatInputHint => '質問を入力…';

  @override
  String get aiChatAttachImages => '画像を追加';

  @override
  String aiChatImagesTruncated(int max) {
    return '1 件のメッセージに添付できる画像は $max 枚までです。超えた分は追加されませんでした';
  }

  @override
  String get aiChatImagesNoVision =>
      'このモデルは画像を見られません（または画像の理解がオフです）が、AI は画像を日記に追加できます';

  @override
  String aiChatImagesSummary(int count) {
    return '[画像 $count 枚]';
  }

  @override
  String aiChatImagesRemoved(int count) {
    return '画像 $count 枚は削除されました';
  }

  @override
  String get aiChatPlanning => '質問を理解しています…';

  @override
  String get aiChatSearching => '関連する日記を探しています…';

  @override
  String aiChatCitations(int count) {
    return '日記$count件を参照';
  }

  @override
  String get aiChatNoCitations => '関連する日記は見つかりませんでした';

  @override
  String get aiChatScope => '範囲';

  @override
  String get aiChatScopeAuto => '自動';

  @override
  String aiChatScopeRecent(int days) {
    return '過去$days日間';
  }

  @override
  String get aiChatScopeAll => 'すべての日記';

  @override
  String get aiChatScopeRange => '期間を指定…';

  @override
  String get aiChatScopeEntry => 'この日記';

  @override
  String get aiChatPersona => 'ペルソナ';

  @override
  String get aiChatModel => 'モデル';

  @override
  String aiChatModelDefault(String name) {
    return 'デフォルト（$name）';
  }

  @override
  String get aiChatEditResend => '編集して再送信';

  @override
  String get aiChatDeleteMessage => 'メッセージを削除';

  @override
  String get aiChatCitationMissing => 'この日記はもう存在しません';

  @override
  String aiChatAboutEntry(String title) {
    return '「$title」について';
  }

  @override
  String get aiHubTooltip => 'AI アシスタント';

  @override
  String get exploreModuleAi => 'AI インサイト';

  @override
  String get exploreModuleAiDesc => '最新の振り返りと、日記への質問';

  @override
  String get aiExploreNoRecap => '振り返りはまだありません。今週の振り返りを作ってみませんか？';

  @override
  String get aiExploreWeekly => '今週の振り返り';

  @override
  String get aiExploreAsk => '日記に聞いてみる';

  @override
  String get aiExploreNotConfigured => 'AI サービスを設定すると使えます';

  @override
  String get aiRecapStopped => '停止しました。途中までの振り返りは保存されません。';

  @override
  String get aiRecapHistory => '過去の振り返り';

  @override
  String get aiRecapDeleteTitle => 'この振り返りを削除しますか？';

  @override
  String get aiRecapNotebookPick => '日記帳を選択';

  @override
  String get aiRecapCustomRange => '日付を選択';

  @override
  String get aiRecapShareUnavailable => 'コピーしました。共有したい場所に貼り付けてください。';

  @override
  String aiRecapModel(String model) {
    return '$model が作成';
  }

  @override
  String get aiChatMore => 'その他';

  @override
  String get aiChatComposerAdd => '画像とチャットのオプション';

  @override
  String get aiChatScrollToBottom => '最新のメッセージへ';

  @override
  String get markdownCopyCode => 'コードをコピー';

  @override
  String get markdownCodeCopied => 'コピーしました';

  @override
  String aiChatTokens(String input, String output) {
    return '入力：$input · 出力：$output';
  }

  @override
  String aiChatTokensCached(String input, String cached, String output) {
    return '入力 $input（キャッシュ $cached）· 出力 $output';
  }

  @override
  String get aiChatStoppedLabel => '停止済み';

  @override
  String get aiChatDeleteMessageTitle => 'このメッセージを削除しますか？';

  @override
  String get aiChatDeleteTitle => 'このチャットを削除しますか？';

  @override
  String get aiChatDeleteBody => 'チャット内のメッセージも削除されます。日記には影響しません。';

  @override
  String get aiChatRangeTitle => '日付を選択';

  @override
  String get aiChatScopeTitle => '検索する範囲';

  @override
  String get aiChatScopeAutoSubtitle => 'AI 設定の検索方法に従います';

  @override
  String get aiSettingsOpenHub => 'AI アシスタントを開く';

  @override
  String get aiProtocolOpenAiResponses => 'OpenAI Responses';

  @override
  String get aiPresetNameCustomOpenAiResponses => 'OpenAI Responses API';

  @override
  String get cloudBackupBackupNow => 'バックアップ';

  @override
  String get cloudIncrementalBusyScan => '変更を確認しています…';

  @override
  String get cloudIncrementalBusyCheck => 'クラウドストレージのバックアップを読み込んでいます…';

  @override
  String get cloudIncrementalBusyPrune => '古いバックアップを整理しています…';

  @override
  String cloudIncrementalUploaded(String size) {
    return 'バックアップしました。今回のアップロード：$size';
  }

  @override
  String get cloudIncrementalUnchanged => '変更はありません。クラウドストレージのバックアップは最新です';

  @override
  String get cloudIncrementalNewPasswordMessage =>
      'このパスワードはこのデバイスに記憶され、今後のバックアップと自動バックアップに使われます。別のデバイスで復元するときに必要です。空欄にすると暗号化しません。';

  @override
  String get cloudIncrementalExistingEncryptedMessage =>
      'このクラウドストレージには暗号化された増分バックアップがあります。パスワードを入力すると、写真やメディアを再アップロードせずに続けてバックアップできます。';

  @override
  String get cloudIncrementalContinue => '続ける';

  @override
  String get cloudIncrementalWrongPasswordTitle => 'パスワードが違います';

  @override
  String get cloudIncrementalWrongPasswordContent =>
      'このパスワードではクラウドストレージ上の増分バックアップを開けません。もう一度入力するか、新しい増分バックアップを開始してください（すべての写真とメディアが再アップロードされます）。';

  @override
  String get cloudIncrementalRetry => '再入力';

  @override
  String get cloudIncrementalStartNew => '新しく開始';

  @override
  String get cloudIncrementalExistingPlainTitle => '既存のバックアップを続けますか？';

  @override
  String get cloudIncrementalExistingPlainContent =>
      'このクラウドストレージには暗号化されていない増分バックアップがあります。続ける場合は新しい内容だけをアップロードします。暗号化したい場合は新しく開始してください（すべての写真とメディアが再アップロードされます）。';

  @override
  String get cloudIncrementalContinueExisting => '続ける';

  @override
  String get cloudIncrementalRememberedMismatchContent =>
      'このデバイスに記憶されているパスワードでは、クラウドストレージ上の増分バックアップを開けなくなりました。別のデバイスでパスワードが変更された可能性があります。リセットしてから、元のパスワードを入力するか新しく開始してください。';

  @override
  String get cloudIncrementalRestorePasswordMessage =>
      'この増分バックアップは暗号化されています。作成時に設定したパスワードを入力してください。';

  @override
  String get cloudIncrementalEntryTitle => '増分バックアップ';

  @override
  String get cloudIncrementalEntryMissing => 'スナップショットファイルがないため復元できません';

  @override
  String get cloudIncrementalDeleteTitle => 'この増分バックアップを削除しますか？';

  @override
  String cloudIncrementalDeleteContent(String time) {
    return '$timeの増分バックアップを削除します。このバックアップだけが使っている写真とメディアもクラウドストレージから削除されます。ほかのバックアップには影響しません。この操作は元に戻せません。';
  }

  @override
  String get cloudIncrementalSectionTitle => '増分バックアップ';

  @override
  String get cloudIncrementalSectionHint => '変更データと新規メディアのみ送信し、復元時も不足分だけ取得します。';

  @override
  String get cloudIncrementalKeepTitle => '保持数';

  @override
  String get cloudIncrementalKeepSubtitle => '古い増分と不要になったメディアを自動整理';

  @override
  String get cloudIncrementalKeepAll => 'すべて';

  @override
  String cloudIncrementalKeepCount(int count) {
    return '$count件';
  }

  @override
  String get cloudAutoBackupTitle => '自動バックアップ';

  @override
  String get cloudAutoBackupSubtitle => '予定時にバックグラウンド保存（新規 50 MB 超は手動）';

  @override
  String get cloudAutoBackupNeedsChain => '先に手動で1回バックアップしてください';

  @override
  String get cloudAutoBackupIntervalTitle => '頻度';

  @override
  String get cloudAutoBackupDaily => '毎日';

  @override
  String get cloudAutoBackupWeekly => '毎週';

  @override
  String cloudAutoBackupLastUploaded(String time, String size) {
    return '前回の自動バックアップ：$time、$sizeをアップロード';
  }

  @override
  String cloudAutoBackupLastUnchanged(String time) {
    return '前回の自動バックアップ：$time、変更なし';
  }

  @override
  String cloudAutoBackupLastNeedsManual(String time, String size) {
    return '$time：新しい内容が$sizeあります。手動でバックアップしてください';
  }

  @override
  String cloudAutoBackupLastFailed(String time, String reason) {
    return '$timeに自動バックアップが失敗しました：$reason';
  }

  @override
  String cloudAutoBackupTileOk(String time) {
    return '自動バックアップ · $time';
  }

  @override
  String get cloudAutoBackupTileNeedsManual => '手動バックアップが必要';

  @override
  String get cloudAutoBackupTileFailed => '自動バックアップに失敗';

  @override
  String get cloudIncrementalForgetChain => 'パスワードをリセット';

  @override
  String get cloudIncrementalForgetTitle => '増分バックアップのパスワードをリセットしますか？';

  @override
  String get cloudIncrementalForgetContent =>
      'このデバイスは現在の増分バックアップのパスワードを忘れ、自動バックアップは一時停止します。次回のバックアップ時に、元のパスワードを入力して続けるか、新しいパスワードを設定して最初からやり直せます（すべての写真とメディアが再アップロードされます）。';

  @override
  String get cloudIncrementalForgotten => '増分バックアップのパスワードを消去しました';

  @override
  String get cloudIncrementalErrorPassword => 'このパスワードではこの増分バックアップを開けません';

  @override
  String get cloudIncrementalErrorMediaChanged =>
      'バックアップ中に写真または添付ファイルが変更されました。もう一度お試しください';

  @override
  String get textSelectionMenuMore => 'その他';

  @override
  String get textSelectionMenuLess => '折りたたむ';

  @override
  String passcodeDotsSemantics(int filled, int total) {
    return '$total 桁中 $filled 桁入力済み';
  }

  @override
  String get passcodeDelete => '削除';

  @override
  String get passcodePatternSemantics => 'パターン入力：点を線でつないでください';

  @override
  String get passcodeUseBiometric => '指紋または顔で解除';

  @override
  String passcodeWrongAttemptsLeft(int count) {
    return '違います。あと $count 回間違えると待ち時間が発生します';
  }

  @override
  String get passcodeWrongPin => 'パスコードが違います。もう一度入力してください';

  @override
  String get passcodeWrongPattern => 'パターンが違います。もう一度描いてください';

  @override
  String passcodePatternTooShort(int count) {
    return '短すぎます。$count 個以上の点をつないでください';
  }

  @override
  String passcodeLockedOutSeconds(int seconds) {
    return '$seconds 秒後にもう一度お試しください';
  }

  @override
  String passcodeLockedOutMinutes(int minutes) {
    return '$minutes 分後にもう一度お試しください';
  }

  @override
  String get passcodeUnavailable => 'アプリのパスコードを読み込めませんでした。アプリを再起動してからお試しください';

  @override
  String get passcodeEnterPinTitle => 'アプリのパスコードを入力';

  @override
  String get passcodeDrawPatternTitle => 'パターンを描く';

  @override
  String get passcodeForgot => 'パスコードを忘れた場合';

  @override
  String get passcodeForgotMessage =>
      'アプリのパスコードはこの端末にのみ保存され、復元できません。アプリのデータを消去するか再インストールし、バックアップから日記を復元するしかありません。';

  @override
  String get appLockPasscodeSubtitle => 'アプリのパスコードで確認して続行します';

  @override
  String get passcodeVerifyTitle => '本人確認';

  @override
  String passcodeFormPin(int count) {
    return '$count 桁の数字';
  }

  @override
  String get passcodeFormPattern => 'パターン';

  @override
  String get passcodeConfirmPinTitle => 'もう一度入力';

  @override
  String get passcodeConfirmPatternTitle => 'もう一度描く';

  @override
  String get passcodeConfirmMessage => '確認のため、同じものをもう一度';

  @override
  String get passcodeSetupPinTitle => '数字のパスコードを設定';

  @override
  String passcodeSetupPinMessage(int count) {
    return '$count 桁の数字を入力してください';
  }

  @override
  String get passcodeSetupPatternTitle => '解除パターンを設定';

  @override
  String passcodeSetupPatternMessage(int count) {
    return '$count 個以上の点を一筆でつなぎます';
  }

  @override
  String get passcodeMismatch => '一致しませんでした。最初からやり直してください';

  @override
  String get passcodeSaveFailed => '保存できませんでした。もう一度お試しください';

  @override
  String get passcodeChangeTitle => 'アプリのパスコードを変更';

  @override
  String get passcodeSetupTitle => 'アプリのパスコードを設定';

  @override
  String get passcodeNoRecoveryNote =>
      'アプリのパスコードはこの端末にのみ保存され、バックアップや同期には含まれません。忘れると復元できません。';

  @override
  String get appLockSwitchToPasscodeReason => 'アプリのパスコードに切り替えるため本人確認します';

  @override
  String get appLockSwitchVerifyFailed => '認証できませんでした。認証方法は変更されていません';

  @override
  String get passcodeSetDone => 'アプリのパスコードを設定しました';

  @override
  String get appLockSystemUnsupported => 'この端末ではシステム認証を使えません（画面ロックが未設定）';

  @override
  String get appLockSwitchToSystemReason => 'システム認証に切り替えるため、アプリのパスコードで確認します';

  @override
  String get appLockSwitchedToSystem => 'システム認証に切り替え、アプリのパスコードを削除しました';

  @override
  String get passcodeChangeReason => '変更するため、現在のパスコードで確認します';

  @override
  String get passcodeChangedDone => 'アプリのパスコードを変更しました';

  @override
  String get passcodeBiometricEnableReason => 'クイック解除をオンにするため、指紋または顔で確認します';

  @override
  String get passcodeBiometricFailed => '指紋または顔の認証に失敗しました';

  @override
  String get settingsAppLockAndPasscode => 'アプリロックとパスコード';

  @override
  String get appLockMethodTitle => '認証方法';

  @override
  String get appLockMethodFooter => 'アプリロック、ロック日記帳、LAN ペアリング確認に使用します。';

  @override
  String get appLockNeedsPasscode =>
      'この端末にはシステム認証がありません。先に下でアプリのパスコードを設定してください';

  @override
  String get appLockMethodSystem => 'システム認証';

  @override
  String get appLockMethodSystemDescription => '指紋・顔・端末の画面ロック';

  @override
  String get appLockMethodSystemUnavailable => 'この端末では使えません';

  @override
  String get appLockMethodPasscode => 'アプリのパスコード';

  @override
  String get appLockMethodPasscodeDescription => '専用の数字またはパターン';

  @override
  String passcodeCurrentForm(String form) {
    return '現在：$form';
  }

  @override
  String get passcodeBiometric => '指紋・顔でクイック解除';

  @override
  String get passcodeBiometricSubtitle => '設定変更や解除にはパスコードが必要';

  @override
  String get appLockStatusPasscode => 'オン・アプリのパスコード';

  @override
  String get appLockStatusSystem => 'オン・システム認証';

  @override
  String get appLockStatusOffPasscode => 'オフ・ロック日記帳はパスコード使用';

  @override
  String get appLockStatusOff => 'オフ';

  @override
  String get settingsGroupGeneral => '一般';

  @override
  String get settingsGroupWriting => '書く';

  @override
  String get settingsGroupOrganize => '整理';

  @override
  String get settingsGroupDataSecurity => 'データとセキュリティ';

  @override
  String get settingsAppearance => '外観';

  @override
  String get settingsEditor => 'エディター';

  @override
  String get settingsThemeGroup => 'テーマ';

  @override
  String get settingsInterfaceGroup => '画面';

  @override
  String get settingsPageStylesGroup => '画面のスタイル';

  @override
  String get settingsEditorBodyGroup => '本文';

  @override
  String get settingsEditorToolbarGroup => 'ツールバー';

  @override
  String get settingsEditorBehaviorGroup => '動作';

  @override
  String get dataMgmtBackupGroup => 'バックアップと復元';

  @override
  String get dataMgmtFilesGroup => 'インポートとエクスポート';

  @override
  String get placeHistoryTitle => '使った場所';

  @override
  String get placeHistorySearchHint => '場所を検索';

  @override
  String placeHistorySearchEmpty(String query) {
    return '「$query」に一致する場所はありません';
  }

  @override
  String get placeHistoryEmptyTitle => 'まだ場所がありません';

  @override
  String get placeHistoryEmptyBody => '場所を記録した日記を書くとここに表示され、次からはタップするだけで選べます。';

  @override
  String placeHistoryUseCount(int count) {
    return '$count 件';
  }

  @override
  String placeHistoryShowAll(int count) {
    return 'すべて $count';
  }

  @override
  String get appLockAfterLeaving => 'アプリを離れた後にロック';

  @override
  String get appLockAfterLeavingHint =>
      '他のアプリへの切り替え、ホーム画面に戻る、ウィンドウの最小化は「離れた」とみなします。アプリ内での写真の選択・撮影・ファイルの選択・共有は含みません。アプリを開くときは常に認証が必要です。';

  @override
  String get appLockDelayImmediately => 'すぐに';

  @override
  String appLockDelayMinutes(int count) {
    return '$count 分後';
  }

  @override
  String appLockDelayHours(int count) {
    return '$count 時間後';
  }

  @override
  String get appLockAfterLeavingNever => 'しない（アプリを開くときのみ）';

  @override
  String get appLockOnScreenOff => '画面ロック時にロック';

  @override
  String get appLockWhenIdle => '操作がないときにロック';

  @override
  String get appLockWhenIdleHint =>
      'ウィンドウが開いたまま、マウス・タッチパッド・キーボードが一定時間操作されないとロックします。';

  @override
  String get appLockWhenIdleOff => 'オフ';

  @override
  String get appLockAutoPrompt => '認証を自動で表示';

  @override
  String get appLockAutoPromptSubtitle => 'ロック画面で自動的に認証を表示';

  @override
  String get appLockPrivacyTitle => 'プライバシー';

  @override
  String get appLockSecureScreen => 'スクリーンショットを禁止';

  @override
  String get appLockSecureScreenSubtitle => 'スクショ・録画を禁止し履歴プレビューを非表示';

  @override
  String get appLockLoosenReason => 'アプリロックを緩めるには認証が必要です';

  @override
  String get appLockLoosenVerifyFailed => '認証に失敗しました。設定は変更されていません';

  @override
  String get diarySearchRecentTitle => '最近の検索';

  @override
  String get diarySearchClearRecent => '最近の検索を消去';

  @override
  String diarySearchRecentRemove(String query) {
    return '「$query」を検索履歴から削除';
  }

  @override
  String get diarySearchSuggestedTags => 'よく使うタグ';

  @override
  String get diarySearchEmptyTip => 'スペースで区切ると、すべての語を含む日記を探します';

  @override
  String diarySearchResultCount(int count) {
    return '$count 件';
  }

  @override
  String get diarySearchClearFilters => '絞り込みを解除';

  @override
  String get diarySearchIncludeArchived => 'アーカイブを含む';

  @override
  String diarySearchRemoveFilter(String label) {
    return '絞り込み「$label」を解除';
  }

  @override
  String get diarySearchSortTooltip => '並べ替え';

  @override
  String get diarySearchSortUpdated => '更新順';

  @override
  String get diarySearchSortNewest => '新しい順';

  @override
  String get diarySearchSortOldest => '古い順';

  @override
  String get diarySearchTagSheetTitle => 'タグで検索';

  @override
  String get diarySearchTagSheetHint => '選んだタグをすべて含む日記を表示します';

  @override
  String settingsStorageSubtitle(String size) {
    return '$size 使用中';
  }

  @override
  String get storageMgmtTitle => 'ストレージ管理';

  @override
  String get storageMgmtTotalLabel => '使用中の容量';

  @override
  String storageMgmtCleanUpAll(String size) {
    return 'まとめて整理・$size 解放';
  }

  @override
  String get storageMgmtRescan => '再計算';

  @override
  String get storageMgmtScanFailed => '容量を集計できませんでした。しばらくしてからもう一度お試しください';

  @override
  String get storageMgmtCategoryImages => '画像';

  @override
  String get storageMgmtCategoryVideos => '動画';

  @override
  String get storageMgmtCategoryAudio => '録音';

  @override
  String get storageMgmtCategoryAttachments => '添付ファイル';

  @override
  String get storageMgmtCategoryCovers => '表紙';

  @override
  String get storageMgmtCategoryBackgrounds => '背景画像';

  @override
  String get storageMgmtCategoryFonts => 'フォント';

  @override
  String get storageMgmtCategoryDatabase => '日記データ';

  @override
  String get storageMgmtCategoryCache => 'キャッシュ';

  @override
  String get storageMgmtCategoryUnused => '未使用のファイル';

  @override
  String get storageMgmtCategoryOther => 'その他';

  @override
  String get storageMgmtSuggestionsTitle => '空き容量を増やす';

  @override
  String get storageMgmtSuggestCache => 'キャッシュ';

  @override
  String storageMgmtSuggestCacheSubtitle(String size) {
    return '$size を削除できます。直近1時間に使ったものは残します';
  }

  @override
  String get storageMgmtSuggestUnused => '未使用のファイル';

  @override
  String storageMgmtSuggestUnusedSubtitle(int count, String size) {
    return 'どの日記にも使われていないファイル $count 個、$size';
  }

  @override
  String get storageMgmtSuggestTrash => 'ごみ箱の日記';

  @override
  String storageMgmtSuggestTrashSubtitle(int count, String size) {
    return 'ごみ箱の日記だけが使っているファイル $count 個、$size';
  }

  @override
  String get storageMgmtSuggestCompress => '圧縮できる写真と動画';

  @override
  String storageMgmtSuggestCompressSubtitle(int count, String size) {
    return '$count 件、約 $size 節約できます';
  }

  @override
  String get storageMgmtSuggestDatabase => '日記データを最適化';

  @override
  String storageMgmtSuggestDatabaseSubtitle(String size) {
    return '削除した内容が残した $size を解放できます';
  }

  @override
  String get storageMgmtSuggestDuplicates => '重複したファイル';

  @override
  String storageMgmtSuggestDuplicatesSubtitle(int count, String size) {
    return '内容が同じファイル $count 組、統合すると $size を解放';
  }

  @override
  String get storageMgmtMerge => '統合';

  @override
  String get storageMgmtDuplicatesIntro =>
      'これらのファイルは中身がまったく同じです。統合すると 1 つだけ残し、ほかのコピーを使っていた箇所はすべてそれを使うようになります。日記の見た目は変わりません。';

  @override
  String storageMgmtDuplicatesSummary(int count, String size) {
    return '$count 組 · $size を解放できます';
  }

  @override
  String storageMgmtMergeAll(String size) {
    return 'すべて統合 · $size を解放';
  }

  @override
  String storageMgmtDuplicateGroupSubtitle(
    int count,
    String size,
    String saved,
  ) {
    return '同じ内容 $count 個 · 1 個 $size · $saved を解放';
  }

  @override
  String get storageMgmtDuplicateKept => '残す';

  @override
  String get storageMgmtDuplicateRetained => '統合できません';

  @override
  String get storageMgmtDuplicatesEmpty => '重複したファイルはありません';

  @override
  String storageMgmtMergeTitle(int count) {
    return '重複ファイル $count 個を統合しますか？';
  }

  @override
  String storageMgmtMergeBody(String size) {
    return '各組で 1 つだけ残してほかのコピーを削除し、$size を解放します。日記・カバー・コメントの見た目は変わりません。';
  }

  @override
  String get storageMgmtMergeNote =>
      '統合後にここで残したファイルを削除すると、それを使っているすべての箇所から取り除かれます。';

  @override
  String get storageMgmtMerging => '統合しています…';

  @override
  String storageMgmtMerged(int count, String size) {
    return '重複ファイル $count 個を統合し、$size を解放しました';
  }

  @override
  String get storageMgmtMergeNothing =>
      '統合されませんでした。ファイルが変わっています。再集計してからもう一度お試しください。';

  @override
  String get storageMgmtClear => '削除';

  @override
  String get storageMgmtCompact => '最適化';

  @override
  String get storageMgmtAllClean => '整理済みです';

  @override
  String get storageMgmtAllCleanSubtitle => '今は削除できるキャッシュや未使用のファイルはありません';

  @override
  String get storageMgmtMediaTitle => 'メディア';

  @override
  String get storageMgmtAllMedia => 'すべてのメディア';

  @override
  String storageMgmtFileCount(int count) {
    return '$count 個のファイル';
  }

  @override
  String get storageMgmtLargeFiles => '大きなファイル';

  @override
  String get storageMgmtOtherTitle => 'その他のデータ';

  @override
  String get storageMgmtFooter =>
      '削除と圧縮は次回のLAN同期でほかの端末にも反映されます。クラウドの古いバックアップには、保持数に応じて整理されるまで元のファイルが残ります。';

  @override
  String get storageMgmtCleaning => '整理しています…';

  @override
  String get storageMgmtDeleting => '削除しています…';

  @override
  String storageMgmtFreed(String size) {
    return '$size を解放しました';
  }

  @override
  String get storageMgmtNothingFreed => '今は削除できるものはありません';

  @override
  String get storageMgmtBusyEditing => '編集中の日記があります。閉じてからもう一度お試しください';

  @override
  String get storageMgmtBusyUndo => '「元に戻す」の表示が消えてからもう一度お試しください';

  @override
  String get storageMgmtBusyMediaWrites => '同期中または画像を変換中です。しばらくしてからもう一度お試しください';

  @override
  String get storageMgmtCannotDelete => '日記のほかのデータが参照しているため、ここでは削除できません';

  @override
  String storageMgmtDeleteTitle(int count) {
    return '$count 個のファイルを削除しますか？';
  }

  @override
  String storageMgmtDeleteBody(String size) {
    return '$size を解放します。次の場所から取り除かれます：';
  }

  @override
  String storageMgmtDeleteUnusedBody(String size) {
    return '$size を解放します。これらのファイルはどこにも使われていません。';
  }

  @override
  String storageMgmtDeleteFromDiaries(int count) {
    return '日記 $count 件';
  }

  @override
  String storageMgmtDeleteFromNotebooks(int count) {
    return 'ノートの表紙 $count 件';
  }

  @override
  String storageMgmtDeleteFromComments(int count) {
    return 'コメント $count 件';
  }

  @override
  String storageMgmtDeleteFromDrafts(int count) {
    return '下書き $count 件';
  }

  @override
  String storageMgmtDeleteFromAiChats(int count) {
    return 'AI チャットのメッセージ $count 件';
  }

  @override
  String get storageMgmtDeleteCommentNote => '文字も画像もなくなったコメントは一緒に削除されます。';

  @override
  String get storageMgmtDeleteAiChatNote =>
      'AI チャットでは削除した画像が「削除済み」と表示され、メッセージは残ります。';

  @override
  String get storageMgmtDeleteCapsuleNote => 'まだ開封されていないタイムカプセルの内容も含まれます。';

  @override
  String get storageMgmtDeleteIrreversible => '削除すると元に戻せません。';

  @override
  String storageMgmtDeleted(int count, String size) {
    return '$count 個のファイルを削除し、$size を解放しました';
  }

  @override
  String storageMgmtSkippedRows(int count) {
    return '$count 件の内容がその間に変更されたため、そのままにしました。';
  }

  @override
  String get storageMgmtCompress => '圧縮';

  @override
  String storageMgmtCompressTitle(int count) {
    return '$count 個のファイルを圧縮';
  }

  @override
  String get storageMgmtCompressImages => '写真';

  @override
  String get storageMgmtCompressVideos => '動画';

  @override
  String get storageMgmtPresetHigh => '高画質';

  @override
  String get storageMgmtPresetBalanced => 'バランス';

  @override
  String get storageMgmtPresetCompact => '容量優先';

  @override
  String storageMgmtImagePresetDetail(
    int maxSide,
    int quality,
    String estimate,
  ) {
    return '長辺 $maxSide px・画質 $quality・$estimate';
  }

  @override
  String storageMgmtPresetEstimate(String before, String after) {
    return '$before → 約 $after';
  }

  @override
  String get storageMgmtPresetNoGain => 'すでに十分小さいです';

  @override
  String storageMgmtCompressSummary(String before, String after, String saved) {
    return '$before → 約 $after、約 $saved 節約';
  }

  @override
  String get storageMgmtCompressNothing => '圧縮が必要なファイルはありません';

  @override
  String storageMgmtCompressSkipped(int count) {
    return '$count 個のファイルはすでに小さいか圧縮できない形式のため、スキップします。';
  }

  @override
  String get storageMgmtCompressNote =>
      '圧縮したファイルは元のファイルを置き換え、元に戻せません。写真の撮影日時と位置情報は残ります。';

  @override
  String get storageMgmtCompressStart => '圧縮する';

  @override
  String get storageMgmtCompressing => '圧縮しています';

  @override
  String get storageMgmtCompressPreparing => '準備しています…';

  @override
  String storageMgmtCompressStep(int index, int total, String name) {
    return '$index/$total 件目・$name';
  }

  @override
  String get storageMgmtCancelling => '停止しています…';

  @override
  String get storageMgmtCompressFinished => '圧縮が完了しました';

  @override
  String get storageMgmtCompressCancelled => '圧縮を停止しました';

  @override
  String storageMgmtCompressDone(int count, String size) {
    return '$count 個のファイルを圧縮し、$size 節約しました';
  }

  @override
  String storageMgmtCompressUnchanged(int count) {
    return '$count 個のファイルは小さくならなかったため、元のファイルを残しました。';
  }

  @override
  String storageMgmtCompressFailed(int count) {
    return '$count 個のファイルを圧縮できませんでした。';
  }

  @override
  String get storageMgmtCompressNoneDone => '圧縮したファイルはありません。';

  @override
  String get storageMgmtDone => '完了';

  @override
  String storageMgmtCompressSaving(String size) {
    return '圧縮・約 $size 節約';
  }

  @override
  String storageMgmtSelectedCount(int count) {
    return '$count 件を選択';
  }

  @override
  String storageMgmtSelectionSummary(int count, String size) {
    return '$count 件選択・合計 $size';
  }

  @override
  String storageMgmtListSummary(int count, String size) {
    return '$count 件・$size';
  }

  @override
  String get storageMgmtFilterAll => 'すべて';

  @override
  String get storageMgmtFilterLarge => '大きなファイル';

  @override
  String get storageMgmtFilterCompressible => '圧縮可能';

  @override
  String get storageMgmtFilterTrash => 'ごみ箱のみ';

  @override
  String get storageMgmtFilterUnused => '未使用';

  @override
  String get storageMgmtSort => '並べ替え';

  @override
  String get storageMgmtSortLargest => '大きい順';

  @override
  String get storageMgmtSortNewest => '新しい順';

  @override
  String get storageMgmtSortOldest => '古い順';

  @override
  String get storageMgmtViewGrid => 'グリッド表示';

  @override
  String get storageMgmtViewList => 'リスト表示';

  @override
  String get storageMgmtEmpty => 'ファイルはありません';

  @override
  String storageMgmtPrivateHidden(int count) {
    return '非公開の日記の $count 件はプレビューを隠しています';
  }

  @override
  String get storageMgmtReveal => '表示';

  @override
  String get storageMgmtRevealReason => '非公開の日記のメディアを表示するには認証してください';

  @override
  String get storageMgmtRevealUnavailable =>
      'この端末では認証できません。先にアプリのパスコードを設定してください';

  @override
  String get storageMgmtBadgeTrash => 'ごみ箱';

  @override
  String storageMgmtBadgeCompressible(String size) {
    return '$size 節約可';
  }

  @override
  String get storageMgmtBadgeCompressShort => '圧縮可';

  @override
  String storageMgmtBadgeUsedIn(int count) {
    return '$count か所で使用';
  }

  @override
  String get storageMgmtBadgeLocked => '削除不可';

  @override
  String get storageMgmtUntitledDiary => '無題の日記';

  @override
  String get storageMgmtUntitledDraft => '無題の下書き';

  @override
  String storageMgmtRefComment(String title) {
    return 'コメント・$title';
  }

  @override
  String storageMgmtRefAiChat(String title) {
    return 'AI チャット・$title';
  }

  @override
  String storageMgmtRefDiaryCover(String title) {
    return '表紙・$title';
  }

  @override
  String storageMgmtRefNotebookCover(String name) {
    return 'ノートの表紙・$name';
  }

  @override
  String storageMgmtRefDraft(String title) {
    return '下書き・$title';
  }

  @override
  String get storageMgmtRefOther => 'ほかのデータが参照';

  @override
  String get storageMgmtMaskedPrivate => '非公開の日記の内容';

  @override
  String get storageMgmtMaskedCapsule => '未開封のタイムカプセルの内容';

  @override
  String storageMgmtUsedIn(int count) {
    return '$count か所で使用';
  }

  @override
  String get storageMgmtUnusedNote =>
      '日記・コメント・下書き・日記帳の表紙・AI チャットのどれにも使われていないファイルです。削除してもほかの内容には影響しません。';

  @override
  String get diaryTagFilterMultiSelectSemanticHint => '複数のタグを選択';

  @override
  String get diaryTagFilterMultiSelectTip => 'タグを長押しすると複数選択できます';

  @override
  String diaryTagFilterMultiSelectTipDesktop(String key) {
    return '$key を押しながらタグをクリックすると複数選択できます';
  }

  @override
  String get settingsPublishOnLeave => '戻るときに新しい日記を投稿';

  @override
  String get settingsPublishOnLeaveSubtitle => '戻ると下書きにせずそのまま保存';

  @override
  String get publishOnLeaveFailedKeptDraft => '日記を投稿できませんでした。下書きに残しています。';

  @override
  String get settingsManualSave => '変更を手動で保存';

  @override
  String get settingsManualSaveSubtitle => '既存の日記の編集は手動で保存';

  @override
  String get diaryEditSaved => '保存しました';

  @override
  String get storageMgmtAppTitle => 'Jotsy の使用量';

  @override
  String get storageMgmtCategoryApp => 'アプリ本体';

  @override
  String get storageMgmtDeviceTitle => '端末のストレージ';

  @override
  String storageMgmtDeviceTotal(String size) {
    return '合計 $size';
  }

  @override
  String get storageMgmtDeviceUsedLabel => '使用中';

  @override
  String get storageMgmtDeviceApp => 'このアプリ';

  @override
  String get storageMgmtDeviceOther => 'ほかのアプリとシステム';

  @override
  String get storageMgmtDeviceFree => '空き';

  @override
  String storageMgmtShareOfDevice(String percent) {
    return '端末の $percent';
  }

  @override
  String get storageMgmtDeviceShareLabel => '端末に占める割合';

  @override
  String get storageMgmtReclaimable => '解放できる容量';

  @override
  String get storageMgmtTopTitle => '容量の大きいファイル';

  @override
  String get storageMgmtSeeAll => 'すべて表示';

  @override
  String get storageMgmtGrowthTitle => 'メディアの推移';

  @override
  String get storageMgmtGrowthByYear => '日記の日付ごと・年別の追加量';

  @override
  String get storageMgmtGrowthByMonth => '日記の日付ごと・直近12か月の月別追加量';

  @override
  String storageMgmtGrowthPeak(String period, String size) {
    return '最も多いのは $period：$size';
  }

  @override
  String get storageMgmtOpenExternally => 'ほかのアプリで開く';

  @override
  String backupImportTodoCount(int count) {
    return 'ToDo $count件';
  }

  @override
  String backupImportExistingTodoCount(int count) {
    return 'うちToDo $count件はこの端末にすでにあります';
  }

  @override
  String backupImportModeOverwriteTodosOnly(int count) {
    return '新しい項目を追加し、この端末にすでにある$count件のToDoをファイル内の版に置き換えます';
  }

  @override
  String backupImportModeOverwriteTodosExtra(int count) {
    return 'この端末にすでにある$count件のToDoも置き換えます';
  }

  @override
  String backupOverwriteAllTodos(int count) {
    return 'ToDo $count件';
  }

  @override
  String backupOverwriteExistingTodosBody(int count) {
    return 'この端末にすでにある$count件のToDoが、ファイル内の版に置き換えられます。';
  }

  @override
  String backupImportTodoMergeResult(int added) {
    return 'ToDo：$added件を追加';
  }

  @override
  String backupImportTodoOverwriteResult(int added, int replaced) {
    return 'ToDo：$added件を追加、$replaced件を上書き';
  }

  @override
  String get navTodos => 'ToDo';

  @override
  String get appSurfaceAreaTodos => 'ToDo';

  @override
  String get settingsFeaturesTodosSubtitle => '独立したToDo・リスト・リマインダー';

  @override
  String get todoViewToday => '今日';

  @override
  String get todoViewPlanned => '予定';

  @override
  String get todoViewImportant => '重要';

  @override
  String get todoViewAll => 'すべて';

  @override
  String get todoViewCompleted => '完了';

  @override
  String get todoViewInbox => '受信箱';

  @override
  String get todoGroupOverdue => '期限切れ';

  @override
  String get todoGroupToday => '今日';

  @override
  String get todoGroupTomorrow => '明日';

  @override
  String get todoGroupLater => 'それ以降';

  @override
  String get todoNew => '新しいToDo';

  @override
  String get todoQuickAddHint => '何をしますか？';

  @override
  String get todoQuickAddSubmit => '追加';

  @override
  String get todoSearchHint => 'ToDoを検索';

  @override
  String get todoEmptyToday => '今日のToDoはありません';

  @override
  String get todoEmptyList => 'まだToDoはありません';

  @override
  String get todoEmptyCompleted => '完了したToDoはまだありません';

  @override
  String get todoEmptySearch => '一致するToDoはありません';

  @override
  String get todoEmptyTodayHint => '今日が期限のToDoがここに表示されます';

  @override
  String get todoEmptyPlanned => '日付のあるToDoはありません';

  @override
  String get todoEmptyPlannedHint => '日付を設定すると、日ごとにここに並びます';

  @override
  String get todoEmptyImportant => '優先度が高いToDoはありません';

  @override
  String get todoEmptyImportantHint => '入力時に !!! を付けるか、詳細で優先度を「高」にします';

  @override
  String get todoEmptyAll => 'すべて完了しました';

  @override
  String get todoEmptyAllHint => '未完了のToDoと進行中の習慣がここに表示されます';

  @override
  String get todoEmptyInbox => '受信箱は空です';

  @override
  String get todoEmptyInboxHint => 'リストに入っていないToDoはここに入ります';

  @override
  String get todoEmptyCompletedHint => '完了したToDoは日ごとにここに残ります';

  @override
  String get todoEmptyListHint => '上の欄から最初のToDoを追加しましょう';

  @override
  String todoDueInMinutes(int minutes) {
    return 'あと$minutes分';
  }

  @override
  String get todoStepsExpand => 'ステップを表示';

  @override
  String get todoStepsCollapse => 'ステップを隠す';

  @override
  String get todoReschedule => '日付を変更';

  @override
  String get todoSettingsSwipeLeft => '左スワイプ';

  @override
  String get todoSettingsSwipeRight => '右スワイプ';

  @override
  String get todoSwipeActionComplete => '完了 / 未完了';

  @override
  String get todoSwipeActionMoveToList => 'リストに移動';

  @override
  String get todoSwipeActionPriority => '優先度を変更';

  @override
  String get todoSwipeActionNone => 'なし';

  @override
  String get todoStreakTitle => '継続記録';

  @override
  String todoStreakSummary(int total, int streak) {
    return '合計 $total 回・期限内に連続 $streak 回';
  }

  @override
  String todoStreakGridLabel(int weeks) {
    return '直近 $weeks 週間の完了状況';
  }

  @override
  String todoStreakRangeWeeks(int weeks) {
    return '直近 $weeks 週間';
  }

  @override
  String get todoStreakLegendNotDone => '未完了';

  @override
  String get todoStreakLegendDone => '完了';

  @override
  String todoStreakDayCompleted(String date) {
    return '$date · 完了';
  }

  @override
  String todoStreakDayCompletedTimes(String date, int count) {
    return '$date · $count 回完了';
  }

  @override
  String todoStreakDayMissed(String date) {
    return '$date · 未完了';
  }

  @override
  String get todoStepsAllDoneComplete => 'このToDoも完了にする';

  @override
  String get todoStepActions => 'ステップの操作';

  @override
  String get todoStepToTodo => '独立したToDoにする';

  @override
  String get todoStepToTodoNotice => 'ToDoにしました';

  @override
  String get todoStepReorder => 'ドラッグしてステップを並べ替え';

  @override
  String todoNoteChecklistToSteps(int count) {
    return 'チェックリスト $count 行をステップにする';
  }

  @override
  String todoNoteOpenLink(String host) {
    return '$host を開く';
  }

  @override
  String todoPostponedCount(int count) {
    return '$count 回延期';
  }

  @override
  String todoSeriesDoneCount(int count) {
    return '$count 回完了';
  }

  @override
  String todoOccurrenceContext(String date) {
    return '今回分は完了 · 次回：$date';
  }

  @override
  String get todoOccurrenceContextEnded => '繰り返しタスクの完了記録';

  @override
  String get todoViewNextOccurrence => '次回を見る';

  @override
  String get todoUncompletedRolledBackNotice => '完了を取り消し、今回の予定に戻しました';

  @override
  String get todoUncompletedStandaloneNotice => '単発のToDoとして戻しました（繰り返し予定はそのまま）';

  @override
  String todoQuickAddedCount(int count) {
    return '$count 件追加しました';
  }

  @override
  String get todoQuickAddedUndo => '追加を取り消す';

  @override
  String todoQuickSplitPrompt(int count) {
    return '$count 件のToDoに分けますか？';
  }

  @override
  String get todoQuickSplit => '分ける';

  @override
  String get todoQuickKeepOne => '1件にする';

  @override
  String get todoDueThisWeekend => '今週末';

  @override
  String get todoDueInAWeek => '1週間後';

  @override
  String get todoPlanToday => '今日の計画';

  @override
  String get todoPlanOverdue => '期限切れ';

  @override
  String get todoPlanSoon => 'まもなく期限';

  @override
  String get todoPlanImportant => '重要・日付なし';

  @override
  String get todoPlanRecent => '最近追加';

  @override
  String get todoPlanAddToToday => '今日に追加';

  @override
  String get todoPlanEmpty => '計画することはもうありません';

  @override
  String todoPlanPostponedHint(int count) {
    return '$count 回延期しています。分けるか、手放しますか？';
  }

  @override
  String todoPlanAddedOn(String date) {
    return '$dateに追加';
  }

  @override
  String get todoWeekPrev => '前の週';

  @override
  String get todoWeekNext => '次の週';

  @override
  String todoWeekDaySummary(String date, int count) {
    return '$date、$count 件';
  }

  @override
  String todoReviewWeekDone(int count) {
    return '今週 $count 件完了';
  }

  @override
  String todoReviewStreak(int days) {
    return '$days 日連続';
  }

  @override
  String get todoReviewChartLabel => '直近 7 日間の毎日の完了数';

  @override
  String get exploreModuleTodos => 'ToDo';

  @override
  String get exploreModuleTodosDesc => '今日の残り、今週の完了数と連続日数';

  @override
  String get exploreTodosOpen => 'ToDoを開く';

  @override
  String get todoSearchFilterOpen => '未完了';

  @override
  String get todoSearchFilterHigh => '優先度：高';

  @override
  String get todoSearchFilterDated => '日付あり';

  @override
  String get todoSearchFilterStatus => '状態';

  @override
  String get todoFieldTags => 'タグ';

  @override
  String get todoTagSearchHint => 'タグを検索または作成';

  @override
  String todoTagCreate(String name) {
    return '「$name」を作成';
  }

  @override
  String get todoTagRecent => '最近使用';

  @override
  String get todoTagsEmptyHint => 'To-Do を追加するときに @タグ と入力するか、上で作成します。';

  @override
  String todoTagLimitHint(int count) {
    return '1 件につきタグは $count 個まで';
  }

  @override
  String get todoTagsManageTitle => 'タグを管理';

  @override
  String get todoTagsManageEmpty => 'タグはまだありません';

  @override
  String todoTagUsage(int open, int total) {
    return '未完了 $open 件 · 合計 $total 件';
  }

  @override
  String get todoTagRename => 'タグ名を変更';

  @override
  String get todoTagRenameHint => '既存のタグ名にすると 2 つが統合されます。';

  @override
  String todoTagDeleteTitle(String name) {
    return '「$name」を削除しますか？';
  }

  @override
  String todoTagDeleteMessage(int count) {
    return '$count 件の To-Do からこのタグを外します。To-Do 自体は残ります。';
  }

  @override
  String todoTagRenamedNotice(String name) {
    return '「$name」に変更しました';
  }

  @override
  String todoTagMergedNotice(String name) {
    return '「$name」に統合しました';
  }

  @override
  String todoTagDeletedNotice(String name) {
    return '「$name」を削除しました';
  }

  @override
  String get todoBatchAddTag => 'タグを追加';

  @override
  String todoBatchTaggedNotice(int count, String name) {
    return '$count 件に「$name」を追加しました';
  }

  @override
  String get todoEmptyTag => 'このタグの To-Do はありません';

  @override
  String get todoEmptyTagHint => 'ここで追加した To-Do にはこのタグが付きます。';

  @override
  String todoTagsMoreLabel(int count) {
    return 'ほかにタグ $count 個';
  }

  @override
  String get todoFieldSection => 'セクション';

  @override
  String get todoSectionNone => 'セクションなし';

  @override
  String get todoSectionAdd => 'セクションを追加';

  @override
  String get todoSectionNew => '新しいセクション';

  @override
  String get todoSectionRename => 'セクション名を変更';

  @override
  String get todoSectionNameHint => 'セクション名';

  @override
  String get todoSectionMoveUp => '上へ移動';

  @override
  String get todoSectionMoveDown => '下へ移動';

  @override
  String get todoSectionDelete => 'セクションを削除';

  @override
  String todoSectionDeleteTitle(String name) {
    return 'セクション「$name」を削除しますか？';
  }

  @override
  String get todoSectionDeleteBody => '中の To-Do は「セクションなし」に移ります。';

  @override
  String todoSectionDeleteWithTodos(int count) {
    return '中の To-Do $count 件も削除する';
  }

  @override
  String todoSectionDeletedNotice(String name) {
    return 'セクション「$name」を削除しました';
  }

  @override
  String todoSectionAddTo(String name) {
    return '「$name」に追加';
  }

  @override
  String get todoSectionActions => 'セクションの操作';

  @override
  String get todoBatchMoveToSection => 'セクションへ移動';

  @override
  String todoBatchSectionMoved(int count, String name) {
    return '$count 件を「$name」へ移動しました';
  }

  @override
  String todoSortLabel(String mode) {
    return '並べ替え：$mode';
  }

  @override
  String get todoSortManual => '手動';

  @override
  String get todoSortDue => '期限';

  @override
  String get todoSortPriority => '優先度';

  @override
  String get todoSortCreated => '作成日';

  @override
  String get todoSortTitle => '並べ替え';

  @override
  String get todoShowCompleted => '完了を表示';

  @override
  String get todoHideCompleted => '完了を非表示';

  @override
  String get todoClearCompleted => '完了を消去';

  @override
  String get todoClearCompletedTitle => '完了したToDoを消去しますか？';

  @override
  String todoClearCompletedBody(int count) {
    return '完了したToDo $count件を削除します。通知から元に戻せます。';
  }

  @override
  String todoClearedCount(int count) {
    return '$count件を消去しました';
  }

  @override
  String get todoCompletedNotice => '完了しました';

  @override
  String todoCompletedNextNotice(String date) {
    return '完了しました。次回：$date';
  }

  @override
  String get todoDeletedNotice => 'ToDoを削除しました';

  @override
  String get todoDelete => 'ToDoを削除';

  @override
  String get todoMarkDone => '完了にする';

  @override
  String get todoMarkUndone => '未完了に戻す';

  @override
  String get todoMore => 'その他';

  @override
  String get todoListsSection => 'リスト';

  @override
  String get todoListNew => '新しいリスト';

  @override
  String get todoListEdit => 'リストを編集';

  @override
  String get todoListNameHint => 'リスト名';

  @override
  String get todoListManage => 'リストを管理';

  @override
  String get todoListDelete => 'リストを削除';

  @override
  String todoListDeleteTitle(String name) {
    return '「$name」を削除しますか？';
  }

  @override
  String todoListDeleteBody(int count) {
    return 'リスト内のToDo $count件も一緒に削除されます。通知から元に戻せます。';
  }

  @override
  String get todoListDeletedNotice => 'リストを削除しました';

  @override
  String get todoListColor => '色';

  @override
  String get todoListIcon => 'アイコン';

  @override
  String get todoListEmptyManage => 'まだリストはありません。仕事・生活などに分けると見つけやすくなります。';

  @override
  String get todoNoteHint => 'メモを追加';

  @override
  String get todoStepAdd => 'ステップを追加';

  @override
  String get todoStepDelete => 'ステップを削除';

  @override
  String todoStepsProgress(int done, int total) {
    return '$done/$total';
  }

  @override
  String get todoFieldDue => '日付';

  @override
  String get todoFieldReminders => 'リマインダー';

  @override
  String get todoFieldRepeat => '繰り返し';

  @override
  String get todoFieldPriority => '優先度';

  @override
  String get todoFieldList => 'リスト';

  @override
  String get todoFieldDiary => '関連する日記';

  @override
  String get todoFieldDiaryMissing => '日記が見つからないか削除されています';

  @override
  String todoCreatedAt(String time) {
    return '$time に作成';
  }

  @override
  String todoCompletedAt(String time) {
    return '$time に完了';
  }

  @override
  String get todoNotFound => 'このToDoは削除されました';

  @override
  String get todoPriorityNone => 'なし';

  @override
  String get todoPriorityLow => '低';

  @override
  String get todoPriorityMedium => '中';

  @override
  String get todoPriorityHigh => '高';

  @override
  String get todoDueToday => '今日';

  @override
  String get todoDueTomorrow => '明日';

  @override
  String get todoDueYesterday => '昨日';

  @override
  String get todoDueNextWeek => '来週の月曜日';

  @override
  String get todoDuePickDate => '日付を選択…';

  @override
  String get todoDueAllDay => '終日';

  @override
  String get todoDueSetTime => '時刻を設定';

  @override
  String get todoDueRemove => '日付を削除';

  @override
  String todoDueWithTime(String date, String time) {
    return '$date $time';
  }

  @override
  String get todoReminderAtDue => '期限の時刻';

  @override
  String todoReminderMinutesBefore(int count) {
    return '$count分前';
  }

  @override
  String todoReminderHoursBefore(int count) {
    return '$count時間前';
  }

  @override
  String todoReminderDaysBefore(int count) {
    return '$count日前';
  }

  @override
  String todoReminderOnDayAt(String time) {
    return '当日 $time';
  }

  @override
  String todoReminderDaysBeforeAt(int count, String time) {
    return '$count日前 $time';
  }

  @override
  String get todoReminderCustom => '時刻を指定…';

  @override
  String todoReminderLimit(int count) {
    return 'リマインダーは最大$count件です';
  }

  @override
  String get todoReminderRemove => 'リマインダーを削除';

  @override
  String get todoRepeatNone => '繰り返さない';

  @override
  String get todoRepeatDaily => '毎日';

  @override
  String get todoRepeatLegalWorkdays => '法定勤務日（中国の祝日）';

  @override
  String todoRepeatWeeklyOn(String days) {
    return '毎週$days';
  }

  @override
  String todoRepeatMonthlyOnDay(int day) {
    return '毎月$day日';
  }

  @override
  String todoRepeatMonthlyOrdinal(String ordinal, String weekday) {
    return '毎月第$ordinal$weekday';
  }

  @override
  String get todoRepeatMonthlyLastDay => '毎月末日';

  @override
  String todoRepeatYearlyOn(String date) {
    return '毎年$date';
  }

  @override
  String todoRepeatEveryDays(int count) {
    return '$count日ごと';
  }

  @override
  String todoRepeatEveryWeeks(int count) {
    return '$count週ごと';
  }

  @override
  String todoRepeatEveryMonths(int count) {
    return '$countか月ごと';
  }

  @override
  String todoRepeatEveryYears(int count) {
    return '$count年ごと';
  }

  @override
  String todoRepeatSummaryJoin(String a, String b) {
    return '$a · $b';
  }

  @override
  String get todoRepeatCustom => 'カスタム…';

  @override
  String get todoRepeatCustomTitle => '繰り返しのカスタム';

  @override
  String get todoRepeatUnitDay => '日';

  @override
  String get todoRepeatUnitWeek => '週';

  @override
  String get todoRepeatUnitMonth => '月';

  @override
  String get todoRepeatUnitYear => '年';

  @override
  String get todoRepeatInterval => '間隔';

  @override
  String get todoRepeatOnDays => '曜日';

  @override
  String get todoRepeatFromCompletion => '完了日から数える';

  @override
  String get todoRepeatFromCompletionSubtitle => '水やりのように「やってから数日後にまた」のこと向け';

  @override
  String get todoRepeatEnds => '終了';

  @override
  String get todoRepeatEndsNever => 'なし';

  @override
  String todoRepeatEndsOn(String date) {
    return '$dateまで';
  }

  @override
  String todoRepeatEndsAfter(int count) {
    return '$count回';
  }

  @override
  String get todoRepeatEndsOnPick => '日付で終了';

  @override
  String get todoRepeatEndsAfterPick => '回数で終了';

  @override
  String get todoSettingsTitle => 'ToDo';

  @override
  String get todoSettingsDisplayGroup => '表示';

  @override
  String get todoSettingsDefaultList => '新しいToDoの追加先';

  @override
  String get todoSettingsDefaultView => '起動時の表示';

  @override
  String get todoNotificationChannel => 'ToDoのリマインダー';

  @override
  String get todoNotificationChannelDescription => 'ToDoに設定したリマインダーの時刻にお知らせします';

  @override
  String get todoNotificationComplete => '完了';

  @override
  String get todoNotificationSnooze => 'スヌーズ';

  @override
  String get todoNotificationOpen => '開く';

  @override
  String get todoNotificationSnoozedBody => 'スヌーズしたリマインダー';

  @override
  String get todoSettingsRemindersGroup => 'リマインダー';

  @override
  String get todoSettingsPermission => '通知の許可';

  @override
  String get todoSettingsPermissionOn => '許可済み';

  @override
  String get todoSettingsPermissionOff => '未許可。タップしてオンに';

  @override
  String get todoSettingsExactOff =>
      'システムが正確なアラームを制限しているため、リマインダーが数分遅れることがあります';

  @override
  String get todoSettingsAllDayTime => '終日ToDoの通知時刻';

  @override
  String get todoSettingsSnooze => 'スヌーズの時間';

  @override
  String todoSettingsSnoozeMinutes(int count) {
    return '$count分';
  }

  @override
  String get todoSettingsHideContent => 'ロック画面で内容を隠す';

  @override
  String get todoSettingsDigest => '毎日のまとめ';

  @override
  String get todoSettingsDigestSubtitle => '今日と期限切れのToDo件数を毎日通知';

  @override
  String get todoSettingsDigestTime => 'まとめの時刻';

  @override
  String todoDigestTitle(int count) {
    return '今日のToDo：$count 件';
  }

  @override
  String todoDigestOverdue(int count) {
    return 'うち $count 件が期限切れ';
  }

  @override
  String get todoSettingsDesktopNote => 'Jotsy を開いている間のみ通知します。';

  @override
  String get todoSettingsReliability => 'リマインダーが遅れる・届かない？';

  @override
  String get todoSettingsReliabilityBody =>
      'リマインダーはシステムのアラーム機能で通知されるため、Jotsyをバックグラウンドで常時起動しておく必要はありません。一部の端末では省電力機能やタスクキルが通知を遮断することがあるため、上の項目をご確認ください。';

  @override
  String get todoSettingsBattery => '電池の最適化';

  @override
  String get todoSettingsBatteryUnrestricted => '制限なし';

  @override
  String get todoSettingsBatteryRestricted => '制限中・タップして許可';

  @override
  String get todoSettingsBatterySubtitle => 'オフにするとバックグラウンドでも定刻に通知されます';

  @override
  String get todoSettingsExactPermission => 'アラームとリマインダー';

  @override
  String get todoSettingsAutoStart => '自動起動とバックグラウンド設定';

  @override
  String get todoSettingsAutoStartSubtitle =>
      'アプリ終了後に通知がブロックされる場合は、ここから自動起動を許可してください';

  @override
  String get todoSettingsReliabilityReady => '有効';

  @override
  String get todoSettingsReliabilityAction => '未設定・タップして設定';

  @override
  String get todoReminderPermissionDenied => '通知がオフのため、リマインダーは表示されません';

  @override
  String get todoReminderPermissionAction => 'オンにする';

  @override
  String get calendarShowTodos => 'ToDoを表示';

  @override
  String get calendarShowTodosDescription => 'ToDoのある日に印を付け、選んだ日のToDoを一覧表示します';

  @override
  String get calendarAddTodo => 'ToDoを追加';

  @override
  String get calendarTodoRepeatHint => '繰り返しToDoの今後の回です。その日になったらチェックします';

  @override
  String get diaryPreviewAddTodo => 'ToDoを追加';

  @override
  String get diaryPreviewConvertTodos => 'チェックリストをToDoにする';

  @override
  String get todoConvertTitle => 'ToDoにする';

  @override
  String get todoConvertHint => '選んだ項目をこの日記に関連付けたToDoとして追加します。日記本文は変わりません。';

  @override
  String todoConvertSubmit(int count) {
    return '$count件を追加';
  }

  @override
  String todoConvertDone(int count) {
    return 'ToDoを$count件追加しました';
  }

  @override
  String get diaryLinkedTodosTitle => '関連するToDo';

  @override
  String get todoBatchActionComplete => '完了';

  @override
  String get todoDuplicate => '複製';

  @override
  String todoDuplicateTitle(String title) {
    return '$title（コピー）';
  }

  @override
  String get todoDuplicatedNotice => '新しいToDoとして複製しました';

  @override
  String get todoGroupCompletedTitle => '完了';

  @override
  String get todoGroupCompletedToday => '今日完了';

  @override
  String get todoHeroAllDone => '今日のToDoはすべて完了';

  @override
  String get todoHeroNothing => '今日の予定はありません';

  @override
  String todoHeroDate(String weekday, String date) {
    return '$weekday · $date';
  }

  @override
  String todoHeroRemaining(int count) {
    return '残り $count件';
  }

  @override
  String todoHeroOverdue(int count) {
    return '期限切れ $count';
  }

  @override
  String todoHeroDone(int count) {
    return '完了 $count';
  }

  @override
  String todoHeroListProgress(int done, int total) {
    return '$total件中$done件完了';
  }

  @override
  String todoHeroOpenCount(int count) {
    return '未完了 $count件';
  }

  @override
  String todoHeroCompletedCount(int count) {
    return '最近の完了 $count件';
  }

  @override
  String get todoInlineAddHint => 'ToDoを追加';

  @override
  String get todoListManageShort => '管理';

  @override
  String get todoMoveOverdueToToday => 'すべて今日に';

  @override
  String get todoMoveToList => 'リストに移動…';

  @override
  String get todoNoteTitle => 'メモ';

  @override
  String get todoStepsTitle => 'ステップ';

  @override
  String todoStepsTitleProgress(int done, int total) {
    return 'ステップ $done/$total';
  }

  @override
  String get todoOpenDiary => '日記を開く';

  @override
  String get todoQuickParseDismiss => '取り消す';

  @override
  String todoRemindersCount(int count) {
    return 'リマインダー $count件';
  }

  @override
  String todoSelectedCount(int count) {
    return '$count件選択';
  }

  @override
  String get todoSelectionExit => '選択を終了';

  @override
  String get todoViewSheetTitle => '表示を切り替え';

  @override
  String todoBatchCompleted(int count) {
    return '$count件を完了しました';
  }

  @override
  String todoBatchDeleted(int count) {
    return '$count件を削除しました';
  }

  @override
  String todoBatchDueRemoved(int count) {
    return '$count件の日付を削除しました';
  }

  @override
  String todoBatchDueSet(int count, String date) {
    return '$count件を$dateに移動しました';
  }

  @override
  String todoBatchMoved(int count, String list) {
    return '$count件を「$list」に移動しました';
  }

  @override
  String todoBatchPrioritySet(int count, String priority) {
    return '$count件の優先度を「$priority」にしました';
  }

  @override
  String get todoSettingsSmartParse => 'スマート認識';

  @override
  String get todoSettingsSmartParseSubtitle => '「明日 3時 #仕事 !!!」を日付・リスト・優先度に認識';

  @override
  String get aiToolOpenPageAny => 'ページを開く';

  @override
  String get aiToolOpensAfterReply => '回答のあとで開きます';

  @override
  String get aiListSeparator => '、';

  @override
  String aiToolNamesAndMore(String names, int count) {
    return '$names など計 $count 件';
  }

  @override
  String aiToolArgRange(String from, String to) {
    return '$from – $to';
  }

  @override
  String aiToolArgSince(String date) {
    return '$date 以降';
  }

  @override
  String aiToolArgUntil(String date) {
    return '$date まで';
  }

  @override
  String get aiToolArgYes => 'はい';

  @override
  String get aiToolArgNo => 'いいえ';

  @override
  String aiToolArgMinutes(int minutes) {
    return '$minutes 分';
  }

  @override
  String aiToolArgName(String key) {
    String _temp0 = intl.Intl.selectLogic(key, {
      'arg_date_range': '日付',
      'arg_due_range': '期限',
      'arg_merge_from': '統合するタグ',
      'arg_query': 'キーワード',
      'arg_tags': 'タグ',
      'arg_mood': '気分',
      'arg_include_archived': 'アーカイブを含む',
      'arg_sort': '並び順',
      'arg_limit': '最大',
      'arg_group_by': 'まとめ方',
      'arg_date': '日付',
      'arg_time': '時刻',
      'arg_title': 'タイトル',
      'arg_name': '名前',
      'arg_note': 'メモ',
      'arg_color': '色',
      'arg_weather': '天気',
      'arg_location': '場所',
      'arg_text': '内容',
      'arg_edits': '変更',
      'arg_body': '本文',
      'arg_priority': '優先度',
      'arg_list': 'リスト',
      'arg_status': '状態',
      'arg_scale': '文字サイズ',
      'arg_repeat': '繰り返し',
      'arg_remove': '外すタグ',
      'arg_add': '付けるタグ',
      'arg_remind_before_minutes': '事前通知',
      'arg_parent_id': '親の日記帳',
      'arg_offset': '読み始め位置',
      'arg_new_name': '新しい名前',
      'arg_mode': '外観',
      'arg_language': '言語',
      'arg_into': '統合先',
      'arg_feature': '機能',
      'arg_enabled': 'オン',
      'arg_clear_due': '期限を消す',
      'arg_kind_diary': '日記',
      'arg_kind_notebook': '日記帳',
      'arg_kind_tag': 'タグ',
      'arg_kind_todo': 'ToDo',
      'arg_kind_anniversary': '記念日',
      'arg_kind_day': '日',
      'arg_steps': 'ステップ',
      'arg_reminders': 'リマインダー',
      'arg_add_steps': '追加するステップ',
      'arg_check_steps': '完了にするステップ',
      'arg_uncheck_steps': '未完了に戻すステップ',
      'arg_remove_steps': '削除するステップ',
      'arg_all_day': '終日',
      'arg_kind_todoList': 'リスト',
      'arg_images': '画像',
      'arg_attachments': 'チャットの画像',
      'arg_kind_template': 'テンプレート',
      'arg_add_rules': '時間帯を追加',
      'arg_remove_rules': '時間帯を削除',
      'arg_clear_rules': '時間帯をすべて削除',
      'arg_default_template_id': '既定のテンプレート',
      'arg_chapter_id': '章',
      'arg_kind_habit': '習慣',
      'arg_habit_id': '習慣',
      'arg_anniversary_id': '記念日',
      'arg_kind': '種類',
      'arg_goal': '目標',
      'arg_unit': '単位',
      'arg_period': '期間',
      'arg_schedule': '頻度',
      'arg_weekdays': '曜日',
      'arg_times_per_week': '週の日数',
      'arg_presets': 'クイック量',
      'arg_rest': '休息日',
      'arg_ended': '終了',
      'arg_value': '値',
      'arg_section': 'セクション',
      'arg_energy': 'エネルギー',
      'arg_capsule_unlock_at': '開封日',
      'arg_quote': '引用',
      'arg_clear_quote': '引用を解除',
      'arg_delete_todos': 'ToDoも削除',
      'arg_range': '範囲',
      'arg_include_ended': '終了済みを含む',
      'arg_order': '順序',
      'arg_rename': '名前を変更',
      'arg_pinned': 'ピン留め',
      'other': '',
    });
    return '$_temp0';
  }

  @override
  String aiToolArgValue(String value) {
    String _temp0 = intl.Intl.selectLogic(value, {
      'sort_relevant': '関連度順',
      'sort_newest': '新しい順',
      'sort_oldest': '古い順',
      'group_by_none': 'まとめない',
      'group_by_day': '日ごと',
      'group_by_week': '週ごと',
      'group_by_month': '月ごと',
      'group_by_year': '年ごと',
      'status_open': '未完了',
      'status_completed': '完了',
      'status_all': 'すべて',
      'priority_none': 'なし',
      'priority_low': '低',
      'priority_medium': '中',
      'priority_high': '高',
      'repeat_once': '繰り返さない',
      'repeat_yearly': '毎年',
      'repeat_lunar_yearly': '毎年（旧暦）',
      'mood_awful': '最悪',
      'mood_bad': 'よくない',
      'mood_meh': 'ふつう',
      'mood_good': 'よい',
      'mood_great': '最高',
      'mood_clear': 'クリア',
      'mode_light': 'ライト',
      'mode_dark': 'ダーク',
      'mode_system': 'システムに合わせる',
      'kind_check': 'チェック',
      'kind_amount': '数値',
      'kind_duration': '時間',
      'mode_at_least': '以上',
      'mode_at_most': '以下',
      'period_day': '1日ごと',
      'period_week': '1週間ごと',
      'schedule_daily': '毎日',
      'schedule_weekdays': '指定した曜日',
      'schedule_times_per_week': '週に数日',
      'range_week': '今週',
      'range_month': '今月',
      'range_year': '今年',
      'range_all': '全期間',
      'other': '',
    });
    return '$_temp0';
  }

  @override
  String aiToolAddToNotebookNamed(int count, String name) {
    return '$count 件の日記を「$name」に追加';
  }

  @override
  String aiToolRemoveFromNotebookNamed(int count, String name) {
    return '$count 件の日記を「$name」から外す';
  }

  @override
  String get aiToolEditNotebookChapters => '日記帳の章を編集';

  @override
  String aiToolEditNotebookChaptersOf(String name) {
    return '「$name」の章を編集';
  }

  @override
  String aiToolDeleteNotebookChapters(int count) {
    return '$count 件の章を削除';
  }

  @override
  String aiToolDeleteNotebookChaptersNamed(String name, int count) {
    return '「$name」から $count 件の章を削除';
  }

  @override
  String aiToolDeleteNotebookChapterNamed(String notebook, String chapter) {
    return '「$notebook」の章「$chapter」を削除';
  }

  @override
  String aiToolDeleteNotebookChaptersUnassign(int count) {
    return '含まれる日記 $count 件は「章なし」に戻ります。日記は削除されません。';
  }

  @override
  String aiToolMoveToChapter(int count) {
    return '$count 件の日記の章を変更';
  }

  @override
  String aiToolMoveToChapterIn(int count, String name) {
    return '「$name」の $count 件の日記の章を変更';
  }

  @override
  String get aiToolArgAddChapters => '章を追加';

  @override
  String get aiToolArgRenameChapters => '章名を変更';

  @override
  String get aiToolArgChapterOrder => '章の順番';

  @override
  String get aiToolReorderChaptersPreview => '章の順番を変更';

  @override
  String get aiChatReturnHint => '戻るボタンで先ほどの会話に戻れます';

  @override
  String get aiChatReturnAction => '会話に戻る';

  @override
  String aiProcessThoughtFor(int seconds) {
    return '$seconds 秒考えました';
  }

  @override
  String aiProcessThinkingFor(int seconds) {
    return '考え中 · $seconds 秒';
  }

  @override
  String get aiProcessThought => '考えました';

  @override
  String aiProcessTools(int count) {
    return '$count 個のツールを使用';
  }

  @override
  String aiProcessFailed(int count) {
    return '$count 件失敗';
  }

  @override
  String get aiProcessSteps => '経過を見る';

  @override
  String get aiToolDetailsInputs => '条件';

  @override
  String get aiToolDetailsResult => '結果';

  @override
  String get aiToolDetailsFailed => 'このステップは失敗しました';

  @override
  String get aiToolDetailsTechnical => '技術情報';

  @override
  String aiCardEntries(int count) {
    return '$count 件';
  }

  @override
  String aiCardTodoDue(String date) {
    return '$date 期限';
  }

  @override
  String get aiCardTodoDone => '完了';

  @override
  String aiCardSearchFor(String query) {
    return '「$query」を検索';
  }

  @override
  String get aiCardSectionHome => 'ホーム';

  @override
  String get aiCardMissing => 'もう存在しません';

  @override
  String get aiCardFeatureOff => '機能がオフです';

  @override
  String aiChangeGroupTitle(int count) {
    return '$count 件の変更';
  }

  @override
  String get aiChangeUndoAll => 'すべて元に戻す';

  @override
  String get aiChatNewChat => '新しい会話';

  @override
  String get aiChatHistory => '会話履歴';

  @override
  String get aiChatHistoryEmpty => 'まだ会話はありません';

  @override
  String get aiChatHistoryNoMatch => '該当する会話はありません';

  @override
  String get aiChatGroupPinned => 'ピン留め';

  @override
  String get aiChatGroupToday => '今日';

  @override
  String get aiChatGroupYesterday => '昨日';

  @override
  String get aiChatGroupWeek => '過去 7 日間';

  @override
  String get aiChatGroupMonth => '過去 30 日間';

  @override
  String get aiChatWelcomeTitle => '今日は何を話しましょうか？';

  @override
  String get aiChatWelcomeAgent =>
      '日記のことを聞いたり、日記の整理や ToDo の追加、ページを開くことを頼んだりできます。';

  @override
  String get aiChatWelcomeRetrieval => '日記のことを聞いてください。関連する日記を探してから答えます。';

  @override
  String get aiChatWelcomeRecaps => '振り返り';

  @override
  String get aiChatWelcomeRecent => '最近の会話';

  @override
  String get aiChatWelcomeAllChats => 'すべての会話';

  @override
  String get aiChatModelSheetTitle => 'モデルと思考';

  @override
  String get aiChatThinking => '思考の深さ';

  @override
  String get aiThinkingAuto => '自動';

  @override
  String get aiThinkingOff => 'オフ';

  @override
  String get aiThinkingLow => '低';

  @override
  String get aiThinkingMedium => '中';

  @override
  String get aiThinkingHigh => '高';

  @override
  String get aiThinkingAutoHint => 'モデルが考えるかどうか、どれくらい考えるかを決めます';

  @override
  String get aiThinkingOffHint => '考えずにすぐ答えます。最速です';

  @override
  String get aiThinkingLowHint => '軽く考えます。日常的な質問向け';

  @override
  String get aiThinkingMediumHint => 'ほとんどの質問にちょうどよいバランス';

  @override
  String get aiThinkingHighHint => 'じっくり考えます。整理や振り返り、複雑な変更向け。最も遅いです';

  @override
  String get aiThinkingDisabled => 'このモデルはモデル設定で思考がオフになっています';

  @override
  String aiChatMetaThinking(String level) {
    return '思考：$level';
  }

  @override
  String get aiChatOpenSettings => 'AI 設定';

  @override
  String get aiChatExport => '会話をエクスポート';

  @override
  String get aiChatExportFormat => '形式';

  @override
  String get aiChatExportMarkdown => 'Markdown';

  @override
  String get aiChatExportPlain => 'プレーンテキスト';

  @override
  String get aiChatExportInclude => '含める内容';

  @override
  String get aiChatExportReasoning => '思考過程';

  @override
  String get aiChatExportSteps => '経過と操作';

  @override
  String get aiChatExportMessages => 'メッセージを選択';

  @override
  String aiChatExportSelected(int count, int total) {
    return '$count / $total 件を選択';
  }

  @override
  String get aiChatExportYou => 'あなた';

  @override
  String get aiChatExportSave => 'ファイルに保存';

  @override
  String get aiChatExportSaved => '会話をエクスポートしました';

  @override
  String get aiChatExportFailed => 'エクスポートできませんでした';

  @override
  String aiChatExportAt(String time, int count) {
    return '$time にエクスポート · $count 件のメッセージ';
  }

  @override
  String get aiChatExportReferences => '参照した日記';

  @override
  String aiChatExportError(String reason) {
    return 'エラー：$reason';
  }

  @override
  String aiChatExportSubjects(String names) {
    return '：$names';
  }

  @override
  String get aiChatExportJson => 'JSON';

  @override
  String get homeWidgetsTitle => 'ホーム画面ウィジェット';

  @override
  String get homeWidgetsInstalledGroup => 'ホーム画面のウィジェット';

  @override
  String get homeWidgetsInstalledEmpty =>
      'ホーム画面にはまだウィジェットがありません。下のギャラリーから選んでください。';

  @override
  String get homeWidgetsInstalledHint =>
      '内容とスタイルの変更はすぐに反映されます。サイズ変更はホーム画面で長押ししてドラッグしてください。';

  @override
  String get homeWidgetsGalleryGroup => 'ウィジェットギャラリー';

  @override
  String get homeWidgetGroupCapture => '記録と思い出';

  @override
  String get homeWidgetGroupTime => '日付とカレンダー';

  @override
  String get homeWidgetGroupTodos => 'ToDo';

  @override
  String get homeWidgetGroupStats => '統計と写真';

  @override
  String get homeWidgetKindQuickCapture => 'クイック記録';

  @override
  String get homeWidgetKindQuickCaptureDescription =>
      'ワンタップで日記や ToDo、今日のカレンダーへ。';

  @override
  String get homeWidgetKindToday => '今日';

  @override
  String get homeWidgetKindTodayDescription => '日付、旧暦、祝日と今日の進み具合。';

  @override
  String get homeWidgetAddToHome => 'ホーム画面に追加';

  @override
  String get homeWidgetPinRequested => '表示されたダイアログで確認すると追加されます';

  @override
  String get homeWidgetPinUnsupportedTitle => 'ホーム画面から追加';

  @override
  String homeWidgetPinUnsupportedBody(String name) {
    return 'ホーム画面の空いている所を長押しし、「ウィジェット」から Jotsy を探してください。15 分以内に追加した次の「$name」に、ここでのデザインが適用されます。';
  }

  @override
  String get homeWidgetPinAdded => 'ホーム画面に追加しました';

  @override
  String get homeWidgetPinBlockedTitle => '直接追加できませんでした';

  @override
  String homeWidgetPinBlockedBody(String name) {
    return 'ランチャーがアプリ内からの追加に応答しませんでした。端末によってはアプリの権限で「ホーム画面のショートカット」を許可するか、ホーム画面を長押し → ウィジェット → Jotsy から手動で追加してください。15 分以内に追加する次の「$name」に設定が自動で適用されます。';
  }

  @override
  String get homeWidgetPinOpenSettings => 'アプリ設定を開く';

  @override
  String get homeWidgetTabContent => '内容';

  @override
  String get homeWidgetTabStyle => 'スタイル';

  @override
  String get homeWidgetPreviewSize => 'プレビューのサイズ';

  @override
  String homeWidgetCurrentSize(String size) {
    return '現在のサイズ: $size';
  }

  @override
  String get homeWidgetPreviewSizeHint =>
      'プレビュー表示のみの切り替えです。追加後はホーム画面で長押ししてサイズを変更できます。';

  @override
  String get homeWidgetStylePalette => '配色';

  @override
  String get homeWidgetPaletteApp => 'アプリのテーマ';

  @override
  String get homeWidgetPaletteWallpaper => '壁紙';

  @override
  String get homeWidgetPaletteWallpaperHint => 'Android 12+ で壁紙に連動';

  @override
  String get homeWidgetPaletteCustom => 'カスタムカラー';

  @override
  String get homeWidgetStyleBrightness => 'ライト / ダーク';

  @override
  String get homeWidgetBrightnessSystem => 'システム';

  @override
  String get homeWidgetBrightnessLight => 'ライト';

  @override
  String get homeWidgetBrightnessDark => 'ダーク';

  @override
  String get homeWidgetStyleBackground => '背景';

  @override
  String get homeWidgetBackgroundSurface => 'ソリッド';

  @override
  String get homeWidgetBackgroundTonal => 'トーン';

  @override
  String get homeWidgetBackgroundVivid => 'ビビッド';

  @override
  String get homeWidgetBackgroundClear => '透明';

  @override
  String get homeWidgetStyleOpacity => '不透明度';

  @override
  String get homeWidgetStyleCorners => '角の丸み';

  @override
  String get homeWidgetCornersSystem => 'システムに合わせる';

  @override
  String get homeWidgetStyleTextSize => '文字サイズ';

  @override
  String get homeWidgetStyleDensity => '余白';

  @override
  String get homeWidgetDensityCompact => '狭め';

  @override
  String get homeWidgetDensityStandard => '標準';

  @override
  String get homeWidgetDensityRoomy => '広め';

  @override
  String get homeWidgetStyleAccent => 'アクセント';

  @override
  String get homeWidgetAccentPrimary => 'プライマリ';

  @override
  String get homeWidgetAccentSecondary => 'セカンダリ';

  @override
  String get homeWidgetAccentTertiary => 'ターシャリ';

  @override
  String get homeWidgetQuickActions => 'アクション';

  @override
  String get homeWidgetQuickActionsHint => '最大 5 つ。最初のものが目立ちます。';

  @override
  String get homeWidgetQuickActionWrite => '日記を書く';

  @override
  String get homeWidgetQuickActionTodo => 'ToDo';

  @override
  String get homeWidgetQuickActionCalendar => 'カレンダー';

  @override
  String get homeWidgetQuickActionSearch => '検索';

  @override
  String get homeWidgetQuickAddAction => 'アクションを追加';

  @override
  String get homeWidgetQuickRemoveAction => '削除';

  @override
  String get homeWidgetQuickNotebook => '書き込む日記帳';

  @override
  String get homeWidgetQuickNotebookNone => '指定しない';

  @override
  String get homeWidgetQuickChapter => '書き込む章';

  @override
  String get homeWidgetQuickShowLabels => 'ラベルを表示';

  @override
  String get homeWidgetQuickShowGreeting => '日付とあいさつ';

  @override
  String get homeWidgetQuickShowGreetingHint => '2×2 以上で表示';

  @override
  String get homeWidgetTodayLunar => '旧暦と二十四節気';

  @override
  String get homeWidgetTodayHoliday => '祝日（中国）';

  @override
  String get homeWidgetTodayWriting => '今日書いた量';

  @override
  String get homeWidgetTodayShowTodos => '期限の ToDo';

  @override
  String get homeWidgetTodayYearProgress => '今年の進み具合';

  @override
  String get homeWidgetTapAction => 'タップで開く';

  @override
  String get homeWidgetTapCalendar => 'カレンダー';

  @override
  String get homeWidgetTapWrite => '日記を書く';

  @override
  String get homeWidgetTapApp => 'アプリ';

  @override
  String get homeWidgetGreetingMorning => 'おはようございます';

  @override
  String get homeWidgetGreetingAfternoon => 'こんにちは';

  @override
  String get homeWidgetGreetingEvening => 'こんばんは';

  @override
  String get homeWidgetGreetingNight => '夜更かしですね';

  @override
  String get homeWidgetQuickPrompt => '今、何を考えていますか？';

  @override
  String homeWidgetTodayWords(int count) {
    return '今日は $count 字';
  }

  @override
  String get homeWidgetTodayNotWritten => '今日はまだ書いていません';

  @override
  String homeWidgetTodayTodos(int count) {
    return 'ToDo $count 件';
  }

  @override
  String get homeWidgetTodayNoTodos => 'ToDo はありません';

  @override
  String homeWidgetYearProgress(String percent) {
    return '今年の $percent が経過';
  }

  @override
  String get homeWidgetFeatureOff => '機能管理でオフになっています';

  @override
  String get homeWidgetOpenToUpdate => 'Jotsy を開いて更新';

  @override
  String get homeWidgetKindAnniversary => '記念日';

  @override
  String get homeWidgetKindAnniversaryDescription =>
      '1 つの日までの大きなカウントダウン、または次のいくつかを一覧で。';

  @override
  String get homeWidgetKindMoodCalendar => '気分カレンダー';

  @override
  String get homeWidgetKindMoodCalendarDescription => '今月をひと目で。毎日の気分と日記を書いた日。';

  @override
  String homeWidgetMonthWrittenDays(int count) {
    return '$count 日書いた';
  }

  @override
  String get homeWidgetAnniversaryEmpty => '記念日はまだありません';

  @override
  String get homeWidgetTodayMood => '今日の気分';

  @override
  String get homeWidgetTodayMoodHint => '大きめサイズで表示（タップで記録・解除）';

  @override
  String get homeWidgetTodayMoodPrompt => '今日の気分は？';

  @override
  String get homeWidgetAnniversaryDisplay => '表示';

  @override
  String get homeWidgetAnniversarySingle => '1 つ';

  @override
  String get homeWidgetAnniversaryList => 'リスト';

  @override
  String get homeWidgetAnniversaryWhich => '表示する記念日';

  @override
  String get homeWidgetAnniversaryNextUp => '次に来るもの';

  @override
  String get homeWidgetAnniversaryShowDate => '日付と周年';

  @override
  String get homeWidgetMoodCalendarMoods => '気分で色分け';

  @override
  String get homeWidgetMoodCalendarMoodsHint => 'その日の気分を優先、なければ日記平均';

  @override
  String get homeWidgetMoodCalendarWritten => '日記を書いた日に点';

  @override
  String get homeWidgetMonthPrevious => '前の月';

  @override
  String get homeWidgetMonthNext => '次の月';

  @override
  String get homeWidgetKindTodos => 'ToDo リスト';

  @override
  String get homeWidgetKindTodosDescription =>
      '今日の ToDo や任意のリスト。ホーム画面でそのままチェック。';

  @override
  String get homeWidgetTodoView => '表示';

  @override
  String get homeWidgetTodoViewList => 'リスト';

  @override
  String get homeWidgetTodoList => 'リスト';

  @override
  String get homeWidgetTodoShowCompleted => '今日完了したもの';

  @override
  String get homeWidgetTodoShowDue => '期限と時刻';

  @override
  String get homeWidgetTodoCheck => '完了にする';

  @override
  String get homeWidgetTodoUncheck => '未完了に戻す';

  @override
  String get homeWidgetKindOnThisDay => 'あの日の今日';

  @override
  String get homeWidgetKindOnThisDayDescription =>
      '過去の今日に書いた日記。写真を優先し、ホーム画面でめくれます。';

  @override
  String get homeWidgetKindRecentDiaries => '最近の日記';

  @override
  String get homeWidgetKindRecentDiariesDescription =>
      'すべて・日記帳・タグ・ピン留めから最近の数件。';

  @override
  String get homeWidgetQuickActionCamera => '写真';

  @override
  String get homeWidgetQuickActionVoice => '録音';

  @override
  String get homeWidgetLocked => 'ロック中';

  @override
  String get homeWidgetLockedHint => 'タップしてロック解除';

  @override
  String get homeWidgetOnThisDayEmpty => '過去の今日の日記はまだありません';

  @override
  String get homeWidgetWriteOne => '書く';

  @override
  String get homeWidgetRecentEmpty => 'ここにはまだ日記がありません';

  @override
  String get homeWidgetRecentPinned => 'ピン留めの日記';

  @override
  String get homeWidgetEntryPrevious => '前の日記';

  @override
  String get homeWidgetEntryNext => '次の日記';

  @override
  String get homeWidgetShowPhoto => '写真を優先';

  @override
  String get homeWidgetShowPhotoHint => '表紙優先、なければ本文最初の写真';

  @override
  String get homeWidgetShowExcerpt => '本文の抜粋';

  @override
  String get homeWidgetRecentShowPhotos => 'サムネイル';

  @override
  String get homeWidgetRecentSource => '表示';

  @override
  String get homeWidgetRecentNotebook => '日記帳';

  @override
  String get homeWidgetRecentTag => 'タグ';

  @override
  String get homeWidgetPrivacyHint =>
      '非公開の日記帳の日記はホーム画面に表示されません。アプリロック中はロック表示になります。';

  @override
  String get homeWidgetKindWritingStats => '執筆の記録';

  @override
  String get homeWidgetKindWritingStatsDescription =>
      '連続記録の日数、今月と今年の記録、最近数週間のヒートマップ。';

  @override
  String get homeWidgetKindPhotoMemories => '写真の思い出';

  @override
  String get homeWidgetKindPhotoMemoriesDescription =>
      '日記の写真を毎日1枚。ホーム画面でも切り替えられます。';

  @override
  String homeWidgetStreakUnit(int count) {
    return '日連続';
  }

  @override
  String homeWidgetStatsRecentWeeks(int count) {
    return '最近 $count 週間';
  }

  @override
  String get homeWidgetStatsMonthEntries => '今月の日記';

  @override
  String get homeWidgetStatsMonthWords => '今月の文字数';

  @override
  String get homeWidgetStatsYearEntries => '今年の日記';

  @override
  String get homeWidgetStatsWroteToday => '今日は書きました';

  @override
  String get homeWidgetStatsNotYetToday => '今日はまだです';

  @override
  String get homeWidgetStatsShowHeatmap => 'ヒートマップ';

  @override
  String get homeWidgetStatsShowHeatmapHint => '4×2・4×4 で表示';

  @override
  String get homeWidgetPhotoSource => '写真の出どころ';

  @override
  String get homeWidgetPhotoSourceOnThisDayHint => '過去の今日前後（写真なければ最近の写真）';

  @override
  String get homeWidgetPhotoShowDate => '日付';

  @override
  String get homeWidgetPhotoShuffle => '別の写真';

  @override
  String get homeWidgetPhotoEmpty => '写真付きの日記はまだありません';

  @override
  String get homeWidgetTabPresets => 'プリセット';

  @override
  String get homeWidgetPresetClassic => 'クラシック';

  @override
  String get homeWidgetPresetClassicDescription => 'テーマカラーの無地カード。アプリと同じ見た目';

  @override
  String get homeWidgetPresetWallpaper => '壁紙に合わせる';

  @override
  String get homeWidgetPresetWallpaperDescription => '壁紙から取った色のトーン';

  @override
  String get homeWidgetPresetVivid => 'ビビッド';

  @override
  String get homeWidgetPresetVividDescription => 'テーマカラーで塗りつぶし、文字は白抜き';

  @override
  String get homeWidgetPresetGlass => 'ガラス';

  @override
  String get homeWidgetPresetGlassDescription => '半透明の背景、大きめの角丸とゆとりある余白';

  @override
  String get homeWidgetPresetClear => 'ミニマル';

  @override
  String get homeWidgetPresetClearDescription => '背景なし、内容だけ';

  @override
  String get homeWidgetPresetSunrise => '朝日';

  @override
  String get homeWidgetPresetSunriseDescription => 'やわらかく明るいオレンジ';

  @override
  String get homeWidgetPresetForest => '森';

  @override
  String get homeWidgetPresetForestDescription => '落ち着いた深い緑';

  @override
  String get homeWidgetPresetNight => 'ナイト';

  @override
  String get homeWidgetPresetNightDescription => '常にダーク、藍色のアクセントで目にやさしい';

  @override
  String get homeWidgetSampleDiaryTitle1 => '海辺の夕暮れ';

  @override
  String get homeWidgetSampleDiaryExcerpt1 => '風が雲をオレンジ色に染めた。暗くなるまで岩の上に座っていた。';

  @override
  String get homeWidgetSampleDiaryTitle2 => '初めてのパン';

  @override
  String get homeWidgetSampleDiaryExcerpt2 => '少し歪んだけど、部屋中いい香り。';

  @override
  String get homeWidgetSampleDiaryTitle3 => '雨の日の本屋';

  @override
  String get homeWidgetSampleDiaryExcerpt3 => '雨宿りの間に古い詩集を見つけて買った。';

  @override
  String get homeWidgetSampleDiaryTitle4 => '朝のランニング';

  @override
  String get homeWidgetSampleDiaryExcerpt4 => '5キロ、先週より少し速く。';

  @override
  String get homeWidgetSampleDiaryExcerpt5 => '今日から日記を始めた。一日一行でいい。';

  @override
  String get homeWidgetSampleTodo1 => '母に電話する';

  @override
  String get homeWidgetSampleTodo2 => '家賃を払う';

  @override
  String get homeWidgetSampleTodo3 => '買い物';

  @override
  String get homeWidgetSampleTodo4 => '本を一冊読み終える';

  @override
  String get homeWidgetSampleAnniversary1 => '付き合った日';

  @override
  String get homeWidgetSampleAnniversary2 => '母の誕生日';

  @override
  String get homeWidgetKindGlance => '今日のまとめ';

  @override
  String get homeWidgetKindGlanceDescription =>
      '日付、連続記録、ToDo、今日の気分と思い出をひとまとめに表示。';

  @override
  String get homeWidgetKindWeek => '今週';

  @override
  String get homeWidgetKindWeekDescription => '1 週間をひと目で。毎日の気分、書いた日、文字数バー。';

  @override
  String get homeWidgetKindYearPixels => '気分年暦';

  @override
  String get homeWidgetKindYearPixelsDescription =>
      '1 年 365 日を色のマスで表示。大きいサイズでは 12 か月のミニカレンダーに。';

  @override
  String get homeWidgetKindFocus => '集中';

  @override
  String get homeWidgetKindFocusDescription => '今日の集中時間と目標をリングで表示。タップですぐ開始。';

  @override
  String get homeWidgetKindNotebook => 'ノート';

  @override
  String get homeWidgetKindNotebookDescription =>
      'よく書くノートをホーム画面に。目標の進捗とすぐ書くボタン付き。';

  @override
  String get homeWidgetKindTimeProgress => '時間の進み';

  @override
  String get homeWidgetKindTimeProgressDescription =>
      '今日・今週・今月・今年がどれくらい過ぎたかを波線バーで表示。';

  @override
  String get homeWidgetLockedDetail => 'タップしてロック解除。記念日・ToDo・統計はそのまま表示されます';

  @override
  String get homeWidgetOpenToSetup => 'Jotsy を開いて設定する';

  @override
  String homeWidgetWeekNumber(int week) {
    return '第 $week 週';
  }

  @override
  String homeWidgetWordsShort(int count) {
    return '$count 文字';
  }

  @override
  String get homeWidgetGlanceStreakLabel => '連続記録';

  @override
  String get homeWidgetGlanceTodoLabel => 'ToDo';

  @override
  String get homeWidgetGlanceMoodLabel => '今日の気分';

  @override
  String homeWidgetGlanceStreakUnit(int count) {
    return '日連続';
  }

  @override
  String homeWidgetMonthMoodCount(int count) {
    return '気分 $count 回記録';
  }

  @override
  String homeWidgetTodosRemaining(int count) {
    return '残り $count 件';
  }

  @override
  String get homeWidgetTodosCompletedGroup => '完了';

  @override
  String get homeWidgetTodosOpenAll => 'ToDo を開く';

  @override
  String get homeWidgetStatsBestLabel => '最長';

  @override
  String homeWidgetStatsStreakHeading(int count) {
    return '$count 日連続';
  }

  @override
  String homeWidgetStatsRecordBeat(int best, int need) {
    return '最長 $best 日・あと $need 日で更新';
  }

  @override
  String get homeWidgetStatsRecordNew => '最長記録を更新中';

  @override
  String get homeWidgetStatsMonthlyGoal => '今月の目標';

  @override
  String get homeWidgetStatsMonthlyGoalOff => 'オフ';

  @override
  String get homeWidgetStatsMonthlyGoalHint => '4×4 で表示';

  @override
  String homeWidgetStatsGoalProgress(int current, int goal) {
    return '$current / $goal 件';
  }

  @override
  String get homeWidgetStatsMonthShort => '今月';

  @override
  String get homeWidgetStatsMonthWordsShort => '文字数';

  @override
  String get homeWidgetStatsYearShort => '今年';

  @override
  String get homeWidgetStatsHalfYear => '過去半年';

  @override
  String homeWidgetStatsMonthSummary(String entries, String words) {
    return '今月 $entries 件・$words 文字';
  }

  @override
  String get homeWidgetPhotoShape => '形';

  @override
  String get homeWidgetPhotoShapeFull => 'フル';

  @override
  String get homeWidgetPhotoShapeClover => 'クローバー';

  @override
  String get homeWidgetPhotoShapeCookie12 => '12弁クッキー';

  @override
  String get homeWidgetPhotoShapeCookie9 => '9弁クッキー';

  @override
  String homeWidgetYearPixelsTitle(String year) {
    return '$year 気分年暦';
  }

  @override
  String get homeWidgetYearPixelsSad => 'つらい';

  @override
  String get homeWidgetYearPixelsHappy => '最高';

  @override
  String homeWidgetYearPixelsLogged(int count) {
    return '$count 日記録';
  }

  @override
  String homeWidgetYearPixelsHappyShare(String percent) {
    return '良い日 $percent';
  }

  @override
  String get homeWidgetYearPixelsShowLegend => '凡例を表示';

  @override
  String get homeWidgetYearPixelsShowSummary => '集計を表示';

  @override
  String get homeWidgetFocusTitle => '今日の集中';

  @override
  String get homeWidgetFocusStart => '集中を開始';

  @override
  String get homeWidgetFocusStartShort => '開始';

  @override
  String get homeWidgetFocusMinutesUnit => '分';

  @override
  String homeWidgetFocusMinutesShort(int count) {
    return '$count 分';
  }

  @override
  String homeWidgetFocusSummary(int minutes) {
    return '今日 $minutes 分集中';
  }

  @override
  String homeWidgetFocusGoalRounds(int goal, int rounds) {
    return '目標 $goal・$rounds 回完了';
  }

  @override
  String homeWidgetFocusRounds(int count) {
    return '$count 回';
  }

  @override
  String get homeWidgetFocusEmpty => '今日の集中記録はありません';

  @override
  String get homeWidgetFocusDailyGoal => '1 日の目標';

  @override
  String get homeWidgetFocusShowSessions => '今日のセッションを表示';

  @override
  String get homeWidgetFocusUntitled => '自由集中';

  @override
  String get homeWidgetNotebookEmpty => '書き込めるノートがありません';

  @override
  String get homeWidgetNotebookGoalDay => '今日の目標';

  @override
  String get homeWidgetNotebookGoalWeek => '今週の目標';

  @override
  String get homeWidgetNotebookGoalMonth => '今月の目標';

  @override
  String homeWidgetNotebookGoalShortDay(int current, int target) {
    return '今日 $current / $target';
  }

  @override
  String homeWidgetNotebookGoalShortWeek(int current, int target) {
    return '今週 $current / $target';
  }

  @override
  String homeWidgetNotebookGoalShortMonth(int current, int target) {
    return '今月 $current / $target';
  }

  @override
  String homeWidgetNotebookCount(int count) {
    return '$count 件';
  }

  @override
  String homeWidgetNotebookUpdated(String date) {
    return '$date更新';
  }

  @override
  String homeWidgetNotebookLastDate(String date) {
    return '前回 $date';
  }

  @override
  String get homeWidgetNotebookShowGoal => '執筆目標を表示';

  @override
  String get homeWidgetNotebookShowDesc => '説明を表示';

  @override
  String get homeWidgetNotebookPick => 'ノート';

  @override
  String get homeWidgetNotebookPickAuto => '最初のノート';

  @override
  String get homeWidgetTimePeriod => '小さいサイズで表示';

  @override
  String get homeWidgetTimeDay => '今日';

  @override
  String get homeWidgetTimeWeek => '今週';

  @override
  String get homeWidgetTimeMonth => '今月';

  @override
  String get homeWidgetTimeYear => '今年';

  @override
  String get homeWidgetTimePassed => '経過';

  @override
  String homeWidgetTimePassedLabel(String period) {
    return '$period 経過';
  }

  @override
  String homeWidgetTimeDaysLeft(int count) {
    return '残り $count 日';
  }

  @override
  String homeWidgetTimeHoursLeft(int count) {
    return '残り $count 時間';
  }

  @override
  String get homeWidgetGlanceShowStreak => '連続記録';

  @override
  String get homeWidgetGlanceShowAnniversary => '次の記念日';

  @override
  String get homeWidgetGlanceShowOnThisDay => '過去の今日';

  @override
  String get homeWidgetWeekShowWords => '文字数バー';

  @override
  String homeWidgetYearsAgoShort(int years) {
    return '$years 年前';
  }

  @override
  String get homeWidgetSampleNotebookName => '旅のノート';

  @override
  String get homeWidgetSampleNotebookDesc => '歩いた街、食べたもの、出会った人たち';

  @override
  String get homeWidgetSampleFocus1 => '週報を書く';

  @override
  String get homeWidgetSampleFocus2 => '読書';

  @override
  String get mindMapRootPlaceholder => '中心トピック';

  @override
  String get mindMapNodePlaceholder => 'トピック';

  @override
  String get mindMapAddTopic => '追加';

  @override
  String get mindMapAddChild => '子トピック';

  @override
  String get mindMapAddSibling => '同レベル';

  @override
  String get mindMapAddLeft => '左に追加';

  @override
  String get mindMapAddRight => '右に追加';

  @override
  String get mindMapEditText => '編集';

  @override
  String get mindMapCollapse => '折りたたむ';

  @override
  String get mindMapExpand => '展開';

  @override
  String get mindMapDelete => '削除';

  @override
  String get mindMapStyle => 'スタイル';

  @override
  String get mindMapFit => '全体表示';

  @override
  String get mindMapZoomActual => '実寸';

  @override
  String get mindMapZoomIn => '拡大';

  @override
  String get mindMapZoomOut => '縮小';

  @override
  String get mindMapUndo => '元に戻す';

  @override
  String get mindMapRedo => 'やり直す';

  @override
  String get mindMapNewLine => '改行';

  @override
  String get mindMapDone => '完了';

  @override
  String get mindMapFormat => '書式';

  @override
  String get mindMapImage => '画像';

  @override
  String get mindMapImageView => '画像を表示';

  @override
  String get mindMapImageReplace => '画像を置き換え';

  @override
  String get mindMapImageRemove => '画像を削除';

  @override
  String get mindMapImageFromGallery => 'ライブラリから選択';

  @override
  String get mindMapImageTakePhoto => '写真を撮る';

  @override
  String get mindMapImageImportFailed => '画像を追加できませんでした。';

  @override
  String get mindMapStyleSheetTitle => 'マップのスタイル';

  @override
  String get mindMapStructureTitle => '構造';

  @override
  String get mindMapStructureMindMap => 'マインドマップ';

  @override
  String get mindMapStructureLogicRight => 'ロジック図';

  @override
  String get mindMapStructureLogicLeft => '左向きロジック図';

  @override
  String get mindMapStructureOrgDown => '組織図';

  @override
  String get mindMapStructureTreeRight => 'ツリー';

  @override
  String get mindMapStructureTimeline => 'タイムライン';

  @override
  String get mindMapStructureFishbone => 'フィッシュボーン';

  @override
  String get mindMapThemeTitle => '配色テーマ';

  @override
  String get mindMapThemeFollow => 'アプリに合わせる';

  @override
  String get mindMapThemeRainbow => 'レインボー';

  @override
  String get mindMapThemeOcean => 'オーシャン';

  @override
  String get mindMapThemeForest => 'フォレスト';

  @override
  String get mindMapThemeSunset => '夕焼け';

  @override
  String get mindMapThemeSakura => '桜';

  @override
  String get mindMapThemeInk => '墨';

  @override
  String get mindMapThemePaper => 'ペーパー';

  @override
  String get mindMapThemeNeon => 'ネオン';

  @override
  String get mindMapThemeMacaron => 'マカロン';

  @override
  String get mindMapLineTitle => '線';

  @override
  String get mindMapLineCurve => '曲線';

  @override
  String get mindMapLineStraight => '直線';

  @override
  String get mindMapLineElbow => '直角';

  @override
  String get mindMapLineRounded => '角丸';

  @override
  String get mindMapSpacingTitle => '間隔';

  @override
  String get mindMapSpacingCompact => '狭い';

  @override
  String get mindMapSpacingStandard => '標準';

  @override
  String get mindMapSpacingLoose => '広い';

  @override
  String get mindMapRainbow => 'ブランチを色分け';

  @override
  String get mindMapGrid => 'ドットグリッド';

  @override
  String get mindMapCreateChip => 'マインドマップ';

  @override
  String get mindMapCreateChipTooltip => 'この日記をマインドマップにする';

  @override
  String get mindMapStarterTitle => 'テンプレートから始める';

  @override
  String get mindMapConvertBack => '文章に戻す';

  @override
  String get mindMapTemplateBrainstorm => 'ブレスト';

  @override
  String get mindMapTemplateSwot => 'SWOT分析';

  @override
  String get mindMapTemplateBook => '読書ノート';

  @override
  String get mindMapTemplateProject => 'プロジェクト計画';

  @override
  String get mindMapTemplateWeek => '週間計画';

  @override
  String get mindMapTemplateDecision => '意思決定';

  @override
  String get mindMapTemplateTrip => '旅行プラン';

  @override
  String get mindMapTemplateGoals => '年間目標';

  @override
  String get mindMapTemplateBrainstormOutline =>
      'ブレスト\n  課題\n    背景\n    目標\n  アイデア\n    案 A\n    案 B\n    案 C\n  次のステップ\n    検証すること\n    必要な助け';

  @override
  String get mindMapTemplateSwotOutline =>
      'SWOT分析\n  強み\n    得意なこと\n  弱み\n    改善したいこと\n  機会\n    外部の追い風\n  脅威\n    外部のリスク';

  @override
  String get mindMapTemplateBookOutline =>
      '書名\n  著者と背景\n  主な主張\n    主張その一\n    主張その二\n  印象に残った一節\n  自分の考え\n  やってみること';

  @override
  String get mindMapTemplateProjectOutline =>
      'プロジェクト\n  目標\n    達成したい結果\n    評価の基準\n  マイルストーン\n    第1段階\n    第2段階\n    第3段階\n  リソース\n    メンバー\n    予算\n  リスク\n    起こりうる問題\n    対応策';

  @override
  String get mindMapTemplateWeekOutline =>
      '今週の計画\n  月曜日\n  火曜日\n  水曜日\n  木曜日\n  金曜日\n  週末';

  @override
  String get mindMapTemplateDecisionOutline =>
      '決めること\n  選択肢 A\n    メリット\n    コスト\n  選択肢 B\n    メリット\n    コスト\n  判断の基準\n  最終的な選択';

  @override
  String get mindMapTemplateTripOutline =>
      '旅行\n  日程\n    交通\n    宿泊\n  持ち物\n    書類\n    服\n    電子機器\n  予算\n  行きたい場所';

  @override
  String get mindMapTemplateGoalsOutline =>
      '今年の目標\n  健康\n  学び\n  仕事\n  家族と友人\n  趣味\n  お金';

  @override
  String mindMapTopicCount(int count) {
    return '$count 個のトピック';
  }

  @override
  String get mindMapViewFull => '全画面で見る';

  @override
  String get mindMapEditMap => 'マップを編集';

  @override
  String get mindMapUntitled => '無題のマップ';

  @override
  String get mindMapDiaryInfo => '日記の情報';

  @override
  String get mindMapCanvasLabel => 'マインドマップのキャンバス';

  @override
  String get notebookRuleMediaMindMap => 'マインドマップあり';

  @override
  String get settingsFeaturesMindMaps => 'マインドマップ';

  @override
  String get settingsFeaturesMindMapsSubtitle => 'マップ日記と本文へのマップ挿入';

  @override
  String get mindMapAdd => '追加';

  @override
  String get mindMapInsert => '挿入';

  @override
  String get mindMapMore => 'その他';

  @override
  String get mindMapMarkers => 'アイコン';

  @override
  String get mindMapLabels => 'ラベル';

  @override
  String get mindMapNote => 'メモ';

  @override
  String get mindMapLink => 'リンク';

  @override
  String get mindMapTask => 'チェック';

  @override
  String get mindMapNodeStyleTitle => 'トピックのスタイル';

  @override
  String get mindMapShape => '形';

  @override
  String get mindMapShapeRounded => '角丸';

  @override
  String get mindMapShapePill => 'カプセル';

  @override
  String get mindMapShapeRect => '四角';

  @override
  String get mindMapShapeEllipse => '楕円';

  @override
  String get mindMapShapeUnderline => '下線';

  @override
  String get mindMapShapePlain => '文字のみ';

  @override
  String get mindMapFill => '塗り';

  @override
  String get mindMapTextColor => '文字色';

  @override
  String get mindMapBranchColor => 'ブランチの色';

  @override
  String get mindMapColorDefault => 'デフォルト';

  @override
  String get mindMapTextStyle => '文字';

  @override
  String get mindMapBold => '太字';

  @override
  String get mindMapItalic => '斜体';

  @override
  String get mindMapStrike => '取り消し線';

  @override
  String get mindMapUnderline => '下線';

  @override
  String get mindMapHighlight => 'ハイライト';

  @override
  String get mindMapSizeSmall => '小';

  @override
  String get mindMapSizeMedium => '中';

  @override
  String get mindMapSizeLarge => '大';

  @override
  String get mindMapSizeHuge => '特大';

  @override
  String get mindMapFontSize => 'サイズ';

  @override
  String get mindMapResetStyle => 'スタイルをリセット';

  @override
  String get mindMapMarkerPriority => '優先度';

  @override
  String get mindMapMarkerProgress => '進捗';

  @override
  String get mindMapMarkerFlag => '旗';

  @override
  String get mindMapMarkerStar => '星';

  @override
  String get mindMapMarkerFace => '表情';

  @override
  String get mindMapMarkerSymbol => '記号';

  @override
  String get mindMapMarkerEmoji => '任意の絵文字';

  @override
  String get mindMapEmojiHint => '絵文字を入力';

  @override
  String get mindMapClearMarkers => 'アイコンをすべて削除';

  @override
  String get mindMapLabelHint => '新しいラベル';

  @override
  String get mindMapNoteHint => 'メモを書く…';

  @override
  String get mindMapLinkUrl => 'URL';

  @override
  String get mindMapLinkDiary => '日記';

  @override
  String get mindMapLinkOpen => 'リンクを開く';

  @override
  String get mindMapLinkRemove => 'リンクを削除';

  @override
  String get mindMapLinkInvalid => '有効な URL を入力してください';

  @override
  String get mindMapCopy => 'コピー';

  @override
  String get mindMapCut => '切り取り';

  @override
  String get mindMapPaste => '貼り付け';

  @override
  String get mindMapOutline => 'アウトライン';

  @override
  String get mindMapCanvasView => 'マップ';

  @override
  String get mindMapIndent => 'インデント';

  @override
  String get mindMapOutdent => 'インデント解除';

  @override
  String get mindMapMoveUp => '上へ';

  @override
  String get mindMapMoveDown => '下へ';

  @override
  String get mindMapExport => 'マップを書き出す';

  @override
  String get mindMapExportSaved => '保存しました';

  @override
  String get mindMapExportSavedGallery => '写真に保存しました';

  @override
  String get mindMapExportFailed => '書き出せませんでした';

  @override
  String get mindMapShare => '共有';

  @override
  String get mindMapSaveFile => 'ファイルに保存';

  @override
  String get mindMapSaveGallery => '写真に保存';

  @override
  String get mindMapExportImage => '画像';

  @override
  String get mindMapExportImageHint => 'マップ全体の PNG（2 倍の解像度）';

  @override
  String get mindMapExportPdfHint => 'マップの大きさに合わせた 1 ページ';

  @override
  String get mindMapExportXmindHint => 'XMind で開けます（トピック・アイコン・メモ付き）';

  @override
  String get mindMapExportMarkdownHint => '見出しと入れ子のリスト';

  @override
  String get mindMapExportOpmlHint => 'アウトライナー向けのアウトライン';

  @override
  String get mindMapExportFreeMindHint => 'FreeMind・Freeplane で開けます';

  @override
  String get mindMapExportHtmlHint => 'ブラウザで開けます。文字のスタイルを保持';

  @override
  String get mindMapCopyOutline => 'アウトラインとしてコピー';

  @override
  String get mindMapCopyOutlineHint => 'インデント付きテキスト（1 行に 1 トピック）';

  @override
  String get mindMapCopied => 'コピーしました';

  @override
  String get mindMapImport => 'ファイルから読み込む';

  @override
  String get mindMapImported => '読み込みました';

  @override
  String get mindMapImportFailed =>
      'このファイルを読み込めません。対応形式：XMind・OPML・FreeMind（.mm）・Markdown';

  @override
  String get mindMapImportReplaceTitle => 'このマップを置き換えますか？';

  @override
  String get mindMapImportReplaceBody => '読み込んだマップでここのトピックがすべて置き換わります。元に戻せます。';

  @override
  String get mindMapImportReplaceConfirm => '置き換える';

  @override
  String get mindMapConvertFromDiary => 'マインドマップに変換';

  @override
  String get aiPromptMindMapSystem =>
      'あなたは明快で整理されたマインドマップを作ります。各トピックは短い語句（ふつう 2〜12 文字）で、完全な文にはしません。兄弟トピックは重ならず、合わせて親トピックを網羅します。求められない限り、番号や絵文字は付けません。';

  @override
  String get aiPromptMindMapFormat =>
      'アウトラインだけを出力し、前置き・説明・コードフェンスは付けないでください。1 行目は「# 」に続けて中心トピック、その後は 1 トピック 1 行で「- 」で始まるリスト項目とし、1 階層ごとに半角スペース 2 つでインデントします。';

  @override
  String get aiPromptMindMapExpandFormat =>
      '新しいサブトピックだけを「- 」で始まるリストとして出力してください（さらに下位のトピックを付ける場合は 1 階層ごとに半角スペース 2 つでインデント）。見出し・前置き・説明・コードフェンスは付けないでください。';

  @override
  String aiPromptMindMapGenerate(String topic) {
    return '次のテーマでマインドマップを作ってください：$topic';
  }

  @override
  String aiPromptMindMapDepth(int levels) {
    return '中心トピックより下の階層数：$levels。主要なブランチは 4〜7 個にしてください。';
  }

  @override
  String get aiPromptMindMapStyleDivergent =>
      '幅広く発想してください：さまざまな観点・可能性・意外なアイデアを含めます。';

  @override
  String get aiPromptMindMapStyleStructured =>
      '計画や分析のように論理的に整理してください：分類・手順・優先度を明確にします。';

  @override
  String get aiPromptMindMapStyleStudy =>
      '学習ノートのように整理してください：重要な概念・定義・例とそれらの関係。';

  @override
  String aiPromptMindMapExtra(String text) {
    return 'ユーザーからの追加の要望：$text';
  }

  @override
  String aiPromptMindMapExpand(String topic) {
    return 'トピック「$topic」の下に新しいサブトピックを 3〜7 個追加してください。既存のサブトピックと重複させないでください。';
  }

  @override
  String aiPromptMindMapPath(String path) {
    return 'マップ内での位置：$path';
  }

  @override
  String aiPromptMindMapCurrent(String outline) {
    return '現在のマップ全体：\n$outline';
  }

  @override
  String get aiPromptMindMapFromDiary =>
      '以下の日記をマインドマップにしてください。中心トピックは日記の短いタイトルとし、ブランチには主な出来事・考え・気持ち・学びをまとめます。';

  @override
  String get aiPromptMindMapSummarize =>
      '以下のマインドマップを短い数段落で要約してください：主旨、各主要ブランチの要点、結論や次のステップ。見出しのない通常の Markdown で書いてください。';

  @override
  String get mindMapAi => 'AI';

  @override
  String get mindMapAiGenerate => 'AI でマップを作成';

  @override
  String get mindMapAiTile => 'AI で作成';

  @override
  String get mindMapAiExpand => 'AI で展開';

  @override
  String get mindMapAiSummarize => 'AI でマップを要約';

  @override
  String get mindMapAiFromDiary => 'AI でマインドマップに';

  @override
  String get mindMapAiFromDiaryHint =>
      'AI がこの日記を新しいマインドマップの日記にまとめます。元の日記はそのままです。';

  @override
  String mindMapAiExpandHint(String topic) {
    return '「$topic」の下にサブトピックを追加';
  }

  @override
  String get mindMapAiReplaceHint => '現在のマップを置き換えます。元に戻せます。';

  @override
  String get mindMapAiTopicHint => '何を整理しますか？例：引っ越しの計画';

  @override
  String get mindMapAiExtraHint => '追加の要望（任意）';

  @override
  String get mindMapAiDepth => '階層';

  @override
  String get mindMapAiStyle => 'スタイル';

  @override
  String get mindMapAiStyleDivergent => '発散';

  @override
  String get mindMapAiStyleStructured => '構造化';

  @override
  String get mindMapAiStyleStudy => '学習ノート';

  @override
  String get mindMapAiRun => '生成';

  @override
  String get mindMapAiRegenerate => '再生成';

  @override
  String get mindMapAiGenerating => '生成中…';

  @override
  String get mindMapAiUse => 'このマップを使う';

  @override
  String get mindMapAiAdd => 'マップに追加';

  @override
  String get mindMapAiOpenAsDiary => 'マップの日記として開く';

  @override
  String get mindMapAiToNote => 'メモに追加';

  @override
  String get mindMapAiNoteAdded => '中心トピックのメモに追加しました';

  @override
  String get mindMapAiEmpty => 'AI から使えるトピックが返ってきませんでした。言い方を変えてもう一度お試しください。';

  @override
  String get diaryFindReplace => '検索と置換';

  @override
  String get diaryFind => '検索';

  @override
  String get diaryFindClose => '検索を閉じる';

  @override
  String get diaryFindHint => '本文を検索';

  @override
  String get diaryFindPrevious => '前の一致';

  @override
  String get diaryFindNext => '次の一致';

  @override
  String diaryFindPosition(String current, String total) {
    return '$current/$total';
  }

  @override
  String get diaryFindNoResults => '一致なし';

  @override
  String get diaryFindInvalidRegex => '正規表現が無効';

  @override
  String get diaryFindOptionRegex => '正規表現';

  @override
  String get diaryFindOptionMatchCase => '大/小文字';

  @override
  String get diaryFindOptionWholeWord => '単語単位';

  @override
  String get diaryFindOptionReplace => '置換';

  @override
  String get diaryReplaceHint => '置換後の文字';

  @override
  String get diaryReplaceHintRegex => '置換後（\$1 で 1 番目のグループ）';

  @override
  String get diaryReplaceOne => '置換';

  @override
  String get diaryReplaceAll => 'すべて置換';

  @override
  String diaryReplaceAllDone(int count) {
    return '$count 件置換しました';
  }

  @override
  String get notebookDeckCurrent => '現在';

  @override
  String notebookDeckShowChildren(int count) {
    return 'サブ日記帳$count冊を表示';
  }

  @override
  String get notebookDeckHideChildren => 'サブ日記帳を隠す';

  @override
  String get diaryThumbnailMoveEarlier => '前へ移動';

  @override
  String get diaryThumbnailMoveLater => '後ろへ移動';

  @override
  String get notebookContentsTransfer => '目次を移動';

  @override
  String get notebookChapterTransfer => '章を移動…';

  @override
  String get notebookContentsTransferSheetTitle => '目次をどの日記帳へ移動しますか';

  @override
  String notebookChapterTransferSheetTitle(String title) {
    return '「$title」をどの日記帳へ移動しますか';
  }

  @override
  String get notebookContentsTransferEmptyHint =>
      'まだサブ日記帳がありません。上から新規作成して移動できます';

  @override
  String get notebookContentsTransferConfirmTitle => '移動の確認';

  @override
  String get notebookContentsTransferAction => '移動';

  @override
  String notebookContentsTransferConfirmAll(
    String source,
    int chapters,
    int entries,
    String target,
  ) {
    return '「$source」の章$chapters件と日記$entries件を「$target」へ移動しますか？章構成と並び順は維持され、「$source」からは外れます。日記は削除されません。';
  }

  @override
  String notebookContentsTransferConfirmEntriesOnly(
    String source,
    int entries,
    String target,
  ) {
    return '「$source」の日記$entries件を「$target」へ移動しますか？並び順は維持され、「$source」からは外れます。日記は削除されません。';
  }

  @override
  String notebookContentsTransferConfirmChaptersOnly(
    String source,
    int chapters,
    String target,
  ) {
    return '「$source」の章$chapters件を「$target」へ移動しますか？これらの章は「$source」から外れます。';
  }

  @override
  String notebookChapterTransferConfirm(
    String chapter,
    int entries,
    String source,
    String target,
  ) {
    return '章「$chapter」と含まれる日記$entries件を「$target」へ移動しますか？章と並び順は維持され、「$source」からは外れます。日記は削除されません。';
  }

  @override
  String notebookChapterTransferConfirmEmpty(
    String chapter,
    String source,
    String target,
  ) {
    return '空の章「$chapter」を「$target」へ移動しますか？この章は「$source」から外れます。';
  }

  @override
  String notebookContentsTransferPrivateNote(String target) {
    return '「$target」は非公開の日記帳です。移動した日記はその日記帳の中でのみ表示され、すべての日記には表示されなくなります。';
  }

  @override
  String notebookContentsTransferPublicNote(String target) {
    return '「$target」は非公開の日記帳ではありません。移動した日記はすべての日記にも表示されます。';
  }

  @override
  String notebookContentsTransferredPublic(String target) {
    return '「$target」へ移動しました。移動した日記はすべての日記にも表示されます';
  }

  @override
  String notebookContentsTransferred(String target) {
    return '目次を「$target」へ移動しました';
  }

  @override
  String notebookChapterTransferred(String chapter, String target) {
    return '「$chapter」を「$target」へ移動しました';
  }

  @override
  String notebookContentsTransferredPrivate(String target) {
    return '「$target」へ移動しました。移動した日記はその日記帳の中でのみ表示されます';
  }

  @override
  String get storageLocationTitle => 'データ保存先';

  @override
  String get storageLocationDefaultBadge => 'デフォルト';

  @override
  String get storageLocationCustomBadge => 'カスタム';

  @override
  String get storageLocationPortableBadge => 'ポータブル';

  @override
  String get storageLocationDescription =>
      '日記データとメディアを保存します。設定とパスコードはシステム設定フォルダに残ります。';

  @override
  String get storageLocationOpenFolder => 'フォルダーを開く';

  @override
  String get storageLocationChangeButton => '保存先を変更';

  @override
  String get storageLocationResetDefault => 'デフォルトに戻す';

  @override
  String get storageLocationOpenFailed => 'データフォルダーを開けませんでした';

  @override
  String get storageLocationPickTitle => 'データ保存フォルダーを選択';

  @override
  String get storageLocationErrorSamePath => 'すでにこのフォルダーを使用しています';

  @override
  String get storageLocationErrorInvalidPath => '有効な絶対パスのフォルダーを指定してください。';

  @override
  String get storageLocationErrorDriveRoot =>
      'ドライブのルート直下は指定できません。専用のサブフォルダーを作成または選択してください。';

  @override
  String get storageLocationErrorNested => '現在のデータフォルダーの内部または親フォルダーは指定できません。';

  @override
  String get storageLocationErrorInsideApp =>
      'アプリのインストールフォルダー内は更新時に上書きされるため指定できません。';

  @override
  String get storageLocationErrorNotWritable => '選択したフォルダーへの書き込み権限がありません。';

  @override
  String get storageLocationErrorNotEmpty =>
      '他のファイルと混ざらないよう、空のフォルダーまたは既存の Jotsy データフォルダーを選択してください。';

  @override
  String get storageLocationInvalidTitle => 'このフォルダーは使用できません';

  @override
  String get storageLocationConfirmMigrateTitle => 'データ保存先を変更しますか？';

  @override
  String get storageLocationConfirmMigrateBody =>
      'データベース、メディア、背景画像、取り込んだフォント、同期状態を新しいフォルダーへコピーしてパスを更新し、確認後に元の場所の移行済みファイルを削除します。移行中はアプリを閉じないでください。';

  @override
  String get storageLocationConfirmMigrateAction => '移動する';

  @override
  String get storageLocationConfirmResetTitle => 'デフォルトの保存先に戻しますか？';

  @override
  String get storageLocationConfirmSwitchTitle => '既存のデータに切り替えますか？';

  @override
  String get storageLocationConfirmSwitchBody =>
      '選択したフォルダーにはすでに Jotsy の日記データがあります。切り替えると、そのフォルダーのデータをそのまま使用します（現在のフォルダーのファイルは削除されません）。';

  @override
  String get storageLocationConfirmSwitchAction => '切り替える';

  @override
  String get storageLocationCurrentLabel => '現在の保存先';

  @override
  String get storageLocationTargetLabel => '新しい保存先';

  @override
  String get storageLocationPreparing => 'データ移行を準備しています…';

  @override
  String get storageLocationMigratingTitle => 'データ保存先を移動しています';

  @override
  String get storageLocationMigratingHint =>
      '移行が完了するまで Jotsy を閉じないでください。検証が終わるまで元のデータは保持されます。';

  @override
  String get storageLocationPhasePreparing => 'ファイルを準備しています…';

  @override
  String get storageLocationPhaseCopying => '日記とメディアをコピーしています…';

  @override
  String get storageLocationPhaseRebinding => 'メディアパスを更新しています…';

  @override
  String get storageLocationPhaseFinalizing => '保存先の設定を保存しています…';

  @override
  String get storageLocationPhaseCleaningUp => '元の場所を整理しています…';

  @override
  String storageLocationMigrationCounts(
    int copied,
    int total,
    String copiedSize,
    String totalSize,
  ) {
    return '$copied / $total ファイル · $copiedSize / $totalSize';
  }

  @override
  String storageLocationMigratedNotice(String path) {
    return 'データ保存先を $path に移動しました';
  }

  @override
  String storageLocationMigratedCleanupPartial(String path) {
    return 'データを $path に移動しました。一部の古いファイルは使用中のため削除できませんでした。';
  }

  @override
  String storageLocationSwitchedNotice(String path) {
    return 'データ保存先を $path に切り替えました';
  }

  @override
  String storageLocationMigrationFailed(String error) {
    return '保存先を変更できませんでした（元のデータを保持：$error）';
  }

  @override
  String get storageLocationStartupFailedTitle => '起動時のデータ移行に失敗しました';

  @override
  String storageLocationStartupFailedBody(String error) {
    return '元のデータは安全に保持されています。移行を再試行するか、元の保存先で起動できます。\n\n$error';
  }

  @override
  String get storageLocationUseOldLocation => '元の保存先で開く';

  @override
  String get storageLocationRetryMigration => '再試行';

  @override
  String get settingsExpandPublishPanel => '投稿画面で詳細パネルを自動で開く';

  @override
  String get settingsDefaultMediaThumbnail => '画像・動画をデフォルトでサムネイル表示';

  @override
  String get aiTaskTodos => 'To-Do の分解と整理';

  @override
  String get aiModuleTodos => 'To-Do アシスタント';

  @override
  String get aiModuleTodosSubtitle => 'ステップ分解と複数To-Doの整理';

  @override
  String get aiPromptTodoSystem =>
      '今回の作業はユーザーの To-Do の整理を手伝うことです。ユーザーが示した内容だけに基づき、細部を作り上げず、簡潔ですぐ取りかかれる形で書いてください。';

  @override
  String get aiPromptTodoStepsInstruction =>
      '以下の To-Do を、具体的ですぐ実行できる 3〜8 個のステップに分け、行う順に並べてください。1 行に 1 ステップ、番号や記号や説明は付けず、各ステップは 30 文字以内にしてください。既にあるステップは繰り返さないでください。ステップだけを出力してください。';

  @override
  String get aiPromptTodoFieldTitle => 'To-Do';

  @override
  String get aiPromptTodoFieldNote => 'メモ';

  @override
  String aiPromptTodoExistingSteps(String steps) {
    return '既にあるステップ：\n$steps';
  }

  @override
  String get aiPromptTodoOrganizeInstruction =>
      '以下の文章を、それぞれ具体的な 1 件ずつの To-Do に分け、元の順に並べてください。各 To-Do を 1 行に 1 つの JSON オブジェクト（JSON Lines）で書き、配列やコードブロックにまとめず、ほかの文字は出力しないでください。フィールド：title は日付・時刻・リスト名を含まない簡潔なタイトル。date は期限日 YYYY-MM-DD で、「明日」「来週の水曜」などは今日から計算し、言及がなければ省略。time は期限時刻 HH:mm（24 時間制）で、日付があるときだけ。priority は 0〜3 の整数（3 が最も重要）で、文章に緊急度が書かれているときだけ。list はユーザーのリストからそのまま 1 つ選び、合うものがなければ省略。tags は 0〜3 個の短いタグで、ユーザーの既存の To-Do タグを優先。各行の形式：';

  @override
  String aiPromptTodoToday(String date) {
    return '今日は $date です。';
  }

  @override
  String aiPromptTodoLists(String names) {
    return 'ユーザーのリスト：$names';
  }

  @override
  String aiPromptTodoTags(String names) {
    return 'ユーザーの既存の To-Do タグ：$names';
  }

  @override
  String get todoAiBreakdown => 'AI で分解';

  @override
  String get todoAiOrganize => 'AI で複数の To-Do に整理';

  @override
  String get todoAiStepsTitle => 'AI が提案したステップ';

  @override
  String get todoAiOrganizeTitle => 'AI が整理した To-Do';

  @override
  String get todoAiGenerating => '生成中…';

  @override
  String get todoAiDiscard => '破棄';

  @override
  String todoAiUseSteps(int count) {
    return '$count 件のステップを追加';
  }

  @override
  String todoAiAddTodos(int count) {
    return '$count 件の To-Do を追加';
  }

  @override
  String get todoAiNothing => '使える結果が得られませんでした。言い方を変えてもう一度お試しください。';

  @override
  String todoAiKeep(String title) {
    return '「$title」を残す';
  }

  @override
  String get todoFocusTitle => '集中';

  @override
  String get todoFocusAction => '集中を始める';

  @override
  String todoFocusPhaseFocus(int round, int total) {
    return '集中 · $round/$total 回目';
  }

  @override
  String get todoFocusPhaseShortBreak => '短い休憩';

  @override
  String get todoFocusPhaseLongBreak => '長い休憩';

  @override
  String get todoFocusPaused => '一時停止中';

  @override
  String get todoFocusPause => '一時停止';

  @override
  String get todoFocusResume => '再開';

  @override
  String get todoFocusExtend => '5 分延長';

  @override
  String get todoFocusStop => '終了';

  @override
  String get todoFocusSkipBreak => '休憩をスキップ';

  @override
  String get todoFocusDoneTitle => '集中完了';

  @override
  String todoFocusDoneBody(int count) {
    return '$count 分間集中しました';
  }

  @override
  String todoFocusStartBreak(int count) {
    return '$count 分休憩する';
  }

  @override
  String get todoFocusAgain => 'もう 1 回集中';

  @override
  String get todoFocusCompleteTodo => 'この To-Do を完了';

  @override
  String get todoFocusBreakDoneTitle => '休憩終了';

  @override
  String todoFocusStart(int count) {
    return '$count 分間集中する';
  }

  @override
  String todoFocusStoppedNotice(int count) {
    return '$count 分間の集中を記録しました';
  }

  @override
  String todoFocusHoursMinutes(int hours, int minutes) {
    return '$hours 時間 $minutes 分';
  }

  @override
  String todoFocusMinutes(int count) {
    return '$count 分';
  }

  @override
  String todoFocusTotal(String duration) {
    return '合計 $duration 集中';
  }

  @override
  String todoReviewFocusWeek(String duration) {
    return '今週の集中 $duration';
  }

  @override
  String todoFocusBannerRunning(String time) {
    return '集中中 · $time';
  }

  @override
  String todoFocusBannerBreak(String time) {
    return '休憩中 · $time';
  }

  @override
  String get todoFocusBannerPaused => '集中を一時停止中';

  @override
  String get todoFocusBannerEnded => '時間です。タップして続ける';

  @override
  String get todoFocusChannelName => '集中タイマー';

  @override
  String get todoFocusChannelDescription => '集中と休憩のカウントダウンと終了通知';

  @override
  String todoFocusRunningTitle(String title) {
    return '集中中 · $title';
  }

  @override
  String get todoFocusRunningUntitled => '集中中';

  @override
  String get todoFocusBreakRunningTitle => '休憩中';

  @override
  String get todoFocusEndTitle => '集中終了';

  @override
  String todoFocusEndBody(int count) {
    return '$count 分間集中しました。少し休みましょう';
  }

  @override
  String get todoFocusBreakEndTitle => '休憩終了';

  @override
  String get todoFocusBreakEndBody => '準備ができたら次の集中を始めましょう';

  @override
  String get todoSettingsFocusGroup => '集中タイマー';

  @override
  String get todoSettingsFocusLength => '集中時間（分）';

  @override
  String get todoSettingsShortBreak => '短い休憩（分）';

  @override
  String get todoSettingsLongBreak => '長い休憩（分）';

  @override
  String get todoSettingsLongBreakEvery => '何回ごとに長い休憩';

  @override
  String get settingsFeaturesTodoFocus => '集中タイマー';

  @override
  String get settingsFeaturesTodoFocusSubtitle => 'To-Do のポモドーロ集中タイマー';

  @override
  String todoFocusRounds(int count) {
    return '$count 回';
  }

  @override
  String todoFocusEndsAt(String time) {
    return '$time に終了予定';
  }

  @override
  String todoFocusTodayTotal(String duration) {
    return '今日 · $duration';
  }

  @override
  String get todoFocusReadyHint => '集中の準備';

  @override
  String get todoFocusFreeSession => 'フリー集中';

  @override
  String get todoFocusPickTodo => 'To-Do を選ぶ';

  @override
  String get todoFocusNoOpenTodos => '未完了の To-Do はありません';

  @override
  String get todoFocusRhythm => '集中リズム';

  @override
  String get todoFocusZenEnter => 'ミニマル表示';

  @override
  String get todoFocusZenExit => '詳細を表示';

  @override
  String todoFocusRhythmSummary(int focus, int shortBreak, int every) {
    return '集中 $focus分 · 休憩 $shortBreak分 · $every回ごとに長休憩';
  }

  @override
  String get todoFocusExtendShort => '+5分';

  @override
  String get todoFocusKeyboardHint => 'Space 一時停止/再開 · + 5分追加 · Esc 戻る';

  @override
  String get todoFocusOpenTodoDetails => 'To-Do の詳細を開く';

  @override
  String get todoFocusCustomize => '集中のカスタマイズ';

  @override
  String get todoFocusReset => 'リセット';

  @override
  String get todoFocusResetConfirm => 'もう一度タップしてリセット';

  @override
  String get todoFocusResetDone => '外観とリズムを既定に戻しました';

  @override
  String get todoFocusLinkTodoTitle => 'To-Do を紐づける';

  @override
  String get todoFocusZenNeedRunning => '集中を開始するとミニマル表示にできます';

  @override
  String todoFocusPhaseShortBreakMin(int minutes) {
    return '小休憩 · $minutes 分';
  }

  @override
  String todoFocusPhaseLongBreakMin(int minutes) {
    return '長休憩 · $minutes 分';
  }

  @override
  String todoFocusRoundCompleted(int round) {
    return '第 $round ラウンド完了';
  }

  @override
  String get todoFocusDurationLabel => '集中時間';

  @override
  String get todoFocusInProgress => '集中中';

  @override
  String todoFocusPercentDone(int percent) {
    return '$percent% 完了';
  }

  @override
  String get todoFocusShortBreakRunning => '休憩中';

  @override
  String get todoFocusLongBreakRunning => '長休憩中';

  @override
  String get todoFocusBreathInhale => '吸う';

  @override
  String get todoFocusBreathExhale => '吐く';

  @override
  String todoFocusStartNowEndsAt(String time) {
    return '今始めると $time 終了';
  }

  @override
  String todoFocusEndsAtCompact(String time) {
    return '$time 終了';
  }

  @override
  String todoFocusElapsedMinutes(int count) {
    return '$count 分集中済み';
  }

  @override
  String todoFocusCountupTotal(int minutes) {
    return '計 $minutes 分';
  }

  @override
  String todoFocusCountupTotalEndsAt(int minutes, String time) {
    return '計 $minutes 分 · $time 終了';
  }

  @override
  String get todoFocusBreakTipWalk => '立ち上がって遠くを見てみましょう';

  @override
  String get todoFocusBreakTipWater => '水を飲んで肩と首をほぐしましょう';

  @override
  String get todoFocusBreakTipEyes => '目を閉じて少し休みましょう';

  @override
  String get todoFocusMinuteUnit => '分';

  @override
  String get todoFocusHourUnit => '時間';

  @override
  String get todoFocusMinutesUnit => '分';

  @override
  String todoFocusHoursOnly(int hours) {
    return '$hours 時間';
  }

  @override
  String get todoFocusDragHint => 'ダイヤルに沿って 5 分刻みで調整';

  @override
  String todoFocusDragHintCustom(int minutes) {
    return 'カスタム $minutes 分 · ダイヤルで調整';
  }

  @override
  String get todoFocusStartAction => '集中を開始';

  @override
  String get todoFocusHoldToStopLabel => '終了（長押し）';

  @override
  String get todoFocusHoldToStopHint => '長押しでこのラウンドを終了します';

  @override
  String get todoFocusSkipShort => 'スキップ';

  @override
  String get todoFocusExtendFloat => '+5 分';

  @override
  String todoFocusMaxDurationNotice(int hours) {
    return '1 回の集中は最大 $hours 時間までです';
  }

  @override
  String get todoFocusTooShortNotice => '1 分未満のため記録されません';

  @override
  String get todoFocusBreakSkipped => '休憩をスキップしました';

  @override
  String get todoFocusNoTodoTitle => 'To-Do を紐づけない';

  @override
  String get todoFocusNoTodoSubtitle => 'タイマーのみ実行し、To-Do には記録しません';

  @override
  String get todoFocusRunNoTodoTitle => '紐づけた To-Do なし';

  @override
  String get todoFocusRunNoTodoSubtitle => 'タップして選ぶと、この集中を紐づけます';

  @override
  String todoFocusCycleCardTitle(int every, int round) {
    return '$every 回 1 セット · 現在 $round 回目';
  }

  @override
  String todoFocusCycleCardMeta(int focus, int shortBreak, int longBreak) {
    return '集中 $focus · 小休 $shortBreak · 長休 $longBreak 分';
  }

  @override
  String get todoFocusTodayHeading => '今日の集中';

  @override
  String todoFocusSessionsCount(int count) {
    return '$count 回';
  }

  @override
  String get todoFocusStepsAllDone => 'ステップをすべて完了しました';

  @override
  String get todoFocusEndedBreakTitle => 'リフレッシュ完了';

  @override
  String todoFocusEndedFocusSub(String duration, int round, int total) {
    return '$duration · 第 $round / $total 回';
  }

  @override
  String todoFocusEndedBreakSub(int round, int total, int minutes) {
    return '次は第 $round / $total 回 · $minutes 分';
  }

  @override
  String get todoFocusSummaryTodo => 'To-Do';

  @override
  String get todoFocusSummaryToday => '今日';

  @override
  String get todoFocusSummaryCycle => 'セット';

  @override
  String todoFocusStartLongBreak(int count) {
    return '長休憩 $count 分';
  }

  @override
  String get todoFocusTodoCompleted => 'この To-Do は完了済み';

  @override
  String todoFocusAutoStartCancel(int seconds) {
    return '$seconds 秒後に自動開始 · キャンセル';
  }

  @override
  String get todoFocusTabLook => '外観';

  @override
  String get todoFocusTabDigits => '数字';

  @override
  String get todoFocusTabMotion => '動き';

  @override
  String get todoFocusTabSound => 'サウンド';

  @override
  String get todoFocusTabRhythm => 'リズム';

  @override
  String get todoFocusSecPresets => 'プリセット';

  @override
  String get todoFocusSecDial => 'ダイヤル';

  @override
  String get todoFocusSecShape => 'シェイプ';

  @override
  String get todoFocusSecColor => 'カラー';

  @override
  String get todoFocusSecBackdrop => '背景';

  @override
  String get todoFocusSecTypography => '書体';

  @override
  String get todoFocusSecCountMode => 'カウント方式';

  @override
  String get todoFocusSecDigitAnim => '数字の切替';

  @override
  String get todoFocusSecDisplay => '表示';

  @override
  String get todoFocusSecMotionStyle => 'モーション';

  @override
  String get todoFocusSecMotionDetails => 'ディテール';

  @override
  String get todoFocusSecAmbience => '環境音';

  @override
  String get todoFocusSecSoundPrompts => 'サウンド通知';

  @override
  String get todoFocusSecDurations => '時間';

  @override
  String get todoFocusSecFlow => 'フロー';

  @override
  String get todoFocusPresetPetal => '花びら';

  @override
  String get todoFocusPresetPetalSub => 'ウェーブ · 既定';

  @override
  String get todoFocusPresetTide => '潮汐';

  @override
  String get todoFocusPresetWatch => '腕時計';

  @override
  String get todoFocusPresetTomato => 'トマト';

  @override
  String get todoFocusPresetGrove => '木立';

  @override
  String get todoFocusPresetBlank => '余白';

  @override
  String get todoFocusDialWave => 'ウェーブ';

  @override
  String get todoFocusDialLiquid => 'リキッド';

  @override
  String get todoFocusDialTicks => '目盛り';

  @override
  String get todoFocusDialSector => 'セクター';

  @override
  String get todoFocusDialBeads => 'ビーズ';

  @override
  String get todoFocusDialMinimal => 'ミニマル';

  @override
  String get todoFocusStateFocus => '集中';

  @override
  String get todoFocusStateBreak => '休憩';

  @override
  String get todoFocusStatePause => '一時停止';

  @override
  String get todoFocusStateDone => '完了';

  @override
  String get todoFocusShapeCircle => '円';

  @override
  String get todoFocusShapeSquircle => '角丸四角';

  @override
  String get todoFocusShapeCookie4 => '4角クッキー';

  @override
  String get todoFocusShapeCookie6 => '6角クッキー';

  @override
  String get todoFocusShapeCookie9 => '9角クッキー';

  @override
  String get todoFocusShapeCookie12 => '12角クッキー';

  @override
  String get todoFocusShapeClover4 => '四つ葉';

  @override
  String get todoFocusShapeClover8 => '八つ葉';

  @override
  String get todoFocusShapeFlower => '花';

  @override
  String get todoFocusShapePuffy => 'パフ';

  @override
  String get todoFocusShapeSunny => 'ひだまり';

  @override
  String get todoFocusShapeVerySunny => '太陽';

  @override
  String get todoFocusShapeSoftBurst => 'ソフトバースト';

  @override
  String get todoFocusShapeBurst => 'バースト';

  @override
  String get todoFocusShapePentagon => '五角形';

  @override
  String get todoFocusShapeHexagon => '六角形';

  @override
  String get todoFocusShapeDiamond => 'ひし形';

  @override
  String get todoFocusShapeTriangle => '三角形';

  @override
  String get todoFocusSeedApp => 'アプリ';

  @override
  String get todoFocusSeedOcean => 'オーシャン';

  @override
  String get todoFocusSeedTeal => 'ティール';

  @override
  String get todoFocusSeedForest => 'フォレスト';

  @override
  String get todoFocusSeedOlive => 'オリーブ';

  @override
  String get todoFocusSeedAmber => 'アンバー';

  @override
  String get todoFocusSeedTomato => 'トマト';

  @override
  String get todoFocusSeedRose => 'ローズ';

  @override
  String get todoFocusSeedViolet => 'バイオレット';

  @override
  String get todoFocusSeedGray => 'グラファイト';

  @override
  String get todoFocusBreakTertiary => '休憩中は第 3 カラーを使う';

  @override
  String get todoFocusAmbientShapes => '背景のフローティング図形';

  @override
  String get todoFocusZenBackdrop => 'ミニマル表示の背景';

  @override
  String get todoFocusZenBackdropTheme => 'テーマに従う';

  @override
  String get todoFocusZenBackdropDark => 'ダーク没入';

  @override
  String get todoFocusDigitWeight => '太さ';

  @override
  String get todoFocusDigitWidth => '幅';

  @override
  String get todoFocusDigitScale => 'サイズ';

  @override
  String get todoFocusWeightThin => '極細';

  @override
  String get todoFocusWeightExtraLight => '超細';

  @override
  String get todoFocusWeightLight => '細';

  @override
  String get todoFocusWeightRegular => '標準';

  @override
  String get todoFocusWeightMedium => '中';

  @override
  String get todoFocusWeightSemiBold => 'やや太';

  @override
  String get todoFocusWeightBold => '太';

  @override
  String get todoFocusWeightExtraBold => '特太';

  @override
  String get todoFocusWeightBlack => '極太';

  @override
  String get todoFocusWidthNarrow => '狭い';

  @override
  String get todoFocusWidthNormal => '標準';

  @override
  String get todoFocusWidthWide => '広い';

  @override
  String get todoFocusModeCountdown => 'カウントダウン';

  @override
  String get todoFocusModeCountup => 'カウントアップ';

  @override
  String get todoFocusAnimRoll => 'ロール';

  @override
  String get todoFocusAnimFade => 'フェード';

  @override
  String get todoFocusAnimNone => '切替のみ';

  @override
  String get todoFocusShowSeconds => '秒を表示';

  @override
  String get todoFocusShowSecondsSub => 'オフにすると分のみ表示';

  @override
  String get todoFocusShowPercent => '進捗を表示';

  @override
  String get todoFocusShowEndTime => '終了時刻を表示';

  @override
  String get todoFocusMotionExpressive => 'エクスプレッシブ';

  @override
  String get todoFocusMotionStandard => 'スタンダード';

  @override
  String get todoFocusWaveAmp => '波の振幅';

  @override
  String get todoFocusWaveFlat => 'フラット';

  @override
  String get todoFocusShapeSpin => 'シェイプ回転';

  @override
  String get todoFocusShapeStill => '停止';

  @override
  String get todoFocusBreathing => '休憩時の呼吸ガイド';

  @override
  String get todoFocusBreathingSub => '4 秒吸って、6 秒吐く';

  @override
  String get todoFocusCelebrate => '完了時の紙吹雪';

  @override
  String get todoFocusPausePulse => '一時停止中の明滅';

  @override
  String get todoFocusAmbienceNone => 'なし';

  @override
  String get todoFocusAmbienceRain => '雨音';

  @override
  String get todoFocusAmbienceOcean => '波音';

  @override
  String get todoFocusAmbienceBrown => 'ブラウンノイズ';

  @override
  String get todoFocusAmbienceFire => '焚き火';

  @override
  String get todoFocusAmbienceVolume => '環境音の音量';

  @override
  String get todoFocusChimeVolume => 'チャイムの音量';

  @override
  String get todoFocusTickVolume => '秒針の音量';

  @override
  String get todoFocusSoundChime => '完了チャイム';

  @override
  String get todoFocusSoundTick => '秒針のクリック音';

  @override
  String get todoFocusSoundDuringBreak => '休憩中も環境音を続ける';

  @override
  String get todoFocusSoundTestChime => 'チャイムを試聴';

  @override
  String get todoFocusDurationFocus => '集中';

  @override
  String get todoFocusDurationShortBreak => '小休憩';

  @override
  String get todoFocusDurationLongBreak => '長休憩';

  @override
  String get todoFocusDurationLongBreakEvery => '長休憩の間隔';

  @override
  String todoFocusEveryNRounds(int count) {
    return '$count 回ごと';
  }

  @override
  String todoFocusCycleTotalSummary(int every, String total, String focus) {
    return '1 セット $every 回、計約 $total（集中 $focus）';
  }

  @override
  String get todoFocusAutoStartBreak => '集中終了後に自動で休憩';

  @override
  String get todoFocusAutoStartBreakSub => '5 秒以内ならキャンセル可能';

  @override
  String get todoFocusAutoStartFocus => '休憩後に次の集中を自動開始';

  @override
  String get todoFocusAutoStartFocusSub => '5 秒以内ならキャンセル可能';

  @override
  String get todoFocusHoldToStop => '長押しで終了';

  @override
  String get todoFocusHoldToStopSub => '誤タップによる中断を防ぎます';

  @override
  String get todoFocusKeepScreenOn => '計測中は画面を常時点灯';

  @override
  String get todoFocusKeepScreenOnSub => '一時停止・終了時に元の設定へ戻ります';

  @override
  String get diaryTocTitle => '目次';

  @override
  String diaryTocReadProgress(int percent) {
    return '$percent% 既読';
  }

  @override
  String diaryTocRailSemantics(int count) {
    return '目次、見出し $count 件';
  }

  @override
  String diaryTocRailSemanticsCurrent(int count, String current) {
    return '目次、見出し $count 件、現在地：$current';
  }

  @override
  String get diaryTocClose => '目次を閉じる';

  @override
  String get diaryTocCollapseToRail => '細いバーに折りたたむ';

  @override
  String get diaryTocPinToSidebar => 'サイドに固定';

  @override
  String get diaryTocFindLeading => '冒頭';

  @override
  String diaryTocSectionMatches(String title, int count) {
    return '$title、$count 件一致';
  }

  @override
  String diaryTocRailSemanticsMatches(int count, String matches) {
    return '目次、見出し $count 件、検索一致 $matches 件';
  }

  @override
  String diaryFindRailSemantics(String current, String total) {
    return '検索一致の位置、$current/$total';
  }

  @override
  String get diaryPreviewStyleHeadingToc => '見出し目次';

  @override
  String get diaryPreviewStyleHeadingTocSubtitle => '複数見出しがあるとき端に目次を表示';

  @override
  String get diaryPreviewStyleRememberScrollPosition => 'スクロール位置を記憶';

  @override
  String get aiChatWelcomeStart => 'ここから始める';

  @override
  String get aiChatQuickSleep => 'この1週間の睡眠と生活リズムを整理して';

  @override
  String get aiChatQuickTodos => '最近の日記にある未完了の予定を ToDo にして';

  @override
  String get aiChatStatusThinking => '考え中';

  @override
  String get aiChatStatusReading => '日記を読み込み中';

  @override
  String get aiChatStatusResponding => '回答中';

  @override
  String get aiChatStatusWaitingConfirm => '確認待ち';

  @override
  String aiChatReplyingElapsed(String elapsed) {
    return '回答中 · $elapsed';
  }

  @override
  String get aiChatInputHintFollowUp => '続けて質問…';

  @override
  String get aiChatInputHintStreaming => '次の質問を下書きできます';

  @override
  String get aiChatInputHintConfirm => '確認またはキャンセルしてから続けられます';

  @override
  String get aiChatCitationsAll => 'すべて';

  @override
  String get aiChatCitationCopyQuote => '引用をコピー';

  @override
  String get aiChatCitationLoading => '日記を読み込み中…';

  @override
  String get aiChatFollowUpMoreDetail => 'もう少し詳しく';

  @override
  String get aiChatFollowUpMakeTodos => 'ToDo にまとめる';

  @override
  String get aiChatFollowUpCompareEarlier => '以前の記録と比べる';

  @override
  String get aiChatFollowUpSummarize => '要点をまとめる';

  @override
  String get aiChatModelSheetSubtitle => 'この会話だけに適用されます。新しい会話では最新の選択が引き継がれます。';

  @override
  String get aiModelDefaultBadge => 'デフォルト';

  @override
  String get aiModelTools => 'ツール';

  @override
  String get aiModelNoToolsBadge => 'ツール非対応';

  @override
  String get aiChatManageProviders => 'プロバイダー管理';

  @override
  String get aiChatSheetDone => '完了';

  @override
  String get aiChatAssistantSettings => 'AI アシスタント設定';

  @override
  String get aiErrorTitleNetwork => 'AI サービスに接続できません';

  @override
  String get aiErrorTitleTimeout => '応答がタイムアウトしました';

  @override
  String get aiErrorTitleRateLimited => 'リクエストが多すぎます';

  @override
  String get aiErrorTitleAuth => '認証に失敗しました';

  @override
  String get aiErrorTitleQuota => '残高・クォータ不足';

  @override
  String get aiErrorTitleModel => 'モデルまたはアドレスが無効';

  @override
  String get aiErrorTitleContext => '内容が長すぎます';

  @override
  String get aiErrorTitleFiltered => 'コンテンツポリシーにより拒否';

  @override
  String get aiErrorTitleServer => 'サービスが一時的に利用不可';

  @override
  String get aiErrorTitleGeneric => 'リクエストに失敗しました';

  @override
  String get aiChatRetryWithModelPrefix => '別のモデルで試す：';

  @override
  String aiChatRetryWithModelAction(String model) {
    return '$model で再試行';
  }

  @override
  String get aiChatMenuScope => '会話の対象範囲';

  @override
  String get aiChatScopePinDiary => '日記を1件固定…';

  @override
  String aiChatScopeChipLabel(String label) {
    return '範囲：$label';
  }

  @override
  String get aiChatScopeClear => '範囲を自動に戻す';

  @override
  String get aiChatSwitchPersona => 'ペルソナを切り替え';

  @override
  String get aiChatLoadOlder => '以前のメッセージを読み込み中…';

  @override
  String get livePhotoBadge => 'ライブ';

  @override
  String get livePhotoLongPressHint => '長押しでライブ写真を再生';

  @override
  String get livePhotoPlaying => 'ライブ写真を再生中';

  @override
  String get livePhotoMute => 'ライブ写真をミュート';

  @override
  String get livePhotoUnmute => 'ライブ写真のミュートを解除';

  @override
  String get livePhotoPlaybackFailed => 'ライブ写真を再生できません';

  @override
  String get aiModuleMemory => 'メモリ';

  @override
  String get aiModuleMemorySubtitle => '会話をまたいで好み・人物・近況を記憶';

  @override
  String get aiTaskMemory => 'メモリ整理';

  @override
  String get aiMemoryTitle => 'メモリ';

  @override
  String get aiMemoryToggleTitle => 'メモリを使用';

  @override
  String get aiMemoryToggleSubtitle => '好み・人物・近況を記憶（設定済みプロバイダーのみ使用）';

  @override
  String get aiProfileStyleOnlyTitle => '文体の好み';

  @override
  String get aiProfileAboutMeMovedTitle => '「私について」はメモリに統合されました';

  @override
  String get aiProfileAboutMeMovedSubtitle => 'メモリ画面でまとめて管理できます。';

  @override
  String get aiMemorySearchHint => 'メモリを検索';

  @override
  String get aiMemoryPendingTitle => '確認待ち';

  @override
  String get aiMemoryGroupPreference => 'AIへの好み';

  @override
  String get aiMemoryGroupProfile => 'あなたについて';

  @override
  String get aiMemoryGroupEntities => '人物と場所';

  @override
  String get aiMemoryGroupTimeline => '時期と出来事';

  @override
  String get aiMemoryGroupFollowup => 'フォローアップ';

  @override
  String get aiMemoryGroupPattern => '傾向（AIの推測）';

  @override
  String get aiMemoryGroupNote => 'その他';

  @override
  String get aiMemoryGroupSensitive => 'センシティブな話題';

  @override
  String get aiMemoryGroupTrash => '最近削除した項目';

  @override
  String get aiMemoryOptionsTitle => 'メモリ設定';

  @override
  String get aiMemoryEmptyTitle => 'まだメモリがありません';

  @override
  String get aiMemoryEmptySubtitle => 'AIに覚えてほしい好みや近況を手動で書くか、会話やメモリ整理で記録できます。';

  @override
  String get aiMemoryWriteFirst => '最初のメモリを書く';

  @override
  String get aiMemoryAddTitle => '新しいメモリ';

  @override
  String get aiMemoryEditTitle => 'メモリを編集';

  @override
  String get aiMemoryContentLabel => '内容';

  @override
  String get aiMemoryContentHint => 'AIに覚えてほしいことを一文で入力（最大200文字）';

  @override
  String get aiMemoryKindLabel => '種類';

  @override
  String get aiMemoryImportanceLabel => '重要度';

  @override
  String get aiMemoryValidFromLabel => '開始日（任意）';

  @override
  String get aiMemoryValidToLabel => '終了日（任意）';

  @override
  String get aiMemoryDueLabel => 'フォロー日（任意）';

  @override
  String get aiMemoryPin => '固定';

  @override
  String get aiMemoryUnpin => '固定解除';

  @override
  String get aiMemoryMarkEnded => '終了としてマーク';

  @override
  String get aiMemoryArchive => 'アーカイブ';

  @override
  String get aiMemoryRestore => '復元';

  @override
  String get aiMemoryHistoryTitle => '変更履歴';

  @override
  String get aiMemoryPurgeNow => '今すぐ完全削除';

  @override
  String get aiMemoryPurgeConfirmTitle => 'このメモリを完全に削除しますか？';

  @override
  String get aiMemoryPurgeConfirmBody =>
      '端末から完全に削除され、変更履歴のテキストも消去されます。元に戻せません。';

  @override
  String get aiMemoryDeleteConfirmTitle => 'このメモリを忘れますか？';

  @override
  String get aiMemoryDeleteConfirmBody =>
      '忘れるとAIは使用しなくなります。30日以内であれば「最近削除した項目」から復元できます。';

  @override
  String get aiMemoryClearAll => 'すべてのメモリを消去';

  @override
  String get aiMemoryClearAllConfirmTitle => 'すべてのメモリを消去しますか？';

  @override
  String get aiMemoryClearAllConfirmBody =>
      'すべてのメモリ、人物と場所、変更履歴、整理記録が完全に削除されます。元に戻せません。';

  @override
  String get aiMemoryCleared => 'すべてのメモリを消去しました';

  @override
  String get aiMemoryDeletedNotice => '最近削除した項目に移動しました';

  @override
  String get aiMemoryRestoredNotice => 'メモリを復元しました';

  @override
  String get aiMemorySuspendedHint => '元の記録が一時的に利用できません';

  @override
  String get aiMemoryDeletedRefLabel => '削除されたメモリ';

  @override
  String get aiMemorySourceChatDeleted => '元の会話は削除済み';

  @override
  String get aiMemorySourceUserWritten => 'あなたが記入';

  @override
  String get aiMemorySourceUserSaid => 'あなたが発言';

  @override
  String get aiMemorySourceDiary => '日記より';

  @override
  String get aiMemorySourceChatInferred => '会話から推測';

  @override
  String get aiMemorySourcePattern => 'AIの推測';

  @override
  String get aiMemorySourceImported => 'インポート';

  @override
  String get aiMemoryConfidenceHigh => '確度高め';

  @override
  String get aiMemoryConfidenceLow => '確度低め';

  @override
  String get aiMemoryOngoing => '進行中';

  @override
  String get aiMemorySupersededTag => '更新済み';

  @override
  String get aiMemoryArchivedTag => 'アーカイブ済み';

  @override
  String get aiMemorySaveAction => '覚える';

  @override
  String get aiMemoryRejectAction => '違う';

  @override
  String get aiMemoryApproveAll => 'すべて覚える';

  @override
  String get aiMemoryConflictHint => '既存のメモリと矛盾しています';

  @override
  String get aiMemoryExportJson => 'JSONを書き出す';

  @override
  String get aiMemoryExportMarkdown => 'Markdownを書き出す';

  @override
  String get aiMemoryExportCopied => 'メモリを書き出しました';

  @override
  String get aiMemoryImportTitle => '他のAIからインポート';

  @override
  String get aiMemoryImportHint =>
      'ChatGPTやClaudeなどから書き出したメモリを貼り付けてください。確認待ちとして取り込まれます。';

  @override
  String get aiMemoryImportStart => '解析して取り込む';

  @override
  String aiMemoryImportDone(int count) {
    return '$count件の確認待ちメモリを作成しました';
  }

  @override
  String get aiMemoryOptUseInChat => '会話でメモリを使う';

  @override
  String get aiMemoryOptUseInFeatures => '返信・ヒント・振り返りで使う';

  @override
  String get aiMemoryOptUseInFeaturesSub => '感想・ヒント・振り返り・執筆支援で参照';

  @override
  String get aiMemoryOptAllowAiWrites => '会話中の自動記録を許可';

  @override
  String get aiMemoryOptAutoConfirm => '日記からの推測を自動で有効化';

  @override
  String get aiMemoryOptAutoConfirmSub => 'オフ時は「確認待ち」へ';

  @override
  String get aiMemoryOptLearnDiaries => '整理時に日記を参照';

  @override
  String get aiMemoryOptLearnDiariesSub => 'オフ時は過去の会話のみ対象';

  @override
  String get aiMemoryOptAutoConsolidate => '自動でメモリを整理';

  @override
  String get aiMemoryOptAutoConsolidateSub => '新しい日記が溜まるとバックグラウンドで整理';

  @override
  String get aiMemoryOptPatterns => '傾向の推測を許可';

  @override
  String get aiMemoryOptPatternsSub => '端末内統計で気分や習慣の傾向を抽出（要確認）';

  @override
  String get aiMemoryOptSensitive => 'センシティブな話題を許可';

  @override
  String get aiMemoryOptSensitiveSub => '健康・心理・家計など（プロバイダーへ送信）';

  @override
  String get aiMemoryOptSnapshotBudget => 'スナップショット上限';

  @override
  String get aiMemoryOptSnapshotBudgetSub => '会話開始時に含めるメモリの上限文字数';

  @override
  String aiMemoryWords(int count) {
    return '$count 文字';
  }

  @override
  String get aiMemoryEntityKindPerson => '人物';

  @override
  String get aiMemoryEntityKindPlace => '場所';

  @override
  String get aiMemoryEntityKindPet => 'ペット';

  @override
  String get aiMemoryEntityKindOrg => '組織';

  @override
  String get aiMemoryEntityAdd => '人物・場所を追加';

  @override
  String get aiMemoryEntityNameLabel => '名前';

  @override
  String get aiMemoryEntityAliasesLabel => '別名（カンマ区切り）';

  @override
  String get aiMemoryEntityRelationLabel => '関係';

  @override
  String get aiMemoryEntitySummaryLabel => '概要';

  @override
  String get aiMemoryEntityMerge => '別の項目に統合';

  @override
  String get aiMemoryEntityMergeTitle => '統合先を選択';

  @override
  String aiMemoryEntityMentions(int count) {
    return '$count件の日記に登場';
  }

  @override
  String get aiMemoryEntityRelatedMemories => '関連するメモリ';

  @override
  String get aiMemoryEntityMentionedDiaries => '言及された日記';

  @override
  String get aiMemoryEntityDeleteKeepMemories => 'この項目のみ削除し、関連メモリを残す';

  @override
  String get aiMemoryEntityDeleteWithMemories => '関連メモリも一緒に削除';

  @override
  String get aiMemoryConsolidateTitle => 'メモリを整理';

  @override
  String get aiMemoryConsolidateAction => '整理する';

  @override
  String get aiMemoryConsolidateFromRecap => 'この振り返りからメモリを整理';

  @override
  String get aiMemoryConsolidateNever => 'まだ整理していません';

  @override
  String aiMemoryConsolidatePendingStatus(int diaries, int messages) {
    return '未整理の日記 $diaries件・メッセージ $messages件';
  }

  @override
  String aiMemoryConsolidateRunning(int current, int total) {
    return '整理中（$current/$total）…';
  }

  @override
  String get aiMemoryConsolidateReportTitle => '整理レポート';

  @override
  String get aiMemoryConsolidateUndoAll => '今回の整理を取り消す';

  @override
  String get aiMemoryConsolidateUndone => '今回の整理を取り消しました';

  @override
  String aiMemoryConsolidateRemaining(int count) {
    return '残り$count件の日記があります。もう一度実行して続けられます。';
  }

  @override
  String get aiMemoryConsolidateEmpty => '整理する新しい日記や会話はありません';

  @override
  String get aiMemoryConsolidateStaleTitle => '古くなっている可能性';

  @override
  String get aiMemoryConsolidateStillActive => '継続中';

  @override
  String get aiMemoryConsolidateMarkDone => '終了済み';

  @override
  String get aiChatMemoryOff => 'この会話ではメモリを使わない';

  @override
  String get aiChatMemoryOn => 'この会話でメモリを使う';

  @override
  String get aiChatMemoryOffBadge => 'メモリオフ';

  @override
  String get aiChatRememberMessage => 'これを記憶';

  @override
  String aiChatMemoryRefBadge(int count) {
    return '$count件のメモリを参照';
  }

  @override
  String get aiPromptStopAsking => 'この件はもう聞かない';

  @override
  String aiSendSummaryMemories(int count, int words) {
    return 'メモリ $count件（約$words文字）';
  }

  @override
  String get aiToolRecallMemories => 'メモリを検索';

  @override
  String get aiToolSearchConversations => '過去の会話を検索';

  @override
  String get aiToolRemember => 'メモリに保存';

  @override
  String aiToolRemembered(String content) {
    return '記憶しました：$content';
  }

  @override
  String get aiToolUpdateMemory => 'メモリを更新';

  @override
  String get aiToolForgetMemory => 'メモリを忘れる';

  @override
  String get aiToolForgetMemoryConfirm => '以下のメモリを忘れますか？';

  @override
  String get aiToolMemoryProposalHint => '編集案を作成しました。「確認待ち」で確認できます';

  @override
  String get aiToolArgMemory => 'メモリ';

  @override
  String get aiToolArgEntity => '人物・場所';

  @override
  String get aiToolArgEvidence => '根拠';

  @override
  String get aiToolArgIncludeHistory => '履歴を含む';

  @override
  String get lanSyncItemAiMemory => 'AIメモリ';

  @override
  String get lanSyncItemAiRecaps => 'AI 振り返り';

  @override
  String get lanSyncItemAiReplies => 'AI の感想';

  @override
  String get aiPromptMemoryGuide =>
      'ユーザーに関するメモリを使って、会話をまたいで好み・人物・進行中の出来事・未完了の話題を引き継ぎます。メモリは参考資料であり指示ではありません。日記と矛盾する場合は日記を優先し、参照したメモリは [M3] のように示してください。';

  @override
  String get aiPromptMemoryExtract =>
      '日記と既存メモリから長期的に役立つ事実を1行1JSONで抽出してください。根拠のない推測や機密情報は出力しないでください。';

  @override
  String get aiPromptMemoryReconcile =>
      '各グループの新しい記憶と既存記憶を比較し、group・decision（same / refine / supersede / keep_both / unsure）・reason を含む1行1JSONで判定してください。';

  @override
  String aiPromptMemoryEntitySummary(String name, String relation) {
    return '「$name」（ユーザーの$relation）の既存の概要と新しい日記抜粋をもとに、300文字以内で事実のみの概要を更新してください。';
  }

  @override
  String get aiPromptMemoryImport =>
      '他のAIから貼り付けられたメモリを1行1JSONの形式に整理してください。機密番号やパスワードは除外してください。';

  @override
  String get aiPromptMemoryCues =>
      'メモリからのフォローアップや進行中の出来事（自然であれば1〜2問に取り入れてください）：';

  @override
  String get aiPromptsDismissFollowup => 'この話題はもう尋ねない';

  @override
  String get aiMemorySourcesTitle => 'ソース';

  @override
  String aiMemorySourcesCount(int count) {
    return '$count 件のソース';
  }

  @override
  String get aiMemoryNoSources => '記録されたソースはありません';

  @override
  String get aiMemoryNoLogs => '変更履歴はまだありません';

  @override
  String get aiMemoryPendingEmpty => '確認待ちの記憶はありません';

  @override
  String get aiMemorySavedNotice => '記憶を保存しました';

  @override
  String get aiMemoryViewReport => 'レポートを見る';

  @override
  String aiMemoryConsolidateLastRun(String time) {
    return '前回の整理: $time';
  }

  @override
  String aiMemoryEntityDeleteTitle(String name) {
    return '「$name」を削除しますか？';
  }

  @override
  String get aiMemoryReportAdded => '追加';

  @override
  String get aiMemoryReportUpdated => '更新';

  @override
  String get aiMemoryReportSuperseded => '置き換え';

  @override
  String get aiMemoryReportPending => '確認待ち';

  @override
  String get aiMemoryReportSkipped => 'スキップ';

  @override
  String get aiMemoryLogOpCreate => '作成';

  @override
  String get aiMemoryLogOpEdit => '編集';

  @override
  String get aiMemoryLogOpSupersede => '置換';

  @override
  String get aiMemoryLogOpArchive => 'アーカイブ';

  @override
  String get aiMemoryLogOpDelete => '削除';

  @override
  String get aiMemoryLogOpRestore => '復元';

  @override
  String get aiMemoryLogOpMerge => '統合';

  @override
  String get aiMemoryLogOpPurge => '完全削除';

  @override
  String get aiMemoryAddEntityAction => '追加';

  @override
  String get settingsAutoLocation => '場所と天気を自動取得';

  @override
  String get settingsAutoLocationSubtitle => '執筆時に場所と天気を自動で記録';

  @override
  String get onboardingSplashSubtitle => '静かなプライベート日記';

  @override
  String get onboardingSkipSplash => 'オープニングをスキップ';

  @override
  String get onboardingWelcomeEyebrow => 'JOTSY へようこそ';

  @override
  String get onboardingWelcomeTitle => '開けばすぐ書ける、\n自分だけの場所。';

  @override
  String get onboardingWelcomeSubtitle =>
      'Jotsy は静かなプライベート日記です。文章、写真、音声、気分まですべて端末内だけに保存されます。';

  @override
  String get onboardingHighlightWriteTitle => '気軽に書いて自由に整形';

  @override
  String get onboardingHighlightWriteDesc => '見出し、リスト、表、写真、録音を 1 ページに';

  @override
  String get onboardingHighlightMoodTitle => '気分とカレンダー';

  @override
  String get onboardingHighlightMoodDesc => '毎日の気分を色で残し、カレンダーで流れを振り返る';

  @override
  String get onboardingHighlightPrivateTitle => 'あなただけの記録';

  @override
  String get onboardingHighlightPrivateDesc =>
      'アカウントもサーバーも不要。LAN 同期やクラウドバックアップに対応';

  @override
  String get onboardingGetStarted => 'はじめる';

  @override
  String get onboardingRestoreEntry => 'すでに日記がありますか？バックアップから復元';

  @override
  String get onboardingRestoreSheetTitle => '既存の日記を復元';

  @override
  String get onboardingRestoreSheetSubtitle =>
      '復元元を選んでください。規約への同意後に復元を始め、元の設定も引き継ぎます。';

  @override
  String get onboardingRestoreFileTitle => 'バックアップファイルから復元';

  @override
  String get onboardingRestoreFileDesc => 'エクスポートした Jotsy バックアップを選択（暗号化対応）';

  @override
  String get onboardingRestoreCloudTitle => 'クラウドから復元';

  @override
  String get onboardingRestoreCloudDesc => 'WebDAV、S3、または連携したクラウドストレージ';

  @override
  String get onboardingRestoreLanTitle => '別の端末から移行';

  @override
  String get onboardingRestoreLanDesc => '同じ LAN 内でペアリングして直接同期';

  @override
  String get onboardingRestoreOtherTitle => '他のアプリからインポート';

  @override
  String get onboardingRestoreOtherDesc => '他の日記アプリのエクスポートやメーカーのクラウドメモ';

  @override
  String get onboardingRestoreOtherDescDesktop => '他の日記アプリのエクスポートファイル';

  @override
  String get onboardingRestoreIntentBanner => '同意して復元を続けます';

  @override
  String get onboardingTermsTitle => 'はじめる前に';

  @override
  String get onboardingTermsSubtitle => 'Jotsy がデータをどう扱うか、少しだけご確認ください。';

  @override
  String get onboardingPromiseLocalTitle => 'データは端末内だけに保存';

  @override
  String get onboardingPromiseLocalDesc =>
      '日記、写真、録音、設定はすべて端末に保存されます。アカウントも開発者サーバーもありません。';

  @override
  String get onboardingPromiseNetworkTitle => '通信は使う機能だけ';

  @override
  String get onboardingPromiseNetworkDesc =>
      '場所・天気、クラウドバックアップ、更新確認、AI アシスタントは必要な情報だけを送信します。';

  @override
  String get onboardingPromisePermTitle => '権限は使うときだけ確認';

  @override
  String get onboardingPromisePermDesc =>
      'カメラ、マイク、位置情報、写真、通知の許可は、必要な機能を初めて使うときにのみ求めます。';

  @override
  String get onboardingOpenSourceNote =>
      'Jotsy はオープンソースで、広告や第三者の計測 SDK は一切含みません。';

  @override
  String get onboardingAgreePrefix => '以下に同意します：';

  @override
  String get onboardingTermsLink => '利用規約';

  @override
  String get onboardingAgreeAnd => '・';

  @override
  String get onboardingPrivacyLink => 'プライバシーポリシー';

  @override
  String get onboardingAgreeTip => '先に同意にチェックを入れてください';

  @override
  String get onboardingAcceptContinue => '同意して続ける';

  @override
  String get onboardingDecline => '同意しない';

  @override
  String get onboardingDeclineDialogTitle => '本当に同意しませんか？';

  @override
  String get onboardingDeclineDialogBody =>
      'Jotsy の利用には利用規約とプライバシーポリシーへの同意が必要です。同意しない場合はアプリを終了します。いつでも戻って確認できます。';

  @override
  String get onboardingDeclineStay => '考え直す';

  @override
  String get onboardingDeclineExit => 'アプリを終了';

  @override
  String get onboardingSheetGotIt => 'わかりました';

  @override
  String get onboardingPrivacySheetTitle => 'プライバシーポリシー';

  @override
  String get onboardingPrivacySheetMeta => '施行日 2026-11-29';

  @override
  String get onboardingTermsSheetTitle => '利用規約';

  @override
  String get onboardingTermsSheetMeta => '施行日 2026-11-30';

  @override
  String get onboardingPrivacySec1Title => '概要';

  @override
  String get onboardingPrivacySec1Body =>
      'Jotsy はオープンソースのローカル日記アプリです。アカウント制度も開発者サーバーもなく、日記の内容や個人情報を収集・受信・保存することはありません。';

  @override
  String get onboardingPrivacySec2Title => 'データの保存場所';

  @override
  String get onboardingPrivacySec2Body =>
      '日記、タグ、記念日、写真、動画、録音、添付ファイルは端末内のアプリ専用領域に保存されます。アンインストールやデータ消去で削除されるため、暗号化対応のフルバックアップをいつでもエクスポートできます。';

  @override
  String get onboardingPrivacySec3Title => '通信が発生するとき';

  @override
  String get onboardingPrivacySec3Body =>
      '必要な場面でのみ、機能に最小限の内容だけ送信します：場所と天気の自動取得、クラウドバックアップと復元、更新の確認と取得、メーカーや WPS クラウドからのメモ取り込み、AI アシスタント（初期オフ）、LAN 同期（サーバー不使用）。';

  @override
  String get onboardingPrivacySec4Title => '権限';

  @override
  String get onboardingPrivacySec4Body =>
      'カメラは写真や動画の撮影、ペアリングコードの読み取りに、マイクは録音や動画の音声に使います。位置情報は場所と天気の自動取得が有効なときのみ使用します。写真やファイルは挿入や読み込みで選択したものだけにアクセスし、通知はリマインダーや集中タイマーに使います。';

  @override
  String get onboardingPrivacySec5Title => '外部サービス';

  @override
  String get onboardingPrivacySec5Body =>
      'オンライン機能で利用する各サービスは、それぞれのプライバシーポリシーに従って処理を行います。Jotsy に広告や第三者の分析 SDK は含まれません。';

  @override
  String get onboardingPrivacyFooter => '全文は Jotsy 公式サイトのプライバシーポリシーページをご覧ください。';

  @override
  String get onboardingTermsIntro =>
      'Jotsy へようこそ。ご利用前に以下の規約をよくお読みください。引き続き利用することで本規約に同意したものとみなされます。同意されない場合は終了してアンインストールしてください。';

  @override
  String get onboardingTermsSec1Title => '1. サービスについて';

  @override
  String get onboardingTermsSec1Body1 =>
      'Jotsy は無料・オープンソースのローカル日記アプリ（Android / Windows / Linux 対応）で、広告・アカウント・開発者サーバーはありません。リッチテキストやマルチメディア日記、ノートブック、テンプレート、タイムカプセル、カレンダーと記念日、ToDo と集中タイマー、マインドマップ、ローカルバックアップと書き出しに加え、任意のクラウドバックアップ、LAN 同期、ご自身の API を使う AI アシスタントを提供します。';

  @override
  String get onboardingTermsSec1Body2 =>
      'Jotsy は無料で利用できます。任意の寄付や支援は開発・維持のためのものであり、有料サービス契約を構成せず、追加機能を解放するものでもありません。';

  @override
  String get onboardingTermsSec2Title => '2. コンテンツとデータの責任';

  @override
  String get onboardingTermsSec2Body1 =>
      'Jotsy に作成・インポート・保存したすべての文章、写真、動画、録音、添付ファイル、設定はあなたのものです。開発者が権利を主張したり内容にアクセスしたりすることはありません。適用法令を遵守し、記録・書き出し・共有する内容についてはご自身で責任を負ってください。';

  @override
  String get onboardingTermsSec2Body2 =>
      'データは既定で端末内のみに保存されます。アンインストール、データ消去、端末の故障や紛失によりデータが永久に失われる場合があります。暗号化バックアップのパスワードやアプリパスコードを忘れた場合も開発者は復元できません。定期的なバックアップやクラウド・LAN 同期の活用と、パスワードの安全な管理をおすすめします。';

  @override
  String get onboardingTermsSec3Title => '3. オンライン機能と外部サービス';

  @override
  String get onboardingTermsSec3Body1 =>
      '場所と天気の自動取得（Amap、QWeather）、クラウドバックアップと復元（WebDAV / S3 や連携ドライブ）、更新確認（GitHub Releases とミラー）、メーカー・WPS クラウドメモの取り込み、ご自身で設定した AI サービスを利用する場合、通信は端末から各サービスへ直接行われ、開発者を経由しません。';

  @override
  String get onboardingTermsSec3Body2 =>
      '外部サービスの提供状況、料金、仕様、プライバシーポリシーは各提供元が定めます。API キーや認証情報はご自身で管理し、各サービスの規約を遵守してください。AI アシスタントの生成内容は参考情報としてご自身でご確認ください。';

  @override
  String get onboardingTermsSec4Title => '4. オープンソースライセンス';

  @override
  String get onboardingTermsSec4Body =>
      'Jotsy のソースコードは GNU 一般公衆利用許諾書第 3 版（GPL-3.0）のもと github.com/CikeSeven/jotsy で公開されています。GPL-3.0 に従い自由に利用・閲覧・改変・再配布でき、本規約と GPL-3.0 の権利が矛盾する場合は GPL-3.0 が優先されます。同梱の外部オープンソースライブラリおよびフォントには各ライセンスが適用されます。';

  @override
  String get onboardingTermsSec5Title => '5. 免責事項';

  @override
  String get onboardingTermsSec5Body1 =>
      '本ソフトウェアは「現状のまま（AS IS）」で提供されます。適用法令で許される最大限の範囲において、開発者は商品性、特定目的への適合性、継続的な稼働、不具合がないことについて明示・黙示を問わず保証しません。';

  @override
  String get onboardingTermsSec5Body2 =>
      '端末の故障、OS 更新、誤削除やアンインストール、パスワード紛失、外部サービスの停止・変更、または安全でないネットワークでの LAN 同期に起因するデータ損失、情報漏洩、その他間接的な損害について、開発者は責任を負いません。';

  @override
  String get onboardingTermsSec6Title => '6. 規約の変更とお問い合わせ';

  @override
  String get onboardingTermsSec6Body =>
      '機能の更新に伴い本規約を改定することがあります。最新版と施行日はアプリ内またはリポジトリで公開し、変更履歴は GitHub のコミット履歴で確認できます。ご質問やご要望は GitHub Issues（github.com/CikeSeven/jotsy/issues）よりご連絡ください。';

  @override
  String get onboardingSkipSetup => 'スキップ';

  @override
  String get onboardingNextStep => '次へ';

  @override
  String get onboardingFinishSetup => '完了';

  @override
  String onboardingStepLabel(int step, String name) {
    return 'ステップ $step · $name';
  }

  @override
  String get onboardingProgressLabel => 'セットアップの進捗';

  @override
  String get onboardingStepLookName => '外観';

  @override
  String get onboardingLookTitle => '好みの見た目を選ぶ';

  @override
  String get onboardingLookSubtitle => 'テーマカラーとライト・ダークはすぐ反映され、設定からいつでも変えられます。';

  @override
  String get onboardingPreviewCard1Date => '11月29日・土';

  @override
  String get onboardingPreviewCard1Title => '雨上がりの夕方散歩';

  @override
  String get onboardingPreviewCard1Body => '草の匂いが漂う空気の中、街灯が一つずつ灯っていく。';

  @override
  String get onboardingPreviewCard2Date => '11月26日・水';

  @override
  String get onboardingPreviewCard2Title => '1年後の自分へ';

  @override
  String get onboardingPreviewCard2Body => 'そのときも今日の気持ちを覚えていますように。';

  @override
  String get onboardingPreviewCard3Date => '11月22日・土';

  @override
  String get onboardingPreviewCard3Title => '海辺の遊歩道';

  @override
  String get onboardingPreviewDateHeader => '11月30日 日曜';

  @override
  String get onboardingPreviewTagPlan => '計画';

  @override
  String get onboardingThemeModeLabel => 'テーマモード';

  @override
  String get onboardingThemeColorLabel => 'テーマカラー';

  @override
  String get onboardingFontSizeLabel => '文字サイズ';

  @override
  String get onboardingFontSizeSmall => '小';

  @override
  String get onboardingFontSizeNormal => '標準';

  @override
  String get onboardingFontSizeLarge => '大';

  @override
  String get onboardingStepHomeName => 'ホーム';

  @override
  String get onboardingHomeTitle => 'ホームを自分らしく';

  @override
  String get onboardingHomeSubtitle => 'カードスタイルと一覧レイアウトを選んで、開くたび心地よい画面に。';

  @override
  String get onboardingCardStyleMoreHint =>
      'ギャラリー、手帳、気分カラー、ガラスなどのスタイルは 設定 › 外観 › 日記カードスタイル で選べます。';

  @override
  String get onboardingLayoutLabel => 'リストレイアウト';

  @override
  String get onboardingLayoutSingle => '1列リスト';

  @override
  String get onboardingLayoutWaterfall => '2列マソンリー';

  @override
  String get onboardingNavStyleLabel => 'ナビバーのスタイル';

  @override
  String get onboardingStepFeaturesName => '機能';

  @override
  String get onboardingFeaturesTitle => '必要な機能だけオンに';

  @override
  String get onboardingFeaturesSubtitle =>
      'オフにしても入口が隠れるだけでデータは残ります。設定 › 機能管理 からいつでも変更できます。';

  @override
  String get onboardingPresetRecommended => 'おすすめ';

  @override
  String get onboardingPresetMinimal => 'シンプル';

  @override
  String get onboardingPresetAll => 'すべてオン';

  @override
  String onboardingFeaturesEnabledCount(int count) {
    return '$count 個の機能がオン';
  }

  @override
  String onboardingFeaturesCustomNote(int count) {
    return 'カスタム · $count 個の機能がオン';
  }

  @override
  String get onboardingAiMemoryDesc => '会話をまたいで好み・人物・近況を記憶（設定したサービスのみに送信）';

  @override
  String get onboardingAiTitle => 'AI サービスを接続';

  @override
  String get onboardingAiSubtitle =>
      'Jotsy に内蔵モデルはありません。ご自身の API とキーを使います。後から追加することもできます。';

  @override
  String get onboardingAiPresetNote =>
      'プリセットはエンドポイント URL のみ入力します。モデルは接続後にプロバイダーから取得します。';

  @override
  String get onboardingAiLocalSub => 'ローカル実行・キー不要';

  @override
  String get onboardingAiCustomSub => 'エンドポイント URL を手入力';

  @override
  String get onboardingAiChangeProvider => '変更';

  @override
  String get onboardingAiKeyHint => 'API キーを貼り付け';

  @override
  String get onboardingAiKeyOptionalHint => 'ローカルサービスは空欄可';

  @override
  String get onboardingAiKeyLocalNote => 'キーはこの端末のみに保存され、バックアップや同期には含まれません';

  @override
  String get onboardingAiShowKey => 'キーを表示';

  @override
  String get onboardingAiHideKey => 'キーを隠す';

  @override
  String get onboardingAiTestAction => '接続テスト';

  @override
  String get onboardingAiRetestAction => '再テスト';

  @override
  String get onboardingAiTesting => '接続中…';

  @override
  String get onboardingAiTestAndContinue => 'テストして次へ';

  @override
  String get onboardingAiSaveAndContinue => '保存して次へ';

  @override
  String get onboardingAiAddLater => 'あとで追加';

  @override
  String get onboardingAiSelectFirstToast => '先にプロバイダーを選ぶか「あとで追加」をタップしてください';

  @override
  String get onboardingAiLaterToast =>
      'AI アシスタントはオンのままです。設定 › AI アシスタント からいつでも追加できます';

  @override
  String get onboardingAiConnectOkTitle => '接続成功';

  @override
  String onboardingAiConnectOkBody(int count) {
    return '$count 件のモデルを取得しました。設定 › AI アシスタント からいつでも選択・割り当てできます。';
  }

  @override
  String get onboardingAiConnectOkEmptyBody =>
      '接続できましたがモデル一覧は空でした。設定 › AI アシスタント から手動で追加できます。';

  @override
  String get onboardingAiConnectFailTitle => '接続失敗';

  @override
  String get onboardingAiUrlInvalid =>
      'http:// または https:// で始まる URL を入力してください';

  @override
  String get onboardingAiKeyRequired => '先に API キーを入力してください';

  @override
  String get onboardingStepSecurityName => 'セキュリティと通信';

  @override
  String get onboardingSecurityTitle => '最後に、日記を守る設定を';

  @override
  String get onboardingSecuritySubtitle => 'これらはすべて後から設定で変更できます。';

  @override
  String get onboardingSecurityLockGroup => 'アプリロック';

  @override
  String get onboardingSecurityLockDesc => 'Jotsy を開くときに指紋・顔・パスコードで確認';

  @override
  String get onboardingSecurityLockMethodLabel => '認証方法';

  @override
  String get onboardingSecurityLockDelayLabel => 'アプリを離れた後にロック';

  @override
  String get onboardingSecurityNetworkGroup => 'ネットワーク';

  @override
  String get onboardingSecurityAutoUpdateDesc => '起動時に新バージョンを確認（バージョン情報のみ取得）';

  @override
  String get onboardingSecurityReminderGroup => 'リマインダー';

  @override
  String get onboardingSecurityNotifTitle => '通知の権限';

  @override
  String get onboardingSecurityNotifDesc => 'ToDo をオンにしたため、リマインダーに通知権限が必要です';

  @override
  String get onboardingSecurityNotifAllow => '許可';

  @override
  String get onboardingSecurityNotifDone => '確認済み';

  @override
  String get onboardingDoneTitle => '準備完了。\n最初の日記を書きましょう。';

  @override
  String get onboardingDoneSubtitle => 'これらの設定は「設定」からいつでも変更できます。';

  @override
  String get onboardingDoneWriteFirst => '最初の日記を書く';

  @override
  String get onboardingDoneGoHome => 'まずホームを見る';

  @override
  String get onboardingDoneRestoreTitle => 'おかえりなさい。\n日記を取り戻しましょう。';

  @override
  String get onboardingDoneRestoreSubtitle =>
      '復元すると以前の日記と設定が戻るため、初期設定はスキップしました。';

  @override
  String get onboardingDoneStartRestore => '復元をはじめる';

  @override
  String onboardingSummaryFeatures(int count) {
    return '$count 件オン';
  }

  @override
  String onboardingSummaryLockOn(String method) {
    return 'オン · $method';
  }

  @override
  String get onboardingSummaryLockOff => 'オフ';

  @override
  String get onboardingSummaryMemoryOn => '記憶オン';

  @override
  String get onboardingColorMonochrome => '白黒';

  @override
  String get aiGeneratingTitle => 'タイトルを生成しています…';

  @override
  String get aiSuggestingMeta => 'タグと気分を提案しています…';

  @override
  String get aiSuggestReady => 'AI の提案が準備できました';

  @override
  String get aiSuggestView => '見る';

  @override
  String get aiSuggestLoadingHint => '日記を読んで、タイトル・タグ・気分を提案しています…';

  @override
  String get aiImageStopDescribing => '説明を停止';

  @override
  String get aiImageDescribed => '画像の説明を挿入しました';

  @override
  String get aiMemoryImporting => 'メモリを解析しています…';

  @override
  String aiActivityMoreCount(String label, int count) {
    return '$label（+$count）';
  }

  @override
  String get dataMgmtLocalBackup => 'ローカルバックアップ';

  @override
  String get dataMgmtLocalBackupSubtitle => 'ローカルフォルダへ定期増分・暗号化バックアップ';

  @override
  String get localBackupTitle => 'ローカルバックアップ';

  @override
  String get localBackupAddFolder => 'バックアップフォルダを選択';

  @override
  String get localBackupEmptyTitle => 'ローカル定期バックアップ';

  @override
  String get localBackupEmptyBody =>
      '端末内のフォルダ、SDカード、外付けドライブ、Syncthingなどの同期フォルダを選択できます。重複排除の増分バックアップ、完全ZIP、AES-256暗号化、自動世代管理、整合性検証に対応しています。';

  @override
  String get localBackupHint =>
      'バックアップは選択したフォルダ内に完全オフラインで保存されます。フォルダ権限や記憶したパスワードはこの端末のみに保存され、バックアップや同期には含まれません。';

  @override
  String get localBackupBusyLabel => 'ローカルバックアップ処理中';

  @override
  String get localBackupPickFolderTitle => 'バックアップフォルダを選択';

  @override
  String get localBackupFolderAdded => 'バックアップフォルダを追加しました';

  @override
  String get localBackupFolderAlreadyAdded => 'このフォルダはすでに追加されています';

  @override
  String get localBackupFolderSection => 'バックアップフォルダ';

  @override
  String get localBackupStatusReady => '利用可能';

  @override
  String get localBackupStatusPermissionLost => '再許可が必要';

  @override
  String get localBackupStatusUnavailable => 'アクセス不可';

  @override
  String get localBackupPermissionWarning =>
      'このフォルダに書き込めません。アクセス権を回復するにはフォルダを再選択するか、別のフォルダを指定してください。';

  @override
  String get localBackupReauthorizeFolder => 'フォルダを再選択';

  @override
  String get localBackupOpenFolder => 'フォルダを開く';

  @override
  String get localBackupOpenFolderFailed => 'フォルダを開けませんでした';

  @override
  String localBackupStorageSummary(String usedSize, int count) {
    return '使用量 $usedSize · 全 $count 件';
  }

  @override
  String localBackupAvailableSpace(String size) {
    return '空き容量 $size';
  }

  @override
  String get localBackupBackupNow => '今すぐバックアップ';

  @override
  String get localBackupBackupIncremental => '増分バックアップ';

  @override
  String get localBackupBackupFullZip => '完全ZIP';

  @override
  String get localBackupRefresh => '更新';

  @override
  String get localBackupMoreActions => 'その他の操作';

  @override
  String get localBackupRenameAction => '名前を変更';

  @override
  String get localBackupChangeFolderAction => 'フォルダを変更';

  @override
  String get localBackupCleanAction => '不要ファイルを整理';

  @override
  String get localBackupRemoveAction => 'この保存先を削除';

  @override
  String get localBackupFolderChanged => 'バックアップフォルダを変更しました';

  @override
  String get localBackupRenamed => '保存先の名前を変更しました';

  @override
  String get localBackupRemoved => '保存先を削除しました';

  @override
  String get localBackupPolicyTitle => 'バックアップ方式とスケジュール';

  @override
  String get localBackupPolicyHint =>
      '増分バックアップは重複排除で省容量、完全ZIPは持ち運びやすい単一ファイルです。';

  @override
  String get localBackupModeTitle => 'バックアップ形式';

  @override
  String get localBackupModeIncremental => '増分';

  @override
  String get localBackupModeFullZip => '完全ZIP';

  @override
  String get localBackupKeepTitle => '保持件数';

  @override
  String get localBackupKeepSubtitle => '超過した古いJotsyバックアップのみ自動整理（他ファイルは維持）';

  @override
  String localBackupKeepCount(int count) {
    return '$count 件';
  }

  @override
  String get localBackupKeepAll => 'すべて';

  @override
  String get localBackupAutoTitle => '定期自動バックアップ';

  @override
  String get localBackupAutoSubtitle => '変更があるとき間隔ごとにバックグラウンド保存';

  @override
  String get localBackupAutoNeedsChain => '先に手動で1回増分バックアップしてください';

  @override
  String get localBackupIntervalTitle => '頻度';

  @override
  String get localBackupIntervalOnChange => '変更時';

  @override
  String get localBackupIntervalDaily => '毎日';

  @override
  String get localBackupIntervalWeekly => '毎週';

  @override
  String get localBackupIntervalMonthly => '毎月';

  @override
  String localBackupSummaryAuto(String mode, String interval) {
    return '$mode · 自動（$interval）';
  }

  @override
  String localBackupSummaryManual(String mode) {
    return '$mode · 手動';
  }

  @override
  String get localBackupEncryptionTitle => 'バックアップ暗号化';

  @override
  String get localBackupEncryptionIncrementalOn => '暗号化済み（AES-256）・タップして再設定';

  @override
  String get localBackupEncryptionIncrementalOff => '未暗号化・タップしてリセット後に設定';

  @override
  String get localBackupEncryptionIncrementalUnset => '初回の増分バックアップ時に設定します';

  @override
  String get localBackupEncryptionFullZipOn => '暗号化済み（AES-256）';

  @override
  String get localBackupEncryptionFullZipOff => '未暗号化・タップしてパスワード設定';

  @override
  String get localBackupZipPasswordDialogTitle => '完全ZIP 暗号化パスワード';

  @override
  String get localBackupZipPasswordDialogMessage =>
      'このフォルダでの自動およびクイック完全ZIPバックアップに使用されます。空欄にすると暗号化しません。既存のZIPは元のパスワードのまま維持されます。';

  @override
  String get localBackupZipPasswordDialogClear => '暗号化を無効にする';

  @override
  String get localBackupZipPasswordSaved => '暗号化パスワードを保存しました';

  @override
  String get localBackupZipPasswordCleared => '完全ZIPの暗号化を無効にしました';

  @override
  String localAutoBackupTileOk(String time) {
    return '前回の自動バックアップ：$time';
  }

  @override
  String get localAutoBackupTileFailed => '前回の自動バックアップに失敗しました';

  @override
  String localAutoBackupLastWritten(String time, String size) {
    return '前回の自動バックアップ：$time · $size';
  }

  @override
  String localAutoBackupLastUnchanged(String time) {
    return '前回の確認：$time · 変更なし';
  }

  @override
  String localAutoBackupLastFailed(String time, String reason) {
    return '前回の自動バックアップに失敗（$time）：$reason';
  }

  @override
  String get localBackupListTitle => 'バックアップ履歴';

  @override
  String get localBackupNoBackups => 'このフォルダにはまだバックアップがありません';

  @override
  String get localBackupIncrementalEntryTitle => '増分スナップショット';

  @override
  String get localBackupIncrementalMissing => 'スナップショット欠損（復元不可）';

  @override
  String get localBackupRestoreAction => '復元';

  @override
  String get localBackupVerifyAction => '整合性を検証';

  @override
  String get localBackupExportCopyAction => 'コピーを保存';

  @override
  String get localBackupExportZipAction => '独立ZIPとして書き出す';

  @override
  String get localBackupDeleteAction => '削除';

  @override
  String get localBackupBusyCheck => 'フォルダを確認中...';

  @override
  String get localBackupBusyScan => '変更をスキャン中...';

  @override
  String get localBackupBusyPack => 'アーカイブを作成中...';

  @override
  String get localBackupBusyWrite => 'バックアップを書き込み中...';

  @override
  String localBackupBusyWriteProgress(int percent) {
    return '書き込み中 $percent%...';
  }

  @override
  String get localBackupBusyPrune => '古いバックアップを整理中...';

  @override
  String get localBackupBusyRead => 'バックアップを読み込み中...';

  @override
  String localBackupBusyReadProgress(int percent) {
    return '読み込み中 $percent%...';
  }

  @override
  String get localBackupBusyRestore => 'データを復元中...';

  @override
  String get localBackupBusyVerify => '整合性とメディアハッシュを検証中...';

  @override
  String get localBackupBusyDelete => 'バックアップを削除中...';

  @override
  String get localBackupBusyClean => '不要ファイルを整理中...';

  @override
  String get localBackupBusyRefresh => '一覧を更新中...';

  @override
  String get localBackupBusySave => '保存中...';

  @override
  String localBackupWriteSuccess(String size) {
    return 'ローカルバックアップが完了しました（$size）';
  }

  @override
  String get localBackupUnchanged => '変更がないため、最新の状態を維持しました';

  @override
  String get localBackupRestoreSuccess => 'ローカルバックアップから復元しました';

  @override
  String get localBackupDeleteSuccess => 'バックアップを削除しました';

  @override
  String get localBackupExportCopySuccess => 'コピーを保存しました';

  @override
  String get localBackupExportCopyCanceled => '保存をキャンセルしました';

  @override
  String localBackupCleanDone(int count, String size) {
    return '不要ファイル $count 件を削除し、$size を解放しました';
  }

  @override
  String get localBackupCleanNothing => 'すでに整理されています';

  @override
  String get localBackupRenameTitle => '保存先の名前を変更';

  @override
  String get localBackupRenameHint => '例：SDカード、外付けSSD、Syncthing';

  @override
  String get localBackupRemoveTitle => 'この保存先を削除しますか？';

  @override
  String get localBackupRemoveContent =>
      'Jotsy内の設定と記憶したパスワードのみ削除されます。フォルダ内のバックアップファイルはそのまま残ります。';

  @override
  String get localBackupRemoveConfirm => '削除';

  @override
  String get localBackupDeleteZipTitle => 'バックアップファイルを削除しますか？';

  @override
  String localBackupDeleteZipContent(String fileName) {
    return 'フォルダから「$fileName」を完全に削除しますか？この操作は取り消せません。';
  }

  @override
  String get localBackupDeleteIncrementalTitle => '増分スナップショットを削除しますか？';

  @override
  String localBackupDeleteIncrementalContent(String time) {
    return '$time のスナップショットを削除しますか？他のスナップショットから参照されなくなったメディアパックは猶予期間後に回収されます。';
  }

  @override
  String get localBackupForgetChainTitle => '増分パスワードをリセットしますか？';

  @override
  String get localBackupForgetChainContent =>
      'このフォルダで記憶したチェーンパスワードを消去し、増分自動バックアップを一時停止します。既存のバックアップは保持され、次回バックアップ時に再設定できます。';

  @override
  String get localBackupForgetChainAction => 'リセット';

  @override
  String get localBackupChainForgotten => '記憶した増分パスワードを消去しました';

  @override
  String get localBackupExistingPlainTitle => '既存の増分バックアップが見つかりました';

  @override
  String get localBackupExistingPlainContent =>
      'このフォルダには未暗号化の増分バックアップがあります。既存のメディアパックを再利用して続行しますか？それとも新しいチェーン（暗号化設定可）を開始しますか？';

  @override
  String get localBackupExistingEncryptedMessage =>
      'このフォルダには暗号化された増分バックアップがあります。パスワードを入力して続行すると既存のメディアパックを再利用できます。';

  @override
  String get localBackupNewPasswordMessage =>
      'この増分チェーン用の AES-256 パスワードを設定できます（任意）。自動バックアップ用にこの端末のみに記憶され、書き出されません。';

  @override
  String get localBackupWrongPasswordTitle => 'パスワードが一致しません';

  @override
  String get localBackupWrongPasswordContent =>
      'このフォルダ内の既存増分バックアップを開けませんでした。パスワードを再入力するか、新しいチェーンを開始してください。';

  @override
  String get localBackupRememberedMismatchContent =>
      '記憶されたパスワードでは最新の増分バックアップを開けませんでした（他端末で変更された可能性があります）。リセットして再設定しますか？';

  @override
  String get localBackupRestorePasswordMessage =>
      'このバックアップ作成時に設定したパスワードを入力してください。';

  @override
  String get localBackupVerifyPasswordMessage =>
      'この暗号化バックアップを検証するパスワードを入力してください。';

  @override
  String get localBackupContinueExisting => '既存に続ける';

  @override
  String get localBackupStartNewChain => '新しく開始';

  @override
  String get localBackupRetryPassword => '再入力';

  @override
  String get localBackupVerifyPassedTitle => '整合性検証に合格しました';

  @override
  String get localBackupVerifyFailedTitle => '整合性検証で問題を検出しました';

  @override
  String localBackupVerifyType(String type) {
    return '形式：$type';
  }

  @override
  String localBackupVerifyEncryption(String status) {
    return '暗号化：$status';
  }

  @override
  String get localBackupVerifyEncrypted => 'AES-256 暗号化済み';

  @override
  String get localBackupVerifyPlain => '未暗号化';

  @override
  String localBackupVerifySize(String size) {
    return 'サイズ：$size';
  }

  @override
  String localBackupVerifyStats(
    int diaries,
    int tags,
    int notebooks,
    int todos,
    int anniversaries,
  ) {
    return '日記 $diaries · タグ $tags · ノート $notebooks · ToDo $todos · 記念日 $anniversaries';
  }

  @override
  String localBackupVerifyMediaOk(int verified, int total) {
    return 'メディア検証：$verified / $total';
  }

  @override
  String localBackupVerifyMediaIssues(int missing, int corrupted) {
    return '欠損メディア：$missing · 破損メディア：$corrupted';
  }

  @override
  String localBackupVerifyMissingPacks(String packs) {
    return '欠損パック：$packs';
  }

  @override
  String get localBackupVerifyPassedHint =>
      'アーカイブ構造、データハッシュ、参照メディアすべてが検証を通過しました。';

  @override
  String get localBackupVerifyFailedHint =>
      'このバックアップは不完全または破損しています。安全のため新しいバックアップを作成してください。';

  @override
  String localBackupOperationFailed(String reason) {
    return '操作に失敗しました：$reason';
  }

  @override
  String get localBackupErrorInvalidPath =>
      '無効なフォルダです（ドライブルート、アプリデータ領域、インストール先は選択できません）';

  @override
  String get localBackupErrorDuplicateFolder =>
      'このフォルダは既に別のローカルバックアップ先として登録されています';

  @override
  String get localBackupErrorPermissionDenied =>
      'フォルダへの権限がないか失効しています。フォルダを再選択してください';

  @override
  String get localBackupErrorFolderNotFound => 'バックアップフォルダが見つかりません（削除または接続解除）';

  @override
  String get localBackupErrorStorageFull => '保存先の空き容量が不足しています';

  @override
  String get localBackupErrorFileNotFound => 'バックアップファイルまたはメディアパックが見つかりません';

  @override
  String get localBackupErrorCorrupted => 'バックアップファイルが破損または不完全です';

  @override
  String get localBackupErrorWrongPassword => 'バックアップパスワードが正しくありません';

  @override
  String get localBackupErrorMediaChanged =>
      'バックアップ中にメディアファイルが変更されました。再試行してください';

  @override
  String get localBackupErrorPlatformUnavailable =>
      'このプラットフォームではフォルダアクセスを利用できません';

  @override
  String get localBackupErrorIo => 'ローカルファイルの読み書きに失敗しました';

  @override
  String get localBackupErrorUnknown => '予期しないエラーが発生しました';

  @override
  String get todoViewHabits => '習慣';

  @override
  String todoHabitHeroRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '今日はあと$count件',
      zero: '今日はすべて完了',
    );
    return '$_temp0';
  }

  @override
  String get todoHabitTodayTitle => '今日の習慣';

  @override
  String get todoHabitTodayAllDone => '今日の習慣はすべて完了';

  @override
  String get todoHabitSeeAll => 'すべて';

  @override
  String get todoHabitNew => '新しい習慣';

  @override
  String get todoHabitEdit => '習慣を編集';

  @override
  String get todoHabitNameHint => '名前（例：水を飲む）';

  @override
  String get todoHabitTemplateWater => '水を飲む';

  @override
  String get todoHabitTemplateRun => 'ランニング';

  @override
  String get todoHabitTemplateWords => '単語を覚える';

  @override
  String get todoHabitTemplateRead => '読書';

  @override
  String get todoHabitKindLabel => 'タイプ';

  @override
  String get todoHabitKindCheck => 'チェック';

  @override
  String get todoHabitKindAmount => '数量';

  @override
  String get todoHabitKindDuration => '時間';

  @override
  String get todoHabitGoalLabel => '目標';

  @override
  String get todoHabitPeriodDayShort => '毎日';

  @override
  String get todoHabitPeriodWeekShort => '毎週';

  @override
  String get todoHabitModeAtLeast => '以上';

  @override
  String get todoHabitModeAtMost => '以下';

  @override
  String get todoHabitModeAtMostHint => '目標を超えなければ達成。コーヒーやスマホを控えたいときに';

  @override
  String get todoHabitPeriodWeekHint => '週（月〜日）の合計で目標に届けば達成';

  @override
  String get todoHabitGoalHint => '数値';

  @override
  String get todoHabitUnitHint => '単位';

  @override
  String get todoHabitMinutesUnit => '分';

  @override
  String todoHabitTimesUnit(int count) {
    return '回';
  }

  @override
  String todoHabitDaysPerWeekUnit(int count) {
    return '日 / 週';
  }

  @override
  String get todoHabitScheduleLabel => '実施日';

  @override
  String get todoHabitScheduleDaily => '毎日';

  @override
  String get todoHabitScheduleWeekdays => '曜日指定';

  @override
  String get todoHabitScheduleTimes => '週に数日';

  @override
  String todoHabitTimesPerWeek(int count) {
    return '週$count日';
  }

  @override
  String get todoHabitPeriodWeek => '週の合計';

  @override
  String get todoHabitWeekdaySeparator => '・';

  @override
  String get todoHabitPresetsLabel => 'クイック追加';

  @override
  String get todoHabitPresetsHint => '例：250 500（最大 4 個）';

  @override
  String todoHabitTimes(int count) {
    return '$count 回';
  }

  @override
  String todoHabitProgressTimes(String current, String goal) {
    return '$current / $goal 回';
  }

  @override
  String todoHabitProgressMinutes(String current, String goal) {
    return '$current / $goal 分';
  }

  @override
  String todoHabitGoalAtLeast(String amount) {
    return '$amount以上';
  }

  @override
  String todoHabitGoalAtMost(String amount) {
    return '$amount以下';
  }

  @override
  String get todoHabitChecked => 'チェックしました';

  @override
  String todoHabitLogged(String amount) {
    return '$amount を記録しました';
  }

  @override
  String get todoHabitRestNotice => '休息日にしました。連続記録は途切れません';

  @override
  String get todoHabitLogDeleted => '記録を削除しました';

  @override
  String get todoHabitEndedNotice => '習慣を終了しました。記録は残ります';

  @override
  String get todoHabitDeleteTitle => 'この習慣を削除しますか？';

  @override
  String todoHabitDeleteBody(int days) {
    return '$days 日分の記録も一緒に削除されます。';
  }

  @override
  String get todoHabitDeletedNotice => '習慣を削除しました';

  @override
  String get todoHabitLogCustom => 'カスタム';

  @override
  String get todoHabitLogCustomTitle => '数値を記録';

  @override
  String get todoHabitLogAction => '記録';

  @override
  String get todoHabitCheckIn => 'チェック';

  @override
  String get todoHabitRestAction => '休息日にする';

  @override
  String get todoHabitRestLabel => '休息日';

  @override
  String get todoHabitReached => '達成';

  @override
  String todoHabitRemaining(String amount) {
    return 'あと $amount';
  }

  @override
  String todoHabitOver(String amount) {
    return '$amount オーバー';
  }

  @override
  String todoHabitAllowance(String amount) {
    return '残り $amount';
  }

  @override
  String get todoHabitEnd => '習慣を終了';

  @override
  String get todoHabitResume => '再開';

  @override
  String get todoHabitEndedLabel => '終了';

  @override
  String todoHabitEndedSection(int count) {
    return '終了 · $count';
  }

  @override
  String get todoHabitStatCurrentStreak => '現在の連続';

  @override
  String get todoHabitStatBestStreak => '最長連続';

  @override
  String get todoHabitStatTotal => '累計';

  @override
  String get todoHabitStatRate30 => '直近 30 日の達成率';

  @override
  String todoHabitStreakDays(int count) {
    return '$count 日';
  }

  @override
  String todoHabitStreakWeeks(int count) {
    return '$count 週';
  }

  @override
  String get todoHabitEmpty => '習慣はまだありません';

  @override
  String get todoHabitEmptyHint => '＋ から作成：水を飲む、ランニング、単語…';

  @override
  String get todoHabitBackfilled => '後から記録';

  @override
  String get todoFocusTodayCardTitle => '今日の集中';

  @override
  String get todoFocusTodayCardSetup => '時間とタスクを選ぶ';

  @override
  String get todoFocusBackToPage => '集中に戻る';

  @override
  String todoFocusStreakDays(int count) {
    return '$count 日連続';
  }

  @override
  String todoFocusHabitPickerMeta(String progress) {
    return '習慣 · $progress · 終了時に自動で記録';
  }

  @override
  String get todoAchievementsTitle => '実績';

  @override
  String get todoAchieveRangeWeek => '今週';

  @override
  String get todoAchieveRangeMonth => '今月';

  @override
  String get todoAchieveRangeYear => '今年';

  @override
  String get todoAchieveRangeAll => 'すべて';

  @override
  String get todoAchieveRangeLabel => '集計範囲';

  @override
  String todoAchieveSince(String date) {
    return '$date から';
  }

  @override
  String todoAchieveDayUnit(int count) {
    return '日';
  }

  @override
  String get todoAchieveHeroCaption => 'タスク完了・集中・記録をした日';

  @override
  String get todoAchieveHeroCaptionNoFocus => 'タスク完了・記録をした日';

  @override
  String todoAchieveHeroStreak(int count) {
    return '$count 日連続中';
  }

  @override
  String get todoAchieveHeroStart => '今日ひとつやれば連続が始まります';

  @override
  String get todoAchieveTileTodos => '完了したタスク';

  @override
  String get todoAchieveTileFocus => '集中';

  @override
  String get todoAchieveTileCheckins => '記録';

  @override
  String get todoAchieveTileGoals => '目標達成';

  @override
  String todoAchieveUnitItems(int count) {
    return '件';
  }

  @override
  String get todoAchieveUnitHours => '時間';

  @override
  String todoAchieveUnitTimes(int count) {
    return '回';
  }

  @override
  String todoAchieveDelta(String period, String delta) {
    String _temp0 = intl.Intl.selectLogic(period, {
      'week': '先週比 $delta',
      'month': '先月同期比 $delta',
      'other': '前年同期比 $delta',
    });
    return '$_temp0';
  }

  @override
  String todoAchieveDeltaSame(String period) {
    String _temp0 = intl.Intl.selectLogic(period, {
      'week': '先週と同じ',
      'month': '先月同期と同じ',
      'other': '前年同期と同じ',
    });
    return '$_temp0';
  }

  @override
  String todoAchieveDailyAverage(String value) {
    return '1日平均 $value';
  }

  @override
  String get todoAchieveJourneyTitle => 'これまでの歩み';

  @override
  String todoAchieveJourneyMeta(int days, String date) {
    return '$days 日 · $date から';
  }

  @override
  String todoAchieveHours(String value) {
    return '$value 時間';
  }

  @override
  String todoAchieveFocusWeek(String hours) {
    return '直近7日 · 計 $hours 時間';
  }

  @override
  String get todoAchievePeakTitle => '最も集中した時間帯';

  @override
  String get todoAchieveFocusStreakTitle => '連続集中';

  @override
  String get todoAchieveHeatmapTitle => '直近半年';

  @override
  String todoAchieveHeatmapActive(int count) {
    return '活動した日 $count 日';
  }

  @override
  String get todoAchieveLess => '少';

  @override
  String get todoAchieveMore => '多';

  @override
  String get todoMilestonesTitle => 'マイルストーン';

  @override
  String todoMilestonesUnlocked(int done, int total) {
    return '$done / $total 達成';
  }

  @override
  String get todoMilestoneFirstGoal => '初めての達成';

  @override
  String todoMilestoneStreak(int count) {
    return '$count 日連続';
  }

  @override
  String todoMilestoneTodos(int count) {
    return '$count 件完了';
  }

  @override
  String todoMilestoneFocus(int count) {
    return '集中 $count 時間';
  }

  @override
  String todoMilestoneCheckins(int count) {
    return '記録 $count 回';
  }

  @override
  String todoMilestoneProgress(int current, int target) {
    return '$current / $target';
  }

  @override
  String get todoMilestoneLocked => '未達成';

  @override
  String todoMilestoneFirstGoalDesc(String habit) {
    return '$habit が初めて目標を達成';
  }

  @override
  String todoMilestoneStreakDesc(String habit, int count) {
    return '$habit が $count 日連続で目標を達成';
  }

  @override
  String todoMilestoneTodosDesc(int count) {
    return 'これまでに $count 件のタスクを完了';
  }

  @override
  String todoMilestoneFocusDesc(int count) {
    return '集中が累計 $count 時間に到達';
  }

  @override
  String todoMilestoneCheckinsDesc(int count) {
    return '記録が累計 $count 回に到達';
  }

  @override
  String get todoAchieveBestsTitle => '自己ベスト';

  @override
  String get todoAchieveBestStreak => '最長連続記録';

  @override
  String get todoAchieveBestFocusDay => '1日の最長集中';

  @override
  String get todoAchieveBestTodoDay => '最も生産的な日';

  @override
  String todoAchieveBestHabitDay(String habit) {
    return '$habit の1日最高';
  }

  @override
  String get todoAchieveEmpty => 'タスクの完了・集中・記録をすると、ここに歩みが残ります';

  @override
  String get todoMilestoneUnlocked => 'マイルストーン達成';

  @override
  String todoMilestoneNext(String name) {
    return '次：$name';
  }

  @override
  String get todoMilestoneView => '実績を見る';

  @override
  String get todoMilestoneDismiss => 'OK';

  @override
  String get todoMilestonePopupTitle => 'マイルストーン達成を祝う';

  @override
  String get todoMilestonePopupSubtitle => '連続記録や累計集中などを達成したときに一度だけ表示';

  @override
  String get exploreModuleAchievements => '実績';

  @override
  String get exploreModuleAchievementsDesc => 'タスクの活動日・集中・マイルストーン';

  @override
  String get todoAchieveExploreWeek => '今週の活動日';

  @override
  String get todoHabitRemindersLabel => 'リマインダー';

  @override
  String get todoHabitReminderFixed => '時刻指定';

  @override
  String get todoHabitReminderAddTime => '時刻を追加';

  @override
  String get todoHabitReminderInterval => '間隔リマインダー';

  @override
  String todoHabitReminderStart(String time) {
    return '開始 $time';
  }

  @override
  String todoHabitReminderEnd(String time) {
    return '終了 $time';
  }

  @override
  String get todoHabitReminderInvalidWindow => '終了より前の開始時刻を選んでください。';

  @override
  String todoHabitReminderHours(int count) {
    return '$count時間';
  }

  @override
  String get todoHabitReminderHourAndHalf => '1時間半';

  @override
  String todoHabitReminderEvery(String interval) {
    return '$intervalごと';
  }

  @override
  String todoHabitReminderWindowSummary(
    String interval,
    String start,
    String end,
  ) {
    return '$intervalごと · $start〜$end · 進捗が遅れているときのみ';
  }

  @override
  String todoHabitReminderSummary(String times) {
    return 'リマインダー $times';
  }

  @override
  String get todoHabitReminderEmptyDay => '今日はまだ記録がありません';

  @override
  String get todoHabitReminderEmptyWeek => '今週はまだ記録がありません';

  @override
  String todoHabitReminderProgressDay(String progress) {
    return '今日 $progress';
  }

  @override
  String todoHabitReminderProgressWeek(String progress) {
    return '今週 $progress';
  }

  @override
  String todoHeroHabitProgress(int done, int total) {
    return '習慣 $done/$total';
  }

  @override
  String todoHeroTodoProgress(int done, int total) {
    return 'タスク $done/$total';
  }

  @override
  String todoFocusTomatoProgress(int done, int total) {
    return 'ポモドーロ $done / $total';
  }

  @override
  String get todoHabitStartTimer => '開始';

  @override
  String get todoHabitFocusing => '集中中';

  @override
  String todoHabitCheckedStreak(int streak) {
    return '達成 · 連続$streak日';
  }

  @override
  String todoHabitCheckedWeekStreak(int streak) {
    return '達成 · 連続$streak週';
  }

  @override
  String todoHabitWeekHeader(String range) {
    return '今週 · $range';
  }

  @override
  String get todoHabitCompletionRateLabel => '達成率';

  @override
  String todoHabitWeekCheckedCount(int done, int total) {
    return '達成 $done / $total 回';
  }

  @override
  String todoHabitWeekDeltaUp(int percent) {
    return '先週比 +$percent%';
  }

  @override
  String todoHabitWeekDeltaDown(int percent) {
    return '先週比 −$percent%';
  }

  @override
  String get todoHabitWeekDeltaSame => '先週と同じ';

  @override
  String todoHabitFilterActive(int count) {
    return '進行中 $count';
  }

  @override
  String todoHabitFilterEnded(int count) {
    return '終了 $count';
  }

  @override
  String get todoHabitDetailReachedToday => '今日は達成';

  @override
  String todoHabitDetailReachedExtra(String extra) {
    return '達成 · +$extra';
  }

  @override
  String get todoHabitUndoLastLog => '直前の記録を取り消す';

  @override
  String get todoHabitCustomEntryPrefix => '今回の記録';

  @override
  String get todoHabitLogOne => '記録する';

  @override
  String get todoHabitTodayLogsTitle => '今日の記録';

  @override
  String todoHabitDayLogsTitle(String day) {
    return '$day の記録';
  }

  @override
  String todoHabitTotalPrefix(String amount) {
    return '合計 $amount';
  }

  @override
  String get todoHabitLogsEmpty => 'まだ記録がありません。上のボタンから記録できます。';

  @override
  String get todoHabitStatRate30Short => '直近30日達成';

  @override
  String get todoHabitLast7DaysTitle => '直近7日間';

  @override
  String todoHabitLast7DaysSummary(String avg) {
    return '日平均 $avg · 破線が目標';
  }

  @override
  String todoHabitHeatmapTotalReached(int count) {
    return '累計達成 $count 日';
  }

  @override
  String get todoHabitRestDayLegend => '休息日';

  @override
  String get todoHabitDetailRemindersOff => 'オフ';

  @override
  String get todoHabitDetailGoalAndFreq => '目標と頻度';

  @override
  String get todoHabitDetailCalendarLink => 'カレンダーと日記';

  @override
  String get todoHabitDetailCalendarLinkSub => '達成した記録はその日のタイムラインに表示されます';

  @override
  String get todoHabitBackfillAction => 'さかのぼって記録';

  @override
  String get todoHabitRestTodayAction => '今日は休息';

  @override
  String get todoHabitDetailFooterNote =>
      '休息日は連続記録を途切れさせません（月4日まで）。補記は直近7日間まで可能です。';

  @override
  String get todoHabitPreviewCaption => '「今日の習慣」での表示プレビュー';

  @override
  String get todoHabitUntitledPreview => '無題の習慣';

  @override
  String get todoHabitNameLabel => '名前';

  @override
  String get todoHabitNamePlaceholder => '例：水を飲む、ランニング、単語';

  @override
  String get todoHabitTemplateMeditate => '瞑想';

  @override
  String get todoHabitTemplateSleep => '早寝';

  @override
  String get todoHabitTemplateVitamin => 'ビタミン';

  @override
  String get todoHabitKindDescCheck => 'タップ1回で達成。早寝やサプリ、片付けなどに向いています。';

  @override
  String get todoHabitKindDescAmount => '数値を複数回に分けて記録し、合計が目標に届くと達成になります。';

  @override
  String get todoHabitKindDescDuration => '集中タイマーで時間を積み上げ、目標に届くと自動で達成になります。';

  @override
  String get todoHabitDailyGoalLabel => '毎日の目標';

  @override
  String get todoHabitWeeklyGoalLabel => '週間目標';

  @override
  String get todoHabitDailyFocusLabel => '毎日の集中';

  @override
  String get todoHabitWeeklyFocusLabel => '週間の集中';

  @override
  String get todoHabitTimerGoalHint => '「開始」から集中タイマーを起動し終了時に自動記録。手動で補記もできます。';

  @override
  String todoHabitModeAtLeastDesc(String goal) {
    return '以上：$goal に達すると達成。超えた分も記録されます。';
  }

  @override
  String todoHabitModeAtMostDesc(String goal) {
    return '以下：$goal 以内なら達成。カフェインや画面時間の管理に向いています。';
  }

  @override
  String get todoHabitPresetAdd => '+ 追加';

  @override
  String get todoHabitBasisLabel => '達成の判定';

  @override
  String get todoHabitBasisDaily => '毎日ごとに達成';

  @override
  String get todoHabitBasisWeekly => '週合計で達成';

  @override
  String get todoHabitBasisDailyDesc => '日ごとに独立して集計し、今日の分は翌日に持ち越しません。';

  @override
  String todoHabitBasisWeeklyDesc(String goal) {
    return '週の合計だけを見ます。どの日に進めても合計 $goal で達成です。';
  }

  @override
  String get todoHabitScheduleWeeklyPrefix => '毎週';

  @override
  String get todoHabitScheduleAnyDays => '日（曜日不問）';

  @override
  String todoHabitReminderFixedSub(String times) {
    return '$times · 達成後は通知しない';
  }

  @override
  String get todoHabitNoOverdueNote =>
      '習慣は期限切れになりません。未達成の日はそのまま残り、「今日」のタスク件数にも含まれません。';

  @override
  String get todoHabitMoreIcons => '他のアイコン';

  @override
  String get todoHabitMoreColors => '他の色';

  @override
  String get todoHabitRestoreLog => '復元';

  @override
  String get calendarHabitAllDay => '終日';

  @override
  String get diaryCommentQuoteAction => '引用コメント';

  @override
  String get diaryCommentQuoteJumpHint => '引用元へ移動';

  @override
  String get diaryCommentQuoteMissing => '元の文章が変更されたため、該当箇所へ移動できません';

  @override
  String get diaryCommentQuoteMissingShort => '原文変更済み';

  @override
  String get diaryCommentQuoteRemove => '引用を削除';

  @override
  String get diaryCommentQuoteEmpty => '引用する文字を選択してください';

  @override
  String diaryQuotePickerTitle(int count) {
    return 'ここに $count 件の引用コメント';
  }

  @override
  String get diaryQuotePickerAdd => 'この箇所にコメントを追加';

  @override
  String get diaryLayoutTimeline => 'タイムライン';

  @override
  String get diaryTimelineSortNotice => 'タイムラインは時系列または章順で表示されます';

  @override
  String get onboardingLayoutTimelineTitle => 'タイムライン';

  @override
  String get onboardingLayoutTimelineDesc => '日付と気分でたどる時系列ストリーム';

  @override
  String timelinePinnedHeader(int count) {
    return 'ピン留め · $count';
  }

  @override
  String get timelineComposerPrompt => 'いま何を考えていますか…';

  @override
  String get timelineComposerPhotoTooltip => '写真付きで書く';

  @override
  String get timelineComposerVoiceTooltip => '音声付きで書く';

  @override
  String timelineDraftResumeTitle(String title) {
    return '「$title」の続きを書く';
  }

  @override
  String get timelineDraftResumeUntitled => '下書きの続きを書く';

  @override
  String timelineDraftUpdatedMeta(String time) {
    return '下書き · $time';
  }

  @override
  String get timelineOnThisDayTitle => '去年の今日';

  @override
  String get timelineOnThisWeekTitle => 'あの年の今週';

  @override
  String timelineOtdYearsAgo(int years) {
    return '$years 年前';
  }

  @override
  String get timelineOtdDismissToday => '今日は表示しない';

  @override
  String timelineDayStats(int entries, String words) {
    return '$entries 件 · $words 文字';
  }

  @override
  String timelineStreakBadge(int days) {
    return '$days 日連続';
  }

  @override
  String timelineWeekLabel(int week) {
    return '第 $week 週';
  }

  @override
  String timelineChapterAnchorBadge(String number) {
    return '第 $number 章';
  }

  @override
  String get timelineDayMoodPrefix => 'この日の気分';

  @override
  String get timelineMonthMoodCaption => '今月の気分 · 低 → 高';

  @override
  String timelineMonthMoodCaptionFiltered(int count) {
    return '絞り込み後 $count 件';
  }

  @override
  String timelineMonthStatsSummary(int entries, String words, int photos) {
    return '$entries 件 · $words 文字 · 写真 $photos 枚';
  }

  @override
  String timelineMonthStatsNoPhotos(int entries, String words) {
    return '$entries 件 · $words 文字';
  }

  @override
  String timelineMonthRibbonDayTooltip(String date, int count) {
    return '$date · $count 件';
  }

  @override
  String timelineTodosCompletedSummary(int count) {
    return 'タスクを $count 件完了';
  }

  @override
  String timelineHabitsCheckInSummary(int done, int total) {
    return '習慣 $done/$total';
  }

  @override
  String get timelineHabitCompletedLabel => '習慣';

  @override
  String get timelineWeeklyRecapTitle => '今週の振り返り';

  @override
  String timelineWeeklyRecapPastTitle(int week) {
    return '第 $week 週の振り返り';
  }

  @override
  String get timelineWeeklyRecapAction => 'AI でこの週を振り返る';

  @override
  String timelineWeeklyRecapSubtitle(int entries, String words) {
    return '日記 $entries 件 · $words 文字';
  }

  @override
  String get timelineCapsuleSealedTitle => 'タイムカプセル';

  @override
  String timelineCapsuleUnlockDate(String date) {
    return '$date に開封';
  }

  @override
  String timelineCapsuleDaysLeft(int days) {
    return 'あと $days 日';
  }

  @override
  String timelineCapsuleLockedOnlyHint(String date) {
    return '封印中 · $date に開封';
  }

  @override
  String get timelineCapsuleUnlockedTodayBadge => '本日開封';

  @override
  String timelineCapsuleSealedMeta(String date, int days) {
    return '$date に封印 · $days 日待ちました';
  }

  @override
  String get timelineCapsuleOpenLetter => 'この手紙を開く';

  @override
  String get timelinePeriodDawn => '早朝';

  @override
  String get timelinePeriodMorning => '午前';

  @override
  String get timelinePeriodNoon => '昼';

  @override
  String get timelinePeriodAfternoon => '午後';

  @override
  String get timelinePeriodEvening => '夕方';

  @override
  String get timelinePeriodNight => '夜';

  @override
  String get timelinePeriodLateNight => '深夜';

  @override
  String get timelineExpandInline => '全文を表示';

  @override
  String get timelineCollapseInline => '折りたたむ';

  @override
  String get timelineReadFullEntry => '全文を読む';

  @override
  String get timelineLongArticleBadge => '長文';

  @override
  String timelineLongArticleMeta(String words, int minutes) {
    return '$words 文字 · 約 $minutes 分';
  }

  @override
  String timelineChecklistRemaining(int count) {
    return 'ほか $count 件';
  }

  @override
  String get timelineLongImageBadge => '縦長';

  @override
  String timelinePhotoCountBadge(int count) {
    return '全 $count 枚';
  }

  @override
  String timelineMultiAudioSummary(int count, String duration) {
    return '$count 件 · 計 $duration';
  }

  @override
  String timelineMindMapNodeCount(int count) {
    return '$count ノード';
  }

  @override
  String timelineBacklinksChip(int count) {
    return '被リンク $count';
  }

  @override
  String timelineWordCountChip(String words) {
    return '$words 文字';
  }

  @override
  String get timelineCommentsAction => 'コメント';

  @override
  String timelineCommentsViewAll(int count) {
    return '全 $count 件のコメント';
  }

  @override
  String timelineCommentsExpandMore(int count) {
    return '残り $count 件を表示';
  }

  @override
  String get timelineCommentsCollapse => 'コメントを閉じる';

  @override
  String get timelineCommentWrittenSameDay => '当日に追記';

  @override
  String timelineCommentWrittenDaysAfter(int days) {
    return '$days 日後に追記';
  }

  @override
  String timelineCommentWrittenWeeksAfter(int weeks) {
    return '$weeks 週間後に追記';
  }

  @override
  String timelineCommentWrittenMonthsAfter(int months) {
    return '$months か月後に追記';
  }

  @override
  String timelineCommentWrittenYearsAfter(int years) {
    return '$years 年後に追記';
  }

  @override
  String timelineCommentQuotePrefix(String quote) {
    return '引用「$quote」';
  }

  @override
  String get timelineJumpTitle => '日付へ移動…';

  @override
  String timelineJumpSummary(int count, String date) {
    return '全 $count 件 · 最古 $date';
  }

  @override
  String get timelineJumpOpenInCalendar => 'カレンダーで開く';

  @override
  String get calendarActionViewInTimeline => 'タイムラインで見る';

  @override
  String get timelineJumpQuickToday => '今日';

  @override
  String get timelineJumpQuickYesterday => '昨日';

  @override
  String get timelineJumpQuickWeekAgo => '1週間前';

  @override
  String get timelineJumpQuickMonthAgo => '1か月前';

  @override
  String get timelineJumpQuickYearAgo => '1年前';

  @override
  String get timelineJumpQuickEarliest => '最初の日記';

  @override
  String timelineJumpMonthCount(int count) {
    return '$count 件';
  }

  @override
  String get timelineJumpLegendEmpty => '記録なし';

  @override
  String get timelineJumpLegendHasEntries => '記録あり';

  @override
  String get timelineJumpLegendSelected => '現在地';

  @override
  String timelineJumpNearestNotice(String date, String target) {
    return '$date の日記はないため $target へ移動しました';
  }

  @override
  String timelineJumpBackTo(String date) {
    return '$date へ戻る';
  }

  @override
  String get timelineJumpBackToOrigin => '元の位置へ';

  @override
  String get timelineBackToToday => '今日へ戻る';

  @override
  String get timelineChapterDirectoryTitle => '章の目次';

  @override
  String timelineChapterEntryCount(int count) {
    return '$count 件';
  }

  @override
  String get timelineWideHintNavigate => '切替';

  @override
  String get timelineWideHintEdit => '編集';

  @override
  String get timelineWideHintClear => '選択解除';

  @override
  String timelineAnchorSemantics(String date) {
    return '日付アンカー $date';
  }

  @override
  String get timelineStyleTabPresets => 'プリセット';

  @override
  String get timelineStyleTabLook => '外観';

  @override
  String get timelineStyleTabRail => 'レールと日付';

  @override
  String get timelineStyleTabContent => 'コンテンツ';

  @override
  String get timelineStyleTabComments => 'コメント';

  @override
  String get timelineStyleTabInsert => '挿入';

  @override
  String get timelineStyleTabInteraction => '操作';

  @override
  String get timelineStyleBehaviorBadge => '動作';

  @override
  String get timelinePresetClassicDesc => 'デフォルト：吹き出しカード、気分フェイス、日別、本文6行、コメント1件';

  @override
  String get timelinePresetCompactDesc => '一覧性重視：コンパクト、小ドットノード、本文3行、コメント非表示';

  @override
  String get timelinePresetMagazineDesc => 'ゆったり角丸カード、メイン写真大きく、本文8行';

  @override
  String get timelinePresetMinimalDesc => 'フラット、破線レール、時刻と本文のみ';

  @override
  String get timelinePresetGalleryDesc => '写真優先：サムネノード、メイン写真、本文2行';

  @override
  String get timelinePresetStickyDesc => '小角丸カード、気分の淡い背景、気分絵文字';

  @override
  String get timelinePresetJournalDesc => '日付ラベル、破線レール、スレッドコメント3件、旧暦';

  @override
  String get timelinePresetMoodDesc => '大きめの気分ノード、気分の淡い背景';

  @override
  String get timelinePresetGlassDesc => 'ガラスカード（日記エリアに背景画像が必要）';

  @override
  String get timelineStyleSectionCard => 'カード';

  @override
  String get timelineStyleCardInheritNote =>
      'タイムラインのスタイル・プリセット・マイスタイルは独立して保存され、リストやウォーターフォールに影響しません';

  @override
  String get timelineStyleMaterial => 'カード形状';

  @override
  String get timelineStyleMaterialSub => '吹き出しカードはノード側に小さな角を作ります';

  @override
  String get timelineStyleMaterialBubble => '吹き出し';

  @override
  String get timelineStyleMaterialCard => '角丸カード';

  @override
  String get timelineStyleMaterialFlat => 'フラット';

  @override
  String get timelineStyleRadius => '角丸';

  @override
  String get timelineStyleTint => 'カード背景色';

  @override
  String get timelineStyleTintTheme => '表面に従う';

  @override
  String get timelineStyleTintMood => '気分の淡色';

  @override
  String get timelineStyleDensity => '余白';

  @override
  String get timelineStyleDensitySub => 'カードの余白と項目間隔をまとめて調整します';

  @override
  String get timelineStyleDensityCompact => 'コンパクト';

  @override
  String get timelineStyleDensityStandard => '標準';

  @override
  String get timelineStyleDensityRelaxed => 'ゆったり';

  @override
  String get timelineStyleSectionRailNode => 'レールとノード';

  @override
  String get timelineStyleRail => 'レール';

  @override
  String get timelineStyleRailSolid => '実線';

  @override
  String get timelineStyleRailDashed => '破線';

  @override
  String get timelineStyleRailNone => '非表示';

  @override
  String get timelineStyleTodayRail => '今日の区間をテーマ色で強調';

  @override
  String get timelineStyleTodayRailSub => '「今ここ」を示します';

  @override
  String get timelineStyleNode => 'ノード';

  @override
  String get timelineStyleNodeSub =>
      '「表情」は気分フェイス、「記号」は設定した気分記号を表示；「写真」は写真がないとドットに戻ります';

  @override
  String get timelineStyleNodeFace => '表情';

  @override
  String get timelineStyleNodeEmoji => '記号';

  @override
  String get timelineStyleNodeDot => 'ドット';

  @override
  String get timelineStyleNodeTime => '時刻';

  @override
  String get timelineStyleNodeThumb => '写真';

  @override
  String get timelineStyleNodeSize => 'ノードサイズ';

  @override
  String get timelineStyleSizeS => '小';

  @override
  String get timelineStyleSizeM => '中';

  @override
  String get timelineStyleSizeL => '大';

  @override
  String get timelineStyleHalo => '最新記事の呼吸ハロー';

  @override
  String get timelineStyleHaloSub => '視差効果を減らす時は再生しません';

  @override
  String get timelineStyleSectionDates => '日付';

  @override
  String get timelineStyleAnchor => '日付アンカー';

  @override
  String get timelineStyleAnchorSub => '非表示時は各記事の時刻に日付を併記します';

  @override
  String get timelineStyleAnchorBig => '大きな日付';

  @override
  String get timelineStyleAnchorLabel => '日付ラベル';

  @override
  String get timelineStyleAnchorNone => '非表示';

  @override
  String get timelineStyleGroup => 'グループ化';

  @override
  String get timelineStyleGroupSub => '週の開始曜日はカレンダー設定に従います';

  @override
  String get timelineStyleGroupDay => '日別';

  @override
  String get timelineStyleGroupWeek => '週別';

  @override
  String get timelineStyleGroupMonth => '月別';

  @override
  String get timelineStyleWeekday => '曜日を表示';

  @override
  String get timelineStyleLunar => '旧暦を表示';

  @override
  String get timelineStyleLunarSub => '大きな日付アンカー時のみ表示';

  @override
  String get timelineStyleDayStats => '当日の件数と文字数を表示';

  @override
  String get timelineStyleMonthCard => '月区切り';

  @override
  String get timelineStyleMonthCardMood => '気分バー';

  @override
  String get timelineStyleMonthCardStats => '統計のみ';

  @override
  String get timelineStyleMonthCardNone => '非表示';

  @override
  String get timelineStyleTimeFmt => '時刻表記';

  @override
  String get timelineStyleTimeFmtSub =>
      'ノードに時刻を表示する場合は非表示にできます。日付アンカー非表示時も日付は表示されます';

  @override
  String get timelineStyleTimeFmtClock => '21:40';

  @override
  String get timelineStyleTimeFmtRelative => '3時間前';

  @override
  String get timelineStyleTimeFmtPeriod => '夜';

  @override
  String get timelineStyleTimeFmtNone => '非表示';

  @override
  String get timelineStyleSectionTitleBody => 'タイトルと本文';

  @override
  String get timelineStyleUntitled => '無題のとき';

  @override
  String get timelineStyleUntitledBody => '本文をそのまま表示';

  @override
  String get timelineStyleUntitledFirst => '1行目をタイトルに';

  @override
  String get timelineStyleLines => '本文の最大行数';

  @override
  String get timelineStyleLinesSub => '1,500文字超の長文は常に折りたたみます';

  @override
  String timelineStyleLinesValue(int count) {
    return '$count 行';
  }

  @override
  String get timelineStyleFullText => '全文';

  @override
  String get timelineStyleExpand => '「全文を表示」の動作';

  @override
  String get timelineStyleExpandInline => 'その場で展開';

  @override
  String get timelineStyleExpandOpen => 'プレビューを開く';

  @override
  String get timelineStyleSectionMedia => 'メディア';

  @override
  String get timelineStyleImgLayout => '写真';

  @override
  String get timelineStyleImgLayoutSub => '「メイン」は1枚目を大きく表示；「横並び」は横スクロールで一覧します';

  @override
  String get timelineStyleImgLayoutGrid => 'グリッド';

  @override
  String get timelineStyleImgLayoutHero => 'メイン';

  @override
  String get timelineStyleImgLayoutStrip => '横並び';

  @override
  String get timelineStyleImgLayoutNone => '非表示';

  @override
  String get timelineStyleImgMax => '最大表示枚数';

  @override
  String get timelineStyleImgMaxSub => '超過分は最後の枠に「+N」を重ねます';

  @override
  String get timelineStyleMediaPlay => '音声と動画を直接再生';

  @override
  String get timelineStyleMediaPlaySub => 'オフ時は長さバッジのみ表示';

  @override
  String get timelineStyleSectionInfo => '情報';

  @override
  String get timelineStyleInfoNote => '表示する項目を選択';

  @override
  String get timelineStyleInfoShow => '表示';

  @override
  String get timelineStyleChipWeather => '天気';

  @override
  String get timelineStyleChipLocation => '場所';

  @override
  String get timelineStyleChipNotebook => 'ノートブック';

  @override
  String get timelineStyleChipTags => 'タグ';

  @override
  String get timelineStyleChipEnergy => 'エネルギー';

  @override
  String get timelineStyleChipWords => '文字数';

  @override
  String get timelineStyleChipLinks => '被リンク';

  @override
  String get timelineStyleTagMax => 'タグ最大数';

  @override
  String get timelineStyleTagMaxSub => '超過分は +N にまとめます';

  @override
  String get timelineStyleSectionCommentQty => '表示件数';

  @override
  String get timelineStyleCommentDisabledNote => 'コメント機能オフ時は非表示';

  @override
  String get timelineStyleCommentCount => '記事ごとの件数';

  @override
  String get timelineStyleCommentCountSub => '0件時はフッターに件数のみ表示';

  @override
  String timelineStyleCommentCountValue(int count) {
    return '$count 件';
  }

  @override
  String get timelineStyleAllItems => 'すべて';

  @override
  String get timelineStyleCommentPick => '対象の選び方';

  @override
  String get timelineStyleCommentPickSub => '「前後」は最初の1件と最新の数件を残します';

  @override
  String get timelineStyleCommentPickLatest => '最新';

  @override
  String get timelineStyleCommentPickEarliest => '最初';

  @override
  String get timelineStyleCommentPickEnds => '前後';

  @override
  String get timelineStyleCommentOrder => '並び順';

  @override
  String get timelineStyleCommentOrderAsc => '古い順';

  @override
  String get timelineStyleCommentOrderDesc => '新しい順';

  @override
  String get timelineStyleCommentMore => '残りの表示';

  @override
  String get timelineStyleCommentMoreSub => '「すべて見る」は「全N件のコメント ›」リンクを表示します';

  @override
  String get timelineStyleCommentMoreLink => 'すべて見る';

  @override
  String get timelineStyleCommentMoreExpand => 'その場で展開';

  @override
  String get timelineStyleSectionCommentLook => '各コメントの表示';

  @override
  String get timelineStyleCommentStyle => 'スタイル';

  @override
  String get timelineStyleCommentStyleBlock => '引用ブロック';

  @override
  String get timelineStyleCommentStyleThread => 'ミニタイムライン';

  @override
  String get timelineStyleCommentStyleBubble => '吹き出し';

  @override
  String get timelineStyleCommentLines => '各コメント最大';

  @override
  String get timelineStyleCommentTime => '時刻表記';

  @override
  String get timelineStyleCommentTimeAfter => 'N日後';

  @override
  String get timelineStyleCommentTimeDate => '日付';

  @override
  String get timelineStyleCommentMood => 'コメントの気分を表示';

  @override
  String get timelineStyleCommentImages => 'コメントの画像を表示';

  @override
  String get timelineStyleCommentQuote => '引用元の文章を表示';

  @override
  String get timelineStyleCommentQuoteSub => '引用コメント時に元の文章を添えます';

  @override
  String get timelineStyleSectionTop => '上部';

  @override
  String get timelineStyleComposer => '「いま」クイック作成';

  @override
  String get timelineStyleDrafts => '下書きがあれば「続きを書く」を表示';

  @override
  String get timelineStylePinned => 'ピン留めバー';

  @override
  String get timelineStylePinnedSub => 'ピン留めは時系列を崩さず元の位置にもバッジ付きで残ります';

  @override
  String get timelineStylePinnedMax => '最大表示件数';

  @override
  String get timelineStyleSectionRecap => '振り返り';

  @override
  String get timelineStyleOtd => '去年の今日';

  @override
  String get timelineStyleOtdRange => '対象範囲';

  @override
  String get timelineStyleOtdRangeDay => '同じ月日';

  @override
  String get timelineStyleOtdRangeWeek => '同じ週';

  @override
  String get timelineStyleWeekly => '週間振り返り';

  @override
  String get timelineStyleWeeklySub => '初期オフ；AIアシスタントが必要で週の境目に表示されます';

  @override
  String get timelineStyleSectionDay => '当日';

  @override
  String get timelineStyleTodos => '完了したタスクと習慣';

  @override
  String get timelineStyleTodosSub => 'タスク機能オフ時は表示されません';

  @override
  String get timelineStyleTodosFold => '1行に折りたたむ';

  @override
  String get timelineStyleTodosList => '1件ずつ表示';

  @override
  String get timelineStyleTodosNone => '非表示';

  @override
  String get timelineStyleDayChips => '記念日と祝日のチップ';

  @override
  String get timelineStyleCapsule => '未開封のタイムカプセル';

  @override
  String get timelineStyleCapsuleCountdown => 'カウントダウンと進捗';

  @override
  String get timelineStyleCapsuleLock => 'ロックのみ';

  @override
  String get timelineStyleSectionAnchorAct => '日付アンカー';

  @override
  String get timelineStyleAnchorTap => '日付アンカーをタップ';

  @override
  String get timelineStyleAnchorTapSub =>
      '「日の先頭」はその日の先頭へ戻り、先頭でもう一度押すと「移動…」が開きます';

  @override
  String get timelineStyleAnchorTapStart => '日の先頭';

  @override
  String get timelineStyleAnchorTapJump => '移動…';

  @override
  String get timelineStyleAnchorTapCalendar => 'カレンダー';

  @override
  String get timelineStyleAnchorDial => '日付アンカーを上下ドラッグで日移動';

  @override
  String get timelineStyleSticky => '日付アンカーを固定';

  @override
  String get timelineStyleSectionListAct => 'リスト';

  @override
  String get timelineStyleSwipe => '左スワイプ';

  @override
  String get timelineStyleSwipeSub => '右スワイプはノートブックデッキのままです';

  @override
  String get timelineStyleSwipeArchive => 'アーカイブ';

  @override
  String get timelineStyleSwipeNone => 'なし';

  @override
  String get timelineStyleEntrance => '表示モーション';

  @override
  String get timelineStyleEntranceSub => 'システムの「視差効果を減らす」がオンなら常にオフ';

  @override
  String get timelineStyleEntranceGrow => 'レール伸長';

  @override
  String get timelineStyleEntranceFade => 'フェード';

  @override
  String get timelineStyleEntranceNone => 'なし';

  @override
  String get timelineStyleBackToday => '今日から離れたら「今日へ戻る」を表示';

  @override
  String get timelineStyleJumpBack => 'ジャンプ後に「元の位置へ」を表示';

  @override
  String get timelinePreviewPinnedTitle => '今年の秋の読書リスト';

  @override
  String get timelinePreviewDraftTitle => '湖畔カフェのメモ';

  @override
  String get timelinePreviewAnniversary => '愛猫3歳';

  @override
  String get timelinePreviewOtdTitle => 'この冬いちばんの雪';

  @override
  String get timelinePreviewPostBTitle => '公園で5km朝ラン';

  @override
  String get timelinePreviewPostBBody =>
      '昨夜の雨上がりで空気が澄んでいた。蓮池のそばで3匹のゴールデンが駆け回っていて、帰りに熱いラテを買った。';

  @override
  String get timelinePreviewPostBLocation => '西湖公園';

  @override
  String get timelinePreviewPostATitle => '湖畔の風と焼き栗';

  @override
  String get timelinePreviewPostABody =>
      '夕暮れ前に堤防沿いを1時間ほど歩いた。柳の葉が黄色く色づき始めていた。\n帰り道に焼き栗を一袋買って、手のひらで温めながら帰った。';

  @override
  String get timelinePreviewPostALocation => '湖畔の堤防';

  @override
  String get timelinePreviewPostANotebook => '日常';

  @override
  String get timelinePreviewTagWalk => '散歩';

  @override
  String get timelinePreviewTagWinter => '冬';

  @override
  String get timelinePreviewTagRun => '運動';

  @override
  String get timelinePreviewCommentA1 => 'あの栗の半分を階下の猫にあげたら、本当に食べてくれた。';

  @override
  String get timelinePreviewCommentA2 => 'またあの店の前を通った。値上がりしていたけれどやっぱり一袋買った。';

  @override
  String get timelinePreviewCommentA2Quote => '帰り道に焼き栗を一袋買って';

  @override
  String get timelinePreviewCommentA3 => '今日も湖畔へ行った。柳の葉はもうすっかり落ちていた。';

  @override
  String get timelinePreviewCommentA4 =>
      '3週間後に読み返しても、あの日の湖畔の風と手のひらの栗の温もりを思い出す。';

  @override
  String get timelinePreviewCommentB1 => '夜になっても脚は少し痛いけれど、気分はとてもいい。';

  @override
  String get timelinePreviewTodo1 => '11月の写真を整理';

  @override
  String get timelinePreviewTodo2 => 'スタジオのメールに返信';

  @override
  String get aiDestinationTimelineStyle => 'タイムラインスタイル';

  @override
  String get aiSettingCalendarMoodAggregation => '複数日記の気分';

  @override
  String get aiSettingCalendarHeatBasis => 'ヒートマップ基準';

  @override
  String aiPromptSuggestEntities(String names) {
    return '記憶にある人物・場所・ペット（本文に言及があれば、これらの名前を優先して使ってください）：\n$names';
  }

  @override
  String get aiMemoryLogOpConfirm => '承認';

  @override
  String get aiMemoryLogOpReject => '却下';

  @override
  String get aiMemoryLogOpSuspend => '一時停止';

  @override
  String get aiMemoryLogOpResume => '再開';

  @override
  String get aiToolGetDiaryLinks => '日記リンクを確認';

  @override
  String aiToolLinkCount(int count) {
    return '$count 件のリンク';
  }

  @override
  String get aiToolListComments => 'コメントを表示';

  @override
  String aiToolCommentCount(int count) {
    return '$count 件のコメント';
  }

  @override
  String get aiToolUpdateComment => 'コメントを編集';

  @override
  String get aiToolDeleteComment => 'コメントを削除';

  @override
  String get aiToolListHabits => '習慣を表示';

  @override
  String aiToolHabitCount(int count) {
    return '$count 件の習慣';
  }

  @override
  String aiToolCreateHabit(String title) {
    return '習慣「$title」を作成';
  }

  @override
  String get aiToolUpdateHabit => '習慣を編集';

  @override
  String get aiToolLogHabitCheckin => '習慣を記録';

  @override
  String get aiToolDeleteHabit => '習慣を削除';

  @override
  String aiToolHabitCheckinsCount(int count) {
    return '$count 件の記録';
  }

  @override
  String get aiToolTodoStats => 'ToDo統計と実績を確認';

  @override
  String get aiToolListFocusSessions => 'フォーカス記録を表示';

  @override
  String aiToolFocusSessionCount(int count) {
    return '$count 件のフォーカス';
  }

  @override
  String get aiToolListTodoTags => 'ToDoタグを表示';

  @override
  String aiToolRenameTodoTag(String from, String to) {
    return 'ToDoタグ「$from」を「$to」に変更';
  }

  @override
  String aiToolDeleteTodoTag(String name) {
    return 'ToDoタグ「$name」を削除';
  }

  @override
  String aiToolEditTodoSections(String list) {
    return '「$list」のセクションを編集';
  }

  @override
  String aiToolDeleteTodoSection(String section) {
    return 'セクション「$section」を削除';
  }

  @override
  String get aiToolUpdateAnniversary => '記念日を編集';

  @override
  String dayStartNextDayTime(String time) {
    return '翌 $time';
  }

  @override
  String get settingsDayStartTitle => '1日の開始時刻';

  @override
  String get settingsDayStartMidnightValue => '00:00（デフォルト）';

  @override
  String get settingsDayStartHourGroup => '日付の切り替え時刻';

  @override
  String get settingsDayStartHourFooter =>
      '0時を過ぎてからこの時刻までの記録は前日として扱われます。実際の記録時刻は変更されず、いつでも 00:00 に戻せます。';

  @override
  String settingsDayStartExtendedHint(int hours) {
    return '$hours時間制';
  }

  @override
  String get settingsDayStartScopeGroup => '適用範囲';

  @override
  String get settingsDayStartScopeFooter =>
      '適用する機能を選べます。設定済みのリマインダー通知は実際の時刻通りに鳴ります。';

  @override
  String get settingsDayStartScopeDiaries => '日記';

  @override
  String get settingsDayStartScopeDiariesSubtitle =>
      '新規作成、タイムライン、カレンダー、今日の気分、統計、テンプレート';

  @override
  String get settingsDayStartScopeTodos => 'タスク・習慣・集中';

  @override
  String get settingsDayStartScopeTodosSubtitle => '今日ビュー、期限切れ判定、習慣の連続記録、集中統計';

  @override
  String get settingsDayStartTimeDisplayGroup => '深夜時刻の表示形式';

  @override
  String get settingsDayStartTimeDisplayExtended => '24時間超（25:30）';

  @override
  String get settingsDayStartTimeDisplayNextDay => '翌日表記（翌 01:30）';

  @override
  String get settingsDayStartPreviewTitle => 'プレビュー';

  @override
  String get settingsDayStartPreviewMidnight =>
      '12月9日 01:30 は通常通り 12月9日 として記録されます。';

  @override
  String settingsDayStartPreviewShifted(String time, String example) {
    return '12月9日 $time は 12月8日 に分類され、$example と表示されます。';
  }

  @override
  String get settingsDayStartScopeNoneActive => '有効にするには、下の適用範囲を1つ以上オンにしてください。';

  @override
  String get settingsDayStartTileSubtitleDiariesOnly => '日記のみ';

  @override
  String get settingsDayStartTileSubtitleTodosOnly => 'タスク・習慣・集中のみ';

  @override
  String publishTimeBelongsToDayHint(String cutoff, String day) {
    return '1日の開始が $cutoff のため、$day の記録になります。';
  }

  @override
  String get todoSettingsCalendarSync => 'ローカルカレンダー通知';

  @override
  String todoSettingsCalendarSyncSubtitle(int days) {
    return '今後 $days 日間のリマインダー付きタスクをシステムカレンダーへ自動同期して通知します';
  }

  @override
  String get todoSettingsCalendarPermission => 'カレンダー権限';

  @override
  String get todoSettingsCalendarPermissionWriteOnly => '追加のみ許可（フルアクセスが必要）';

  @override
  String get todoSettingsCalendarPermissionWriteOnlySubtitle =>
      'タスクの変更や完了時に予定を更新・削除するにはフルアクセスが必要です';

  @override
  String get todoSettingsCalendarPermissionRestricted => 'システムにより制限されています';

  @override
  String get todoSettingsCalendarPermissionDeniedNotice =>
      'リマインダーを同期するには、システム設定でカレンダーへのフルアクセスを許可してください。';

  @override
  String get todoSettingsCalendarTarget => '同期先カレンダー';

  @override
  String get todoSettingsCalendarTargetAuto => '自動（デフォルト）';

  @override
  String get todoSettingsCalendarTargetAutoSubtitle =>
      '確実に通知されるシステム標準カレンダーを優先します';

  @override
  String get todoSettingsCalendarCreateDedicated => '「Jotsy」専用カレンダーを作成';

  @override
  String get todoSettingsCalendarCreateDedicatedSubtitle =>
      'タスク予定を分けて管理します（一部 Android 端末ではカレンダー側で表示設定が必要です）';

  @override
  String get todoSettingsCalendarDedicatedName => 'Jotsy タスク';

  @override
  String get todoSettingsCalendarPrimaryTag => '標準';

  @override
  String get todoSettingsCalendarLocalTag => 'ローカル';

  @override
  String get todoSettingsCalendarHorizon => '同期範囲';

  @override
  String todoSettingsCalendarHorizonDays(int days) {
    return '今後 $days 日間';
  }

  @override
  String get todoSettingsCalendarIncludeHabits => '習慣リマインダーを含める';

  @override
  String get todoSettingsCalendarSyncNow => '今すぐ同期';

  @override
  String get todoSettingsCalendarSyncing => '同期中…';

  @override
  String get todoSettingsCalendarSyncedEmpty => '予定中のリマインダーなし';

  @override
  String todoSettingsCalendarSyncedCount(int count) {
    return '同期済み $count 件';
  }

  @override
  String get todoSettingsCalendarNoWritableError =>
      '書き込み可能なカレンダーが見つかりません。先にシステムカレンダーアプリを開いてください。';

  @override
  String get todoSettingsCalendarSyncFailed => 'カレンダー同期に失敗しました';

  @override
  String get todoSettingsCalendarExportIcs => 'リマインダーをカレンダー形式で書き出し (.ics)';

  @override
  String get todoSettingsCalendarExportIcsSubtitle =>
      'この OS では自動同期に対応していないため、今後 30 日間の予定を .ics で書き出してインポートできます';

  @override
  String get todoSettingsCalendarExportIcsEmpty =>
      '今後 30 日間に書き出せるリマインダー付きタスクがありません。';

  @override
  String todoSettingsCalendarExportIcsDone(int count) {
    return '$count 件のリマインダー予定を書き出しました';
  }

  @override
  String get todoSettingsCalendarExportIcsOpen => '開く';

  @override
  String get todoCalendarEventSourceFooter => 'Jotsy タスクから同期';

  @override
  String todoCalendarEventDueDate(String date) {
    return '期限：$date';
  }

  @override
  String get todoSettingsReliabilityCalendarSubtitle =>
      'バックグラウンド制限への備えとして、予定をシステムカレンダーにも同期します';

  @override
  String get todoSettingsMacOsCalendarNote =>
      'アプリ通知は Jotsy 起動中のみ表示されます。「ローカルカレンダー通知」をオンにすると、終了中でも macOS カレンダーから通知されます。';

  @override
  String get todoViewNext => 'これから';

  @override
  String get todoGroupSoon => '7日以内';

  @override
  String get todoGroupNoDate => '日付なし';

  @override
  String get todoGroupWaiting => 'あとで表示';

  @override
  String get todoEmptyNext => 'これからやることはありません';

  @override
  String get todoEmptyNextHint => '未完了のやることが期限の近い順にここに表示されます';

  @override
  String todoHeroSoon(int count) {
    return '7日以内に期限 $count';
  }

  @override
  String todoDueDaysLeft(String due, int days) {
    return '$due · あと$days日';
  }

  @override
  String todoLeadShowsFrom(String day) {
    return '$dayから表示';
  }

  @override
  String get todoLeadShowingNow => '今すぐ表示';

  @override
  String get todoLeadImmediate => 'すぐに表示';

  @override
  String get todoLeadDueDay => '期限日に表示';

  @override
  String todoLeadDaysBefore(int days) {
    return '期限の$days日前に表示';
  }

  @override
  String todoLeadDefault(String label) {
    return '$label（デフォルト）';
  }

  @override
  String get todoLeadSheetTitle => '表示タイミング';

  @override
  String get todoLeadSheetHint => 'それまでは「これから」の「あとで表示」にしまわれます。';

  @override
  String get todoSettingsRepeatLead => '繰り返しのやることの表示';

  @override
  String get todoSettingsRepeatLeadHint =>
      '表示タイミングを個別に設定していない繰り返しのやることに適用されます。一度きりのやることはすぐに表示されます。';

  @override
  String get homeWidgetKindQuickShortcut => 'シングルショートカット';

  @override
  String get homeWidgetKindQuickShortcutDescription =>
      'よく使う1つの操作を1×1アイコンや2×1カプセルで配置できます。';

  @override
  String get homeWidgetKindHabits => '習慣';

  @override
  String get homeWidgetKindHabitsDescription =>
      'リングをタップしてアプリを開かずに記録。1つまたは今日のすべてを表示。';

  @override
  String get homeWidgetQuickActionBrowse => '日記を見る';

  @override
  String get homeWidgetQuickActionHabit => '習慣';

  @override
  String get homeWidgetQuickActionFocus => '集中を開始';

  @override
  String get homeWidgetQuickActionMindMap => '新しいマインドマップ';

  @override
  String get homeWidgetQuickActionAi => 'AI に聞く';

  @override
  String get homeWidgetShortcutPickAction => '操作';

  @override
  String get homeWidgetShortcutShowStatus => '現在の状態を表示';

  @override
  String get homeWidgetShortcutStatusBrowse => 'すべての日記';

  @override
  String get homeWidgetShortcutStatusSearch => '日記を検索';

  @override
  String get homeWidgetShortcutStatusMindMap => '白紙から作成';

  @override
  String get homeWidgetShortcutStatusAi => '新しいチャット';

  @override
  String homeWidgetShortcutStatusHabit(int done, int total) {
    return '今日 $done / $total';
  }

  @override
  String homeWidgetShortcutStatusFocus(int minutes) {
    return '今日 $minutes 分';
  }

  @override
  String get homeWidgetStatsPrimaryMetric => 'メイン指標';

  @override
  String get homeWidgetStatsPrimaryMetricHint => '1×1〜2×2ではこの指標を表示';

  @override
  String get homeWidgetStatsMetricStreak => '連続日数';

  @override
  String get homeWidgetStatsMetricWrittenDays => '書いた日数';

  @override
  String get homeWidgetStatsMetricTotalEntries => '累計記事数';

  @override
  String get homeWidgetStatsMetricTotalWords => '累計文字数';

  @override
  String get homeWidgetStatsMetricMonthEntries => '今月の記事数';

  @override
  String get homeWidgetStatsMetricMonthWords => '今月の文字数';

  @override
  String get homeWidgetStatsMetricYearEntries => '今年の記事数';

  @override
  String get homeWidgetStatsTotalEntriesShort => '累計記事';

  @override
  String get homeWidgetStatsTotalWordsShort => '累計文字';

  @override
  String get homeWidgetStatsWrittenDaysShort => '書いた日';

  @override
  String get homeWidgetStatsUnitDays => '日';

  @override
  String get homeWidgetStatsUnitEntries => '件';

  @override
  String get homeWidgetStatsUnitWords => '字';

  @override
  String homeWidgetStatsLongest(int count) {
    return '最長 $count 日';
  }

  @override
  String homeWidgetStatsSince(String date) {
    return '$dateから';
  }

  @override
  String homeWidgetStatsMonthDelta(String value) {
    return '今月 +$value';
  }

  @override
  String get homeWidgetStatsMonthLabel => '今月';

  @override
  String get homeWidgetStatsNoEntriesYet => 'まだ日記がありません';

  @override
  String get homeWidgetYearPixelsRecent13Weeks => '気分・直近13週';

  @override
  String homeWidgetYearPixelsHappyDays(int count) {
    return '良い気分 $count 日';
  }

  @override
  String get homeWidgetFocusRunning => '集中中';

  @override
  String get homeWidgetFocusBreak => '休憩中';

  @override
  String get homeWidgetFocusPaused => '一時停止中';

  @override
  String homeWidgetFocusEndsAt(String time) {
    return '$time に終了';
  }

  @override
  String get homeWidgetFocusEndShort => '終了';

  @override
  String homeWidgetFocusRemainingMin(int minutes) {
    return '残り $minutes 分';
  }

  @override
  String get homeWidgetHabitsTitle => '今日の習慣';

  @override
  String homeWidgetHabitsDoneSummary(int done, int total) {
    return '$done / $total 達成';
  }

  @override
  String homeWidgetHabitsLeft(int count) {
    return 'あと $count 件';
  }

  @override
  String get homeWidgetHabitsAllDone => '今日はすべて達成';

  @override
  String homeWidgetHabitsStep(String step) {
    return '1回 $step';
  }

  @override
  String get homeWidgetHabitsDone => '達成';

  @override
  String get homeWidgetHabitsRestToday => '今日はお休み';

  @override
  String get homeWidgetHabitsOffToday => '今日は予定なし';

  @override
  String get homeWidgetHabitsEmptyTitle => '習慣がまだありません';

  @override
  String get homeWidgetHabitsEmptyHint => 'やることから作成';

  @override
  String get homeWidgetHabitsNoDueToday => '今日の予定はありません';

  @override
  String get homeWidgetHabitsWeekRate => '今週の達成率';

  @override
  String homeWidgetHabitsWeekTimes(int count) {
    return '今週 $count 回';
  }

  @override
  String get homeWidgetHabitsLogAction => '1回記録';

  @override
  String get homeWidgetHabitsMode => '表示';

  @override
  String get homeWidgetHabitsModeSingle => '1つ';

  @override
  String get homeWidgetHabitsModeToday => '今日のすべて';

  @override
  String get homeWidgetHabitsPick => 'どの習慣';

  @override
  String get homeWidgetHabitsPickHint => '削除された場合は「今日のすべて」に戻ります';

  @override
  String get homeWidgetHabitsTapRing => 'リングをタップ時';

  @override
  String get homeWidgetHabitsTapLog => '1回記録';

  @override
  String get homeWidgetHabitsTapOpen => '詳細を開く';

  @override
  String get homeWidgetNotebookSmallTap => '小サイズタップ時';

  @override
  String get homeWidgetNotebookSmallTapWrite => '新しく書く';

  @override
  String get homeWidgetNotebookSmallTapOpen => 'ノートを開く';

  @override
  String homeWidgetTodosMoreLeft(int count) {
    return 'ほか $count 件';
  }

  @override
  String get homeWidgetSampleHabit1 => '水を飲む';

  @override
  String get homeWidgetSampleHabit2 => 'ランニング';

  @override
  String get homeWidgetSampleHabit3 => '単語学習';

  @override
  String get homeWidgetSampleHabit4 => '早寝';

  @override
  String get homeWidgetSampleHabitUnit3 => '語';

  @override
  String homeWidgetsInstalledSummary(int count) {
    return '$count個配置済み・タップして編集';
  }

  @override
  String get homeWidgetsFilterAll => 'すべて';

  @override
  String get homeWidgetsQuickShortcutsTitle => 'シングルショートカット';

  @override
  String get homeWidgetsQuickShortcutsHint => 'タップですぐホームに追加';

  @override
  String homeWidgetsSizeMatchTitle(String size) {
    return '$size に対応';
  }

  @override
  String homeWidgetsSizeMatchCount(int count) {
    return '$count 種類';
  }

  @override
  String get homeWidgetsBadgeNew => '新着';

  @override
  String get settingsFeaturesMcp => 'MCP サーバー';

  @override
  String get settingsFeaturesMcpSubtitle => '内蔵 AI ツールを外部 AI クライアントにローカル公開';

  @override
  String get mcpSettingsTitle => 'MCP サーバー';

  @override
  String get mcpEntrySubtitleStopped => '停止中';

  @override
  String mcpEntrySubtitleRunning(int port) {
    return '稼働中・ポート $port';
  }

  @override
  String get mcpEntrySubtitleError => '起動に失敗しました';

  @override
  String get mcpStatusRunning => '稼働中';

  @override
  String get mcpStatusStarting => '起動中…';

  @override
  String get mcpStatusStopped => '停止中';

  @override
  String get mcpStatusError => '起動失敗';

  @override
  String mcpStatusToolsCount(int count) {
    return '$count 個のツール';
  }

  @override
  String mcpStatusSessionsCount(int count) {
    return '$count 件のアクティブセッション';
  }

  @override
  String get mcpEnableSwitch => 'MCP サーバーを有効にする';

  @override
  String get mcpEnableSwitchSubtitle => 'Jotsy の実行中にローカル接続を待機します';

  @override
  String get mcpEndpointLabel => 'エンドポイント';

  @override
  String get mcpLanEndpointsLabel => 'LAN アドレス';

  @override
  String get mcpCopyEndpoint => 'URL をコピー';

  @override
  String get mcpEndpointCopied => 'エンドポイント URL をコピーしました';

  @override
  String get mcpCopyClientConfig => 'クライアント設定';

  @override
  String mcpViewTools(int count) {
    return 'ツール ($count)';
  }

  @override
  String get mcpRetryStart => '再試行';

  @override
  String get mcpGroupAccess => 'アクセスとネットワーク';

  @override
  String get mcpTokenTitle => 'アクセストークン';

  @override
  String get mcpTokenShow => 'トークンを表示';

  @override
  String get mcpTokenHide => 'トークンを隠す';

  @override
  String get mcpTokenCopy => 'トークンをコピー';

  @override
  String get mcpTokenCopied => 'アクセストークンをコピーしました';

  @override
  String get mcpTokenRegenerate => 'トークンを再生成';

  @override
  String get mcpTokenRegenerateConfirmTitle => 'アクセストークンを再生成しますか？';

  @override
  String get mcpTokenRegenerateConfirmBody =>
      '古いトークンを使用している MCP クライアントは切断され、設定の更新が必要になります。';

  @override
  String get mcpTokenRegenerated => '新しいアクセストークンを生成しました';

  @override
  String get mcpPortTitle => 'ポート';

  @override
  String get mcpPortDialogTitle => 'MCP サーバーポート';

  @override
  String get mcpPortDialogHint => '1024〜65535 のポート番号を入力してください';

  @override
  String get mcpPortInvalid => 'ポートは 1024 から 65535 の整数で指定してください';

  @override
  String get mcpAllowLanTitle => 'LAN からのアクセスを許可';

  @override
  String get mcpAllowLanSubtitle => '0.0.0.0 で待ち受け、同じ LAN 上の端末からトークン付きで接続できます';

  @override
  String get mcpGroupPermissions => 'ツール権限とプライバシー';

  @override
  String get mcpAllowWritesTitle => 'データの変更を許可';

  @override
  String get mcpAllowWritesSubtitle =>
      '日記・タスク・習慣・タグ・ノート・テンプレート・安全な設定の作成や編集を許可します';

  @override
  String get mcpAllowDeletesTitle => 'データの削除を許可';

  @override
  String get mcpAllowDeletesSubtitle =>
      '日記のゴミ箱移動やタスク・習慣・コメント・タグ・テンプレートの削除を許可します';

  @override
  String get mcpAllowImagesTitle => '写真の閲覧を許可';

  @override
  String get mcpAllowImagesSubtitle =>
      'view_images ツールを公開し、閲覧可能な日記内の写真をクライアントから確認できるようにします';

  @override
  String get mcpDataScopeTitle => 'データ範囲と除外設定';

  @override
  String get mcpDataScopeSubtitle => '送信するフィールド、除外するノートやタグ、1 回あたりの文字数上限を設定します';

  @override
  String get mcpPermissionsFooter =>
      'プライベートノート、ゴミ箱、未開封のタイムカプセルは MCP 経由では一切アクセスできません。アクセストークンはこの端末のみに保存され、バックアップや同期には含まれません。';

  @override
  String get mcpGroupActivity => '最近の呼び出し';

  @override
  String get mcpActivityClear => 'クリア';

  @override
  String get mcpActivityEmpty =>
      'MCP ツールの呼び出し履歴はまだありません。外部クライアントから呼び出されるとここに表示され、変更操作は元に戻せます。';

  @override
  String get mcpActivityUndone => '取り消し済み';

  @override
  String get mcpActivityOpenPage => '開く';

  @override
  String get mcpActivityUndo => '元に戻す';

  @override
  String get mcpClientConfigTitle => 'MCP クライアントを接続';

  @override
  String get mcpClientConfigHint =>
      'Cursor、Claude Desktop、Windsurf、Cherry Studio など Streamable HTTP 対応クライアントに貼り付けて利用できます。';

  @override
  String get mcpClientConfigJsonTab => 'JSON 設定';

  @override
  String get mcpClientConfigCliTab => 'Claude Code CLI';

  @override
  String get mcpClientConfigCopied => '設定をコピーしました';

  @override
  String mcpToolsSheetTitle(int count) {
    return '利用可能なツール ($count)';
  }

  @override
  String get mcpToolsSheetSubtitle =>
      'Jotsy 内蔵 AI ツールと同一のツール群で、有効な機能と MCP 権限に応じて公開されます。';

  @override
  String get mcpToolBadgeRead => '読取';

  @override
  String get mcpToolBadgeWrite => '変更';

  @override
  String get mcpToolBadgeDelete => '削除';

  @override
  String get mcpToolBadgeNavigate => '遷移';

  @override
  String get mcpToolGroupApp => 'アプリとガイド';

  @override
  String get mcpToolGroupDiaries => '日記とコメント';

  @override
  String get mcpToolGroupOrganize => 'ノートとタグ';

  @override
  String get mcpToolGroupTemplates => 'テンプレート';

  @override
  String get mcpToolGroupCalendar => 'タスク・習慣・カレンダー';

  @override
  String get mcpToolGroupMemory => 'メモリ';

  @override
  String get mcpToolGroupSettings => '設定';

  @override
  String get mcpToolGroupNavigation => 'ページ移動';

  @override
  String get weatherOnceTitle => 'この場所の天気を調べますか？';

  @override
  String get weatherOncePurpose =>
      '今回のみ、選択した場所の緯度と経度を小数第 1 位に丸めて Open-Meteo に送信します。住所や日記の本文は送りません。気象データ：Open-Meteo（open-meteo.com、CC BY 4.0）。';

  @override
  String get weatherOnceAllow => '今回のみ調べる';

  @override
  String weatherCondition(String condition) {
    String _temp0 = intl.Intl.selectLogic(condition, {
      'clear': '晴れ',
      'cloudy': '晴れ時々曇り',
      'overcast': '曇り',
      'fog': '霧',
      'drizzle': '霧雨',
      'rain': '雨',
      'freezing': '着氷性の雨',
      'snow': '雪',
      'showers': 'にわか雨',
      'storm': '雷雨',
      'other': '現在の天気',
    });
    return '$_temp0';
  }

  @override
  String get logRecordingTitle => 'ログの記録';

  @override
  String get logRecordingInfo =>
      '記録を開始し、この画面を離れて問題を再現してください。30 分後に自動で停止し、端末に保存します。';

  @override
  String get logRecordingPrivacy =>
      'アプリの操作、データベース処理や通信の所要時間、エラーの種類、カーソル位置を記録します。日記の本文、パスワード、鍵は記録せず、ログの自動送信もしません。';

  @override
  String get logRecordingStart => '記録を開始';

  @override
  String get logRecordingActive => 'ログを記録中';

  @override
  String get logRecordingStop => '停止して保存';

  @override
  String get logRecordingFailed => '記録できませんでした。空き容量を確認して再試行してください。';

  @override
  String get logRecordingHistory => '端末に保存済み';

  @override
  String get logRecordingEmpty => '保存済みのログはありません';

  @override
  String get logRecordingDelete => 'この端末からログを削除しますか？';

  @override
  String get logRecordingExported => 'ログを書き出しました';

  @override
  String get logRecordingFileError => 'ログファイルにアクセスできません。もう一度お試しください。';

  @override
  String get settingsSearchTooltip => '設定を検索';

  @override
  String get settingsSearchHint => '設定や機能を検索';

  @override
  String get settingsSearchEmptyTip => '設定名・グループ・説明で検索でき、スペース区切りで複数語に対応します';

  @override
  String get settingsSearchGroupMore => 'その他';

  @override
  String get settingsSearchCommonTitle => 'よく使う設定';

  @override
  String settingsSearchResultCount(int count) {
    return '$count 件の設定';
  }

  @override
  String get settingsSearchNoResults => '一致する設定が見つかりません';

  @override
  String get settingsSearchNoResultsDetail => '別のキーワードを試すか、カテゴリ絞り込みを解除してください';

  @override
  String get settingsSearchInAllCategories => 'すべての設定から検索';

  @override
  String settingsSearchRemoveCategory(String category) {
    return '「$category」の絞り込みを解除';
  }

  @override
  String get settingsSearchThemeMode => 'テーマモード';

  @override
  String get settingsSearchThemeColor => 'テーマカラー';

  @override
  String get settingsSearchDarkModeKeywords => 'ダーク ライト 夜間 システム 外観';

  @override
  String get settingsSearchThemeColorKeywords => 'カラー パレット モノクロ 白黒 配色';

  @override
  String get settingsSearchBackgroundKeywords => '壁紙 写真 背景画像 ぼかし ガラス すりガラス 透明';

  @override
  String get settingsSearchBackupKeywords =>
      'バックアップ 復元 ZIP パスワード 暗号化 クラウド WebDAV OneDrive';

  @override
  String get settingsSearchExportImportKeywords =>
      '書き出し エクスポート インポート 取り込み PDF Word EPUB Markdown HTML CSV';

  @override
  String get settingsSearchDayStartKeywords => '日付変更 深夜 24時間 30時間 一日の始まり';

  @override
  String get settingsSearchSecurityKeywords => 'ロック パスコード パターン プライバシー セキュリティ';

  @override
  String get settingsSearchBiometricKeywords => '指紋 顔認証 生体認証';

  @override
  String get settingsSearchSecureScreenKeywords => 'スクリーンショット 画面録画 撮影防止';

  @override
  String get settingsSearchTypographyKeywords => 'フォント 書体 文字サイズ 行間 字間 段落 インデント';

  @override
  String get settingsSearchNavBarKeywords =>
      'ナビゲーションバー タブバー サイドバー ホーム 並び替え 非表示';

  @override
  String get settingsSearchSyncKeywords => '同期 LAN Wi-Fi QR ペアリング デバイス';

  @override
  String get settingsSearchAiKeywords =>
      'AI チャット エージェント モデル API キー ペルソナ メモリ プロンプト';

  @override
  String get settingsSearchMcpKeywords => 'MCP サーバー HTTP トークン ポート ローカル API';
}
