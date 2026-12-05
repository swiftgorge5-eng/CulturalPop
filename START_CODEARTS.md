> V12 更新：先按 START_TRACK1.md 和 CODEARTS_TASK.md 完成赛题对照与部署。本文件下方保留 V11 原生编译步骤；APIG/FunctionGraph 已不再是主部署前提。

# 用 CodeArts 打开并构建 CulturalPop V11

这个 ZIP 是鸿蒙原生源码工程，不是网页或已签名安装包。V11 的界面、相机、应用资源、云端代码与配置保持原样。本包只更新构建入口和使用说明。

## 1. 在码道打开

解压后，在 **CodeArts 码道 IDE → 文件 → 打开项目**，选中 **CulturalPop_HarmonyOS** 文件夹（应直接看见 `entry`、`AppScope` 和 `build-profile.json5`）。IDE 用于打开和编辑；下一步的原生编译交给 CodeArts Build，不必在自己的电脑安装 DevEco Studio。

## 2. 在 CodeArts Build 编译

1. 把工程文件放进队伍的 **CodeArts Repo**。仓库根目录应直接包含 `entry` 和 `AppScope`，不要再套一层解压目录。不要提交密钥或签名证书密码。
2. **CodeArts Build → 新建构建任务 → 图形化构建**，选刚才的仓库和分支。
3. 添加 **HarmonyOS 构建** 步骤，工具版本选 **HarmonyOS-5.0.0-API12**。命令填写：

   ```sh
   sh scripts/build_codearts.sh debug
   ```

4. 保存并运行。日志应打印 `HAP: ...`。可选加 **上传软件包到软件发布库** 步骤，构建包路径填写 `entry/build/**/outputs/**/*.hap`，签名后按需要选择准确的产物路径。发布构建用 `sh scripts/build_codearts.sh release`，对应 `.app`。也可参考 `codearts.build.example.yml` 配置代码化构建。
5. 要装到鸿蒙手机上，需要签名的 HAP 和适用于该设备的调试 Profile。源码包不带证书或密钥，单纯构建出一个未签名 HAP 不代表可以安装。签名请使用队伍自己的受保护构建配置。此包未配置签名；按华为签名指南配置有效的 `app.signingConfigs` 后，让产品 `default` 的 `signingConfig` 指向所选配置，或在构建后给未签名 HAP 签名。不要把密码写入仓库。

若构建日志显示找不到 Hvigor，先确认添加的是 **HarmonyOS 构建** 步骤，不是通用 Shell 步骤。如执行机以非标准位置提供官方 Hvigor，可把该可执行文件的绝对路径通过 `HVIGOR_BIN` 传入。脚本不会从第三方地址下载工具。

## 3. 安装后怎么看

在鸿蒙真机授权相机权限，拍一张图，再试相册和重拍。不开华为云也能先验证相机、相册和本机 OCR。华为云分析仍需配置云入口和隐私政策地址，详见 `release/HUAWEI_CLOUD.md`；不要把 MaaS 密钥填进客户端。

[华为：码道打开项目](https://support.huaweicloud.com/intl/zh-cn/usermanual-codeartsagent/codeartsagent_ug_0002.html) · [华为：CodeArts Build 的 HarmonyOS 构建](https://support.huaweicloud.com/usermanual-codeci/codeci_ug_0115.html) · [华为：Hvigor 命令行](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/ide-hvigor-commandline)

验证范围：工程文件和已有测试可在本地复核；是否在队伍 CodeArts 执行机上成功编译、签名并上机，须分别以构建日志和设备结果为准。
